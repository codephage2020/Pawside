import Foundation

/// The adapter forwards routing keys, lifecycle events and local display
/// metadata. A public source or receiver ID cannot fetch a user's words.
struct PawCodexHook: Decodable, Sendable {
    enum Event: String, Decodable, Sendable {
        case session = "SessionStart"
        case prompt = "UserPromptSubmit", pre = "PreToolUse", post = "PostToolUse"
        case beforeModel = "PreModelRequest", afterModel = "PostModelRequest"
        case beforeCompact = "PreCompact", afterCompact = "PostCompact"
        case childStarted = "SubagentStart", childStopped = "SubagentStop"
        case permission = "PermissionRequest", stop = "Stop", interrupt = "Interrupt", end = "SessionEnd"

        var ruleID: String { rawValue.prefix(1).lowercased() + rawValue.dropFirst() }

        var isBackgroundProgress: Bool {
            switch self {
            case .beforeModel, .afterModel, .beforeCompact, .afterCompact, .childStarted, .childStopped: return true
            default: return false
            }
        }
    }
    enum Category: String, Decodable, Sendable { case read, edit, search, check, ask, tool, model }
    enum ModelStatus: String, Decodable, Sendable { case completed, failed, cancelled, unknown }

    let event: Event
    let sessionId: String
    var turnId: String?
    var category: Category?
    var continuing: Bool?
    var threadId: String?
    var model: String?
    var planMode: Bool?
    var modelStatus: ModelStatus?

    var valid: Bool {
        guard isCodexKey(sessionId, length: 24),
              modelStatus == nil || event == .afterModel,
              threadId.map({ UUID(uuidString: $0) != nil }) ?? true else { return false }
        if let model, model.utf8.count > 100 ||
            model.range(of: #"\A[A-Za-z0-9][A-Za-z0-9._:/-]{0,99}\z"#, options: .regularExpression) == nil { return false }
        if event == .session || event == .end { return turnId == nil || isCodexKey(turnId, length: 24) }
        if event == .childStarted || event == .childStopped, model != nil || planMode != nil { return false }
        return isCodexKey(turnId, length: 24)
    }
}

struct PawCodexCommand: Decodable, Sendable {
    enum Action: String, Decodable, Sendable { case start, check, finish, cancel }
    let action: Action
    var ticket: String?
    var label: String?
    var progress: Double?
    var threadId: String?
    var binding: String?
    var ownerKey: String?

    var valid: Bool {
        guard action == .start ? ticket == nil : isCodexKey(ticket, length: 64),
              threadId.map({ action == .start && UUID(uuidString: $0) != nil }) ?? true,
              binding.map({ threadId != nil && isCodexKey($0, length: 64) }) ?? true,
              ownerKey.map({ binding != nil && $0 != binding && isCodexKey($0, length: 64) }) ?? true,
              (0...1).contains(progress ?? 0) else { return false }
        if let label {
            guard PawBridgeJSON.validContent(label, limit: 48),
                  label.rangeOfCharacter(from: .newlines) == nil,
                  !label.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        }
        return true
    }
}

struct PawCodexAcknowledgement: Decodable, Sendable {
    let ticket: String
    let delivery: String

    var valid: Bool { isCodexKey(ticket, length: 64) && UUID(uuidString: delivery) != nil }
}

private func isCodexKey(_ value: String?, length: Int) -> Bool {
    guard let value, value.utf8.count == length else { return false }
    return value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
}

struct PawCodexReply: Encodable, Sendable {
    var active = false
    var interactive = false
    var source: String?
    var ticket: String?
    var pending = false
    var updates: [String] = []
    var reason: String?
    var delivery: String?
}

/// Each turn has its own capability, volatile queue and display code. No user
/// content goes to hook stdout, lifecycle events, preferences or diagnostics.
@MainActor
final class PawCodexTasks {
    private struct TurnKey: Hashable { let session: String; let turn: String }
    private struct Delivery {
        let id = UUID().uuidString
        let count: Int
        let deadline: Date
    }
    private struct Watch {
        let id: UUID
        let timeout: Task<Void, Never>
        let completion: (PawCodexReply) -> Void
    }
    private struct Turn {
        var receiver: PawCommandReceiver
        let outfitNumber: Int
        let key: TurnKey?
        let threadID: UUID?
        let ticket: String
        let ownerKey: String?
        var lastActivity: Date
        var stage: String
        var progress: Double?
        var state: PawAgentRunState = .working
        var queue: [String] = []
        var delivery: Delivery?
        var lastConfirmed: String?
        var unconfirmedAt: Date?
        var requestedContinuation = false
        var readAt: Date?
        var immediateReceipt = false
        var watch: Watch?
        var pushUntil: Date?
        var target: PawCodexSteering.Target?
        var savedContext: PawTaskContext?
        var activeModel: String?
        var planning: Bool?
        var sending: Task<Void, Never>?
        var resolving: Task<Void, Never>?
        var inspecting: Task<Void, Never>?
        var refreshAfter: Date?

        // A thread read can complete after the first model request. Keep
        // the live model and plan state while accepting a title or effort
        // change from the local thread store.
        mutating func refreshContext(_ hook: PawCodexHook? = nil) {
            if let model = hook?.model {
                activeModel = PawTaskContext.codex(title: nil, model: model, effort: nil).model
            }
            if let plan = hook?.planMode { planning = plan }
            var context = savedContext ?? PawTaskContext()
            if let activeModel { context.model = activeModel }
            if planning == true {
                if let mode = context.mode, mode != "计划模式", mode != "默认模式" {
                    context.mode = "计划模式 · " + mode
                } else { context.mode = "计划模式" }
            } else if planning == false && context.mode == "计划模式" {
                context.mode = nil
            }
            receiver.context = context == PawTaskContext() ? nil : context
        }
    }

    private weak var owner: PawBridgeHub?
    private var turns: [Turn] = []
    private var recent: [TurnKey: Date] = [:]
    // Completion receipts and recovered drafts can outlive their receiver.
    // Keep the local label for their five-minute lifetime only. It is never
    // put in a status, event, CLI payload, preference or recovery file.
    private var closedNames: [String: (title: String, expires: Date, outfitNumber: Int)] = [:]
    private static let inactivityLimit: TimeInterval = 45 * 60
    private static let lifetime: TimeInterval = 8 * 3600
    static let maxPending = 5

    init(hub: PawBridgeHub) { owner = hub }

    // Installed only in the desktop app. Test hubs and unrelated bridges never
    // open the user's Codex installation or look up session metadata.
    var inspectThread: (@Sendable (UUID) async -> PawTaskContext?)?
    var bindLiveTurn: (@Sendable (UUID) async -> PawCodexSteering.Binding)?

    private func updateReceivers() {
        guard let hub = owner else { return }
        let names = Dictionary(grouping: turns.compactMap { $0.receiver.context?.title }, by: { $0 }).mapValues(\.count)
        for index in turns.indices {
            let title = turns[index].receiver.context?.title ?? ""
            turns[index].receiver.disambiguate = title.isEmpty ? turns.count > 1 : names[title, default: 0] > 1
            turns[index].receiver.deliveryMode = turns[index].target != nil ? .direct
                : (turns[index].watch != nil || turns[index].pushUntil != nil ? .push : .queue)
        }
        let updated = turns.map(\.receiver)
        guard hub.receivers.filter(\.isDesktopTask) != updated else { return }
        hub.replaceCodexReceivers(updated)
        hub.onStateChanged?()
    }

    private func inspect(_ id: String, at now: Date) {
        guard let inspectThread, let i = turns.firstIndex(where: { $0.receiver.id == id }),
              let threadID = turns[i].threadID, turns[i].inspecting == nil,
              turns[i].refreshAfter.map({ now >= $0 }) ?? true else { return }
        turns[i].inspecting = Task { [weak self] in
            let context = await inspectThread(threadID)
            guard !Task.isCancelled, let self, self.enabled,
                  let i = self.turns.firstIndex(where: { $0.receiver.id == id }) else { return }
            self.turns[i].inspecting = nil
            self.turns[i].refreshAfter = Date().addingTimeInterval(context?.title == nil ? 12 : 60)
            if let context {
                self.turns[i].savedContext = context
                self.turns[i].refreshContext()
                self.updateReceivers()
            }
        }
    }

    private func resolveLiveTurn(_ id: String) {
        guard let bindLiveTurn, let i = turns.firstIndex(where: { $0.receiver.id == id }),
              let threadID = turns[i].threadID else { return }
        turns[i].resolving = Task { [weak self] in
            let result = await bindLiveTurn(threadID)
            guard !Task.isCancelled, let self, self.enabled,
                  let i = self.turns.firstIndex(where: { $0.receiver.id == id }) else { return }
            self.turns[i].resolving = nil
            // A second server may have a saved copy of this thread. Only a
            // live turn bound at creation can receive direct messages.
            guard case let .bound(target) = result, target.threadID == threadID,
                  self.turns[i].key.map({ $0.turn == target.hookTurnKey }) ?? true else { return }
            self.turns[i].target = target
            self.updateReceivers()
            self.dispatch(id: id)
        }
    }

    private var enabled: Bool {
        guard let hub = owner else { return false }
        return hub.plugins.codexEnabled && hub.settings.enabled && hub.settings.allowCodexTasks && hub.settings.allowInteractiveAsk
    }

    func threadURL(for receiverID: String) -> URL? {
        guard let id = turns.first(where: { $0.receiver.id == receiverID })?.threadID else { return nil }
        return URL(string: "codex://threads/" + id.uuidString.lowercased())
    }

    func localName(for source: String) -> String {
        taskName(for: source) ?? source
    }

    // Keep a task's slot through reordering and the short completion receipt.
    // The slot stays in memory and is independent of routing and access keys.
    func outfitNumber(for source: String) -> Int? {
        if let task = turns.first(where: { $0.receiver.source == source }) { return task.outfitNumber }
        guard let saved = closedNames[source], saved.expires > Date() else { return nil }
        return saved.outfitNumber
    }

    func taskName(for source: String) -> String? {
        if let active = turns.first(where: { $0.receiver.source == source }) { return active.receiver.displayName }
        if let saved = closedNames[source], saved.expires > Date() { return saved.title }
        return nil
    }

    func pendingCount(for receiverID: String) -> Int {
        turns.first { $0.receiver.id == receiverID }?.queue.count ?? 0
    }

    func source(forTicket ticket: String) -> String? {
        guard enabled, isCodexKey(ticket, length: 64) else { return nil }
        expire(at: Date())
        return turns.first { $0.ticket == ticket }?.receiver.source
    }

    private func makeTurn(key: TurnKey?, threadID: UUID?, stage: String, progress: Double?, at now: Date,
                          binding: String? = nil, ownerKey: String? = nil, prompt: PawCodexHook? = nil) -> PawCodexReply {
        if let binding, turns.contains(where: { $0.ticket == binding }) {
            return PawCodexReply(reason: "already_linked")
        }
        if let threadID, let previous = turns.first(where: { $0.threadID == threadID }) {
            // A cancelled desktop turn can vanish before it gets to run cancel.
            // Only a fresh start from the same bound client may retire it.
            // Never take over a hook, a pending question or an in-flight read.
            guard let ownerKey, previous.ownerKey == ownerKey, previous.key == nil,
                  previous.delivery == nil, previous.sending == nil,
                  owner?.questions.contains(where: { $0.desktopTask == true && $0.source == previous.receiver.source }) == false
            else { return PawCodexReply(reason: "already_linked") }
            close(id: previous.receiver.id, at: now, completed: false)
        }
        guard let hub = owner, turns.count < 4 else { return PawCodexReply(reason: "busy") }
        let id = UUID().uuidString
        let taken = Set(hub.receivers.map(\.source) + hub.activeStatuses.map(\.source)).union(closedNames.keys)
        var source = "Codex · " + id.prefix(4)
        if taken.contains(source) { source = "Codex · " + id.prefix(8) }
        let receiver = PawCommandReceiver(id: id, source: source, expiresAt: now.addingTimeInterval(Self.lifetime), desktop: true)
        let ticket = binding ?? (UUID().uuidString + UUID().uuidString).replacingOccurrences(of: "-", with: "").lowercased()
        let occupied = Set(turns.map(\.outfitNumber))
        let number = (1...4).first { !occupied.contains($0) } ?? 1
        var task = Turn(receiver: receiver, outfitNumber: number, key: key, threadID: threadID, ticket: ticket,
                        ownerKey: ownerKey, lastActivity: now,
                        stage: stage, progress: progress)
        if let prompt { task.refreshContext(prompt) }
        turns.append(task)
        updateReceivers()
        inspect(id, at: now)
        resolveLiveTurn(id)
        hub.emitEvent(type: "codex.started", source: source)
        publish(task, at: now)
        return PawCodexReply(active: true, interactive: true, source: source, ticket: binding == nil ? ticket : nil)
    }

    private func publish(_ task: Turn, at now: Date) {
        guard let hub = owner else { return }
        let source = task.receiver.source
        let state = task.state
        var receipt: PawTaskReceipt?
        if task.sending != nil {
            receipt = .init(state: .sending, text: "正在发送到当前任务")
        } else if state == .waiting {
            receipt = task.queue.isEmpty ? nil : .init(state: .queued, text: "\(task.stage) · \(task.queue.count) 条已排队")
        } else if task.delivery != nil {
            receipt = .init(state: .sending, text: "等待 Codex 确认接收")
        } else if let date = task.unconfirmedAt, now.timeIntervalSince(date) < 8 {
            receipt = .init(state: .unconfirmed, text: "接收未确认，在 AI 互联找回")
        } else if !task.queue.isEmpty {
            receipt = .init(state: .queued, text: task.queue.count == 1 ? "补充已排队，等 Codex 取走" : "\(task.queue.count) 条补充已排队")
        } else if let date = task.readAt, now.timeIntervalSince(date) < 3 {
            receipt = .init(state: .delivered, text: task.immediateReceipt ? "已送到当前任务" : "Codex 已取走补充")
        } else {
            receipt = nil
        }
        if state != .waiting, state != .error, receipt?.state != .unconfirmed {
            receipt?.stage = task.stage
        }
        let label = receipt?.text ?? task.stage
        if receipt != task.receiver.receipt, let i = turns.firstIndex(where: { $0.receiver.id == task.receiver.id }) {
            turns[i].receiver.receipt = receipt
            updateReceivers()
        }
        if let previous = hub.activeStatuses.singleTask(for: source), previous.label == label,
           previous.progress == task.progress, previous.state == state,
           (previous.expiresAt?.timeIntervalSince(now) ?? 0) > Self.inactivityLimit / 2 { return }
        hub.setCodexStatus(source: source, state: state, label: label, progress: task.progress,
                           ttl: Self.inactivityLimit)
    }

    func handle(_ hook: PawCodexHook, now: Date = Date()) -> PawCodexReply {
        guard hook.valid, enabled, let hub = owner else { return PawCodexReply(reason: "disabled") }
        let rule = hub.plugins.codexRule(hook.event.ruleID)
        // A muted background event can still refresh the model and mode. It
        // cannot change the visible phase, claim an answer or deliver text.
        guard rule != nil || hook.event.isBackgroundProgress else { return PawCodexReply(reason: "disabled") }
        hub.recordCodexHook(hook.event, at: now)
        expire(at: now)
        if hook.event == .session {
            // Opening or resuming a conversation alone is not a task.
            // After compaction, refresh the one existing root turn in place.
            guard let i = turns.firstIndex(where: { $0.key?.session == hook.sessionId }) else { return PawCodexReply() }
            turns[i].refreshAfter = nil
            inspect(turns[i].receiver.id, at: now)
            return PawCodexReply(active: true)
        }
        if hook.event == .end {
            for task in turns where task.key?.session == hook.sessionId {
                close(id: task.receiver.id, at: now, completed: false)
            }
            return PawCodexReply()
        }
        guard let turn = hook.turnId else { return PawCodexReply(reason: "invalid_turn") }
        let key = TurnKey(session: hook.sessionId, turn: turn)
        if hook.event == .prompt && !turns.contains(where: { $0.key == key }) {
            guard recent[key] == nil else { return PawCodexReply(reason: "ended") }
            // A second prompt may be steering the same live turn. Only a
            // different turn in that thread retires its predecessor.
            let threadID = hook.threadId.flatMap(UUID.init(uuidString:))
            for task in turns where task.key?.session == key.session || (threadID != nil && task.threadID == threadID) {
                close(id: task.receiver.id, at: now, completed: false)
            }
            return makeTurn(key: key, threadID: threadID,
                            stage: rule?.label ?? "已接到任务", progress: nil, at: now, prompt: hook)
        }
        guard let index = turns.firstIndex(where: { $0.key == key }) else { return PawCodexReply(reason: "unknown_turn") }
        let task = turns[index]
        if let id = task.threadID, let reported = hook.threadId,
           UUID(uuidString: reported) != id { return PawCodexReply(reason: "unknown_turn") }
        var reply = PawCodexReply(active: true, interactive: true, source: task.receiver.source)
        turns[index].lastActivity = now
        inspect(task.receiver.id, at: now)
        if hook.model != nil || hook.planMode != nil {
            turns[index].refreshContext(hook)
            if turns[index].receiver.context != task.receiver.context { updateReceivers() }
        }
        // Background events can arrive after an approval or a question. They
        // must never cover that request or deliver text to a child agent.
        if hook.event.isBackgroundProgress && (task.state == .waiting || rule == nil) { return reply }
        var state = rule?.action.status ?? .working
        switch hook.event {
        case .prompt:
            reply.ticket = task.ticket
            turns[index].stage = "正在处理你的请求"
        case .beforeModel:
            turns[index].stage = rule?.label ?? "正在思考"
        case .afterModel:
            guard task.state == .thinking else { return reply }
            // These outcomes describe one request attempt. A retry, tool call
            // or interrupt can still arrive for this same turn.
            switch hook.modelStatus {
            case .completed, nil: turns[index].stage = "正在整理思路"
            case .failed: turns[index].stage = "本次模型请求失败"
            case .cancelled: turns[index].stage = "本次模型请求已取消"
            case .unknown: return reply
            }
        case .beforeCompact, .afterCompact, .childStarted, .childStopped:
            turns[index].stage = rule?.label ?? task.stage
        case .pre:
            switch hook.category {
            case .read: turns[index].stage = "正在查看资料"
            case .edit: turns[index].stage = "正在修改内容"
            case .search: turns[index].stage = "正在查找资料"
            case .check: turns[index].stage = "正在检查结果"
            case .ask:
                state = .waiting
                turns[index].stage = "等你做个选择"
            case .model: turns[index].stage = "正在思考"
            default: turns[index].stage = "正在使用工具"
            }
        case .post:
            turns[index].stage = "正在整理结果"
            if !task.queue.isEmpty && task.sending == nil && task.delivery == nil { reply.pending = true; reply.ticket = task.ticket }
        case .permission:
            turns[index].stage = "请回到 Codex 确认权限"
            state = .waiting
        case .stop:
            // Ask the current turn to continue once for this batch only.
            // A failed pickup is returned as an unsent draft, never replayed.
            if !task.queue.isEmpty && !task.requestedContinuation && hook.continuing != true {
                turns[index].requestedContinuation = true
                reply.pending = true
            } else {
                close(id: task.receiver.id, at: now, completed: true)
                return PawCodexReply()
            }
        case .session: return reply
        case .interrupt, .end:
            close(id: task.receiver.id, at: now, completed: false)
            return PawCodexReply()
        }
        turns[index].state = state
        publish(turns[index], at: now)
        return reply
    }

    func handle(_ request: PawCodexCommand, now: Date = Date()) -> PawCodexReply {
        guard request.valid, enabled else { return PawCodexReply(reason: "disabled") }
        expire(at: now)
        if request.action == .start {
            return makeTurn(key: nil, threadID: request.threadId.flatMap(UUID.init(uuidString:)), stage: request.label ?? "正在处理任务",
                            progress: request.progress, at: now, binding: request.binding, ownerKey: request.ownerKey)
        }
        guard let ticket = request.ticket, let index = turns.firstIndex(where: { $0.ticket == ticket }) else {
            return PawCodexReply(reason: "ended")
        }
        let task = turns[index]
        if request.action == .cancel || (request.action == .finish && task.queue.isEmpty) {
            close(id: task.receiver.id, at: now, completed: request.action == .finish)
            return PawCodexReply()
        }
        turns[index].lastActivity = now
        if let label = request.label { turns[index].stage = label; turns[index].state = .working }
        if let progress = request.progress { turns[index].progress = progress }
        inspect(task.receiver.id, at: now)
        if task.delivery != nil || task.sending != nil {
            publish(turns[index], at: now)
            return PawCodexReply(active: true, interactive: true, source: task.receiver.source, pending: true)
        }
        if !task.queue.isEmpty {
            turns[index].immediateReceipt = false
            turns[index].delivery = Delivery(count: task.queue.count, deadline: now.addingTimeInterval(12))
        }
        publish(turns[index], at: now)
        return PawCodexReply(active: true, interactive: true, source: task.receiver.source,
                             updates: task.queue, delivery: turns[index].delivery?.id)
    }

    // A successful write to a socket only reaches a kernel buffer. Wait for
    // the client to decode this exact batch before showing a pickup receipt.
    func acknowledge(_ ack: PawCodexAcknowledgement, now: Date = Date()) -> Bool {
        guard ack.valid, enabled else { return false }
        expire(at: now)
        guard let index = turns.firstIndex(where: { $0.ticket == ack.ticket }) else { return false }
        if turns[index].lastConfirmed == ack.delivery { return true }
        guard let batch = turns[index].delivery, batch.id == ack.delivery else { return false }
        turns[index].queue.removeFirst(batch.count)
        turns[index].delivery = nil
        turns[index].lastConfirmed = batch.id
        turns[index].lastActivity = now
        turns[index].unconfirmedAt = nil
        turns[index].readAt = now
        turns[index].requestedContinuation = false
        owner?.emitEvent(type: "codex.collected", source: turns[index].receiver.source)
        publish(turns[index], at: now)
        dispatch(id: turns[index].receiver.id)
        return true
    }

    /// One outstanding read per desktop run. The next read begins only after
    /// the first reader confirms delivery. Waiting alone never extends a turn.
    func watch(ticket: String, completion: @escaping (PawCodexReply) -> Void) -> UUID? {
        let now = Date()
        expire(at: now)
        guard enabled, isCodexKey(ticket, length: 64),
              let i = turns.firstIndex(where: { $0.ticket == ticket && $0.ownerKey != nil }) else {
            completion(PawCodexReply(reason: "unavailable"))
            return nil
        }
        guard turns[i].watch == nil else {
            completion(PawCodexReply(reason: "already_watching"))
            return nil
        }
        let id = UUID()
        let timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(23)) } catch { return }
            guard let self, let i = self.turns.firstIndex(where: { $0.watch?.id == id }),
                  let watcher = self.turns[i].watch else { return }
            self.turns[i].watch = nil
            self.turns[i].pushUntil = Date().addingTimeInterval(3)
            watcher.completion(PawCodexReply(active: true, interactive: true, source: self.turns[i].receiver.source))
        }
        let receiverID = turns[i].receiver.id
        turns[i].pushUntil = nil
        turns[i].watch = Watch(id: id, timeout: timeout, completion: completion)
        updateReceivers()
        dispatch(id: receiverID)
        return turns.contains(where: { $0.watch?.id == id }) ? id : nil
    }

    func stopWatching(ticket: String, id: UUID) {
        guard let i = turns.firstIndex(where: { $0.ticket == ticket && $0.watch?.id == id }) else { return }
        turns[i].watch?.timeout.cancel()
        turns[i].watch = nil
        turns[i].pushUntil = nil
        updateReceivers()
    }

    private func dispatch(id: String) {
        guard enabled, let i = turns.firstIndex(where: { $0.receiver.id == id }),
              turns[i].sending == nil, turns[i].delivery == nil, let text = turns[i].queue.first else { return }
        let now = Date()
        if let target = turns[i].target {
            turns[i].sending = Task { [weak self] in
                guard !Task.isCancelled else { return }
                let result = await PawCodexSteering.send(text, to: target)
                guard !Task.isCancelled else { return }
                self?.sent(result, id: id)
            }
            publish(turns[i], at: now)
        } else if let watcher = turns[i].watch {
            watcher.timeout.cancel()
            turns[i].watch = nil
            turns[i].pushUntil = now.addingTimeInterval(3)
            turns[i].immediateReceipt = true
            turns[i].delivery = Delivery(count: turns[i].queue.count, deadline: now.addingTimeInterval(12))
            let task = turns[i]
            publish(task, at: now)
            watcher.completion(PawCodexReply(active: true, interactive: true, source: task.receiver.source,
                                             updates: task.queue, delivery: task.delivery?.id))
        }
    }

    private func sent(_ result: PawCodexSteering.Result, id: String) {
        guard enabled, let i = turns.firstIndex(where: { $0.receiver.id == id }), turns[i].sending != nil,
              let text = turns[i].queue.first else { return }
        turns[i].sending = nil
        let now = Date()
        let source = turns[i].receiver.source
        switch result {
        case .confirmed:
            turns[i].queue.removeFirst()
            turns[i].lastActivity = now
            turns[i].readAt = now
            turns[i].immediateReceipt = true
            turns[i].requestedContinuation = false
            owner?.emitEvent(type: "codex.collected", source: source)
        case .unconfirmed:
            // The peer may have accepted this message. Never re-send it.
            turns[i].queue.removeFirst()
            turns[i].unconfirmedAt = now
            owner?.onUndelivered?(source, [text], 1)
        case .ended:
            close(id: id, at: now, completed: false)
            return
        case .unavailable:
            turns[i].target = nil
            updateReceivers()
        }
        publish(turns[i], at: now)
        dispatch(id: id)
    }

    func lostQuestionConnection(ticket: String) {
        guard let task = turns.first(where: { $0.ticket == ticket && $0.ownerKey != nil }) else { return }
        close(id: task.receiver.id, at: Date(), completed: false)
    }

    func enqueue(_ message: String, to id: String, now: Date = Date()) -> Bool {
        guard enabled, let index = turns.firstIndex(where: { $0.receiver.id == id }),
              turns[index].receiver.expiresAt > now,
              now.timeIntervalSince(turns[index].lastActivity) < Self.inactivityLimit,
              turns[index].queue.count < Self.maxPending else { return false }
        turns[index].queue.append(message)
        turns[index].unconfirmedAt = nil
        owner?.emitEvent(type: "codex.queued", source: turns[index].receiver.source)
        if turns[index].sending == nil && turns[index].delivery == nil &&
            (turns[index].target != nil || turns[index].watch != nil) {
            dispatch(id: id)
        } else {
            publish(turns[index], at: now)
        }
        return true
    }

    func cancel(id: String) { close(id: id, at: Date(), completed: false) }

    func reset() {
        for task in turns { close(id: task.receiver.id, at: Date(), completed: false, discard: true) }
        recent.removeAll()
        closedNames.removeAll()
    }

    func expire(at now: Date) {
        recent = recent.filter { $0.value > now }
        if !closedNames.isEmpty { closedNames = closedNames.filter { $0.value.expires > now } }
        for task in turns {
            if task.receiver.expiresAt <= now || now.timeIntervalSince(task.lastActivity) >= Self.inactivityLimit {
                close(id: task.receiver.id, at: now, completed: false)
                continue
            }
            guard let index = turns.firstIndex(where: { $0.receiver.id == task.receiver.id }) else { continue }
            if let until = task.pushUntil, now >= until {
                turns[index].pushUntil = nil
                updateReceivers()
            }
            var changed = false
            if let batch = task.delivery, now >= batch.deadline {
                turns[index].delivery = nil
                turns[index].queue.removeFirst(batch.count)
                turns[index].unconfirmedAt = now
                turns[index].requestedContinuation = false
                owner?.onUndelivered?(task.receiver.source, Array(task.queue.prefix(batch.count)), batch.count)
                dispatch(id: task.receiver.id)
                changed = true
            }
            if let readAt = task.readAt, now.timeIntervalSince(readAt) >= 3 {
                turns[index].readAt = nil
                changed = true
            }
            if let date = task.unconfirmedAt, now.timeIntervalSince(date) >= 8 {
                turns[index].unconfirmedAt = nil
                changed = true
            }
            if changed { publish(turns[index], at: now) }
        }
    }

    private func close(id: String, at now: Date, completed: Bool, discard: Bool = false) {
        guard let index = turns.firstIndex(where: { $0.receiver.id == id }), let hub = owner else { return }
        let task = turns.remove(at: index)
        task.inspecting?.cancel()
        task.resolving?.cancel()
        task.sending?.cancel()
        task.watch?.timeout.cancel()
        task.watch?.completion(PawCodexReply())
        if let key = task.key {
            if recent.count >= 64, let first = recent.min(by: { $0.value < $1.value }) { recent[first.key] = nil }
            recent[key] = now.addingTimeInterval(300)
        }
        let source = task.receiver.source
        if !discard {
            if closedNames.count >= 60, let oldest = closedNames.min(by: { $0.value.expires < $1.value.expires }) {
                closedNames[oldest.key] = nil
            }
            closedNames[source] = (task.receiver.displayName, now.addingTimeInterval(300), task.outfitNumber)
        }
        updateReceivers()
        for ask in hub.questions.reversed() where ask.desktopTask == true && ask.source == source {
            hub.resolveAsk(id: ask.id, status: "cancelled")
        }
        hub.emitEvent(type: completed ? "codex.finished" : "codex.closed", source: source)
        if !discard && !task.queue.isEmpty {
            let uncertain = task.delivery?.count ?? (task.sending == nil ? 0 : 1)
            hub.onUndelivered?(source, task.queue, uncertain)
            let label = uncertain == 0 ? "补充未送达，在 AI 互联找回" : "接收未确认，在 AI 互联找回"
            hub.setCodexStatus(source: source, state: .error, label: label, ttl: 10)
        } else if completed {
            hub.setCodexStatus(source: source, state: .success, label: "任务已完成", progress: 1, ttl: 7)
        } else {
            hub.clearCodexStatus(source: source)
            hub.onStateChanged?()
        }
    }
}
