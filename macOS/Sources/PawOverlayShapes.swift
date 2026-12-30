import AppKit
import QuartzCore
import SwiftUI

// MARK: - Tail Geometry & Storybook Speech Bubble Shapes

enum PawTailDirection: Equatable {
    case down
    case up
}

/// Smooth, gently curved speech pointer tail pointing toward the pet.
struct PawSpeechTail: Shape {
    var pointingUp: Bool = false

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let w = rect.width
        let midX = rect.midX

        if pointingUp {
            path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.addQuadCurve(
                to: CGPoint(x: midX - 1.3, y: rect.minY + 0.9),
                control: CGPoint(x: midX - w * 0.22, y: rect.maxY - 0.4)
            )
            path.addQuadCurve(
                to: CGPoint(x: midX + 1.3, y: rect.minY + 0.9),
                control: CGPoint(x: midX, y: rect.minY - 0.3)
            )
            path.addQuadCurve(
                to: CGPoint(x: rect.maxX, y: rect.maxY),
                control: CGPoint(x: midX + w * 0.22, y: rect.maxY - 0.4)
            )
            path.closeSubpath()
        } else {
            path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addQuadCurve(
                to: CGPoint(x: midX + 1.3, y: rect.maxY - 0.9),
                control: CGPoint(x: midX + w * 0.22, y: rect.minY + 0.4)
            )
            path.addQuadCurve(
                to: CGPoint(x: midX - 1.3, y: rect.maxY - 0.9),
                control: CGPoint(x: midX, y: rect.maxY + 0.3)
            )
            path.addQuadCurve(
                to: CGPoint(x: rect.minX, y: rect.minY),
                control: CGPoint(x: midX - w * 0.22, y: rect.minY + 0.4)
            )
            path.closeSubpath()
        }
        return path
    }
}

/// Seamless unified speech bubble path (rounded body + smooth curved tail) so
/// the 1pt border stroke and warm shadow wrap continuously without any seam.
struct PawSpeechBubbleShape: Shape {
    var cornerRadius: CGFloat = 16
    var tailOffset: CGFloat = 0
    var tailDirection: PawTailDirection = .down
    var tailWidth: CGFloat = 16
    var tailHeight: CGFloat = 7.5

    var animatableData: CGFloat {
        get { tailOffset }
        set { tailOffset = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let topY = tailDirection == .up ? rect.minY + tailHeight : rect.minY
        let bottomY = tailDirection == .down ? rect.maxY - tailHeight : rect.maxY
        let bodyRect = CGRect(
            x: rect.minX,
            y: topY,
            width: rect.width,
            height: max(0, bottomY - topY)
        )

        let r = min(cornerRadius, bodyRect.width / 2, bodyRect.height / 2)
        let minTailX = bodyRect.minX + r + tailWidth / 2 + 2
        let maxTailX = bodyRect.maxX - r - tailWidth / 2 - 2
        let canDrawTail = maxTailX >= minTailX
        let tailX = canDrawTail ? min(max(bodyRect.midX + tailOffset, minTailX), maxTailX) : bodyRect.midX

        var path = Path()

        // Start at top-left after corner arc
        path.move(to: CGPoint(x: bodyRect.minX + r, y: bodyRect.minY))

        // Top edge (with optional upward tail)
        if canDrawTail && tailDirection == .up {
            path.addLine(to: CGPoint(x: tailX - tailWidth / 2, y: bodyRect.minY))
            path.addQuadCurve(
                to: CGPoint(x: tailX - 1.3, y: rect.minY + 0.9),
                control: CGPoint(x: tailX - tailWidth * 0.22, y: bodyRect.minY - 0.4)
            )
            path.addQuadCurve(
                to: CGPoint(x: tailX + 1.3, y: rect.minY + 0.9),
                control: CGPoint(x: tailX, y: rect.minY - 0.3)
            )
            path.addQuadCurve(
                to: CGPoint(x: tailX + tailWidth / 2, y: bodyRect.minY),
                control: CGPoint(x: tailX + tailWidth * 0.22, y: bodyRect.minY - 0.4)
            )
        }
        path.addLine(to: CGPoint(x: bodyRect.maxX - r, y: bodyRect.minY))

        // Top-right corner
        path.addArc(
            center: CGPoint(x: bodyRect.maxX - r, y: bodyRect.minY + r),
            radius: r,
            startAngle: .degrees(-90),
            endAngle: .degrees(0),
            clockwise: false
        )

        // Right edge
        path.addLine(to: CGPoint(x: bodyRect.maxX, y: bodyRect.maxY - r))

        // Bottom-right corner
        path.addArc(
            center: CGPoint(x: bodyRect.maxX - r, y: bodyRect.maxY - r),
            radius: r,
            startAngle: .degrees(0),
            endAngle: .degrees(90),
            clockwise: false
        )

        // Bottom edge (with optional downward tail)
        if canDrawTail && tailDirection == .down {
            path.addLine(to: CGPoint(x: tailX + tailWidth / 2, y: bodyRect.maxY))
            path.addQuadCurve(
                to: CGPoint(x: tailX + 1.3, y: rect.maxY - 0.9),
                control: CGPoint(x: tailX + tailWidth * 0.22, y: bodyRect.maxY + 0.4)
            )
            path.addQuadCurve(
                to: CGPoint(x: tailX - 1.3, y: rect.maxY - 0.9),
                control: CGPoint(x: tailX, y: rect.maxY + 0.3)
            )
            path.addQuadCurve(
                to: CGPoint(x: tailX - tailWidth / 2, y: bodyRect.maxY),
                control: CGPoint(x: tailX - tailWidth * 0.22, y: bodyRect.maxY + 0.4)
            )
        }
        path.addLine(to: CGPoint(x: bodyRect.minX + r, y: bodyRect.maxY))

        // Bottom-left corner
        path.addArc(
            center: CGPoint(x: bodyRect.minX + r, y: bodyRect.maxY - r),
            radius: r,
            startAngle: .degrees(90),
            endAngle: .degrees(180),
            clockwise: false
        )

        // Left edge
        path.addLine(to: CGPoint(x: bodyRect.minX, y: bodyRect.minY + r))

        // Top-left corner
        path.addArc(
            center: CGPoint(x: bodyRect.minX + r, y: bodyRect.minY + r),
            radius: r,
            startAngle: .degrees(180),
            endAngle: .degrees(270),
            clockwise: false
        )

        path.closeSubpath()
        return path
    }
}

// MARK: - Mood Visual Palette

struct PawMoodStyle {
    let tint: Color
    let soft: Color
    let shouldPulse: Bool

    static func forMood(_ mood: PawMood) -> PawMoodStyle {
        switch mood {
        case .working, .thinking:
            return PawMoodStyle(tint: PawTheme.accent, soft: PawTheme.accentSoft, shouldPulse: true)
        case .success, .happy:
            return PawMoodStyle(tint: PawTheme.mint, soft: PawTheme.mintSoft, shouldPulse: false)
        case .alert:
            return PawMoodStyle(tint: PawTheme.gold, soft: PawTheme.goldSoft, shouldPulse: true)
        case .error:
            return PawMoodStyle(tint: PawTheme.danger, soft: PawTheme.dangerSoft, shouldPulse: false)
        case .ime:
            return PawMoodStyle(tint: PawTheme.mint, soft: PawTheme.mintSoft, shouldPulse: false)
        case .neutral, .curious, .sleepy:
            return PawMoodStyle(tint: PawTheme.muted, soft: PawTheme.well, shouldPulse: false)
        }
    }
}

// MARK: - Flow Layout for Action & Suggestion Chips

struct PawFlowLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 6

    /// A suggested sentence may be longer than the entire card. Give each
    /// control a width constraint *before* computing its row's height.
    private func size(_ subview: LayoutSubview, fitting width: CGFloat) -> CGSize {
        let ideal = subview.sizeThatFits(.unspecified)
        guard width.isFinite, ideal.width > width else { return ideal }
        return subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var rowX: CGFloat = 0
        var rowHeight: CGFloat = 0
        var totalHeight: CGFloat = 0
        var maxRowWidth: CGFloat = 0

        for subview in subviews {
            let size = size(subview, fitting: maxWidth)
            if rowX > 0 && rowX + spacing + size.width > maxWidth {
                maxRowWidth = max(maxRowWidth, rowX)
                totalHeight += rowHeight + lineSpacing
                rowX = size.width
                rowHeight = size.height
            } else {
                if rowX > 0 { rowX += spacing }
                rowX += size.width
                rowHeight = max(rowHeight, size.height)
            }
        }
        maxRowWidth = max(maxRowWidth, rowX)
        totalHeight += rowHeight
        return CGSize(width: min(maxWidth, maxRowWidth), height: totalHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var rows: [[(LayoutSubview, CGSize)]] = []
        var currentRow: [(LayoutSubview, CGSize)] = []
        var rowX: CGFloat = 0

        for subview in subviews {
            let size = size(subview, fitting: bounds.width)
            if !currentRow.isEmpty && rowX + spacing + size.width > bounds.width + 0.5 {
                rows.append(currentRow)
                currentRow = [(subview, size)]
                rowX = size.width
            } else {
                if !currentRow.isEmpty { rowX += spacing }
                currentRow.append((subview, size))
                rowX += size.width
            }
        }
        if !currentRow.isEmpty { rows.append(currentRow) }

        var y = bounds.minY
        for row in rows {
            let rowHeight = row.map { $0.1.height }.max() ?? 0
            var x = bounds.minX
            for (subview, size) in row {
                let itemY = y + (rowHeight - size.height) / 2
                subview.place(at: CGPoint(x: x, y: itemY), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += rowHeight + lineSpacing
        }
    }
}

/// Short cards fit their contents. The scroll view is instantiated only for
/// overflowing content, leaving the reply field and close button in reach.
struct PawCardBody<Content: View>: View {
    let limit: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        ViewThatFits(in: .vertical) {
            content().fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 4) {
                ScrollView(.vertical) {
                    content()
                        .padding(.trailing, 9)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .scrollIndicators(.visible)
                Label("滚动查看完整内容", systemImage: "arrow.up.arrow.down")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(PawTheme.muted)
            }
            .frame(height: limit)
        }
        .frame(maxWidth: .infinity, maxHeight: limit, alignment: .topLeading)
        // SwiftUI can use the scroll view's maximum height when placing a
        // shorter first choice. Keep that layout identical to fittingSize.
        .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Overlay View Model

enum PawOverlayMode: Equatable {
    case none
    case quickCommand
    case ask(PawAskRequest)
    case listen([PawCommandReceiver])
    case ime(PawIMEHint)
    case bubble(PawBubbleItem)
    case status([PawAgentStatus])
    case receipt(PawTaskReceipt)
}

@MainActor
final class PawOverlayModel: ObservableObject {
    @Published var activeBubble: PawBubbleItem?
    @Published var activeStatuses: [PawAgentStatus] = []
    @Published var pendingAsk: PawAskRequest?
    @Published var receivers: [PawCommandReceiver] = []
    @Published var activeIMEHint: PawIMEHint?
    @Published var quiet = false
    @Published var quickCommandOpen: Bool = false
    @Published var commandSession = 0

    @Published var quickCommandText: String = ""
    @Published var askReplyText: String = ""
    @Published var editingAsk = false
    // Keep the original field editor alive when a caller leaves mid-sentence.
    // New requests can still advance in the hub while this draft is on screen.
    @Published var heldAsk: PawAskRequest?
    var displayedAsk: PawAskRequest? { heldAsk ?? pendingAsk }
    @Published var commandRecipient: String?
    @Published var commandDeadline: Date?
    @Published var commandUnavailable = false
    @Published var commandTask: PawCommandReceiver?
    var commandTaskID: String? { commandTask?.id }
    @Published var desktopTasks: [PawCommandReceiver] = []
    @Published var tasksExpanded = false
    @Published var glanceTaskID: String?
    @Published var glancePaused = false

    func desktopTask(for source: String) -> PawCommandReceiver? {
        let matching = desktopTasks.filter { $0.source == source }
        return matching.count == 1 ? matching.first : nil
    }

    var askTask: PawCommandReceiver? {
        guard let ask = displayedAsk, ask.desktopTask == true, heldAsk == nil else { return nil }
        return desktopTask(for: ask.source)
    }

    var askName: String {
        guard let ask = displayedAsk else { return "" }
        guard ask.desktopTask == true else { return ask.source }
        guard let task = askTask, task.context?.title?.isEmpty == false else { return "Codex" }
        return task.displayName
    }

    @Published var queueFailed = false
    @Published var receipt: PawTaskReceipt?
    @Published var failedTaskLink: String?
    var taskButtons: [String: CGRect] = [:]
    var desktopTaskURL: ((String) -> URL?)?
    var localTaskName: ((String) -> String?)?
    var openURL: (URL) -> Bool = { NSWorkspace.shared.open($0) }
    @Published var cardWidth: CGFloat = 316
    @Published var cardHeight: CGFloat = 420

    @Published var thoughtSideY: CGFloat?
    @Published var tailOffset: CGFloat = 0
    @Published var tailDirection: PawTailDirection = .down

    var onResolveAsk: ((String, String?, String?, String?) -> Void)?
    var onDismissAsk: ((String) -> Void)?
    var onPickIME: ((String, PawAskAction) -> Void)?
    var onDismissIME: (() -> Void)?
    var onDismissPluginStatus: ((PawAgentStatus) -> Void)?
    var onSubmitQuickCommand: ((String) -> Void)?
    var onComposeCommand: ((String) -> Void)?
    var onHideInvitations: (() -> Void)?
    var onCloseQuickCommand: (() -> Void)?
    var onMeasuredSizeChanged: ((CGSize) -> Void)?
    var onBeginReply: (() -> Void)?
    var canSubmit: (() -> Bool)?

    var mode: PawOverlayMode {
        if quiet { return .none }
        if quickCommandOpen { return .quickCommand }
        if let ask = displayedAsk { return .ask(ask) }
        if let ime = activeIMEHint, !ime.suggestions.isEmpty { return .ime(ime) }
        // Short lived prompts must remain reachable during long desktop runs.
        let waits = receivers.filter { !$0.isDesktopTask }
        if !waits.isEmpty { return .listen(waits) }
        if let ime = activeIMEHint { return .ime(ime) }
        if let receipt { return .receipt(receipt) }
        if activeBubble == nil, !receivers.isEmpty { return .listen(receivers) }
        return ambientMode
    }

    // The compact card and its pet share the same highlighted task. This
    // leaves the actual receiver list and all reply controls unchanged.
    func priorityTask(in tasks: [PawCommandReceiver]) -> PawCommandReceiver? {
        tasks.first { activeStatuses.singleTask(for: $0.source)?.state == .waiting }
            ?? tasks.first { activeStatuses.singleTask(for: $0.source)?.state == .error }
            ?? tasks.first { $0.receipt?.state == .unconfirmed }
            ?? tasks.first { $0.activeReceipt != nil }
    }

    func leadingTask(in tasks: [PawCommandReceiver]) -> PawCommandReceiver? {
        tasks.first { $0.id == glanceTaskID } ?? priorityTask(in: tasks) ?? tasks.first
    }

    var showsTaskCard: Bool {
        switch mode {
        case .listen(let visible): return visible.first?.isDesktopTask == true
        case .status(let items): return items.contains { $0.pluginID != nil }
        default: return false
        }
    }

    // While Codex owns the thought, plugin updates share its detail view.
    // Otherwise keep all visible ambient sources in the same cloud.
    var appUpdates: [PawAgentStatus] {
        switch mode {
        case .listen: return activeStatuses.filter { $0.pluginID != nil }
        case .status(let items) where items.contains(where: { $0.pluginID != nil }): return items
        default: return []
        }
    }

    var ambientMode: PawOverlayMode {
        if let bubble = activeBubble { return .bubble(bubble) }
        // Dismissing a task cloud must not leave the same task on screen as
        // a long, passive status bar. Other agents still own their updates.
        let visible = activeStatuses.filter { status in
            guard let task = desktopTask(for: status.source) else { return true }
            return receivers.contains { $0.id == task.id }
        }
        if !visible.isEmpty { return .status(visible) }
        return .none
    }

    var showsInputThought: Bool {
        guard case .ime(let hint) = mode else { return false }
        return hint.source == "system-ime" && hint.suggestions.isEmpty && hint.badge?.isEmpty == false
    }

    var showsFinishedThought: Bool {
        if case .receipt = mode { return true }
        guard case .status(let items) = mode, let primary = items.primaryStatus,
              primary.state == .success else { return false }
        return localTaskName?(primary.source) != nil
    }

    var isInteractive: Bool {
        switch mode {
        case .quickCommand, .ask, .listen:
            return true
        case .ime(let hint):
            return !hint.suggestions.isEmpty
        case .status:
            return showsTaskCard
        case .bubble, .receipt, .none:
            return false
        }
    }

    var needsKeyFocus: Bool {
        switch mode {
        case .quickCommand:
            return true
        case .ask(let ask):
            return ask.allowInput && editingAsk
        case .listen, .ime, .bubble, .status, .receipt, .none:
            return false
        }
    }

    func answer(_ ask: PawAskRequest, choosing action: PawAskAction? = nil) {
        guard heldAsk == nil, mode == .ask(ask), ask.expiresAt > Date(), canSubmit?() == true else { return }
        if let action {
            guard ask.actions.contains(action) else { return }
            // A choice never discloses a partially typed draft.
            onResolveAsk?(ask.id, action.id, action.label, nil)
        } else {
            // Return is exclusively a text reply. It must never imply the
            // first choice, even when the sender styled it as primary.
            let draft = askReplyText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard ask.allowInput, editingAsk, !draft.isEmpty,
                  PawBridgeJSON.validContent(draft, limit: 500) else { return }
            onResolveAsk?(ask.id, nil, nil, draft)
        }
    }

    func pick(_ action: PawAskAction, in hint: PawIMEHint) {
        guard mode == .ime(hint), hint.expiresAt > Date(), hint.suggestions.contains(action),
              canSubmit?() == true else { return }
        onPickIME?(hint.id, action)
    }

    private func isCurrent(_ receiver: PawCommandReceiver) -> Bool {
        guard case .listen(let current) = mode else { return false }
        return current.contains { $0.id == receiver.id && $0.source == receiver.source && $0.expiresAt > Date() }
    }

    func compose(_ receiver: PawCommandReceiver) {
        guard isCurrent(receiver), canSubmit?() == true else { return }
        onComposeCommand?(receiver.id)
    }

    func openThread(_ receiver: PawCommandReceiver) {
        guard receiver.isDesktopTask, isCurrent(receiver), canSubmit?() == true else { return }
        // Only the local bridge can supply the thread URL. A click opens
        // Codex for a decision and never submits a choice or a message.
        guard let url = desktopTaskURL?(receiver.id), url.scheme == "codex", url.host == "threads",
              openURL(url) else {
            failedTaskLink = receiver.id
            return
        }
        failedTaskLink = nil
    }

    var primaryStatus: PawAgentStatus? { activeStatuses.primaryStatus }

    func taskTitle(_ receiver: PawCommandReceiver) -> String {
        if receiver.context?.title?.isEmpty == false { return receiver.displayName }
        if let stage = receiver.receipt?.stage ?? activeStatuses.singleTask(for: receiver.source)?.label, !stage.isEmpty { return stage }
        return "Codex 正在执行"
    }

    // Keep the narrow glance readable. If two conversations share a title,
    // a distinctive stage conveys more than a four-character suffix.
    func glanceTitle(_ receiver: PawCommandReceiver) -> String {
        guard let name = receiver.context?.title, !name.isEmpty else { return taskTitle(receiver) }
        guard receiver.disambiguate else { return name }
        let twins = receivers.filter { $0.id != receiver.id && $0.context?.title == name }
        func stage(_ task: PawCommandReceiver) -> String? {
            task.receipt?.stage ?? activeStatuses.singleTask(for: task.source)?.label
        }
        guard !twins.isEmpty, let label = stage(receiver), !label.isEmpty,
              !twins.contains(where: { stage($0) == label }) else { return name }
        return label
    }

    // A short thread code is useful only as a fallback or a tie-breaker.
    func taskDetails(_ receiver: PawCommandReceiver) -> String {
        let source = receiver.context?.title?.isEmpty == false ? "" : receiver.source
        return [source, receiver.displayDetails].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    func progress(for source: String) -> Double? {
        guard let value = activeStatuses.singleTask(for: source)?.progress, value.isFinite,
              (0...1).contains(value) else { return nil }
        return value
    }
}

// MARK: - Reusable Micro-Components

struct PawPulseDot: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let color: Color
    let active: Bool
    var size: CGFloat = 7

    @PawViewState private var pulsing = false

    var body: some View {
        ZStack {
            if active && !reduceMotion {
                Circle()
                    .fill(color.opacity(0.32))
                    .frame(width: size * 1.9, height: size * 1.9)
                    .scaleEffect(pulsing ? 1.15 : 0.72)
                    .opacity(pulsing ? 0.15 : 0.75)
            }
            Circle()
                .fill(color)
                .frame(width: size, height: size)
        }
        .frame(width: size * 2, height: size * 2)
        .onAppear {
            guard active && !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.15).repeatForever(autoreverses: true)) {
                pulsing = true
            }
        }
        .onChange(of: active && !reduceMotion) { _, nowActive in
            if nowActive {
                withAnimation(.easeInOut(duration: 1.15).repeatForever(autoreverses: true)) {
                    pulsing = true
                }
            } else {
                pulsing = false
            }
        }
        .accessibilityHidden(true)
    }
}

struct PawMoodBadgeIcon: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let mood: PawMood
    var compact: Bool = false

    @PawViewState private var breathing = false

    var body: some View {
        let style = PawMoodStyle.forMood(mood)
        let boxSize: CGFloat = compact ? 20 : 22

        ZStack {
            Circle()
                .fill(style.soft)
            if style.shouldPulse && !reduceMotion {
                Circle()
                    .strokeBorder(style.tint.opacity(breathing ? 0.45 : 0.12), lineWidth: 1.2)
                    .scaleEffect(breathing ? 1.06 : 0.92)
            }
            Image(systemName: mood.symbol)
                .font(.system(size: compact ? 10 : 11, weight: .semibold))
                .foregroundStyle(style.tint)
        }
        .frame(width: boxSize, height: boxSize)
        .onAppear {
            guard style.shouldPulse && !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) {
                breathing = true
            }
        }
        .accessibilityLabel(mood.label)
    }
}

struct PawDismissButton: View {
    var label = "关闭"
    let action: () -> Void
    @PawViewState private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(hovering ? PawTheme.ink : PawTheme.muted)
                .frame(width: 22, height: 22)
                .background(
                    Circle()
                        .fill(hovering ? PawTheme.hover : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

/// The pencil always means open an editor. Only the arrow inside the editor sends.
struct PawTaskIcon: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @PawViewState private var hovering = false
    var symbol = "pencil"
    var compact = false
    var primary = true
    var accessory = false
    let label: String
    let action: () -> Void

    var body: some View {
        let hitSize: CGFloat = compact ? 25 : 30
        let size: CGFloat = compact ? 19 : (accessory ? 26 : 28)
        let filled = hovering || (primary && !accessory && !compact)
        return Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: compact ? 11 : 14.5, weight: .semibold))
                .foregroundStyle(filled ? (scheme == .dark ? PawTheme.neuDark : PawTheme.onAccent) :
                                    (primary ? PawTheme.accent : PawTheme.muted))
                .frame(width: size, height: size)
                .background(Circle().fill(filled ? PawTheme.accent : (primary ? PawTheme.accentSoft : PawTheme.well)))
                .overlay(Circle().stroke(PawTheme.glassRimTop.opacity(0.82), lineWidth: 0.85))
                .shadow(color: PawTheme.neuDark.opacity(hovering ? 0.42 : 0.20), radius: 1.6, y: 1)
                .scaleEffect(hovering && !reduceMotion ? 1.06 : 1)
                .frame(width: hitSize, height: hitSize)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovering)
        .accessibilityLabel(label)
        .help(label)
    }
}

struct PawActionButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let style: PawActionStyle
    var compact: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 11.5 : 12, weight: style == .primary ? .semibold : .medium))
            .foregroundStyle(foreground)
            .padding(.horizontal, compact ? 9 : 11)
            .padding(.vertical, compact ? 5 : 6)
            .background(
                RoundedRectangle(cornerRadius: compact ? 9 : 10, style: .continuous)
                    .fill(background(pressed: configuration.isPressed))
            )
            .overlay(
                RoundedRectangle(cornerRadius: compact ? 9 : 10, style: .continuous)
                    .strokeBorder(borderColor, lineWidth: style == .primary ? 0 : 1)
            )
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1.0)
            .animation(reduceMotion ? nil : .spring(response: 0.18, dampingFraction: 0.74), value: configuration.isPressed)
    }

    private var foreground: Color {
        switch style {
        case .primary: return scheme == .dark ? Color.black.opacity(0.84) : PawTheme.onAccent
        case .secondary: return PawTheme.ink
        case .destructive: return PawTheme.danger
        }
    }

    private func background(pressed: Bool) -> Color {
        switch style {
        case .primary: return pressed ? PawTheme.accentPressed : PawTheme.accent
        case .secondary: return pressed ? PawTheme.hover : PawTheme.well
        case .destructive: return pressed ? PawTheme.dangerSoft.opacity(0.75) : PawTheme.dangerSoft
        }
    }

    private var borderColor: Color {
        switch style {
        case .primary: return .clear
        case .secondary: return PawTheme.border
        case .destructive: return PawTheme.danger.opacity(0.32)
        }
    }
}

struct PawSlimProgressBar: View {
    let progress: Double
    let tint: Color
    var height: CGFloat = 3.5

    var body: some View {
        let clamped = progress.isFinite ? min(max(progress, 0), 1) : 0
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(PawTheme.well)
                Capsule()
                    .fill(tint)
                    .frame(width: clamped > 0 ? max(height, geo.size.width * clamped) : 0)
                    .animation(.easeOut(duration: 0.25), value: clamped)
            }
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityLabel("进度")
        .accessibilityValue("\(Int((clamped * 100).rounded()))%")
    }
}

// MARK: - Storybook Surface Container

enum PawOverlayLayoutMetrics {
    static let shadowHorizontalPad: CGFloat = 14
    static let shadowTopPad: CGFloat = 10
    static let shadowBottomPad: CGFloat = 16
    static let tailHeight: CGFloat = 7.5
    static let tailWidth: CGFloat = 16
}

// The dots next to the ear and the cloud share one coordinate system. Its
// width is independent of the title, receiver count and delivery state.
