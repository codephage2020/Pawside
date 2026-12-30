import AppKit
import Carbon
import Combine
import Foundation

// MARK: - AI-Native Bridge Runtime Hub

@MainActor
final class PawBridgeHub: ObservableObject {
    static let protocolVersion = 1

    static var appVersion: String {
        if let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
           !v.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return v
        }
        return "1.0"
    }

    struct BaseState {
        let hidden: Bool
        let corner: String
        let size: String
        let focusing: Bool
        let focusRemaining: Int?
        let roster: [PawPetDescriptor]
    }

    // MARK: Published State

    @Published private(set) var settings: PawBridgeSettings
    @Published private(set) var runtimeInfo: PawRuntimeInfo?
    @Published private(set) var isRunning: Bool = false
    @Published private(set) var activeBubble: PawBubbleItem?
    @Published private(set) var activeStatuses: [PawAgentStatus] = [] {
        didSet {
            if !codexStatusIDs.isEmpty { codexStatusIDs.formIntersection(activeStatuses.map(\.id)) }
            guard !replyLabels.isEmpty else { return }
            replyLabels = replyLabels.filter { id, receipt in
                activeStatuses.contains { $0.id == id && $0.updatedAt == receipt.revision }
            }
        }
    }
    // A model may take a few seconds to start its next tool. Only replace
    // the exact progress revision seen on delivery, locally. The wire state
    // remains the agent's own report. Never keep any of the reply itself.
    private var replyLabels: [String: (revision: Date, message: String)] = [:]
    // A success or failed-delivery receipt can outlive its task. Ownership
    // stays local and is revoked on replacement, dismissal or expiration.
    private var codexStatusIDs: Set<String> = []
    var displayStatuses: [PawAgentStatus] {
        guard !replyLabels.isEmpty else { return activeStatuses }
        return activeStatuses.map { item in
            guard let receipt = replyLabels[item.id], item.updatedAt == receipt.revision else { return item }
            var display = item
            display.label = receipt.message
            display.detail = nil
            display.state = .thinking
            return display
        }
    }

    private func acknowledge(_ source: String, message: String) {
        guard !resetting, settings.enabled, settings.allowInteractiveAsk else { return }
        guard let task = activeStatuses.singleTask(for: source),
              task.state == .waiting || task.state == .working || task.state == .thinking,
              !questions.contains(where: { $0.source.localizedCaseInsensitiveCompare(source) == .orderedSame }),
              !receivers.contains(where: { $0.source.localizedCaseInsensitiveCompare(source) == .orderedSame }) else { return }
        replyLabels[task.id] = (task.updatedAt, task.pluginID == nil ? message : "已回复，等待应用继续")
    }
    @Published private(set) var questions: [PawAskRequest] = []
    @Published private(set) var receivers: [PawCommandReceiver] = []
    private(set) lazy var codex = PawCodexTasks(hub: self)
    let plugins = PawPlugins()
    // This window's diagnostics contain only event type and time. They are
    // never persisted or included in the public bridge snapshot/event feed.
    @Published private(set) var codexHookActivity: [String: Date] = [:]
    @Published private(set) var codexMigrationIssue: String?

    func recordCodexHook(_ event: PawCodexHook.Event, at date: Date) {
        codexHookActivity[event.rawValue] = date
    }

    // A single switch owns the lifecycle. Keep the former preferences field
    // as a projection for existing views and older app installations.
    func codexPluginChanged(enabled: Bool) {
        if !enabled { codexHookActivity.removeAll() }
        if enabled { codexMigrationIssue = nil }
        guard settings.allowCodexTasks != enabled else { return }
        settings.allowCodexTasks = enabled
        if !testingMode { settings.save() }
        if !enabled { resetCodex() }
        onStateChanged?()
    }
    /// The first unconfirmedCount entries may have reached a client that disconnected.
    var onUndelivered: ((_ source: String, _ entries: [String], _ unconfirmedCount: Int) -> Void)?
    func replaceCodexReceivers(_ requests: [PawCommandReceiver]) {
        receivers = receivers.filter { !$0.isDesktopTask } + requests
    }

    /// The title, delivery path and receipt can all change while an editor
    /// has focus. They are presentation data, never a routing credential.
    func currentReceiver(_ original: PawCommandReceiver) -> PawCommandReceiver? {
        receivers.first { $0.id == original.id && $0.source == original.source &&
            $0.expiresAt == original.expiresAt && $0.desktop == original.desktop }
    }

    func questionReceiver(_ question: PawAskRequest) -> PawCommandReceiver? {
        guard question.desktopTask == true else { return nil }
        return receivers.first { $0.isDesktopTask && $0.source == question.source }
    }
    var pendingAsk: PawAskRequest? { questions.first }
    private(set) var askError = ""
    @Published private(set) var activeIMEHint: PawIMEHint? {
        didSet {
            localInputExpiry?.cancel()
            localInputExpiry = nil
        }
    }
    // Plugin input badges are local UI. Their lifetime is independent of
    // the bridge server, its periodic cleanup and its event stream.
    private var localInputExpiry: Task<Void, Never>?
    var hasLocalInputHint: Bool { localInputExpiry != nil }
    // A momentary input-source badge belongs next to the cursor. Keep the
    // connection guide and the meadow steady while users switch keyboards.
    var inboxHint: PawIMEHint? {
        guard let hint = activeIMEHint, hint.source != "system-ime" || !hint.suggestions.isEmpty else { return nil }
        return hint
    }
    @Published private(set) var imeLanguage: String?
    @Published private(set) var imeBadge: String?
    @Published private(set) var imeSourceName: String?
    @Published private(set) var recentEvents: [PawBridgeEvent] = []

    // MARK: App Integration Callbacks

    var onSnapshotBase: (() -> BaseState)?
    var onAct: ((PawActRequest) -> Bool)?
    var onDrawing: ((PawDrawingRequest) -> PawDrawingReceipt)?
    var onCancelDrawings: (() -> Void)?
    var onPetLink: ((PawLinkRequest) -> PawLinkReceipt)?
    var onCancelPetLinks: (() -> Void)?
    var onPlaySoundForPet: ((String?) -> Void)?
    var onMoodReaction: ((PawMood, String?) -> Void)?
    var onStateChanged: (() -> Void)?

    // MARK: Internal State

    private static let maxRecentEvents = 60
    static let maxActiveStatuses = 8
    private static let resolvedAskCacheTTL: TimeInterval = 300
    private static let maxCachedAnswers = 64
    private static let maxPending = 8
    private static let commandNames = ["local.pawside.bridge.command", "local.pawtrio.bridge.command"]

    private var server: PawBridgeServer?
    private var cleanupTimer: Timer?
    private var imeObserver: NSObjectProtocol?
    private var commandObservers: [NSObjectProtocol] = []

    private var eventSeq: Int = 0
    private var askWaiters: [String: @Sendable (PawAskResponse) -> Void] = [:]
    private var listeners: [String: @Sendable (PawCommandReply) -> Void] = [:]
    private var tickets: [String: String] = [:]
    private var resolvedAsks: [String: (response: PawAskResponse, expiresAt: Date, desktop: Bool)] = [:]
    private var resetting = false
    private var lastSoundAt: TimeInterval = -.infinity

    private var started: Bool = false
    // Launch Services can deliver URLs before applicationDidFinishLaunching.
    // Only this first launch interval may hold events for later delivery.
    private var launchURLs: [URL]? = []
    private var testingMode: Bool = false
    private var lastInputSourceID: String?

    init(settings: PawBridgeSettings? = nil) {
        self.settings = settings ?? PawBridgeSettings.load()
    }

    // MARK: Lifecycle

    func start(testing: Bool = false) {
        if started { stop() }
        let pending = launchURLs ?? []
        launchURLs = nil
        started = true
        testingMode = testing
        plugins.start(hub: self, defaults: testing ? nil : prefs, testing: testing)
        codexMigrationIssue = nil
        do {
            try plugins.migrateCodexIfNeeded(wasEnabled: settings.allowCodexTasks)
            codexPluginChanged(enabled: plugins.codexEnabled)
        } catch {
            // Fail closed without overwriting the user's consent during
            // recovery. The next launch can retry an interrupted migration.
            codexMigrationIssue = "Codex 联动暂时停用。请到插件中检查设置。" + error.localizedDescription
            settings.allowCodexTasks = false
        }
        connect()
        for url in pending { handleURL(url) }
    }

    func stop() {
        launchURLs = nil
        started = false
        disconnect()
        plugins.stop()
    }

    private func connect() {
        guard started else { return }
        if settings.enabled && (!testingMode || ProcessInfo.processInfo.environment["PAW_BRIDGE_TEST_SERVER"] == "1") {
            startServer()
        }
        configureObservers()
        if settings.enabled && (isRunning || testingMode) { startCleanupTimer() }
        onStateChanged?()
    }

    func retryConnection() {
        guard !isRunning else { return }
        connect()
    }

    private func configureObservers() {
        removeObservers()
        if !sharesInputSource {
            imeBadge = nil
            imeLanguage = nil
            imeSourceName = nil
            if !hasLocalInputHint { clearSourceBadge() }
        }
        configureInputSourceObserver()
        if !testingMode && isRunning && settings.allowShortcuts {
            registerDistributedCommandObserver()
        }
    }

    private func resetCodex() {
        // Remove queued questions from the back first. Closing each task
        // separately could briefly announce another question being revoked.
        for question in questions.reversed() where question.desktopTask == true {
            resolveAsk(id: question.id, status: "cancelled")
        }
        codex.reset()
        clearCodexStatus()
        // Keep cancellation receipts for waiting clients. Re-enabling the
        // plugin must not make an old turn's private answers retrievable.
        for (id, item) in resolvedAsks where item.desktop && item.response.status == "answered" {
            resolvedAsks[id] = nil
            tickets[id] = nil
        }
    }

    private func cancelConversations() {
        resetting = true
        resetCodex()
        for question in questions { resolveAsk(id: question.id, status: "cancelled") }
        for receiver in receivers { cancelListener(id: receiver.id) }
        resetting = false
    }

    private func disconnect() {
        onCancelDrawings?()
        onCancelPetLinks?()
        stopCleanupTimer()
        plugins.resetRemote()
        removeObservers()
        cancelConversations()
        stopServer()
        lastInputSourceID = nil
        activeBubble = nil
        activeIMEHint = nil
        activeStatuses = []
        imeLanguage = nil
        imeBadge = nil
        imeSourceName = nil
        clearActivity()
        resolvedAsks.removeAll()
        tickets.removeAll()
        lastSoundAt = -.infinity
        onStateChanged?()
    }

    func clearActivity() {
        recentEvents.removeAll()
        codexHookActivity.removeAll()
    }

    func updateSettings(_ mutate: (inout PawBridgeSettings) -> Void) {
        let old = settings
        var next = old
        mutate(&next)
        if started, next.allowCodexTasks != old.allowCodexTasks {
            if plugins.codexEnabled != next.allowCodexTasks {
                do { try plugins.setEnabled(next.allowCodexTasks, id: PawPlugin.codexID) }
                catch { codexMigrationIssue = error.localizedDescription }
            }
            next.allowCodexTasks = plugins.codexEnabled
        }
        guard next != old else { return }
        settings = next
        if !testingMode { settings.save() }
        guard started else { return }
        if next.enabled != old.enabled || next.preferredPort != old.preferredPort {
            if old.enabled { disconnect() }
            if next.enabled { connect() }
            else { configureInputSourceObserver() }
            return
        }
        if old.allowActionCreation && !next.allowActionCreation { onCancelDrawings?() }
        if old.allowInteractiveAsk && !next.allowInteractiveAsk {
            replyLabels.removeAll()
            cancelConversations()
        }
        if old.showIMESwitchBadge != next.showIMESwitchBadge || old.allowShortcuts != next.allowShortcuts {
            configureObservers()
        }
        onStateChanged?()
    }

    var quiet: Bool {
        guard let base = onSnapshotBase?() else { return false }
        return base.hidden || (settings.quietDuringFocus && base.focusing)
    }

    private func cue(_ pet: String?) {
        let now = ProcessInfo.processInfo.systemUptime
        guard settings.enableSoundCues, !quiet, now - lastSoundAt >= 3 else { return }
        lastSoundAt = now
        onPlaySoundForPet?(pet)
    }

    // MARK: Speech Bubbles

    @discardableResult
    func say(
        id: String? = nil,
        pet: String? = nil,
        source: String = "agent",
        title: String? = nil,
        text: String,
        subtitle: String? = nil,
        mood: PawMood = .neutral,
        progress: Double? = nil,
        ttl: Double? = 5.5,
        sound: Bool = false,
        anchor: PawAnchorMode = .pet
    ) -> PawBubbleItem {
        let now = Date()
        let cleanedId = id?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedId = (cleanedId?.isEmpty == false) ? cleanedId! : UUID().uuidString
        let cleanSource = source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "agent" : source.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanPet = nonEmptyTrimmed(pet)

        let createdAt: Date
        if let existing = activeBubble, existing.id == resolvedId {
            createdAt = existing.createdAt
        } else {
            createdAt = now
        }

        let clampedProgress = normalizedProgress(progress)
        let ttl = duration(ttl, fallback: 5.5)
        let expiresAt: Date?
        if let ttl, ttl > 0 {
            expiresAt = now.addingTimeInterval(ttl)
        } else {
            expiresAt = nil
        }

        let item = PawBubbleItem(
            id: resolvedId,
            pet: cleanPet,
            source: cleanSource,
            title: nonEmptyTrimmed(title),
            text: text,
            subtitle: nonEmptyTrimmed(subtitle),
            mood: mood,
            progress: clampedProgress,
            ttl: ttl,
            sound: sound,
            anchor: anchor,
            createdAt: createdAt,
            updatedAt: now,
            expiresAt: expiresAt
        )
        let changed = activeBubble?.id != resolvedId || activeBubble?.mood != mood || activeBubble?.pet != cleanPet
        activeBubble = item
        if changed && pendingAsk == nil {
            if sound { cue(cleanPet) }
            if !quiet { onMoodReaction?(mood, cleanPet) }
        }

        var payload: [String: String] = [
            "id": item.id,
            "source": item.source,
            "mood": item.mood.rawValue,
            "text": item.text
        ]
        if let pet = item.pet { payload["pet"] = pet }
        if let title = item.title { payload["title"] = title }
        emitEvent(type: "say", source: item.source, payload: payload)
        onStateChanged?()
        return item
    }

    func dismissBubble(id: String? = nil) {
        guard let current = activeBubble else { return }
        if let id, !id.isEmpty, current.id != id { return }
        activeBubble = nil
        emitEvent(type: "bubble.dismissed", source: "user", payload: ["id": current.id])
        onStateChanged?()
    }

    // MARK: Agent Statuses

    func setCodexStatus(source: String, state: PawAgentRunState, label: String, progress: Double? = nil, ttl: Double) {
        guard plugins.codexEnabled, settings.enabled, settings.allowCodexTasks, settings.allowInteractiveAsk else { return }
        setStatus(source: source, state: state, label: label, progress: progress, ttl: ttl, codexOwned: true)
    }

    func clearCodexStatus(source: String? = nil) {
        for item in activeStatuses where codexStatusIDs.contains(item.id) && (source == nil || item.source == source) {
            clearStatus(id: item.id, source: item.source)
        }
    }

    @discardableResult
    func setStatus(
        source: String,
        sessionId: String? = nil,
        state: PawAgentRunState,
        label: String,
        detail: String? = nil,
        progress: Double? = nil,
        pet: String? = nil,
        ttl: Double? = nil,
        pluginID: String? = nil,
        codexOwned: Bool = false
    ) -> PawAgentStatus {
        let now = Date()
        let cleanSource = source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "agent" : source.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanSession = nonEmptyTrimmed(sessionId)
        let cleanPet = nonEmptyTrimmed(pet)
        let escaped = cleanSource.replacingOccurrences(of: "%", with: "%25").replacingOccurrences(of: ":", with: "%3A")
        let statusId = cleanSession.map { "\(escaped):\($0)" } ?? escaped
        let clampedProgress = normalizedProgress(progress)
        let ttl = duration(ttl, fallback: 300)

        if state == .idle {
            activeStatuses.removeAll { $0.id == statusId }
            let cleared = PawAgentStatus(
                id: statusId,
                source: cleanSource,
                sessionId: cleanSession,
                state: .idle,
                label: label,
                detail: nonEmptyTrimmed(detail),
                progress: clampedProgress,
                pet: cleanPet,
                updatedAt: now,
                expiresAt: nil
            )
            emitEvent(type: "status.cleared", source: cleanSource, payload: [
                "id": statusId,
                "source": cleanSource
            ])
            onStateChanged?()
            return cleared
        }

        let previousState = activeStatuses.first(where: { $0.id == statusId })?.state

        let expiresAt: Date?
        if let ttl {
            expiresAt = ttl > 0 ? now.addingTimeInterval(ttl) : nil
        } else {
            switch state {
            case .success, .error:
                expiresAt = now.addingTimeInterval(8.0)
            case .thinking, .working, .waiting:
                expiresAt = now.addingTimeInterval(300.0)
            case .idle:
                expiresAt = nil
            }
        }

        let status = PawAgentStatus(
            id: statusId,
            source: cleanSource,
            sessionId: cleanSession,
            state: state,
            label: label,
            detail: nonEmptyTrimmed(detail),
            progress: clampedProgress,
            pet: cleanPet,
            updatedAt: now,
            expiresAt: expiresAt,
            pluginID: pluginID
        )

        // Publish one coherent update even when a progress stream runs at high frequency.
        if codexOwned { codexStatusIDs.insert(statusId) }
        else { codexStatusIDs.remove(statusId) }
        activeStatuses = [status] + activeStatuses.filter { $0.id != statusId }.prefix(Self.maxActiveStatuses - 1)

        if previousState != state && !quiet && pendingAsk == nil && activeBubble == nil &&
            activeIMEHint == nil && activeStatuses.primaryStatus?.id == statusId {
            onMoodReaction?(state.mood, cleanPet)
        }

        var payload: [String: String] = [
            "id": status.id,
            "source": status.source,
            "state": status.state.rawValue,
            "label": status.label
        ]
        if let pet = status.pet { payload["pet"] = pet }
        if let session = status.sessionId { payload["sessionId"] = session }
        emitEvent(type: "status.updated", source: cleanSource, payload: payload)
        onStateChanged?()
        return status
    }

    func dismissPluginStatus(_ item: PawAgentStatus) {
        // The visible label may include a short local acknowledgement.
        guard item.pluginID != nil, activeStatuses.contains(where: {
            $0.id == item.id && $0.pluginID == item.pluginID && $0.updatedAt == item.updatedAt
        }) else { return }
        clearStatus(id: item.id)
    }

    func clearStatus(id: String? = nil, source: String? = nil) {
        let cleanId = nonEmptyTrimmed(id)
        let cleanSource = nonEmptyTrimmed(source)

        if cleanId == nil && cleanSource == nil {
            guard !activeStatuses.isEmpty else { return }
            activeStatuses.removeAll()
            emitEvent(type: "status.cleared", source: "agent", payload: ["scope": "all"])
            onStateChanged?()
            return
        }

        let before = activeStatuses.count
        activeStatuses.removeAll { item in
            if let cleanId, item.id != cleanId { return false }
            if let cleanSource, item.source != cleanSource { return false }
            return true
        }
        guard activeStatuses.count != before else { return }

        var payload: [String: String] = [:]
        if let cleanId { payload["id"] = cleanId }
        if let cleanSource { payload["source"] = cleanSource }
        emitEvent(type: "status.cleared", source: cleanSource ?? "agent", payload: payload)
        onStateChanged?()
    }

    // MARK: Interactive Ask

    @discardableResult
    func openAsk(
        id: String? = nil,
        source: String = "agent",
        pet: String? = nil,
        title: String? = nil,
        prompt: String,
        detail: String? = nil,
        mood: PawMood = .alert,
        actions: [PawAskAction] = [],
        allowInput: Bool = false,
        inputPlaceholder: String? = nil,
        timeout: Double = 60,
        sound: Bool = true,
        taskTicket: String? = nil
    ) -> PawAskRequest? {
        // A display name is public. Only the live turn's credential binds
        // this question to its receiver and to Codex-specific cleanup.
        let cleanSource: String
        if let taskTicket {
            askError = "task_ended"
            guard let owner = codex.source(forTicket: taskTicket) else { return nil }
            cleanSource = owner
        } else {
            cleanSource = nonEmptyTrimmed(source) ?? "agent"
        }
        askError = "interactive_ask_disabled"
        guard settings.enabled && settings.allowInteractiveAsk && !resetting else { return nil }
        let now = Date()
        expireQuestions(at: now)
        pruneExpiredResolvedAsks(now: now)
        let cleanId = nonEmptyTrimmed(id) ?? UUID().uuidString

        askError = "invalid_ask"
        guard validLine(cleanId, limit: 96), validLine(cleanSource, limit: 48),
              let prompt = nonEmptyTrimmed(prompt), validContent(prompt, limit: 240),
              validContent(detail ?? "", limit: 400), validLine(title ?? "", limit: 60),
              validLine(inputPlaceholder ?? "", limit: 80), validLine(pet ?? "", limit: 96),
              timeout.isFinite, (1...600).contains(timeout),
              validChoices(actions, limit: 32) else { return nil }

        guard tickets[cleanId] == nil else {
            askError = "duplicate_ask"
            return nil
        }
        guard questions.count < Self.maxPending else {
            askError = "queue_full"
            return nil
        }
        askError = ""
        let resolvedActions = actions.isEmpty && !allowInput ? [
            PawAskAction(id: "ok", label: "好", style: .primary),
            PawAskAction(id: "cancel", label: "取消")
        ] : actions
        let ask = PawAskRequest(
            id: cleanId, source: cleanSource, pet: nonEmptyTrimmed(pet),
            title: nonEmptyTrimmed(title), prompt: prompt, detail: nonEmptyTrimmed(detail),
            mood: mood, actions: resolvedActions, allowInput: allowInput,
            inputPlaceholder: nonEmptyTrimmed(inputPlaceholder), timeout: timeout,
            sound: sound, createdAt: now, expiresAt: now.addingTimeInterval(timeout),
            desktopTask: taskTicket == nil ? nil : true
        )
        // A caller-supplied correlation ID is public. Only the originating
        // connection receives this independent capability for polling/cancel.
        tickets[ask.id] = (UUID().uuidString + UUID().uuidString)
            .replacingOccurrences(of: "-", with: "").lowercased()
        questions.append(ask)
        if questions.count == 1 {
            announce(ask)
        } else {
            emitEvent(type: "ask.queued", source: ask.source, payload: ["id": ask.id])
        }
        onStateChanged?()
        return ask
    }

    private func announce(_ ask: PawAskRequest) {
        if ask.sound { cue(ask.pet) }
        if !quiet { onMoodReaction?(.alert, ask.pet) }
        emitEvent(type: "ask.opened", source: ask.source, payload: ["id": ask.id])
    }

    func requestForAsk(id: String) -> PawAskRequest? {
        questions.first { $0.id == id }
    }

    func askTicket(id: String) -> String? { tickets[id] }

    func idForTicket(_ ticket: String) -> String? {
        guard ticket.utf8.count == 64 else { return nil }
        let now = Date()
        expireQuestions(at: now)
        pruneExpiredResolvedAsks(now: now)
        return tickets.first { $0.value == ticket }?.key
    }

    func waitForAsk(id: String, completion: @escaping @Sendable (PawAskResponse) -> Void) {
        if let result = askResult(id: id) {
            completion(result)
        } else if requestForAsk(id: id) != nil, askWaiters[id] == nil {
            askWaiters[id] = completion
        } else {
            completion(PawAskResponse(id: id, status: "cancelled", actionId: nil,
                                      actionLabel: nil, text: nil, respondedAt: Date()))
        }
    }

    @discardableResult
    func resolveAsk(
        id: String,
        status: String = "answered",
        actionId: String? = nil,
        actionLabel: String? = nil,
        text: String? = nil
    ) -> PawAskResponse? {
        guard let index = questions.firstIndex(where: { $0.id == id }) else { return nil }
        let request = questions[index]
        let now = Date()
        let outcome = request.expiresAt <= now ? "timeout" : status
        var choice: PawAskAction?
        var message: String?
        switch outcome {
        case "answered":
            guard index == 0, settings.enabled, settings.allowInteractiveAsk else { return nil }
            if let actionId {
                guard let action = request.actions.first(where: { $0.id == actionId }),
                      actionLabel == nil || actionLabel == action.label else { return nil }
                choice = action
            }
            if let reply = nonEmptyTrimmed(text) {
                guard choice == nil, request.allowInput, validContent(reply, limit: 500) else { return nil }
                message = reply
            }
            guard choice != nil || message != nil else { return nil }
        case "cancelled", "dismissed", "timeout": break
        default: return nil
        }
        let response = PawAskResponse(
            id: id, status: outcome, actionId: choice?.id, actionLabel: choice?.label,
            text: message, respondedAt: now
        )
        questions.remove(at: index)
        if outcome == "answered" {
            acknowledge(request.source, message: "已回复，等助手继续")
        }
        resolvedAsks[id] = (response, now.addingTimeInterval(Self.resolvedAskCacheTTL), request.desktopTask == true)
        pruneExpiredResolvedAsks(now: now)
        let waiter = askWaiters.removeValue(forKey: id)
        // Prompt, decision, free-form reply and capability never enter SSE or history.
        emitEvent(type: "ask.resolved", source: request.source, payload: ["id": id, "status": outcome])
        if index == 0 && !resetting {
            if let next = pendingAsk, next.expiresAt > now {
                announce(next)
            } else if outcome == "answered" && !quiet {
                onMoodReaction?(.happy, request.pet)
            }
        }
        waiter?(response)
        if !resetting { onStateChanged?() }
        return response
    }

    private func expireQuestions(at now: Date) {
        // Expire queued requests independently; they cannot wait behind another
        // agent and then unexpectedly interrupt the user after their deadline.
        for ask in questions.reversed() where ask.expiresAt <= now {
            resolveAsk(id: ask.id, status: "timeout")
        }
    }

    /// For synchronous UI updates only. Querying the outcome must not expire
    /// another request or call the UI again while it is updating.
    func resolvedAskStatus(id: String) -> String? { resolvedAsks[id]?.response.status }

    func askResult(id: String) -> PawAskResponse? {
        let now = Date()
        expireQuestions(at: now)
        pruneExpiredResolvedAsks(now: now)
        return resolvedAsks[id]?.response
    }

    // MARK: Explicit, one-shot messages from the user to a waiting app

    func listen(source: String, timeout: Double,
                completion: @escaping @Sendable (PawCommandReply) -> Void) -> String? {
        guard settings.enabled, settings.allowInteractiveAsk, !resetting,
              let source = nonEmptyTrimmed(source), validLine(source, limit: 48),
              (1...600).contains(timeout), listeners.count < 4,
              !receivers.contains(where: { $0.source.localizedCaseInsensitiveCompare(source) == .orderedSame })
        else { return nil }
        let receiver = PawCommandReceiver(id: UUID().uuidString, source: source,
                                         expiresAt: Date().addingTimeInterval(timeout))
        listeners[receiver.id] = completion
        receivers.insert(receiver, at: receivers.firstIndex(where: \.isDesktopTask) ?? receivers.endIndex)
        emitEvent(type: "listen.opened", source: source)
        onStateChanged?()
        return receiver.id
    }

    func cancelListener(id: String) {
        if receivers.contains(where: { $0.id == id && $0.isDesktopTask }) {
            codex.cancel(id: id)
            return
        }
        _ = finishListener(id: id, message: nil)
    }

    @discardableResult
    func sendCommand(_ text: String, to id: String) -> Bool {
        guard settings.enabled, settings.allowInteractiveAsk, let message = nonEmptyTrimmed(text),
              validContent(message, limit: 240) else { return false }
        if receivers.contains(where: { $0.id == id && $0.isDesktopTask }) {
            return codex.enqueue(message, to: id)
        }
        return finishListener(id: id, message: message)
    }

    private func finishListener(id: String, message: String?) -> Bool {
        guard let index = receivers.firstIndex(where: { $0.id == id }),
              let reply = listeners.removeValue(forKey: id) else { return false }
        let receiver = receivers.remove(at: index)
        let status = receiver.expiresAt <= Date() ? "timeout" : (message == nil ? "cancelled" : "received")
        if status == "received" {
            acknowledge(receiver.source, message: "补充已发送，等助手继续")
        }
        emitEvent(type: "listen.closed", source: receiver.source, payload: ["status": status])
        reply(PawCommandReply(status: status, text: status == "received" ? message : nil))
        if !resetting { onStateChanged?() }
        return status == "received"
    }

    // MARK: IME Hints

    @discardableResult
    func showIMEHint(
        id: String? = nil,
        source: String = "ime",
        language: String? = nil,
        badge: String? = nil,
        text: String? = nil,
        suggestions: [PawAskAction] = [],
        copyOnPick: Bool = true,
        ttl: Double = 4.5
    ) -> PawIMEHint {
        let now = Date()
        let cleanId = nonEmptyTrimmed(id) ?? UUID().uuidString
        let cleanSource = nonEmptyTrimmed(source) ?? "ime"
        let cleanLanguage = nonEmptyTrimmed(language)
        let cleanBadge = nonEmptyTrimmed(badge)
        let clampedTTL = max(0.5, min(60.0, ttl))

        // A writing assistant's badge is temporary; only the TIS observer
        // can update the Mac's actual language and indicator.
        let hint = PawIMEHint(
            id: cleanId,
            source: cleanSource,
            language: cleanLanguage ?? imeLanguage,
            badge: cleanBadge ?? imeBadge,
            text: nonEmptyTrimmed(text),
            suggestions: suggestions,
            copyOnPick: copyOnPick,
            ttl: clampedTTL,
            createdAt: now,
            expiresAt: now.addingTimeInterval(clampedTTL)
        )
        activeIMEHint = hint

        var payload: [String: String] = [
            "id": hint.id,
            "source": hint.source
        ]
        if let lang = hint.language { payload["language"] = lang }
        if let badge = hint.badge { payload["badge"] = badge }
        if let text = hint.text { payload["text"] = text }
        emitEvent(type: "ime.hint", source: cleanSource, payload: payload)
        onStateChanged?()
        return hint
    }

    @discardableResult
    func pickIMESuggestion(hintId: String, action: PawAskAction) -> Bool {
        guard let current = activeIMEHint, current.id == hintId,
              current.expiresAt > Date(), current.suggestions.contains(action) else { return false }
        if current.copyOnPick {
            NSPasteboard.general.clearContents()
            guard NSPasteboard.general.setString(action.label, forType: .string) else {
                showIMEHint(source: "爪爪", badge: "!", text: "复制失败，请重试", copyOnPick: false, ttl: 2.5)
                return false
            }
        }

        emitEvent(type: "ime.picked", source: current.source, payload: [
            "hintId": hintId,
            "actionId": action.id
        ])
        showIMEHint(source: "爪爪", badge: "✓", text: current.copyOnPick ? "已复制，按 ⌘V 粘贴" : "已选择",
                    copyOnPick: false, ttl: 1.8)
        return true
    }

    func dismissIMEHint() {
        guard activeIMEHint != nil else { return }
        activeIMEHint = nil
        onStateChanged?()
    }

    // MARK: Actions & URL Handling

    static let gestures: Set<String> = ["lick", "stretch", "jump", "belly", "snack",
                                                "petting", "greet", "nap", "chase"]

    func permitsAction(_ req: PawActRequest) -> Bool {
        let action = req.action.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        // Only authenticated clients can request a stored animation by name.
        // URL shortcuts still accept only the fixed set of built-in gestures.
        return settings.enabled && (Self.gestures.contains(action) || action == "custom" || settings.allowControls)
    }

    @discardableResult
    func performAct(_ req: PawActRequest) -> Bool {
        guard permitsAction(req) else { return false }
        var req = req
        if req.action.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "custom" {
            guard let target = nonEmptyTrimmed(req.pet), let name = req.value,
                  let roster = onSnapshotBase?().roster else { return false }
            let exact = roster.filter { $0.id == target }
            let matches = exact.isEmpty ? roster.filter { $0.name == target } : exact
            guard matches.count == 1, matches[0].customActions?.contains(name) == true else { return false }
            req.pet = matches[0].id
        }
        let ok = onAct?(req) ?? false
        var payload: [String: String] = ["action": req.action, "ok": ok ? "true" : "false"]
        if let pet = nonEmptyTrimmed(req.pet) { payload["pet"] = pet }
        emitEvent(type: "act", source: nonEmptyTrimmed(req.source) ?? "agent", payload: payload)
        return ok
    }

    // URL schemes and distributed notifications have no authenticated caller.
    // Restrict them to short-lived, visibly attributed, passive feedback.
    private var acceptsShortcuts: Bool {
        settings.enabled && settings.allowShortcuts && started && (isRunning || testingMode)
    }

    func openFromSystem(_ urls: [URL]) {
        guard settings.enabled && settings.allowShortcuts else { return }
        if started {
            for url in urls { handleURL(url) }
            return
        }
        guard let count = launchURLs?.count else { return }
        for url in urls.prefix(8 - count) where PawBridgePaths.acceptsScheme(url.scheme) && url.absoluteString.utf8.count <= 8192 {
            launchURLs?.append(url)
        }
    }

    @discardableResult
    func handleURL(_ url: URL) -> Bool {
        guard acceptsShortcuts, PawBridgePaths.acceptsScheme(url.scheme), url.absoluteString.utf8.count <= 8192,
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.user == nil, parts.password == nil, parts.port == nil else { return false }
        let command = parts.host?.lowercased() ?? ""
        var params: [String: String] = [:]
        for item in parts.queryItems ?? [] {
            guard params[item.name] == nil else { return false }
            params[item.name] = item.value ?? ""
        }
        return handleShortcut(command, fields: params, source: "系统链接")
    }

    private func handleShortcut(_ command: String, fields: [String: Any], source: String) -> Bool {
        func value(_ key: String, _ limit: Int) -> String? {
            guard let s = fields[key] as? String, let v = nonEmptyTrimmed(s), validLine(v, limit: limit) else { return nil }
            return v
        }
        func number(_ key: String) -> Double? {
            let value = (fields[key] as? NSNumber)?.doubleValue ?? (fields[key] as? String).flatMap(Double.init)
            return value?.isFinite == true ? value : nil
        }
        let ttl = min(30, max(1, number("ttl") ?? 5.5))
        let progress = normalizedProgress(number("progress"))
        let pet = value("pet", 96)
        let text = value("text", 240)
        switch command {
        case "say":
            guard let text else { return false }
            let mood = value("mood", 24).flatMap(PawMood.init(rawValue:)) ?? .neutral
            say(id: source, pet: pet, source: source, text: text, mood: mood, progress: progress, ttl: ttl)
        case "status":
            let state = value("state", 24).flatMap(PawAgentRunState.init(rawValue:)) ?? .working
            if state == .idle { clearStatus(source: source); return true }
            guard let label = value("label", 100) ?? value("text", 100) else { return false }
            setStatus(source: source, state: state, label: label, progress: progress, pet: pet, ttl: ttl)
        case "ime":
            let badge = value("badge", 8)
            let text = value("text", 140)
            guard badge != nil || text != nil, activeIMEHint?.suggestions.isEmpty != false else { return false }
            showIMEHint(source: source, language: value("language", 48) ?? value("lang", 48),
                        badge: badge, text: text, copyOnPick: false, ttl: ttl)
        case "act":
            guard let name = value("action", 32), Self.gestures.contains(name) else { return false }
            return performAct(PawActRequest(action: name, pet: pet, value: nil, source: source))
        case "dismiss":
            if activeBubble?.source == source { dismissBubble() }
            if activeIMEHint?.source == source { dismissIMEHint() }
        default:
            return false
        }
        return true
    }

    func dismissAllOverlays() {
        dismissBubble()
        dismissIMEHint()
        if let pending = pendingAsk {
            _ = resolveAsk(id: pending.id, status: "dismissed")
        }
    }

    // MARK: Snapshot & Events

    func snapshot() -> PawStateSnapshot {
        let base = onSnapshotBase?() ?? BaseState(
            hidden: false,
            corner: "right",
            size: "medium",
            focusing: false,
            focusRemaining: nil,
            roster: []
        )
        let frontmost: String? = settings.enabled && settings.shareFrontmostApp
            ? NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            : nil
        return PawStateSnapshot(
            version: Self.appVersion,
            protocolVersion: Self.protocolVersion,
            hidden: base.hidden,
            corner: base.corner,
            size: base.size,
            focusing: base.focusing,
            focusRemaining: base.focusRemaining,
            roster: base.roster,
            activeStatuses: activeStatuses,
            pendingAsk: pendingAsk.map { PawPendingInfo(id: $0.id, source: $0.source, expiresAt: $0.expiresAt) },
            pendingAskCount: questions.count,
            receivers: receivers.map(\.source),
            interactive: settings.enabled && settings.allowInteractiveAsk,
            controls: settings.enabled && settings.allowControls,
            quiet: base.hidden || (settings.quietDuringFocus && base.focusing),
            activeBubble: activeBubble,
            imeLanguage: imeLanguage,
            imeBadge: imeBadge,
            frontmostApp: frontmost,
            recentEventsCount: recentEvents.count,
            actionCreation: settings.enabled && settings.allowActionCreation && onDrawing != nil
        )
    }

    func emitEvent(type: String, source: String, payload: [String: String] = [:]) {
        guard settings.enabled, started else { return }
        eventSeq += 1
        let event = PawBridgeEvent(
            seq: eventSeq,
            type: type,
            source: source,
            timestamp: Date(),
            payload: payload
        )
        recentEvents.append(event)
        if recentEvents.count > Self.maxRecentEvents {
            recentEvents.removeFirst(recentEvents.count - Self.maxRecentEvents)
        }
        server?.broadcast(event: event)
    }

    func events(since seq: Int) -> [PawBridgeEvent] {
        recentEvents.filter { $0.seq > seq }
    }

    func notifyUserPetted(petName: String) {
        emitEvent(type: "user.petted", source: "user", payload: ["pet": petName])
    }

    func notifyRosterChanged() {
        emitEvent(type: "roster.changed", source: "app", payload: [:])
    }

    func notifyFocusChanged(focusing: Bool) {
        emitEvent(type: "focus.changed", source: "app", payload: ["focusing": focusing ? "true" : "false"])
        onStateChanged?()
    }

    func targetPetSelector(visibleReceivers: [PawCommandReceiver]? = nil, editingReceiverID: String? = nil) -> String? {
        overlayTarget(visibleReceivers: visibleReceivers, editingReceiverID: editingReceiverID).pet
    }

    // Resolve appearance and pet together so an incoming prompt, a reply or
    // an expiring status never borrows the previous speaker's clothes.
    func overlayTarget(visibleReceivers: [PawCommandReceiver]? = nil, editingReceiverID: String? = nil)
        -> (pet: String?, source: String?) {
        if let editingReceiverID {
            guard let editing = receivers.first(where: { $0.id == editingReceiverID }) else { return (nil, nil) }
            return (activeStatuses.singleTask(for: editing.source)?.pet, editing.source)
        }
        if let ask = pendingAsk { return (ask.pet ?? activeStatuses.singleTask(for: ask.source)?.pet, ask.source) }
        if let hint = activeIMEHint, !hint.suggestions.isEmpty { return (nil, nil) }
        if let receiver = (visibleReceivers ?? receivers).first {
            return (activeStatuses.singleTask(for: receiver.source)?.pet, receiver.source)
        }
        if activeIMEHint != nil { return (nil, nil) }
        if let activeBubble { return (activeBubble.pet, activeBubble.source) }
        guard let status = displayStatuses.primaryStatus else { return (nil, nil) }
        return (status.pet, status.pluginID == nil && status.state != .idle ? status.source : nil)
    }
    // MARK: Private Server Management

    private func startServer() {
        stopServer()
        let srv = PawBridgeServer(hub: self, preferredPort: settings.preferredPort)
        if let info = srv.start() {
            server = srv
            runtimeInfo = info
            isRunning = true
            emitEvent(type: "bridge.started", source: "bridge")
        } else {
            server = nil
            runtimeInfo = nil
            isRunning = false
        }
    }

    private func stopServer() {
        guard let srv = server else {
            runtimeInfo = nil
            isRunning = false
            return
        }
        srv.stop()
        server = nil
        runtimeInfo = nil
        isRunning = false
    }

    // MARK: Private Cleanup Timer

    private func startCleanupTimer() {
        stopCleanupTimer()
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.runCleanupTick()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        cleanupTimer = timer
    }

    private func stopCleanupTimer() {
        cleanupTimer?.invalidate()
        cleanupTimer = nil
    }

    private func runCleanupTick() {
        let now = Date()
        var changed = false

        if let bubble = activeBubble, let exp = bubble.expiresAt, exp <= now {
            activeBubble = nil
            changed = true
        }

        if !activeStatuses.isEmpty {
            let before = activeStatuses.count
            activeStatuses.removeAll { status in
                if let exp = status.expiresAt {
                    return exp <= now
                }
                return false
            }
            if activeStatuses.count != before {
                changed = true
            }
        }

        expireQuestions(at: now)
        codex.expire(at: now)
        for receiver in receivers where receiver.expiresAt <= now { cancelListener(id: receiver.id) }

        if let hint = activeIMEHint, hint.expiresAt <= now {
            activeIMEHint = nil
            changed = true
        }

        pruneExpiredResolvedAsks(now: now)

        if changed {
            onStateChanged?()
        }
    }

    private func pruneExpiredResolvedAsks(now: Date) {
        for (id, value) in resolvedAsks where value.expiresAt <= now {
            resolvedAsks.removeValue(forKey: id)
            tickets.removeValue(forKey: id)
        }
        while resolvedAsks.count > Self.maxCachedAnswers,
              let oldest = resolvedAsks.min(by: { $0.value.expiresAt < $1.value.expiresAt })?.key {
            resolvedAsks.removeValue(forKey: oldest)
            tickets.removeValue(forKey: oldest)
        }
    }

    // MARK: macOS Input Source Observer (Privacy-Safe: Active Source ID & Name Only)

    private var sharesInputSource: Bool {
        started && settings.enabled && settings.showIMESwitchBadge && (isRunning || testingMode)
    }

    private var observesInputSource: Bool {
        started && (sharesInputSource || plugins.hasInputSourceBindings)
    }

    func inputSourcePluginsChanged() {
        guard started else { return }
        configureInputSourceObserver()
        if hasLocalInputHint { dismissIMEHint() }
    }

    private func configureInputSourceObserver() {
        guard observesInputSource else {
            if let imeObserver {
                DistributedNotificationCenter.default().removeObserver(imeObserver)
                self.imeObserver = nil
            }
            lastInputSourceID = nil
            return
        }
        guard !testingMode, imeObserver == nil else { return }
        lastInputSourceID = nil
        registerInputSourceObserver()
    }

    private func clearSourceBadge() {
        if let hint = activeIMEHint, hint.source == "system-ime" && hint.suggestions.isEmpty {
            activeIMEHint = nil
        }
    }

    private func showLocalInputBadge(language: String, badge: String, name: String?, duration: Double) {
        let now = Date()
        activeIMEHint = PawIMEHint(id: UUID().uuidString, source: "system-ime", language: language,
                                  badge: badge, text: name, suggestions: [], copyOnPick: false, ttl: duration,
                                  createdAt: now, expiresAt: now.addingTimeInterval(duration))
        localInputExpiry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(duration)) } catch { return }
            guard !Task.isCancelled else { return }
            self?.dismissIMEHint()
        }
    }

    private func registerInputSourceObserver() {
        let center = DistributedNotificationCenter.default()
        let name = Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String)
        imeObserver = center.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshCurrentInputSource(emitAndShow: true)
            }
        }
        refreshCurrentInputSource(emitAndShow: false)
    }

    func refreshCurrentInputSource(emitAndShow: Bool) {
        guard observesInputSource else { return }
        guard let sourceRef = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else {
            return
        }

        let sourceID = tisStringProperty(sourceRef, kTISPropertyInputSourceID) ?? ""
        let localizedName = tisStringProperty(sourceRef, kTISPropertyLocalizedName) ?? sourceID
        var language: String?
        if let property = TISGetInputSourceProperty(sourceRef, kTISPropertyInputSourceLanguages) {
            let values = Unmanaged<CFArray>.fromOpaque(property).takeUnretainedValue()
            language = (values as? [String])?.first
        }
        observeInputSource(id: sourceID, name: localizedName, language: language, emitAndShow: emitAndShow)
    }

    func observeInputSource(id sourceID: String, name localizedName: String, language: String?, emitAndShow: Bool) {
        guard observesInputSource, !sourceID.isEmpty else { return }
        let previousID = lastInputSourceID
        guard previousID != sourceID else { return }
        let code = primaryInputLanguage(language)
        let mapped = mapInputSource(id: sourceID, localizedName: localizedName, code: code)
        let variant = code == mapped.language ? nil : code
        lastInputSourceID = sourceID
        let shared = sharesInputSource
        if shared {
            imeLanguage = mapped.language
            imeBadge = mapped.badge
            imeSourceName = nonEmptyTrimmed(localizedName)
        }
        guard previousID != nil, emitAndShow else { return }
        if shared {
            emitEvent(type: "ime.changed", source: "system-ime", payload: [
                "language": mapped.language,
                "badge": mapped.badge,
                "name": localizedName,
                "sourceId": sourceID
            ])
        }

        // Two Chinese input methods can share a badge. Surface their names
        // when the source changes, preserving any live writing suggestions.
        let showingAdvice = inboxHint.map { $0.expiresAt > Date() } ?? false
        if showingAdvice || quiet {
            clearSourceBadge()
        } else if let options = plugins.inputSourceChanged(language: mapped.language, variant: variant) {
            if options.showInputBadge {
                showLocalInputBadge(language: mapped.language, badge: mapped.badge,
                                    name: options.showInputName ? nonEmptyTrimmed(localizedName) : nil,
                                    duration: options.inputDuration)
            } else {
                clearSourceBadge()
            }
        } else if shared {
            _ = showIMEHint(
                source: "system-ime",
                language: mapped.language,
                badge: mapped.badge,
                text: localizedName,
                suggestions: [],
                copyOnPick: false,
                ttl: 1.8
            )
            return
        } else {
            clearSourceBadge()
        }
        onStateChanged?()
    }

    private func tisStringProperty(_ source: TISInputSource, _ key: CFString) -> String? {
        guard let ptr = TISGetInputSourceProperty(source, key) else { return nil }
        return Unmanaged<CFString>.fromOpaque(ptr).takeUnretainedValue() as String
    }

    private func primaryInputLanguage(_ language: String?) -> String? {
        guard let code = language?.lowercased().prefix(while: { $0 != "-" && $0 != "_" }),
              (2...3).contains(code.count), code != "und",
              code.utf8.allSatisfy({ (97...122).contains($0) }) else { return nil }
        return String(code)
    }

    private func mapInputSource(id: String, localizedName: String, code: String?) -> (language: String, badge: String) {
        // A more specific TIS tag (e.g. yue) can select its own rule. Keep
        // the usual 中文 badge and fallback when no such rule is installed.
        if let code {
            switch code {
            case "zh", "cmn", "yue": return ("zh", "中")
            case "ja": return ("ja", "あ")
            case "ko": return ("ko", "한")
            case "en": return ("en", "En")
            default: return (code, code.uppercased())
            }
        }
        let combined = "\(id) \(localizedName)".lowercased()

        let chineseMarkers = [
            "pinyin", "wubi", "shuangpin", "zhuyin", "rime", "squirrel", "sogou",
            "wechat", "baidupinyin", "cangjie", "sucheng", "scim", "tcim", "chinese",
            "拼音", "五笔", "双拼", "注音", "仓颉", "鼠须管", "搜狗", "微信", "简体", "繁体", "中文"
        ]
        if chineseMarkers.contains(where: { combined.contains($0) }) {
            return ("zh", "中")
        }

        let japaneseMarkers = [
            "japanese", "hiragana", "katakana", "kotoeri", "romaji",
            "日本語", "ひらがな", "カタカナ"
        ]
        if japaneseMarkers.contains(where: { combined.contains($0) }) {
            return ("ja", "あ")
        }

        let koreanMarkers = [
            "korean", "hangul", "2-set", "3-set", "한국어", "두벌식", "세벌식"
        ]
        if koreanMarkers.contains(where: { combined.contains($0) }) {
            return ("ko", "한")
        }

        let englishMarkers = [
            "keylayout.abc", "keylayout.us", "keylayout.british", "keylayout.australian",
            "keylayout.canadian", "keylayout.colemak", "keylayout.dvorak",
            "u.s.", "english", "abc", "british", "colemak", "dvorak"
        ]
        if englishMarkers.contains(where: { combined.contains($0) }) {
            return ("en", "En")
        }

        // A source name can identify a custom layout. Do not derive badge
        // text or language from it when the user hides the name.
        return ("other", "Aa")
    }

    // MARK: DistributedNotificationCenter Command Channel

    private func registerDistributedCommandObserver() {
        commandObservers = Self.commandNames.map { observeCommand(named: Notification.Name($0)) }
    }

    private func observeCommand(named name: Notification.Name) -> NSObjectProtocol {
        DistributedNotificationCenter.default().addObserver(
            forName: name,
            object: nil,
            queue: nil
        ) { [weak self] notification in
            let userInfo = notification.userInfo
            var stringMap: [String: Any] = [:]
            if let userInfo {
                for (k, v) in userInfo {
                    if let key = k as? String {
                        stringMap[key] = v
                    }
                }
            }
            let jsonString = stringMap["json"] as? String
            var flattened: [String: String] = [:]
            for (k, v) in stringMap {
                if let s = v as? String {
                    flattened[k] = s
                } else if let n = v as? NSNumber {
                    flattened[k] = n.stringValue
                }
            }
            Task { @MainActor [weak self] in
                self?.handleDistributedCommand(jsonString: jsonString, directFields: flattened)
            }
        }
    }

    private func handleDistributedCommand(jsonString: String?, directFields: [String: String]) {
        guard acceptsShortcuts else { return }
        var fields: [String: Any] = directFields
        if let jsonString {
            guard jsonString.utf8.count <= 8192,
                  let parsed = try? JSONSerialization.jsonObject(with: Data(jsonString.utf8)) as? [String: Any]
            else { return }
            fields = parsed
        }
        let name = fields["cmd"] ?? fields["command"] ?? fields["type"]
        guard let command = name as? String else { return }
        _ = handleShortcut(command.lowercased(), fields: fields, source: "本机通知")
    }

    private func removeObservers() {
        let center = DistributedNotificationCenter.default()
        if let imeObserver {
            center.removeObserver(imeObserver)
            self.imeObserver = nil
        }
        for observer in commandObservers { center.removeObserver(observer) }
        commandObservers.removeAll()
    }

    // MARK: Parsing Helpers

    private func nonEmptyTrimmed(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func validLine(_ value: String, limit: Int) -> Bool {
        validContent(value, limit: limit) && value.rangeOfCharacter(from: .newlines) == nil
    }

    private func validContent(_ value: String, limit: Int) -> Bool {
        PawBridgeJSON.validContent(value, limit: limit)
    }

    private func validChoices(_ values: [PawAskAction], limit: Int) -> Bool {
        guard values.count <= 4, Set(values.map(\.id)).count == values.count,
              Set(values.map(\.label)).count == values.count else { return false }
        return values.allSatisfy { choice in
            nonEmptyTrimmed(choice.label) == choice.label && validLine(choice.label, limit: limit) &&
            nonEmptyTrimmed(choice.id) == choice.id && validLine(choice.id, limit: 96) &&
            validLine(choice.shortcut ?? "", limit: 8)
        }
    }

    private func normalizedProgress(_ progress: Double?) -> Double? {
        guard let value = progress, value.isFinite else { return nil }
        return min(1, max(0, value))
    }

    private func duration(_ ttl: Double?, fallback: Double) -> Double? {
        guard let ttl else { return nil }
        return ttl.isFinite && (0...86400).contains(ttl) ? ttl : fallback
    }
}
