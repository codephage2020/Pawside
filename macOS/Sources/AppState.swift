import AppKit
import SwiftUI

enum PawTab: String, CaseIterable, Identifiable {
    case home, pets, wardrobe, stickers, focus, settings
    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return PawL10n.tr("草坪", "Meadow")
        case .pets: return PawL10n.tr("毛孩子", "Pets")
        case .wardrobe: return PawL10n.tr("换装", "Wardrobe")
        case .stickers: return PawL10n.tr("表情包", "Stickers")
        case .focus: return PawL10n.tr("专注", "Focus")
        case .settings: return PawL10n.tr("设置", "Settings")
        }
    }

    var icon: String {
        switch self {
        case .home: return "house"
        case .pets: return "pawprint"
        case .wardrobe: return "tshirt"
        case .stickers: return "face.smiling"
        case .focus: return "timer"
        case .settings: return "gearshape"
        }
    }
}

enum ActiveToy: Hashable {
    static let choices: [ActiveToy] = [.bubbles, .feather, .fetch]
    var icon: String {
        switch self {
        case .none: return "stop.fill"
        case .bubbles: return "bubbles.and.sparkles"
        case .feather: return "wind"
        case .fetch: return "tennisball"
        }
    }
    case none, bubbles, feather, fetch

    var title: String {
        switch self {
        case .none: return PawL10n.tr("未开启", "Off")
        case .bubbles: return PawL10n.tr("扑泡泡", "Bubbles")
        case .feather: return PawL10n.tr("挥羽毛", "Feather")
        case .fetch: return PawL10n.tr("抛接球", "Fetch")
        }
    }
}

enum PawPlacement: Int, CaseIterable, Identifiable {
    case follow, left, right
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .follow: return PawL10n.tr("跟随鼠标", "Follow Cursor")
        case .left: return PawL10n.tr("左下角", "Bottom Left")
        case .right: return PawL10n.tr("右下角", "Bottom Right")
        }
    }
    var icon: String {
        ["cursorarrow.motionlines", "rectangle.inset.bottomleft.filled", "rectangle.inset.bottomright.filled"][rawValue]
    }
}

enum StageSkyMode: Int, CaseIterable, Identifiable {
    case auto, day, night
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .auto: return PawL10n.tr("随日夜", "Auto")
        case .day: return PawL10n.tr("阳光", "Day")
        case .night: return PawL10n.tr("星夜", "Night")
        }
    }
    var icon: String {
        switch self {
        case .auto: return "circle.lefthalf.filled"
        case .day: return "sun.max.fill"
        case .night: return "moon.stars.fill"
        }
    }
}

enum SettingsTab: Int, CaseIterable, Identifiable {
    case desktop, ai, plugins, maker
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .desktop: return PawL10n.tr("桌面偏好", "Desktop")
        case .ai: return PawL10n.tr("AI 互联", "AI Hub")
        case .plugins: return PawL10n.tr("插件", "Plugins")
        case .maker: return PawL10n.tr("桌宠制作", "Pet Maker")
        }
    }
}

@MainActor
final class AppState: ObservableObject {
    // MARK: - Navigation
    @Published var selectedTab: PawTab = .home
    @Published var settingsTab: SettingsTab = .desktop
    @Published var language: PawLanguage = PawL10n.preference
    weak var houseWindow: StudioWindow?
    @Published var inspectedMember: RosterMember? = nil
    @Published var showMaker = false
    let maker = PetMakerModel()
    let petLinks = PawPetLinks()

    func setLanguage(_ next: PawLanguage) {
        guard language != next else { return }
        PawL10n.preference = next
        language = next
        for draft in stickerDrafts.values { draft.refreshLanguage() }
    }

    init() {
        maker.onInstalled = { [weak self] record in
            self?.refreshRecords()
            self?.showToast(PawL10n.tr("「\(record.name)」的 48 帧动作已就绪，可在「毛孩子」中查看。",
                                       "All 48 poses for \(record.name) are ready in Pets."))
        }
        maker.onReplaced = { [weak self] record in
            PetAvatarCache.shared.invalidate(record.id)
            self?.onRecordsMutated?([record.id])
        }
        maker.restore()
    }

    // MARK: - Roster & Pets
    @Published var roster: ActiveRoster = .trio
    @Published var assignedSlots: [RosterSlot] = []
    @Published var showSquadPopover = false
    @Published private var preferredMember: RosterMember?
    @Published var customRecords: [PetRecord] = []
    @Published var loadingIDs: Set<String> = []
    @Published var stageRevision: Int = 0
    @Published var wardrobeMember: RosterMember = .builtin(.bai)
    @Published var stickerMember: RosterMember?
    @Published var stickerFormat: PawStickerFormat = .gif
    private var stickerDrafts: [RosterMember: PawStickerDraft] = [:]
    @Published var wardrobeRevision: Int = 0
    private var undoLooks: [RosterMember: [PetWardrobe]] = [:]
    @Published var stylePoints: Int = PawWardrobeStore.shared.stylePoints
    @Published var autoFocusGlasses: Bool = PawWardrobeStore.shared.autoFocusGlasses

    // MARK: - Desktop Preferences & Play
    @Published var desktopHidden: Bool = false
    @Published var pawCursorEnabled: Bool = false
    @Published var pawCursorUnavailable = false
    @Published var corner: Int = 0 // 0: follow, 1: bottom-left, 2: bottom-right
    @Published var size: Int = 0   // 0: medium, 1: mini, 2: large
    @Published var tempo: PhotoTempo = .calm
    @Published var highFrameRate = true
    @Published var expandedMotion = false
    @Published var outlined: Bool = false
    @Published var allowPhotoSpin: Bool = true
    @Published var keyboardEnabled: Bool = false
    @Published var quiet: Bool = true
    @Published var optionTouchEnabled: Bool = true
    @Published var shiftAnimateOnSwitch: Bool = true
    @Published var shiftSoundEnabled: Bool = true
    @Published var shiftStyle: ShiftStyle = .random
    @Published var shiftAutoMinutes: Int = 0
    @Published var shiftNextText: String = ""
    @Published var isShifting: Bool = false
    @Published var activeToy: ActiveToy = .none
    @Published var stageSky: StageSkyMode = .auto
    @Published var lastStageActivity: PhotoActivity? = nil
    @Published var stageActivityNonce: Int = 0
    @Published var stageTriggerAction: Int? = nil // maps to base action index in MeadowStageHost

    // MARK: - Focus & Journal
    @Published var focusMinutes = 25
    @Published var activeFocus: PawFocus? = nil
    @Published var focusClockText: String = ""
    @Published var focusRemaining: TimeInterval = 0
    @Published var todayStats: PawDay = PawDay(id: Calendar.current.startOfDay(for: Date()))
    @Published var weekStats: [PawDay] = []

    // MARK: - AI Bridge Live State
    @Published var bridgeRunning: Bool = false
    @Published var activeAgentCount: Int = 0
    @Published var activeAgentSummary: String? = nil
    @Published var meadowNote: PawMeadowNote?
    let inboxDrafts = PawInboxDrafts()
    @Published var setupHost: PawAgentSetup.Host = .codex
    @Published var setupResults: [PawAgentSetup.Host: PawAgentSetup.Result] = [:]
    @Published var dshTool: URL? = AppState.loadDshTool() {
        didSet { AppState.saveDshTool(dshTool) }
    }
    @Published var codexDesktop: PawCodexSetup.Result?
    @Published var codexGuidance: PawCodexSetup.Guidance?
    @Published var registrationPending = false
    @Published var pendingAskCount = 0
    @Published var receivers: [PawCommandReceiver] = []
    @Published var bridgeQuiet = false
    @Published var inboxVisit = 0
    @Published var pluginImportURL: URL?
    @Published var pluginMarketID: String?
    @Published var pluginSettingsID: String?

    private static let dshToolKey = "paw.dsh.toolPath"

    private static func loadDshTool() -> URL? {
        guard let path = UserDefaults.standard.string(forKey: dshToolKey) else { return nil }
        let url = URL(fileURLWithPath: path)
        guard validDshTool(url) else { return nil }
        return url
    }

    private static func saveDshTool(_ url: URL?) {
        let defaults = UserDefaults.standard
        guard let url, validDshTool(url) else {
            defaults.removeObject(forKey: dshToolKey)
            return
        }
        defaults.set(url.path, forKey: dshToolKey)
    }

    private static func validDshTool(_ url: URL) -> Bool {
        url.lastPathComponent == "dsh"
            && FileManager.default.isExecutableFile(atPath: url.path)
            && (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == false
    }

    var bridgeNotice: String {
        if pendingAskCount > 0 { return PawL10n.tr("\(pendingAskCount) 个问题等你回复", "Questions waiting for you (\(pendingAskCount))") }
        if !receivers.isEmpty && receivers.allSatisfy(\.isDesktopTask) {
            return PawL10n.tr("\(receivers.count) 个 Codex 任务 · 可补充指令", "Add instructions to Codex (\(receivers.count))")
        }
        if !receivers.isEmpty { return PawL10n.tr("\(receivers.count) 个助手在等你传话", "Message an assistant (\(receivers.count))") }
        if let note = meadowNote, !note.isDemo, activeAgentSummary == nil { return PawL10n.tr("\(note.source) · 有新消息", "\(note.source) · New message") }
        return activeAgentSummary ?? (bridgeRunning ? PawL10n.tr("已开启本机连接", "Local bridge on") : PawL10n.tr("连接你的助手和输入法", "Connect your agents and input sources"))
    }

    // MARK: - Toast
    @Published var toastText: String? = nil
    @Published var toastError: Bool = false
    private var toastTask: Task<Void, Never>?

    // MARK: - Services
    var bridgeHub: PawBridgeHub?
    var voices: VoiceLibrary?

    // MARK: - Callbacks wired by Family
    var onSelectRoster: ((ActiveRoster) -> Void)?
    var onToggleHidden: (() -> Void)?
    var onSetPawCursor: ((Bool) -> Void)?
    var onSetCorner: ((Int) -> Void)?
    var onSetSize: ((Int) -> Void)?
    var onSetTempo: ((PhotoTempo) -> Void)?
    var onSetHighFrameRate: ((Bool) -> Void)?
    var onSetExpandedMotion: ((Bool) -> Void)?
    var onToggleOutline: (() -> Void)?
    var onToggleSpin: (() -> Void)?
    var onToggleKeyboard: (() -> Void)?
    var onToggleQuiet: (() -> Void)?
    var onToggleOptionTouch: (() -> Void)?
    var onWardrobeChanged: (() -> Void)?
    var onShiftNext: (() -> Void)?
    var onShiftToMember: ((RosterMember) -> Void)?
    var onSetShiftStyle: ((ShiftStyle) -> Void)?
    var onSetShiftAutoMinutes: ((Int) -> Void)?
    var onToggleShiftAnimate: (() -> Void)?
    var onToggleShiftSound: (() -> Void)?
    var onToggleToy: ((ActiveToy) -> Void)?
    var onPlayActivity: ((PhotoActivity) -> Void)?
    var onPlayCustomAction: ((RosterMember, String) -> Bool)?
    var onStartGroupScene: ((Int) -> Void)?
    var onGreet: (() -> Void)?
    var onStartFocus: ((Int) -> Void)?
    var onToggleFocus: (() -> Void)?
    var onEndFocus: (() -> Void)?
    var onVoiceAudition: ((VoicePet) -> Double)?
    var onStopVoice: (() -> Void)?
    var onRecordsMutated: ((Set<String>) -> Void)?
    var onOpenMainWindow: ((PawTab?) -> Void)?
    var onDismissPopover: (() -> Void)?
    var onQuit: (() -> Void)?
    var onComposeCommand: ((String) -> Void)?

    private var focusDisplayTimer: Timer?

    // MARK: - Helpers
    var isFocusing: Bool {
        guard let f = activeFocus else { return false }
        return !f.paused
    }

    var rosterTitle: String {
        roster.title(records: customRecords)
    }

    var hasSquad: Bool { roster.members.count > 1 }
    var compactRosterTitle: String {
        hasSquad ? PawL10n.tr("桌面小队 · \(roster.members.count) 只", "Desktop squad · \(roster.members.count)") : rosterTitle
    }

    // Display order reflects the animation slots. Keep the chosen companion
    // in focus across the house even when a built-in uses the first slot.
    var primarySlot: RosterSlot? {
        assignedSlots.first { $0.member == preferredMember } ??
        assignedSlots.first { $0.record != nil } ?? assignedSlots.first
    }

    var focusProgress: Double {
        guard let f = activeFocus, f.minutes > 0 else { return 0 }
        let total = Double(f.minutes * 60)
        return max(0, min(1, 1.0 - focusRemaining / total))
    }

    func record(for id: String) -> PetRecord? {
        customRecords.first { $0.id == id }
    }

    func isInRoster(_ member: RosterMember) -> Bool {
        roster.members.contains(member)
    }

    func voicePet(for member: RosterMember) -> VoicePet {
        switch member {
        case .builtin(let pet):
            return VoicePet.trio[pet.modelIndex]
        case .custom(let id):
            if let rec = record(for: id) {
                return .personal(id: rec.id, name: rec.name, dog: rec.dog)
            }
            return .personal(id: id, name: PawL10n.tr("伙伴", "Pet"), dog: false)
        }
    }

    func voicePet(for slot: RosterSlot) -> VoicePet {
        voicePet(for: slot.member)
    }

    func showToast(_ text: String, error: Bool = false, duration: Double = 3.2) {
        toastTask?.cancel()
        toastText = text
        toastError = error
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.toastText = nil
        }
    }

    // MARK: - Roster Actions
    func selectSingle(_ member: RosterMember) {
        preferredMember = member
        let next = ActiveRoster(members: [member])
        onSelectRoster?(next)
    }

    func shiftToNext() {
        onShiftNext?()
    }

    func shiftTo(_ member: RosterMember) {
        preferredMember = member
        onShiftToMember?(member)
    }

    func selectTrio() {
        preferredMember = nil
        onSelectRoster?(.trio)
    }

    func replaceSquadMember(_ outgoing: RosterMember, with incoming: RosterMember) {
        var next = roster
        guard !next.members.contains(incoming), let index = next.members.firstIndex(of: outgoing) else { return }
        next.members[index] = incoming
        if preferredMember == outgoing { preferredMember = incoming }
        onSelectRoster?(next)
    }

    func toggleSquadMember(_ member: RosterMember) {
        var current = roster.members
        if let idx = current.firstIndex(of: member) {
            guard current.count > 1 else {
                showToast(PawL10n.tr("桌面上至少需要保留 1 只毛孩子", "Keep at least one pet on the desktop."))
                return
            }
            current.remove(at: idx)
            if preferredMember == member { preferredMember = nil }
        } else {
            if desktopHidden { onToggleHidden?() }
            current.append(member)
            if let id = member.customID, record(for: id) != nil {
                preferredMember = member
            }
        }
        onSelectRoster?(ActiveRoster(members: current))
    }

    // MARK: - Interaction Actions
    func triggerActivity(_ activity: PhotoActivity, onDesktop: Bool = true) {
        lastStageActivity = activity
        stageActivityNonce &+= 1
        if onDesktop {
            onPlayActivity?(activity)
        }
    }

    func playOrStop(_ toy: ActiveToy) {
        if activeToy == toy {
            toggleToy(.none)
        } else {
            if desktopHidden { onToggleHidden?() }
            toggleToy(toy)
        }
    }

    func toggleToy(_ toy: ActiveToy) {
        onToggleToy?(toy)
    }

    func openPetDetail(_ member: RosterMember) {
        inspectedMember = member
        selectedTab = .pets
        onOpenMainWindow?(.pets)
    }

    func wardrobe(for member: RosterMember) -> PetWardrobe {
        let _ = wardrobeRevision
        return PawWardrobeStore.shared.wardrobe(for: member)
    }

    func canUndoLook(for member: RosterMember) -> Bool {
        undoLooks[member]?.isEmpty == false
    }

    func undoLook(for member: RosterMember) {
        guard let last = undoLooks[member]?.popLast() else { return }
        PawWardrobeStore.shared.set(last, for: member)
        wardrobeChanged()
    }

    private func changeLook(_ next: PetWardrobe, for member: RosterMember) {
        let previous = wardrobe(for: member)
        guard previous != next else { return }
        var history = undoLooks[member] ?? []
        if history.count >= 20 { history.removeFirst() }
        history.append(previous)
        undoLooks[member] = history
        PawWardrobeStore.shared.set(next, for: member)
    }

    func updateWardrobe(_ wardrobe: PetWardrobe, for member: RosterMember) {
        changeLook(wardrobe, for: member)
        wardrobeChanged()
    }

    private func wardrobeChanged() {
        wardrobeRevision &+= 1
        stageRevision &+= 1
        onWardrobeChanged?()
    }

    func applySquadTheme(_ theme: SquadWardrobeTheme) {
        let members = assignedSlots.isEmpty ? [wardrobeMember] : assignedSlots.map(\.member)
        for (idx, member) in members.enumerated() {
            let look = theme.looks[idx % theme.looks.count]
            changeLook(wardrobe(for: member).wearing(look), for: member)
        }
        wardrobeChanged()
        showToast(PawL10n.tr("\(members.count) 只伙伴已换上「\(theme.title)」", "\(members.count) pets are wearing “\(theme.title)”."))
    }

    func setAutoFocusGlasses(_ enabled: Bool) {
        autoFocusGlasses = enabled
        PawWardrobeStore.shared.autoFocusGlasses = enabled
        wardrobeRevision &+= 1
        stageRevision &+= 1
        onWardrobeChanged?()
    }

    func earnStylePoints(_ delta: Int) {
        stylePoints = PawWardrobeStore.shared.addStylePoints(delta)
    }

    var companionMembers: [RosterMember] {
        let custom = customRecords.map { RosterMember.custom(id: $0.id) }
        let all = custom + Pet.allCases.map { RosterMember.builtin($0) }
        let current = assignedSlots.map(\.member).filter { all.contains($0) }
        return current + all.filter { !current.contains($0) }
    }

    var selectedStickerMember: RosterMember {
        if let stickerMember, companionMembers.contains(stickerMember) { return stickerMember }
        return primarySlot?.member ?? .builtin(.bai)
    }

    func stickerDraft(for member: RosterMember) -> PawStickerDraft {
        if let saved = stickerDrafts[member] { return saved }
        let draft = PawStickerDraft(member: member)
        stickerDrafts[member] = draft
        return draft
    }

    func openStickers(for member: RosterMember? = nil) {
        if let member {
            stickerMember = member
        } else if selectedTab == .wardrobe {
            stickerMember = wardrobeMember
        } else if selectedTab != .stickers && !hasStickerEdit(for: selectedStickerMember) {
            stickerMember = primarySlot?.member
        }
        selectedTab = .stickers
    }

    func hasStickerEdit(for member: RosterMember) -> Bool {
        stickerDrafts[member]?.edit != nil
    }

    func cancelStickerEditing() -> Bool {
        guard selectedTab == .stickers,
              let draft = stickerDrafts[selectedStickerMember],
              draft.edit != nil else { return false }
        draft.cancelCurrentAction()
        return true
    }

    func selectTab(_ tab: PawTab) {
        guard selectedTab != tab else { return }
        if tab == .stickers {
            openStickers()
            return
        }
        if tab == .wardrobe {
            if selectedTab == .stickers { wardrobeMember = selectedStickerMember }
            else if let lead = primarySlot { wardrobeMember = lead.member }
        }
        selectedTab = tab
    }

    func openWardrobe(for member: RosterMember? = nil) {
        if let member {
            wardrobeMember = member
        } else if let lead = primarySlot {
            wardrobeMember = lead.member
        }
        selectedTab = .wardrobe
        onOpenMainWindow?(.wardrobe)
    }

    func openPlugins(file: URL? = nil) {
        endMeadowDemo()
        selectedTab = .settings
        settingsTab = .plugins
        if let file { pluginImportURL = file }
        onOpenMainWindow?(.settings)
    }

    func openAIHub() {
        endMeadowDemo()
        inboxVisit &+= 1
        selectedTab = .settings
        settingsTab = .ai
        onOpenMainWindow?(.settings)
    }

    func startMeadowDemo() {
        guard !bridgeRunning, !isFocusing else { return }
        meadowNote = PawMeadowNote(demoPet: assignedSlots.first?.slot)
        selectedTab = .home
    }

    func endMeadowDemo() {
        if meadowNote?.isDemo == true { meadowNote = nil }
    }

    var canConfirmReply: Bool {
        // The house can receive a click before it becomes the key window.
        if houseWindow?.canConfirmReply == false { return false }
        if let event = NSApp.currentEvent, event.type == .leftMouseUp || event.type == .leftMouseDown {
            return event.clickCount <= 1 &&
                event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty
        }
        return true
    }

    /// Keep the short meadow buttons and the full inbox on one local reply path.
    @discardableResult
    func reply(_ question: PawAskRequest, choice: PawAskAction? = nil, text: String? = nil) -> Bool {
        guard canConfirmReply else { return false }
        if let preview = meadowNote, preview.isDemo, preview.question == question {
            guard !bridgeRunning, question.expiresAt > Date(),
                  let choice, question.actions.contains(choice) else { return false }
            meadowNote = PawMeadowNote(demoPet: preview.pet, selected: choice)
            return true
        }
        guard let hub = bridgeHub, hub.pendingAsk == question else { return false }
        let ok = hub.resolveAsk(id: question.id, actionId: choice?.id,
                                actionLabel: choice?.label, text: text)?.status == "answered"
        let name = hub.questionReceiver(question)?.displayName ?? question.source
        showToast(ok ? PawL10n.tr("已回复 \(name)", "Reply sent to \(name)") : PawL10n.tr("问题已过期，回复未发送", "The question expired before your reply was sent."), error: !ok)
        return ok
    }


    // MARK: - Data Refresh
    func profileChanged(_ id: String) {
        PetAvatarCache.shared.invalidate(id)
        refreshRecords()
        if preferredMember?.customID == id && record(for: id) == nil { preferredMember = nil }
        if maker.installed && maker.job?.record.id == id {
            Task {
                if maker.installed && maker.job?.record.id == id { _ = await maker.close() }
            }
        }
        onRecordsMutated?([id])
    }

    func refreshRecords() {
        customRecords = PetRecord.list()
        assignedSlots = roster.assign(records: customRecords)
        stickerDrafts = stickerDrafts.filter { member, _ in
            member.customID.map { record(for: $0) != nil } ?? true
        }
    }

    // MARK: - Focus Sync
    func syncFocus(from deskTime: DeskTime) {
        activeFocus = deskTime.activeFocus
        if let minutes = activeFocus?.minutes, minutes != focusMinutes,
           (5...60).contains(minutes), minutes.isMultiple(of: 5) {
            focusMinutes = minutes
        }
        todayStats = deskTime.today
        weekStats = deskTime.week
        updateFocusClock()
        if let f = activeFocus, !f.paused {
            if focusDisplayTimer == nil {
                let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated { self?.updateFocusClock() }
                }
                RunLoop.main.add(t, forMode: .common)
                focusDisplayTimer = t
            }
        } else {
            focusDisplayTimer?.invalidate()
            focusDisplayTimer = nil
        }
    }

    private func updateFocusClock() {
        guard let f = activeFocus else {
            focusClockText = ""
            focusRemaining = 0
            return
        }
        let now = Date()
        focusRemaining = f.remaining(now)
        focusClockText = f.clock(now)
    }

    var allUsedNames: [String] {
        return [PawL10n.tr("三只一起", "All three pets"), "小白", "66", "饭团"]
    }
}
