import AppKit
import SwiftUI

/// The meadow keeps the center clear for the pets, including at minimum size.
struct PawHomeView: View {
    @ObservedObject var state: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @StateObject private var thoughtAnchor = MeadowThoughtAnchor()
    @PawViewState private var playing: PhotoActivity?
    private let activities: [PhotoActivity] = [.petting, .snack, .stretch, .lick, .belly, .jump]
    var body: some View {
        ZStack(alignment: .bottom) {
            MeadowStageView(
                pets: state.assignedSlots.map(\.slot),
                skyMode: state.stageSky,
                focusCalm: state.isFocusing,
                revision: state.stageRevision,
                activity: state.lastStageActivity,
                activityNonce: state.stageActivityNonce,
                topSafeInset: state.meadowNote == nil ? 72 : (state.meadowNote?.receiver == nil ? 149 : 169),
                bottomSafeInset: 82,
                clipRadius: 0,
                reaction: state.meadowNote?.mood,
                reactionNonce: state.meadowNote?.question?.createdAt.hashValue ?? 0,
                reactionPet: state.meadowNote?.pet,
                thoughtAnchor: state.meadowNote?.showsThought == true ? thoughtAnchor : nil
            )
            .ignoresSafeArea()
            .overlay(alignment: .top) {
                if let note = state.meadowNote, note.showsThought {
                    PawMeadowTasks(state: state, note: note, anchor: thoughtAnchor)
                } else if let note = state.meadowNote {
                    PawMeadowSpeech(state: state, note: note)
                        .id(note.question?.createdAt)
                        .id(note.receiver?.id)
                        .padding(.top, 71)
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 5)))
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: state.meadowNote != nil)

            PawGlassGroup(spacing: 6) {
                HStack(spacing: 14) {
                    placementBar
                    activityBar
                    toyBar
                }
            }
            .padding(.bottom, 20)
        }
        .onDisappear { state.endMeadowDemo() }
        .task(id: state.stageActivityNonce) {
            guard let action = playing else { return }
            do { try await Task.sleep(for: .seconds(action.duration)) } catch { return }
            playing = nil
        }
    }

    private var placementBar: some View {
        let spot = PawPlacement(rawValue: state.corner) ?? .follow
        return HStack(spacing: 2) {
            MeadowKey(icon: state.hasSquad ? "person.2" : "arrow.left.arrow.right",
                      title: state.hasSquad ? PawL10n.tr("编辑小队", "Edit squad") : PawL10n.tr("换下一只", "Next pet"), selected: state.isShifting) {
                state.shiftToNext()
            }
            Menu {
                ForEach(PawPlacement.allCases) { option in
                    Button {
                        state.onSetCorner?(option.rawValue)
                    } label: {
                        Label(option.title, systemImage: spot == option ? "checkmark" : option.icon)
                    }
                }
            } label: {
                Image(systemName: spot.icon)
                    .font(.system(size: 18, weight: .medium))
                    .frame(width: 40, height: 40)
                    .foregroundStyle(PawTheme.ink)
                    .contentShape(Circle())
            }
            .menuStyle(.button).buttonStyle(PawToolStyle()).menuIndicator(.hidden)
            .pawHint(PawL10n.tr("桌面位置 · \(spot.title)", "Position · \(spot.title)"))
            MeadowKey(icon: state.stageSky.icon, title: PawL10n.tr("光线 · \(state.stageSky.title)", "Light · \(state.stageSky.title)")) {
                let next = (state.stageSky.rawValue + 1) % StageSkyMode.allCases.count
                state.stageSky = StageSkyMode(rawValue: next) ?? .auto
            }
            .contextMenu {
                ForEach(StageSkyMode.allCases) { mode in
                    Button { state.stageSky = mode } label: {
                        Label(mode.title, systemImage: mode == state.stageSky ? "checkmark" : mode.icon)
                    }
                }
            }
        }
        .padding(6)
        .pawGlass(in: Capsule(), scenic: true)
    }

    private var activityBar: some View {
        HStack(spacing: 4) {
            MeadowKey(icon: "hand.wave", title: state.desktopHidden ? PawL10n.tr("显示并打招呼", "Show and greet") : PawL10n.tr("打招呼", "Say hello")) {
                state.onGreet?()
            }
            ForEach(activities, id: \.rawValue) { activity in
                MeadowKey(icon: activity.icon, title: activity.title, selected: playing == activity,
                          gesture: activity) {
                    playing = activity
                    state.triggerActivity(activity, onDesktop: !state.desktopHidden)
                }
                .accessibilityIdentifier("meadow.gesture.\(activity.rawValue)")
                .accessibilityHint(state.desktopHidden ? PawL10n.tr("仅在草坪上互动", "Plays in the meadow") : PawL10n.tr("草坪和桌面同步互动", "Plays in the meadow and on the desktop"))
            }
        }
        .padding(.horizontal, 9).padding(.vertical, 7)
        .pawGlass(in: Capsule(), scenic: true)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: playing)
    }

    private var toyBar: some View {
        HStack(spacing: 2) {
            ForEach(ActiveToy.choices, id: \.self) { toy in
                let active = state.activeToy == toy
                MeadowKey(icon: active ? "stop.fill" : toy.icon,
                          title: active ? PawL10n.tr("停止\(toy.title)", "Stop \(toy.title)") : toy.title,
                          selected: active, tint: PawTheme.mint) {
                    state.playOrStop(toy)
                }
                .accessibilityIdentifier("meadow.toy.\(toy)")
                .accessibilityHint(state.desktopHidden ? PawL10n.tr("开始时显示桌宠", "Shows your pet on the desktop") : PawL10n.tr("再次点击收起", "Click again to stop"))
            }
        }
        .padding(6)
        .pawGlass(in: Capsule(), scenic: true)
    }
}

/// A short, immediate hover label disambiguates less familiar pet gestures.
private struct MeadowKey: View {
    let icon: String
    let title: String
    var selected = false
    var tint = PawTheme.accent
    var gesture: PhotoActivity? = nil
    var action: () -> Void

    var body: some View {
        Button {
            PawHaptics.press()
            action()
        } label: {
            Group {
                if let gesture, [.lick, .stretch, .belly, .jump].contains(gesture) {
                    PetGestureGlyph(gesture: gesture)
                        .stroke(style: StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round))
                        .frame(width: 24, height: 24)
                } else {
                    Image(systemName: icon)
                        .font(.system(size: 18, weight: .medium))
                        .symbolVariant(selected ? .fill : .none)
                }
            }
            .foregroundStyle(selected ? tint : PawTheme.ink)
            .frame(width: 40, height: 40)
            .background {
                if selected { NeuCircleInset(depth: 2.4, fill: PawTheme.glassSelection) }
            }
        }
        .buttonStyle(PawToolStyle())
        .pawHint(title, style: .floating)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Twenty-four point line drawings for actions without a matching system symbol.
struct PetGestureGlyph: Shape {
    let gesture: PhotoActivity

    func path(in rect: CGRect) -> Path {
        var p = Path()
        func line(_ points: (CGFloat, CGFloat)...) {
            for (i, xy) in points.enumerated() {
                let point = CGPoint(x: xy.0, y: xy.1)
                if i == 0 { p.move(to: point) } else { p.addLine(to: point) }
            }
        }
        func curve(_ x: CGFloat, _ y: CGFloat, _ cx: CGFloat, _ cy: CGFloat) {
            p.addQuadCurve(to: .init(x: x, y: y), control: .init(x: cx, y: cy))
        }
        switch gesture {
        case .lick:
            line((3, 10), (4, 3), (9, 6))
            curve(15, 6, 12, 5)
            line((15, 6), (20, 3), (21, 10))
            curve(17, 18, 23, 16)
            line((3, 10), (3, 11))
            curve(7, 18, 2, 16)
            line((8, 11), (8.1, 11.2))
            line((16, 11), (16.1, 11.2))
            line((10, 15), (14, 15), (14, 18.5))
            curve(10, 18.5, 12, 23)
            line((10, 18.5), (10, 15))
        case .belly:
            line((3, 14), (3, 9), (6, 11), (9, 9), (10, 14))
            curve(3, 14, 6.5, 20)
            line((9, 16), (11, 18))
            curve(20, 15, 20, 20)
            line((20, 15), (20, 12))
            curve(16.5, 12, 18, 9)
            line((16.5, 12), (15.5, 13), (14, 11))
            curve(11, 11, 12.5, 8)
            line((20, 16), (22, 14))
            line((10, 5), (11, 6))
            line((15, 6), (16, 4.5))
        case .stretch:
            line((2, 18), (9, 18))
            curve(16, 12, 13, 18)
            line((16, 12), (19, 18), (22, 18), (20, 9))
            curve(15, 8, 18, 5)
            line((15, 8), (10, 12), (9, 9), (6, 11), (3, 10), (4, 15), (6, 15))
            line((19, 8), (21, 6))
            curve(18, 4, 22, 2)
        case .jump:
            line((3, 19), (7, 13))
            curve(11, 11, 8, 11)
            line((11, 11), (14, 8), (13, 4), (17, 6), (20, 4), (21, 9))
            curve(17, 12, 21, 12)
            line((17, 12), (21, 12))
            curve(21, 15, 23, 13.5)
            line((21, 15), (16, 15), (12, 18), (9, 18), (7, 21))
            line((7, 13), (5, 13))
            curve(3, 9, 1, 13)
        default: break
        }
        return p.applying(.init(scaleX: rect.width / 24, y: rect.height / 24))
    }
}

/// A single short message follows the pet. Detailed questions open the inbox.
struct PawMeadowNote: Equatable {
    let pet: Pet?
    let source: String
    let text: String
    let mood: PawMood
    var progress: Double?
    var question: PawAskRequest?
    var receiver: PawCommandReceiver?
    var tasks: [PawCommandReceiver] = []
    var taskStatuses: [PawAgentStatus] = []
    var completed = false
    var showsThought: Bool { !tasks.isEmpty || completed || taskStatuses.contains { $0.pluginID != nil } }
    var openLabel = PawL10n.tr("查看", "Open")
    var isDemo = false

    /// This preview lives entirely in the window, outside the shared bridge.
    init(demoPet: Pet?, selected: PawAskAction? = nil) {
        pet = demoPet
        source = PawL10n.tr("本机演示", "Local demo")
        isDemo = true
        if let selected {
            mood = .happy
            text = selected.id == "park" ? PawL10n.tr("去公园！带上水，我们出发吧。", "To the park! Bring some water.") : PawL10n.tr("去看展！出门前记得看开馆时间。", "The gallery! Let’s check the opening hours.")
            openLabel = PawL10n.tr("回到 AI 互联", "Back to AI Hub")
            return
        }
        text = PawL10n.tr("周末想去哪儿？", "Where should we go this weekend?")
        mood = .alert
        let now = Date()
        question = PawAskRequest(id: UUID().uuidString, source: source, prompt: text, mood: mood,
            actions: [PawAskAction(id: "park", label: PawL10n.tr("去公园散步", "A park walk"), style: .primary),
                      PawAskAction(id: "gallery", label: PawL10n.tr("去看展", "The gallery"))],
            allowInput: false, timeout: 45, sound: false, createdAt: now, expiresAt: now.addingTimeInterval(45))
    }

    @MainActor init?(hub: PawBridgeHub, resolvePet: (String?) -> Pet?) {
        guard hub.isRunning, !hub.quiet else { return nil }
        // Resolve the pet for the item actually displayed here. An input-source
        // badge on the desktop must not move an unrelated meadow message.
        if let ask = hub.pendingAsk {
            let status = hub.activeStatuses.singleTask(for: ask.source)
            pet = resolvePet(ask.pet ?? status?.pet)
            source = hub.questionReceiver(ask)?.displayName ?? ask.source
            text = ask.prompt
            mood = .alert
            progress = status?.progress
            question = ask
            openLabel = PawL10n.tr("回复", "Reply")
        } else if hub.settings.allowInteractiveAsk, let target = hub.receivers.first(where: { !$0.isDesktopTask }) {
            let status = hub.activeStatuses.singleTask(for: target.source)
            let waits = hub.receivers.filter { !$0.isDesktopTask }.count
            pet = resolvePet(status?.pet)
            source = target.displayName
            text = waits == 1 ? PawL10n.tr("还有什么要补充的吗？", "Anything to add?") : PawL10n.tr("另有 \(waits - 1) 位助手在等你，点此查看", "Other agents waiting · \(waits - 1)")
            mood = .curious
            progress = status?.progress
            receiver = target
            openLabel = PawL10n.tr("补充一句", "Add a note")
        } else if let hint = hub.inboxHint {
            pet = resolvePet(nil)
            source = hint.source
            text = hint.text ?? (hint.suggestions.isEmpty ? hint.language ?? PawL10n.tr("输入提示", "Typing hint") : PawL10n.tr("有新的写作建议", "New writing suggestions"))
            mood = .ime
        } else if let message = hub.activeBubble {
            pet = resolvePet(message.pet)
            source = message.source
            text = message.text
            mood = message.mood
            progress = message.progress
        } else if hub.settings.allowInteractiveAsk, let target = hub.receivers.first(where: \.isDesktopTask) {
            let status = hub.displayStatuses.singleTask(for: target.source)
            pet = resolvePet(status?.pet)
            source = target.displayName
            text = status?.label ?? PawL10n.tr("正在执行", "Working")
            mood = status?.state.mood ?? .working
            progress = status?.progress
            receiver = target
            tasks = hub.receivers.filter(\.isDesktopTask)
            taskStatuses = hub.displayStatuses.filter { item in
                item.pluginID != nil || tasks.contains { $0.source == item.source }
            }
        } else if let status = hub.displayStatuses.primaryStatus {
            pet = resolvePet(status.pet)
            source = hub.codex.localName(for: status.source)
            if hub.displayStatuses.contains(where: { $0.pluginID != nil }) {
                taskStatuses = hub.displayStatuses
            } else {
                completed = status.state == .success && hub.codex.taskName(for: status.source) != nil
            }
            progress = status.progress
            text = status.label
            mood = status.state.mood
        } else {
            return nil
        }
    }

    // Never offer a one-click answer without room to see all relevant context.
    @MainActor var quickQuestion: PawAskRequest? {
        func fits(_ string: String, font: CGFloat, width: CGFloat) -> Bool {
            guard string.rangeOfCharacter(from: .newlines) == nil else { return false }
            let type = NSFont.systemFont(ofSize: font, weight: .semibold)
            return (string as NSString).size(withAttributes: [.font: type]).width <= width
        }
        // At 556 pt the two buttons, their padding and spacing leave 278 pt
        // for the question. A single grapheme may be wider than a CJK glyph.
        guard let q = question, q.title == nil, q.detail == nil, !q.allowInput,
              source.count <= 14, text.count <= 18,
              (1...2).contains(q.actions.count),
              fits(source, font: 12, width: progress == nil ? 160 : 126), fits(text, font: 14.5, width: 268),
              q.actions.allSatisfy({ $0.style != .destructive && $0.label.count <= 7 &&
                  fits($0.label, font: 12, width: 84) }) else { return nil }
        return q
    }
}

// Keep the same cloud, conversation list and click semantics in both
// surfaces. The house owns its draft and never summons a desktop editor.
private struct PawMeadowTasks: View {
    @ObservedObject var state: AppState
    let note: PawMeadowNote
    @ObservedObject var anchor: MeadowThoughtAnchor
    @StateObject private var model = PawOverlayModel()
    // Keep the editor and IME still even when the portrait looks around.
    @PawViewState private var editing: (id: String, crown: CGPoint)?

    var body: some View {
        Group {
            if let crown = editing?.crown ?? anchor.crown {
                let layout = MeadowThoughtLayout(crown: crown)
                layout {
                    Group {
                        if let target = note.tasks.first(where: { $0.id == editing?.id }), let hub = state.bridgeHub {
                            PawThoughtBubble(tailOffset: -28, direction: .down, disclosure: 1, isEditor: true) {
                                PawMeadowComposer(state: state, drafts: state.inboxDrafts, hub: hub, receiver: target,
                                                  progress: model.progress(for: target.source)) { editing = nil }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 11)
                                    .frame(width: 376)
                            }
                        } else if note.completed {
                            PawThoughtBubble(tailOffset: -28, direction: .down) {
                                PawCodexGlance(id: note.source, title: note.source, status: .success)
                                    .accessibilityLabel(note.source + "，" + note.text)
                            }
                            .allowsHitTesting(false)
                        } else {
                            PawTaskCard(receivers: note.tasks, model: model, meadowHeight: layout.cloudHeight)
                                .fixedSize()
                                .coordinateSpace(name: "pawPanel")
                                .onHover { anchor.pinned = $0 }
                                .onDisappear { anchor.pinned = false }
                        }
                    }
                }
                // The AppKit meadow extends behind the window title bar.
                // Use its full coordinate space for the ear, too.
                .ignoresSafeArea(.container, edges: .top)
            }
        }
        .onChange(of: note, initial: true) { [state, anchor] _, item in
            if !item.tasks.contains(where: { $0.id == editing?.id }) { editing = nil }
            let stillRunning = model.receivers.contains { old in item.tasks.contains { $0.id == old.id } }
            let stillShowing = model.activeStatuses.contains { old in
                old.pluginID != nil && item.taskStatuses.contains { $0.pluginID == old.pluginID && $0.id == old.id }
            }
            if !stillRunning && !stillShowing { model.tasksExpanded = false }
            model.receivers = item.tasks
            model.activeStatuses = item.taskStatuses
            model.tailOffset = -28
            model.canSubmit = { [weak state] in state?.canConfirmReply == true }
            model.onDismissPluginStatus = { [weak state] status in
                state?.bridgeHub?.dismissPluginStatus(status)
            }
            model.desktopTaskURL = { [weak state] id in state?.bridgeHub?.codex.threadURL(for: id) }
            model.onComposeCommand = { [weak state, weak anchor, editor = $editing] id in
                guard let state, state.canConfirmReply, let hub = state.bridgeHub, hub.isRunning, !hub.quiet,
                      hub.settings.allowInteractiveAsk, let task = state.meadowNote?.tasks.first(where: { $0.id == id }),
                      hub.currentReceiver(task) != nil, task.expiresAt > Date() else { return }
                let width = (task.displayName as NSString).size(withAttributes: [
                    .font: NSFont.systemFont(ofSize: 12, weight: .semibold)
                ]).width
                if width > 176 { state.openAIHub() }
                else if let crown = anchor?.crown { editor.wrappedValue = (id, crown) }
            }
        }
    }
}

private struct MeadowThoughtLayout: Layout {
    let crown: CGPoint
    private let top: CGFloat = 94
    private var bottom: CGFloat { crown.y - 8 }
    var cloudHeight: CGFloat { bottom - top - PawThoughtMetrics.trail }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            let margin = size.width / 2 + 16
            let x = min(bounds.width - margin, max(margin, crown.x + PawThoughtMetrics.offset))
            let y = max(top + size.height, min(bottom, bounds.height - 158))
            view.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + y), anchor: .bottom, proposal: .unspecified)
        }
    }
}

private struct PawMeadowSpeech: View {
    @ObservedObject var state: AppState
    let note: PawMeadowNote
    @PawViewState private var ready = false
    @PawViewState private var composing = false

    private var tail: CGFloat {
        guard let pet = note.pet, let i = state.assignedSlots.firstIndex(where: { $0.slot == pet }) else { return 0 }
        switch state.assignedSlots.count {
        case 2: return i == 0 ? -136 : 136
        case 3: return CGFloat(i - 1) * 168
        default: return 0
        }
    }

    var body: some View {
        let shape = PawSpeechBubbleShape(cornerRadius: 20, tailOffset: tail, tailWidth: 24, tailHeight: 10)
        Group {
            if composing, let receiver = note.receiver, let hub = state.bridgeHub {
                PawMeadowComposer(state: state, drafts: state.inboxDrafts, hub: hub,
                                   receiver: receiver, progress: note.progress) { composing = false }
            } else {
                message
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, composing ? 7 : 11)
        .padding(.bottom, 10)
        .frame(width: note.quickQuestion != nil || note.receiver != nil ? 556 : 408)
        .background(.regularMaterial, in: shape)
        .background(shape.fill(PawTheme.glassFillStrong))
        .overlay(shape.stroke(.white.opacity(0.58), lineWidth: 1))
        .shadow(color: Color.brown.opacity(0.14), radius: 9, y: 4)
        .task(id: note.quickQuestion?.createdAt) {
            ready = false
            if note.quickQuestion != nil {
                do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
                ready = true
            }
            if note.isDemo {
                let remaining = max(0, note.question?.expiresAt.timeIntervalSinceNow ?? 8)
                do { try await Task.sleep(for: .seconds(remaining)) } catch { return }
                if state.meadowNote == note { state.endMeadowDemo() }
            }
        }
    }

    private var message: some View {
        HStack(spacing: 15) {
            Button {
                state.openAIHub()
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 7) {
                        Image(systemName: note.mood.symbol)
                        Text(verbatim: note.source).lineLimit(1).truncationMode(.middle)
                        if note.receiver?.isDesktopTask != true, let expiry = note.question?.expiresAt ?? note.receiver?.expiresAt {
                            PawDeadline(until: expiry)
                        }
                        if let progress = note.progress {
                            Text(progress, format: .percent.precision(.fractionLength(0))).monospacedDigit()
                        }
                        Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold))
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(note.mood == .error ? PawTheme.danger : PawTheme.accent)
                    Text(verbatim: note.text).font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(PawTheme.ink).lineLimit(1)
                        .help(note.text)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(PawL10n.tr("打开 AI 互联查看完整内容  ⇧⌘A", "Open AI Hub for details  ⇧⌘A"))
            if let question = note.quickQuestion {
                ForEach(question.actions) { action in
                    Button {
                        guard ready, state.meadowNote?.question == question else { return }
                        state.reply(question, choice: action)
                    } label: {
                        Text(verbatim: action.label)
                    }
                    .fixedSize()
                    .buttonStyle(PawActionButtonStyle(style: action.style))
                    .disabled(!ready)
                    .accessibilityLabel(PawL10n.tr("回复 \(note.source)，\(action.label)", "Reply to \(note.source) with \(action.label)"))
                }
            } else if let target = note.receiver {
                PawTaskIcon(label: PawL10n.tr("给 \(target.displayName) \(note.openLabel)", "\(note.openLabel) · \(target.displayName)")) {
                    guard currentHub(for: target) != nil else { return }
                    // Long names need the full inbox to verify the recipient.
                    let width = (target.displayName as NSString).size(withAttributes: [
                        .font: NSFont.systemFont(ofSize: 12, weight: .semibold)
                    ]).width
                    if width > 176 { state.openAIHub() } else { composing = true }
                }
            } else {
                Button(note.openLabel) { state.openAIHub() }
                    .buttonStyle(PawSoftButtonStyle(compact: true)).fixedSize()
            }
        }
    }

    private func currentHub(for target: PawCommandReceiver) -> PawBridgeHub? {
        guard state.canConfirmReply, state.meadowNote?.receiver?.id == target.id,
              let hub = state.bridgeHub, hub.isRunning, !hub.quiet,
              hub.settings.allowInteractiveAsk, hub.currentReceiver(target) != nil,
              target.expiresAt > Date() else { return nil }
        return hub
    }
}

/// Shares one in-memory draft with the inbox. A new wait, even from the
/// same source, starts closed and has its own editor and draft.
private struct PawMeadowComposer: View {
    @ObservedObject var state: AppState
    @ObservedObject var drafts: PawInboxDrafts
    let hub: PawBridgeHub
    let receiver: PawCommandReceiver
    let progress: Double?
    let close: () -> Void
    @FocusState private var focused: Bool
    @PawViewState private var initialUnsentID: UUID?

    private var field: Binding<String> { drafts.field(.init(receiver), hub: hub) }
    private var text: String { field.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var valid: Bool { PawBridgeJSON.validContent(text, limit: 240) }
    private var placeholder: String {
        guard receiver.isDesktopTask else { return PawL10n.tr("说点什么，最多 240 字…", "Write up to 240 characters…") }
        return hub.activeStatuses.singleTask(for: receiver.source)?.state == .waiting
            ? PawL10n.tr("选择请在 Codex 确认…", "Confirm choices in Codex…") : PawL10n.tr("输入新指令，最多 240 字…", "Send instructions (up to 240 characters)…")
    }

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    Text(verbatim: PawL10n.tr("只发给 \(receiver.displayName)", "Only to \(receiver.displayName)")).lineLimit(1)
                    if !receiver.isDesktopTask { PawDeadline(until: receiver.expiresAt) }
                    if let progress {
                        Text(progress, format: .percent.precision(.fractionLength(0))).monospacedDigit()
                    }
                    Spacer(minLength: 0)
                    if !valid && text.count <= 240 {
                        Text(PawL10n.tr("请移除特殊字符", "Remove unsupported characters")).foregroundStyle(PawTheme.danger).fixedSize()
                    } else if text.count > 200 {
                        Text("\(text.count)/240").monospacedDigit()
                            .foregroundStyle(valid ? PawTheme.muted : PawTheme.danger)
                    }
                }
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(PawTheme.accent)
                TextField(placeholder, text: field, axis: .vertical)
                    .textFieldStyle(.plain).lineLimit(1...2)
                    .font(.system(size: 14)).foregroundStyle(PawTheme.ink)
                    .focused($focused)
                    .padding(.vertical, 6).padding(.horizontal, 10)
                    .background(NeuInsetSurface(radius: 11, depth: 2))
                    .accessibilityLabel(PawL10n.tr("给 \(receiver.displayName) 的补充", "Add a note for \(receiver.displayName)"))
                    .task(id: receiver.id) {
                        // Let the pencil's click finish before moving keyboard
                        // focus. A dismissed editor must not retake focus.
                        await Task.yield()
                        guard !Task.isCancelled, hub.currentReceiver(receiver) != nil else { return }
                        focused = true
                    }
            }
            PawTaskIcon(symbol: "arrow.up", label: PawL10n.tr("发送给 \(receiver.displayName)", "Send to \(receiver.displayName)"), action: send)
                .disabled(!valid || text.isEmpty)
                .opacity(!valid || text.isEmpty ? 0.52 : 1)
            Button(action: close) { Image(systemName: "chevron.up").frame(width: 24, height: 28) }
                .buttonStyle(.plain).accessibilityLabel(PawL10n.tr("收起补充输入框", "Hide input")).help(PawL10n.tr("收起，保留草稿", "Hide and keep draft"))
        }
        .onAppear { initialUnsentID = drafts.unsent.first?.id }
        .onDisappear {
            guard hub.isRunning, !hub.quiet, hub.settings.allowInteractiveAsk,
                  hub.currentReceiver(receiver) == nil, let latest = drafts.unsent.first,
                  latest.id != initialUnsentID, latest.source == receiver.source else { return }
            state.showToast(endedMessage, error: true)
        }
    }

    private var endedMessage: String {
        receiver.isDesktopTask ? PawL10n.tr("任务已结束，未发送的草稿可在 AI 互联查看", "Task ended. Your unsent draft is in AI Hub.") : PawL10n.tr("等待已结束，未发送的草稿可在 AI 互联查看", "The agent stopped waiting. Find your draft in AI Hub.")
    }

    private func send() {
        guard state.canConfirmReply, valid, !text.isEmpty,
              let note = state.meadowNote, hub.isRunning, !hub.quiet,
              hub.settings.allowInteractiveAsk, hub.currentReceiver(receiver) != nil else { return }
        // Reordering the list must not retarget a draft to the first row.
        if receiver.isDesktopTask {
            guard note.tasks.contains(where: { $0.id == receiver.id && $0.source == receiver.source }) else { return }
        } else if note.receiver?.id != receiver.id { return }
        let ok = drafts.send(text, to: receiver, hub: hub)
        if receiver.isDesktopTask, ok {
            close()
        } else if receiver.isDesktopTask, hub.currentReceiver(receiver) != nil, receiver.expiresAt > Date() {
            state.showToast(PawL10n.tr("暂时无法排队，草稿已保留，请稍后重试", "Could not queue your message. Draft saved for retry."), error: true)
        } else {
            state.showToast(ok ? PawL10n.tr("已发送给 \(receiver.displayName)", "Sent to \(receiver.displayName)") : endedMessage, error: !ok)
        }
    }
}
