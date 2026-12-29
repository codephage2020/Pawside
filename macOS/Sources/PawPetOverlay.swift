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

private struct PawMoodStyle {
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
private struct PawCardBody<Content: View>: View {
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

private struct PawPulseDot: View {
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

private struct PawMoodBadgeIcon: View {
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

private struct PawDismissButton: View {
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

private struct PawSlimProgressBar: View {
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

private enum PawOverlayLayoutMetrics {
    static let shadowHorizontalPad: CGFloat = 14
    static let shadowTopPad: CGFloat = 10
    static let shadowBottomPad: CGFloat = 16
    static let tailHeight: CGFloat = 7.5
    static let tailWidth: CGFloat = 16
}

// The dots next to the ear and the cloud share one coordinate system. Its
// width is independent of the title, receiver count and delivery state.
enum PawThoughtMetrics {
    static let width: CGFloat = 56
    static let codexWidth: CGFloat = 140
    static let accessoryInset: CGFloat = 16
    static let accessorySpacing: CGFloat = 21
    static let height: CGFloat = 38
    static let trail: CGFloat = 18
    static let offset: CGFloat = 31
}

/// Keep the cheeks round as the thought widens, and soften each crest
/// into a corresponding edge of the expanded sheet. All resting heights
/// below are in points in the 38 pt thought, including the small IME one.
private struct PawThoughtShape: Shape {
    var disclosure: CGFloat
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        let r = min(18, w / 2, h / 2)
        let d = min(1, max(0, disclosure))
        let cheek = min(15, w * 0.14)
        func point(_ x: CGFloat, _ y: CGFloat, _ u: CGFloat, _ v: CGFloat) -> CGPoint {
            // Stretch the middle, keeping the crests shallow as the list
            // grows. The left and right cheeks open about the same axis.
            let py = y + (h - PawThoughtMetrics.height) * min(1, max(0, (y - 9) / 20))
            return CGPoint(x: rect.minX + x + (u - x) * d, y: rect.minY + py + (v - py) * d)
        }

        var p = Path()
        let start = point(0.5, 21, 0, h / 2)
        p.move(to: start)
        p.addCurve(to: point(cheek, 9, 0, r),
                   control1: point(0.5, 14, 0, h * 0.46), control2: point(cheek * 0.4, 9.1, 0, r))
        p.addCurve(to: point(w * 0.31, 5.8, r, 0),
                   control1: point(cheek + 1.4, 3, 0, r * 0.44), control2: point(w * 0.24, 1, r * 0.44, 0))
        p.addCurve(to: point(w * 0.62, 4.8, w - r, 0),
                   control1: point(w * 0.38, -1.4, w * 0.32, 0), control2: point(w * 0.53, -1.4, w * 0.68, 0))
        p.addCurve(to: point(w - cheek, 8, w, r),
                   control1: point(w * 0.72, 0.25, w - r * 0.44, 0), control2: point(w - cheek - 5, 2, w, r * 0.44))
        p.addCurve(to: point(w - 0.5, 20, w, h / 2),
                   control1: point(w - cheek * 0.37, 8, w, r), control2: point(w - 0.5, 13, w, h * 0.46))
        p.addCurve(to: point(w - cheek - 4, 33, w, h - r),
                   control1: point(w - 0.5, 29, w, h * 0.54), control2: point(w - cheek * 0.64, 35, w, h - r))
        p.addCurve(to: point(w * 0.62, 34, w - r, h),
                   control1: point(w * 0.78, 38.6, w, h - r * 0.44), control2: point(w * 0.7, 38, w - r * 0.44, h))
        p.addCurve(to: point(w * 0.35, 34, r, h),
                   control1: point(w * 0.56, 38.5, w * 0.68, h), control2: point(w * 0.42, 39, w * 0.32, h))
        p.addCurve(to: point(cheek + 3, 32.6, 0, h - r),
                   control1: point(w * 0.28, 38, r * 0.44, h), control2: point(w * 0.2, 37.4, 0, h - r * 0.44))
        p.addCurve(to: start, control1: point(cheek * 0.5, 35, 0, h - r), control2: point(0.5, 29, 0, h * 0.54))
        p.closeSubpath()
        return p
    }
}

/// Use the same light as the meadow toolbar on all three drops. The
/// desktop window is transparent, so the ink needs its own quiet ground.
private struct PawThoughtSurface<S: Shape>: View {
    let shape: S
    var bead = false
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let solid = opaque || contrast == .increased
        shape.fill(LinearGradient(
            colors: [PawTheme.thoughtTop, PawTheme.thoughtTop.opacity(solid ? 1 : 0.94),
                     PawTheme.thoughtBase.opacity(solid ? 1 : 0.93)],
            startPoint: .top, endPoint: .bottom))
            .overlay {
                shape.stroke(LinearGradient(
                    colors: [PawTheme.glassRimTop, PawTheme.glassPrismCool,
                             PawTheme.glassRimMid, PawTheme.glassRimBottom],
                    startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: bead ? 0.75 : 1.1)
                if contrast == .increased {
                    shape.stroke(PawTheme.muted, lineWidth: 1)
                }
            }
            .shadow(color: .black.opacity(0.15), radius: bead ? 1.2 : 4.6, y: bead ? 0.9 : 2.8)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

// Use the same silhouette for SwiftUI and AppKit. Clicks in transparent
// corners pass through, while the entire number badge opens the task list.
private struct PawThoughtTarget: Shape {
    var badgeSide: CGFloat
    func path(in rect: CGRect) -> Path {
        let cloud = PawThoughtShape(disclosure: 0).path(in: rect)
        guard badgeSide != 0 else { return cloud }
        let badge = CGRect(x: rect.midX + (rect.width / 2 - 9) * badgeSide - 8, y: rect.midY - 19, width: 16, height: 16)
        return cloud.union(Path(ellipseIn: badge))
    }
}

struct PawThoughtBubble<Content: View>: View {
    let tailOffset: CGFloat
    let direction: PawTailDirection
    var sideY: CGFloat?
    var disclosure: CGFloat = 0
    var isEditor = false
    @ViewBuilder var content: () -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @PawViewState private var appeared = false

    private func puff(diameter: CGFloat, delay: Double) -> some View {
        PawThoughtSurface(shape: Circle(), bead: true)
            .frame(width: diameter, height: diameter)
            .scaleEffect(appeared || reduceMotion ? 1 : 0.15)
            .opacity(appeared || reduceMotion ? 1 : 0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.13).delay(delay), value: appeared)
    }

    var body: some View {
        let up = direction == .up
        let shape = PawThoughtShape(disclosure: disclosure)
        // AppKit can skip a focus request while the field is transparent.
        // Keep editors still and visible from the first frame. The two
        // puffs below them can animate without moving the insertion point.
        let visible = isEditor || appeared || reduceMotion
        content()
            .background {
                PawThoughtSurface(shape: shape)
            }
            .scaleEffect(visible ? 1 : 0.7, anchor: UnitPoint(x: tailOffset > 0 ? 0.8 : 0.2, y: up ? 0 : 1))
            .opacity(visible ? 1 : 0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.19).delay(0.075), value: appeared)
            .padding(up ? .top : .bottom, PawThoughtMetrics.trail)
            .background {
                GeometryReader { geo in
                    let w = geo.size.width
                    let sign: CGFloat = tailOffset > 0 ? -1 : 1
                    let foot = min(w - 4, max(4, w / 2 + tailOffset + sign * 10))
                    let tip = min(w - 8, max(8, foot + sign * 7))
                    let height = geo.size.height
                    let edge = sign > 0 ? CGFloat.zero : w
                    // Round the lower corner as the cloud slides alongside
                    // the ear. Both beads stay clear of the painted outline.
                    let corner = height - PawThoughtMetrics.trail - 7
                    let shift = min(1, max(0, (height - 1 - (sideY ?? height)) / 24))
                    let y = min(corner, sideY ?? corner)
                    let smallY = up ? 2.6 : height - 2.6
                    let bigY = up ? 10.6 : height - 10.6
                    puff(diameter: 5 - 0.8 * shift, delay: 0)
                        .position(x: foot + (edge - sign * 11 - foot) * shift,
                                  y: smallY + (y + 6 - smallY) * shift)
                    puff(diameter: 9 - 2 * shift, delay: 0.04)
                        .position(x: tip + (edge - sign * 5.5 - tip) * shift,
                                  y: bigY + (y - bigY) * shift)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .onAppear { appeared = true }
    }
}

private struct PawThinkingDots: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let highlighted: Bool

    var body: some View {
        // Only these three dots tick. The host window and hit targets never
        // move with the animation. A short rest separates each thought.
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: reduceMotion)) { tick in
            let time = tick.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.9)
            HStack(spacing: 3.3) {
                ForEach(0..<3, id: \.self) { i in
                    let beat = min(1, max(0, (time - Double(i) * 0.16) / 0.66))
                    let lift = reduceMotion ? 0 : pow(sin(beat * .pi), 2)
                    Circle().fill(highlighted ? PawTheme.accent : PawTheme.muted)
                        .frame(width: 5.3, height: 5.3)
                        .scaleEffect(1 + 0.15 * lift)
                        .opacity(0.76 + lift * 0.24)
                        .offset(y: 0.8 - 3.5 * lift)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

private struct PawStorybookBubble<Content: View>: View {
    let cornerRadius: CGFloat
    let tailOffset: CGFloat
    let tailDirection: PawTailDirection
    let bottomEdgeBar: AnyView?
    @ViewBuilder var content: () -> Content

    init(
        cornerRadius: CGFloat = 16,
        tailOffset: CGFloat,
        tailDirection: PawTailDirection,
        bottomEdgeBar: AnyView? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.cornerRadius = cornerRadius
        self.tailOffset = tailOffset
        self.tailDirection = tailDirection
        self.bottomEdgeBar = bottomEdgeBar
        self.content = content
    }

    var body: some View {
        let shape = PawSpeechBubbleShape(
            cornerRadius: cornerRadius,
            tailOffset: tailOffset,
            tailDirection: tailDirection,
            tailWidth: PawOverlayLayoutMetrics.tailWidth,
            tailHeight: PawOverlayLayoutMetrics.tailHeight
        )
        let topTailPad = tailDirection == .up ? PawOverlayLayoutMetrics.tailHeight : 0
        let bottomTailPad = tailDirection == .down ? PawOverlayLayoutMetrics.tailHeight : 0

        ZStack(alignment: .bottom) {
            content()
                .padding(.top, topTailPad)
                .padding(.bottom, bottomTailPad)

            if let bottomEdgeBar {
                bottomEdgeBar
                    .padding(.horizontal, cornerRadius * 0.7)
                    .padding(.bottom, bottomTailPad + 2)
            }
        }
        .background {
            ZStack {
                // Cast one soft shadow from the silhouette. Applying it to a
                // material's backing view can leave rectangular edges.
                shape.fill(PawTheme.paper.opacity(0.55))
                    .shadow(color: Color.black.opacity(0.21), radius: 7, x: 0, y: 3)
                shape.fill(.ultraThinMaterial)
                shape
                    .fill(
                        LinearGradient(
                            colors: [PawTheme.glassFillStrong.opacity(0.84), PawTheme.paper.opacity(0.76)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }
        }
        .overlay(
            shape
                .stroke(
                    LinearGradient(
                        colors: [PawTheme.glassRimTop, PawTheme.glassRimMid, PawTheme.glassRimBottom],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.15
                )
        )
    }
}

// MARK: - Interaction controls

/// Choice labels are content from an integration, never keyboard equivalents.
/// In particular, IME candidate numbers must remain available to the editor.
private struct PawChoiceList: View {
    let choices: [PawAskAction]
    var compact = false
    let select: (PawAskAction) -> Void

    var body: some View {
        PawFlowLayout {
            ForEach(choices) { choice in
                Button {
                    select(choice)
                } label: {
                    Text(choice.label)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .buttonStyle(PawActionButtonStyle(style: choice.style, compact: compact))
            }
        }
    }
}

private struct PawReplyField: View {
    let placeholder: String
    @Binding var text: String
    let limit: Int
    let sendTitle: String
    var enabled = true
    let onSend: () -> Void
    let onEscape: () -> Void
    @FocusState private var focused: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let extra = clean.count - limit
        let valid = PawBridgeJSON.validContent(clean, limit: limit)
        let canSend = !clean.isEmpty && valid && enabled
        HStack(spacing: 7) {
            HStack(spacing: 4) {
                TextField(placeholder, text: $text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(PawTheme.ink)
                    .focused($focused)
                    .onSubmit { if enabled { onSend() } }
                    .onExitCommand(perform: onEscape)
                    .accessibilityLabel(sendTitle)

                if enabled && !valid {
                    Text(extra > 0 ? "超出 \(extra) 字" : "字符不受支持")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(PawTheme.danger)
                        .fixedSize()
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 31)
            .background(RoundedRectangle(cornerRadius: 10).fill(PawTheme.well))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(focused ? PawTheme.accent.opacity(0.7) : PawTheme.border)
            )

            if enabled {
                Button(action: onSend) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(canSend ? (scheme == .dark ? .black : PawTheme.onAccent) : PawTheme.subtle)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(canSend ? PawTheme.accent : PawTheme.well))
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .help(sendTitle)
                .accessibilityLabel(sendTitle)
            }
        }
        .onAppear {
            DispatchQueue.main.async { focused = true }
        }
    }
}

// MARK: - Mode 1: Quick-Command Drawer

private struct PawRemainingTime: View {
    let until: Date

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { tick in
            let left = max(0, Int(ceil(until.timeIntervalSince(tick.date))))
            Text(String(format: "%d:%02d", left / 60, left % 60))
                .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                .foregroundStyle(left <= 10 ? PawTheme.danger : PawTheme.muted)
                .accessibilityLabel("还剩 \(left) 秒")
        }
        .fixedSize()
    }
}

private struct PawCardSource: View {
    let name: String
    let progress: Double?
    var wrap = false

    var body: some View {
        ViewThatFits(in: .horizontal) {
            if let progress {
                HStack(spacing: 7) {
                    Text(verbatim: name)
                    Text(progress, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit()
                        .foregroundStyle(PawTheme.accent)
                        .accessibilityLabel("任务进度 \(Int((progress * 100).rounded()))%")
                }
                .fixedSize()
            }
            Text(verbatim: name)
                .lineLimit(wrap ? nil : 1)
                .truncationMode(.middle)
                .fixedSize(horizontal: false, vertical: true)
        }
        .help(name)
    }
}

/// A listener never gets keyboard focus until the user selects its specific wait.
private struct PawInviteView: View {
    let receivers: [PawCommandReceiver]
    @ObservedObject var model: PawOverlayModel

    var body: some View {
        PawStorybookBubble(cornerRadius: 16, tailOffset: model.tailOffset, tailDirection: model.tailDirection) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "paperplane.fill")
                        .foregroundStyle(PawTheme.accent)
                        .accessibilityHidden(true)
                    Text("还有什么要补充的吗？")
                        .foregroundStyle(PawTheme.ink)
                    Spacer(minLength: 0)
                    PawDismissButton(label: "收起，稍后可从菜单栏传话") {
                        guard model.mode == .listen(receivers), model.canSubmit?() == true else { return }
                        model.onHideInvitations?()
                    }
                }
                .font(.system(size: 13, weight: .semibold))
                PawCardBody(limit: max(60, model.cardHeight - 54)) {
                    VStack(spacing: 7) {
                        ForEach(receivers) { receiver in
                            HStack(spacing: 8) {
                                PawCardSource(name: receiver.source, progress: model.progress(for: receiver.source))
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(PawTheme.ink)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                PawRemainingTime(until: receiver.expiresAt)
                                PawTaskIcon(label: "给 \(receiver.source) 补充一句") { model.compose(receiver) }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 10)
            .frame(width: model.cardWidth)
        }
    }
}

// The app under a persistent task card still receives clicks on its text,
// margins and shadow. Measure the controls in the hosting view's coordinates.
private struct PawTaskButtonBounds: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

// Keep both text layouts at their natural sizes while the panel grows
// away from the pet's speech tail.
private struct PawTaskDisclosureLayout: Layout {
    let fraction: CGFloat
    let tail: PawTailDirection

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let first = subviews.first else { return .zero }
        let small = first.sizeThatFits(.unspecified)
        guard subviews.count == 2 else { return small }
        let large = subviews[1].sizeThatFits(.unspecified)
        return CGSize(width: small.width + (large.width - small.width) * fraction,
                      height: small.height + (large.height - small.height) * fraction)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (index, view) in subviews.enumerated() {
            if index == 0 && subviews.count == 2 {
                // Keep the task summary next to the pet as details open.
                let top = tail == .up
                view.place(at: CGPoint(x: bounds.midX, y: top ? bounds.minY : bounds.maxY),
                           anchor: top ? .top : .bottom, proposal: .unspecified)
            } else {
                view.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center, proposal: .unspecified)
            }
        }
    }
}

private struct PawThoughtGlyph: View {
    var status: PawAgentRunState?
    var receipt: PawTaskReceipt.State?
    var highlighted = false

    var body: some View {
        if status == .waiting {
            Image(systemName: "questionmark").foregroundStyle(PawTheme.accent)
        } else if status == .success && receipt == nil {
            Image(systemName: "checkmark").foregroundStyle(PawTheme.mint)
        } else {
            switch status == .error ? .unconfirmed : receipt {
            case .unconfirmed: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(PawTheme.danger)
            case .delivered: Image(systemName: "checkmark.bubble.fill").foregroundStyle(PawTheme.mint)
            case .queued: Image(systemName: "clock").foregroundStyle(PawTheme.muted)
            case .sending: Image(systemName: "paperplane.fill").foregroundStyle(PawTheme.accent)
            case nil: PawThinkingDots(highlighted: highlighted)
            }
        }
    }
}

// Use the user's installed Codex artwork, without shipping a copy of it.
// Older versions use the native application icon. The terminal glyph also
// works in the installer preview on a Mac without Codex.
@MainActor
struct PawCodexMark: View {
    @Environment(\.colorScheme) private var scheme
    private static let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.openai.codex")
    private static func icon(_ name: String) -> NSImage? {
        guard let app else { return nil }
        if let image = Bundle(url: app)?.url(forResource: name, withExtension: "png").flatMap(NSImage.init(contentsOf:)) {
            return image
        }
        return NSWorkspace.shared.icon(forFile: app.path)
    }
    private static let light = icon("icon-codex-light")
    private static let dark = icon("icon-codex-dark-color")

    var body: some View {
        Group {
            if let image = scheme == .dark ? Self.dark : Self.light {
                Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
            } else {
                Image(systemName: "terminal.fill").resizable().scaledToFit().foregroundStyle(PawTheme.ink).padding(2)
            }
        }
        .accessibilityHidden(true)
    }
}

struct PawCodexGlance: View {
    let id: String
    let title: String
    var status: PawAgentRunState?
    var receipt: PawTaskReceipt.State?
    var highlighted = false
    var accessoryCount = 0
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var titleColor: Color {
        guard highlighted else { return PawTheme.ink }
        return scheme == .dark ? PawTheme.accent : PawTheme.accentPressed
    }

    // The application mark stays still while the next task rolls in.
    // The title is the only moving layer, including for identical names.
    var body: some View {
        HStack(spacing: 3) {
            PawCodexMark()
                .frame(width: 20, height: 20)
                .overlay(alignment: .bottomTrailing) {
                    if receipt != nil || status == .waiting || status == .success || status == .error {
                        PawThoughtGlyph(status: status, receipt: receipt)
                            .font(.system(size: 8.5, weight: .heavy))
                            .frame(width: 13, height: 13)
                            .background(Circle().fill(PawTheme.thoughtTop))
                            .offset(x: 2, y: 1)
                    }
                }
                .layoutPriority(1)
            ZStack(alignment: .leading) {
                Text(verbatim: title)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(titleColor)
                    .lineLimit(1).minimumScaleFactor(0.92).truncationMode(.middle)
                    .id(id)
                    .transition(reduceMotion ? .identity : .asymmetric(
                        insertion: .offset(y: 17).combined(with: .opacity),
                        removal: .offset(y: -17).combined(with: .opacity)))
            }
            .frame(maxWidth: accessoryCount == 0 ? nil : .infinity, alignment: .leading)
            .frame(height: 19)
            .animation(reduceMotion ? nil : .timingCurve(0.28, 0.06, 0.22, 1, duration: 0.30), value: id)
            .clipped()
        }
        .padding(.horizontal, 7)
        .padding(.trailing, CGFloat(accessoryCount) * PawThoughtMetrics.accessorySpacing)
        .frame(width: PawThoughtMetrics.codexWidth, height: PawThoughtMetrics.height)
        .accessibilityLabel("Codex，" + title)
    }
}

// The desktop and the meadow share the same glance, badge and shortcut.
// Details stay in the tooltip, VoiceOver and the explicit disclosure.
private struct PawThoughtControls<Shortcut: View>: View {
    let status: PawAgentRunState?
    let receipt: PawTaskReceipt.State?
    let count: Int
    let side: CGFloat
    let summary: String
    let detail: String
    var reportBounds = false
    var progress: Double?
    var codex: (id: String, title: String)?
    var hasShortcut = false
    private var width: CGFloat { codex == nil ? PawThoughtMetrics.width : PawThoughtMetrics.codexWidth }
    private var accessoryX: CGFloat { width / 2 - PawThoughtMetrics.accessoryInset }
    let disclose: () -> Void
    @ViewBuilder var shortcut: () -> Shortcut
    @PawViewState private var hovering = false

    var body: some View {
        ZStack {
            Button(action: disclose) {
                Group {
                    if let codex {
                        PawCodexGlance(id: codex.id, title: codex.title, status: status, receipt: receipt, highlighted: hovering,
                                       accessoryCount: (count > 1 ? 1 : 0) + (hasShortcut ? 1 : 0))
                    } else if let progress, progress.isFinite, status == .working || status == .thinking {
                        Text(min(1, max(0, progress)), format: .percent.precision(.fractionLength(0)))
                            .font(.system(size: 12, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(hovering ? PawTheme.accent : PawTheme.ink)
                            .contentTransition(.numericText(value: progress))
                    } else {
                        PawThoughtGlyph(status: status, receipt: receipt, highlighted: hovering)
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                    }
                }
                    .frame(width: width, height: PawThoughtMetrics.height)
                    .contentShape(PawThoughtTarget(badgeSide: codex == nil && count > 1 ? side : 0))
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .background {
                if reportBounds {
                    GeometryReader { geo in
                        Color.clear.preference(key: PawTaskButtonBounds.self,
                                               value: ["disclosure": geo.frame(in: .named("pawPanel"))])
                    }
                }
            }
            .help(summary + "\n" + detail)
            .accessibilityLabel(detail + "，" + summary)

            if count > 1 {
                Text("\(count)")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(PawTheme.muted)
                    .frame(width: 16, height: 16)
                    .background(Circle().fill(codex == nil ? PawTheme.thoughtTop : PawTheme.well))
                    .overlay(Circle().stroke(PawTheme.glassRimTop, lineWidth: 0.85))
                    .offset(x: codex == nil ? (width / 2 - 9) * side : accessoryX, y: codex == nil ? -11 : 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            // A linked decision or mixed app activity can have both a
            // count and a shortcut. Leave the count free to open the list.
            shortcut().offset(x: accessoryX - (count > 1 ? PawThoughtMetrics.accessorySpacing : 0))
        }
        .frame(width: width, height: PawThoughtMetrics.height)
    }
}

struct PawTaskCard: View {
    let receivers: [PawCommandReceiver]
    @ObservedObject var model: PawOverlayModel
    var meadowHeight: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @PawViewState private var motionStart: Date?
    @PawViewState private var initialFraction: CGFloat = 0
    @PawViewState private var hovering = false

    private var updates: [PawAgentStatus] { model.appUpdates }
    private var count: Int { receivers.count + updates.count }
    private var heading: String {
        if receivers.isEmpty { return "应用动态" }
        if !updates.isEmpty { return "任务与应用动态" }
        return receivers.count == 1 ? "Codex" : "Codex · \(receivers.count) 个任务"
    }

    // Give a newly pending decision the next slot immediately. Ordinary
    // progress, model refreshes and renamed threads never reset the clock.
    private var priority: String? {
        (receivers.first { status($0)?.state == .waiting }
            ?? receivers.first { status($0)?.state == .error }
            ?? receivers.first { $0.receipt?.state == .unconfirmed }
            ?? receivers.first { $0.activeReceipt != nil })?.id
    }

    private var lead: PawCommandReceiver? {
        receivers.first { $0.id == model.glanceTaskID }
            ?? receivers.first { $0.id == priority } ?? receivers.first
    }

    private struct Rotation: Equatable {
        let ids: [String]
        let attention: String?
        let paused: Bool
    }

    private var rotation: Rotation {
        Rotation(ids: receivers.map(\.id), attention: priority,
                 paused: model.tasksExpanded || model.glancePaused || motionStart != nil)
    }

    @MainActor private func rotate(_ plan: Rotation) async {
        guard !plan.paused, let first = plan.ids.first else { return }
        if let attention = plan.attention {
            model.glanceTaskID = attention
        } else if !plan.ids.contains(model.glanceTaskID ?? "") {
            model.glanceTaskID = first
        }
        guard plan.ids.count > 1 else { return }
        while !Task.isCancelled {
            do { try await Task.sleep(for: .milliseconds(3200)) } catch { return }
            guard !Task.isCancelled, !model.glancePaused, !model.tasksExpanded, model.showsTaskCard,
                  plan.ids == model.receivers.map(\.id) else { return }
            let index = plan.ids.firstIndex(of: model.glanceTaskID ?? "") ?? 0
            model.glanceTaskID = plan.ids[(index + 1) % plan.ids.count]
        }
    }

    private func status(_ receiver: PawCommandReceiver) -> PawAgentStatus? {
        model.activeStatuses.singleTask(for: receiver.source)
    }

    private func fraction(at time: Date) -> CGFloat {
        let target: CGFloat = model.tasksExpanded ? 1 : 0
        guard let motionStart, !reduceMotion else { return target }
        let elapsed = min(1, max(0, time.timeIntervalSince(motionStart) / 0.22))
        let eased = elapsed * elapsed * (3 - 2 * elapsed)
        return initialFraction + (target - initialFraction) * eased
    }

    private func disclose() {
        guard model.showsTaskCard, model.canSubmit?() == true else { return }
        let now = Date()
        initialFraction = fraction(at: now)
        motionStart = reduceMotion ? nil : now
        hovering = false
        model.tasksExpanded.toggle()
    }

    var body: some View {
        // Only run a timeline during a disclosure. The controller sizes its
        // transparent AppKit window from this SwiftUI layout on each frame.
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: motionStart == nil || reduceMotion)) { tick in
            let progress = fraction(at: tick.date)
            // Reveal details away from the two small puffs first.
            let surface = progress + 0.55 * progress * (1 - progress)
            PawThoughtBubble(tailOffset: model.tailOffset, direction: model.tailDirection, sideY: model.thoughtSideY, disclosure: surface) {
                PawTaskDisclosureLayout(fraction: surface, tail: model.tailDirection) {
                    if !model.tasksExpanded || motionStart != nil {
                        compactContent
                            .opacity(min(1, max(0, (0.55 - progress) / 0.33)))
                            .allowsHitTesting(!model.tasksExpanded && progress < 0.1)
                            .accessibilityHidden(model.tasksExpanded)
                    }
                    if model.tasksExpanded || motionStart != nil {
                        expanded
                            .mask {
                                if progress < 0.72 {
                                    let near = Color.black.opacity(max(0, (progress - 0.46) / 0.26))
                                    LinearGradient(colors: [near, near, .black, .black, .black],
                                                   startPoint: model.tailDirection == .up ? .top : .bottom,
                                                   endPoint: model.tailDirection == .up ? .bottom : .top)
                                } else {
                                    Color.black
                                }
                            }
                            .scaleEffect(min(surface, (1 + progress) * 0.5))
                            .opacity(min(1, max(0, (progress - 0.22) / 0.5)))
                            .allowsHitTesting(model.tasksExpanded && progress > 0.9)
                            .accessibilityHidden(!model.tasksExpanded)
                    }
                }
            }
        }
        .task(id: rotation) { [rotation] in await rotate(rotation) }
        .onHover { inside in
            // The pass-through desktop panel tracks its own hit regions.
            if meadowHeight != nil { model.glancePaused = inside }
        }
        .onDisappear { model.glancePaused = false }
        .task(id: motionStart) {
            guard motionStart != nil else { return }
            do { try await Task.sleep(for: .milliseconds(230)) } catch { return }
            motionStart = nil
        }
    }

    @ViewBuilder private var compactContent: some View {
        if let lead {
            compact(lead)
        } else if let item = updates.primaryStatus {
            let detail = item.source + " · " + item.label + (item.progress.map { " · " + $0.formatted(.percent.precision(.fractionLength(0))) } ?? "")
            PawThoughtControls(status: item.state, receipt: nil, count: count, side: model.tailOffset > 0 ? -1 : 1,
                               summary: "展开应用动态", detail: detail, reportBounds: !model.tasksExpanded,
                               progress: item.progress, disclose: disclose) { EmptyView() }
        }
    }

    private func compact(_ receiver: PawCommandReceiver) -> some View {
        let state = status(receiver)
        let waiting = state?.state == .waiting
        let link = waiting && model.desktopTaskURL?(receiver.id) != nil
        let compose = !waiting && receivers.count == 1
        let title = model.taskTitle(receiver)
        let stage = receiver.activeReceipt ?? state?.label ?? ""
        let detail = [title, model.taskDetails(receiver), stage == title ? "" : stage].filter { !$0.isEmpty }.joined(separator: " · ")
        let summary = count == 1 ? "展开任务详情" : "查看全部 \(count) 条动态"
        let side: CGFloat = model.tailOffset > 0 ? -1 : 1
        return PawThoughtControls(status: state?.state, receipt: receiver.receipt?.state, count: count,
                                  side: side, summary: summary, detail: detail,
                                  reportBounds: !model.tasksExpanded, codex: (receiver.id, model.glanceTitle(receiver)),
                                  hasShortcut: link || compose, disclose: disclose) {
            if link {
                PawTaskIcon(symbol: "arrow.up.right", compact: true, label: "在 Codex 中查看 \(title) 的待确认事项") {
                    model.openThread(receiver)
                    if model.failedTaskLink == receiver.id { disclose() }
                }
                .id("decision-" + receiver.id)
                .background(bounds(for: "thread-" + receiver.id, expanded: false))
            } else if compose {
                composeButton(receiver, compact: true)
            }
        }
    }

    // In a short meadow there is more room beside each title than above
    // the pet. Keep both pencils visible without covering the ears.
    private var inlineDetails: Bool { meadowHeight != nil && receivers.count > 1 }

    private var listHeight: CGFloat {
        guard let meadowHeight else { return max(72, model.cardHeight - 54) }
        let headerAndPadding: CGFloat = inlineDetails ? 37 : 43
        return max(56, min(244, floor(meadowHeight - headerAndPadding)))
    }

    private var expanded: some View {
        VStack(spacing: inlineDetails ? 3 : 5) {
            HStack(spacing: 3) {
                Button(action: disclose) {
                    HStack(spacing: 5) {
                        if !receivers.isEmpty {
                            PawCodexMark().frame(width: 17, height: 17)
                        }
                        Text(heading)
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        Image(systemName: "chevron.up")
                            .font(.system(size: 9.5, weight: .bold))
                    }
                    .foregroundStyle(PawTheme.muted)
                    .padding(.horizontal, 5)
                    .frame(height: 22)
                    .background(Capsule().fill(hovering ? PawTheme.hover : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovering = $0 }
                .background(bounds(for: "disclosure"))
                .help("收起详情")
                .accessibilityLabel("收起" + heading + "详情")
                Spacer(minLength: 0)
                if !receivers.isEmpty, let hide = model.onHideInvitations {
                    PawDismissButton(label: "隐藏 Codex 任务气泡，仍可从菜单栏补充指令") {
                        guard model.showsTaskCard, model.canSubmit?() == true else { return }
                        hide()
                    }
                    .background(bounds(for: ""))
                }
            }

            PawCardBody(limit: listHeight) {
                VStack(spacing: inlineDetails ? 4 : 7) {
                    ForEach(receivers) { receiver in
                        if receiver.id != receivers.first?.id {
                            Rectangle().fill(PawTheme.border).frame(height: 0.5).padding(.leading, 17)
                        }
                        row(receiver)
                    }
                    ForEach(updates) { update in
                        if !receivers.isEmpty || update.id != updates.first?.id {
                            Rectangle().fill(PawTheme.border).frame(height: 0.5).padding(.leading, 17)
                        }
                        updateRow(update)
                    }
                }
            }
        }
        .padding(.horizontal, 9)
        .padding(.top, inlineDetails ? 5 : 6)
        .padding(.bottom, inlineDetails ? 7 : 10)
        .frame(width: inlineDetails ? 352 : min(288, model.cardWidth))
    }

    private func updateRow(_ item: PawAgentStatus) -> some View {
        let style = PawMoodStyle.forMood(item.state.mood)
        return HStack(alignment: .center, spacing: 8) {
            Image(systemName: item.state.mood.symbol)
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(style.tint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    Text(verbatim: item.source)
                        .font(.system(size: 11, weight: .semibold)).foregroundStyle(PawTheme.muted)
                        .lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                    if let progress = item.progress {
                        Text(progress, format: .percent.precision(.fractionLength(0)))
                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            .foregroundStyle(PawTheme.ink).fixedSize()
                    }
                }
                Text(verbatim: item.label).font(.system(size: 12.5, weight: .medium))
                    .lineLimit(3).fixedSize(horizontal: false, vertical: true).foregroundStyle(PawTheme.ink)
                if let progress = item.progress {
                    PawSlimProgressBar(progress: progress, tint: style.tint, height: 3)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .help(item.source + " · " + item.label)
            if item.pluginID != nil, let dismiss = model.onDismissPluginStatus {
                PawDismissButton(label: "收起这条进度，任务继续执行") {
                    guard model.canSubmit?() == true, model.appUpdates.contains(item) else { return }
                    dismiss(item)
                }.background(bounds(for: "plugin-" + item.id))
            }
        }
        .padding(.horizontal, 5).padding(.vertical, 4)
        .background(bounds(for: "status-" + item.id))
    }

    @ViewBuilder private func indicator(_ state: PawAgentStatus?, receipt: PawTaskReceipt?) -> some View {
        let style = PawMoodStyle.forMood(state?.state.mood ?? .working)
        if state?.state == .waiting || state?.state == .error {
            Image(systemName: state?.state == .waiting ? "questionmark.circle.fill" : "exclamationmark.circle.fill")
                .font(.system(size: 12))
                .foregroundStyle(state?.state == .waiting ? PawTheme.accent : PawTheme.danger)
                .accessibilityHidden(true)
        } else if let receipt {
            PawThoughtGlyph(status: state?.state, receipt: receipt.state)
                .font(.system(size: 11.5, weight: .bold))
                .help(receipt.text)
                .accessibilityLabel(receipt.text)
        } else {
            PawPulseDot(color: style.tint, active: style.shouldPulse, size: 5.5)
        }
    }

    private func row(_ receiver: PawCommandReceiver) -> some View {
        let state = status(receiver)
        let waiting = state?.state == .waiting
        let linked = model.desktopTaskURL?(receiver.id) != nil
        let title = model.taskTitle(receiver)
        let details = model.taskDetails(receiver)
        let stage = receiver.receipt?.stage ?? state?.label ?? receiver.activeReceipt ?? "Codex 正在执行"
        return HStack(alignment: .center, spacing: 7) {
            VStack(alignment: .leading, spacing: inlineDetails ? 1 : 3) {
                HStack(spacing: 5) {
                    indicator(state, receipt: receiver.receipt).frame(width: 12)
                    if linked {
                        threadButton(receiver, label: title)
                    } else {
                        Text(verbatim: title)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(PawTheme.ink)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(title)
                    }
                    if inlineDetails && !details.isEmpty {
                        Text(verbatim: details)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(PawTheme.muted)
                            .lineLimit(1)
                            .frame(maxWidth: 160, alignment: .leading)
                            .help(details)
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    if !inlineDetails && !details.isEmpty {
                        Text(verbatim: details)
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(PawTheme.muted)
                            .lineLimit(2)
                            .help(details)
                    }
                    if title != stage {
                        PawCardSource(name: stage, progress: model.progress(for: receiver.source))
                            .font(.system(size: 12))
                            .foregroundStyle(PawTheme.ink)
                    }
                    if waiting && !linked && !stage.localizedCaseInsensitiveContains("Codex") {
                        Text("请到 Codex 确认")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(PawTheme.muted)
                    }
                    if model.failedTaskLink == receiver.id {
                        Text("打开失败，请手动进入 Codex")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(PawTheme.danger)
                            .fixedSize(horizontal: false, vertical: true)
                            .task {
                                do { try await Task.sleep(for: .seconds(5)) } catch { return }
                                if model.failedTaskLink == receiver.id { model.failedTaskLink = nil }
                            }
                    }
                }
                .padding(.leading, 17)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            composeButton(receiver)
        }
    }

    private func composeButton(_ receiver: PawCommandReceiver, compact: Bool = false) -> some View {
        PawTaskIcon(compact: compact, primary: compact || status(receiver)?.state != .waiting, accessory: true,
                    label: "给 \(model.taskTitle(receiver)) 补充指令") {
            model.compose(receiver)
        }
        .background(bounds(for: receiver.id, expanded: !compact))
    }

    private func threadButton(_ receiver: PawCommandReceiver, label: String) -> some View {
        let waiting = status(receiver)?.state == .waiting
        let help = "在 Codex 中打开 \(model.taskTitle(receiver))"
        return Button {
            model.openThread(receiver)
        } label: {
            HStack(spacing: 4) {
                Text(verbatim: label)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(waiting ? PawTheme.accent : PawTheme.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(PawTheme.accent)
            }
            .frame(minHeight: 18)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: false, vertical: true)
        .background(bounds(for: "thread-" + receiver.id))
        .help(help + (waiting ? "的待确认事项" : ""))
        .accessibilityLabel(help + (waiting ? "的待确认事项" : "的对话"))
    }

    private func bounds(for id: String, expanded: Bool = true) -> some View {
        GeometryReader { geometry in
            if model.tasksExpanded == expanded {
                Color.clear.preference(key: PawTaskButtonBounds.self, value: [id: geometry.frame(in: .named("pawPanel"))])
            }
        }
    }
}

private struct PawQuickCommandView: View {
    @ObservedObject var model: PawOverlayModel
    let session: Int

    private var isCurrent: Bool { model.quickCommandOpen && model.commandSession == session }

    @ViewBuilder private func bubble<C: View>(desktop: Bool, @ViewBuilder content: @escaping () -> C) -> some View {
        if desktop {
            PawThoughtBubble(tailOffset: model.tailOffset, direction: model.tailDirection,
                             sideY: model.thoughtSideY, disclosure: 1, isEditor: true, content: content)
        } else {
            PawStorybookBubble(tailOffset: model.tailOffset, tailDirection: model.tailDirection, content: content)
        }
    }

    var body: some View {
        let recipient = model.commandRecipient ?? "本机接收端"
        let desktop = model.commandTaskID != nil
        let task = model.commandTask
        let name = task.map { model.taskTitle($0) } ?? recipient
        let details = task.map { model.taskDetails($0) } ?? ""
        let current = model.activeStatuses.singleTask(for: recipient)
        bubble(desktop: desktop) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Image(systemName: "pawprint.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(PawTheme.accent)
                    PawCardSource(name: "发给 \(name)", progress: model.commandUnavailable ? nil : model.progress(for: recipient), wrap: !desktop)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(PawTheme.ink)
                    Spacer(minLength: 4)
                    if let deadline = model.commandDeadline, !desktop, !model.commandUnavailable {
                        PawRemainingTime(until: deadline)
                    }
                    PawDismissButton(label: desktop && !model.commandUnavailable ? "收起，保留草稿（Esc）" : "关闭（Esc）") {
                        if isCurrent { model.onCloseQuickCommand?() }
                    }
                }

                if desktop {
                    Text(verbatim: details.isEmpty ? "Codex" : details)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(PawTheme.muted)
                        .lineLimit(1)
                        .help(details)
                }

                PawReplyField(
                    placeholder: desktop ? "输入新指令，按回车发送…" : "说点什么，按回车发送…",
                    text: Binding(
                        get: { isCurrent ? model.quickCommandText : "" },
                        set: { if isCurrent { model.quickCommandText = $0 } }
                    ),
                    limit: 240,
                    sendTitle: model.commandUnavailable ? "未发送的传话草稿" : "发送给 \(name)",
                    enabled: !model.commandUnavailable,
                    onSend: submit,
                    onEscape: { if isCurrent { model.onCloseQuickCommand?() } }
                )

                if model.commandUnavailable {
                    PawUnsentNote(nextQuestion: model.displayedAsk != nil, taskEnded: desktop)
                } else if model.queueFailed {
                    Text("暂时无法发送，草稿已保留，请稍后重试。")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(PawTheme.danger)
                        .fixedSize(horizontal: false, vertical: true)
                } else if let task {
                    // Keep the field and its candidate window stationary while
                    // the bridge negotiates a faster delivery path.
                    let note = switch task.deliveryMode {
                    case .queue: "只发给本轮，等 Codex 下次检查时取走。"
                    case .direct: "直接发给本轮，送达后显示回执。"
                    case .push: "后台发给本轮，Codex 执行中也能收到。"
                    }
                    Text(verbatim: current?.state == .waiting ? "在这里发指令，在 Codex 确认选择。" : note)
                        .font(.system(size: 11.5))
                        .foregroundStyle(PawTheme.muted)
                        .lineLimit(model.cardWidth < 260 ? 2 : 1, reservesSpace: true)
                        .fixedSize(horizontal: false, vertical: true)
                        .help(task.deliveryNote)
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 11)
            .frame(width: model.cardWidth)
        }
    }

    private func submit() {
        let text = model.quickCommandText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isCurrent, !model.commandUnavailable, model.canSubmit?() == true,
              !text.isEmpty, PawBridgeJSON.validContent(text, limit: 240) else { return }
        if let deadline = model.commandDeadline, deadline <= Date() {
            model.commandUnavailable = true
            return
        }
        model.onSubmitQuickCommand?(text)
    }
}

// MARK: - Mode 2: Interactive Ask Card

private struct PawUnsentNote: View {
    let nextQuestion: Bool
    var taskEnded = false
    var desktopReply = false

    private var detail: String {
        if taskEnded || desktopReply { return "关闭后，草稿会在 AI 互联保留 5 分钟。" }
        return nextQuestion ? "按 ⌘A、⌘C 复制，关闭后查看下一题。" : "按 ⌘A、⌘C 复制，关闭后清除草稿。"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(taskEnded ? "任务已结束，草稿未发送。" : "等待已结束，草稿未发送。")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(PawTheme.danger)
            Text(detail)
                .font(.system(size: 11.5))
                .foregroundStyle(PawTheme.muted)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct PawAskCardView: View {
    let ask: PawAskRequest
    @ObservedObject var model: PawOverlayModel
    private var held: Bool { model.heldAsk == ask }

    var body: some View {
        let moodStyle = PawMoodStyle.forMood(ask.mood)
        let name = model.askName
        let details = model.askTask?.displayDetails ?? ""

        PawStorybookBubble(
            cornerRadius: 16,
            tailOffset: model.tailOffset,
            tailDirection: model.tailDirection,
            bottomEdgeBar: held ? nil : AnyView(
                PawAskCountdownBar(
                    createdAt: ask.createdAt,
                    expiresAt: ask.expiresAt,
                    totalTimeout: ask.timeout,
                    tint: moodStyle.tint
                )
            )
        ) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 6) {
                    PawMoodBadgeIcon(mood: ask.mood, compact: true)
                    PawCardSource(name: name, progress: held ? nil : model.progress(for: ask.source))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(PawTheme.muted)
                    Spacer(minLength: 4)
                    if !held {
                        PawRemainingTime(until: ask.expiresAt)
                    }
                    PawDismissButton { dismiss() }
                }

                if !details.isEmpty {
                    Text(verbatim: details)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(PawTheme.muted)
                        .lineLimit(1)
                        .help(details)
                }
                PawCardBody(limit: max(72, model.cardHeight - (ask.allowInput ? 96 : 56) - (details.isEmpty ? 0 : 24))) {
                    if held {
                        PawUnsentNote(nextQuestion: model.pendingAsk != nil, desktopReply: ask.desktopTask == true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        questionDetails
                    }
                }

                if ask.allowInput { reply }
            }
            .padding(.horizontal, 13)
            .padding(.top, 11)
            .padding(.bottom, 13)
            .frame(width: model.cardWidth, alignment: .leading)
        }
    }

    private var questionDetails: some View {
        VStack(alignment: .leading, spacing: 7) {
            if let title = ask.title, !title.isEmpty {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(PawTheme.muted)
            }

            Text(ask.prompt)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(PawTheme.ink)
                .lineSpacing(2)

            if let detail = ask.detail, !detail.isEmpty {
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(PawTheme.muted)
                    .lineSpacing(1.5)
            }

            if !ask.actions.isEmpty {
                PawChoiceList(choices: ask.actions) { action in
                    model.answer(ask, choosing: action)
                }
                .padding(.top, 3)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var reply: some View {
        let prompt = ask.inputPlaceholder ?? (ask.actions.isEmpty ? "输入回复…" : "也可以直接回复…")
        if model.editingAsk {
            PawReplyField(
                placeholder: prompt,
                text: Binding(
                    get: { model.displayedAsk == ask ? model.askReplyText : "" },
                    set: { if model.editingAsk && model.displayedAsk == ask { model.askReplyText = $0 } }
                ),
                limit: 500,
                sendTitle: held ? "未发送的回复草稿" : "只发送文字回复",
                enabled: !held,
                onSend: { model.answer(ask) },
                onEscape: dismiss
            )
        } else {
            // No real field exists until the user asks to type. Showing an
            // incoming question can never take the keyboard from another app.
            Button {
                guard model.mode == .ask(ask), held || ask.expiresAt > Date() else { return }
                model.onBeginReply?()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "pencil")
                    Text(model.askReplyText.isEmpty ? prompt : model.askReplyText).lineLimit(1)
                    Spacer()
                }
                .font(.system(size: 12))
                .foregroundStyle(PawTheme.muted)
                .padding(.horizontal, 10)
                .frame(height: 31)
                .background(RoundedRectangle(cornerRadius: 10).fill(PawTheme.well))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(PawTheme.border))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("输入文字回复")
        }
    }

    private func dismiss() {
        guard model.mode == .ask(ask) else { return }
        model.onDismissAsk?(ask.id)
    }
}

private struct PawAskCountdownBar: View {
    let createdAt: Date
    let expiresAt: Date
    let totalTimeout: Double
    let tint: Color

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { context in
            let total = max(1, totalTimeout > 0 ? totalTimeout : expiresAt.timeIntervalSince(createdAt))
            let remaining = max(0, expiresAt.timeIntervalSince(context.date))
            let fraction = min(1, remaining / total)
            let barTint = fraction < 0.2 ? PawTheme.danger : tint.opacity(0.82)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(PawTheme.well.opacity(0.85))
                    Capsule()
                        .fill(barTint)
                        .frame(width: max(0, geo.size.width * fraction))
                        .animation(.linear(duration: 0.25), value: fraction)
                }
            }
            .frame(height: 2.5)
        }
    }
}

// MARK: - Mode 3: IME Hint / Suggestion Pill

// A switch briefly borrows the pet's thought cloud. The same preview appears
// in the editor and on the desktop, where the two puffs track the pet's ear.
struct PawInputThought: View {
    let badge: String
    let name: String?
    var tailOffset: CGFloat = -18
    var direction: PawTailDirection = .down
    var sideY: CGFloat?
    var maxWidth: CGFloat = 188

    var body: some View {
        let english = badge == "En"
        return PawThoughtBubble(tailOffset: tailOffset, direction: direction,
                                sideY: sideY, disclosure: name == nil ? 0 : 1) {
            HStack(spacing: 6) {
                Text(verbatim: badge)
                    .font(.system(size: name == nil ? 15 : 12, weight: .bold, design: .rounded))
                    .foregroundStyle(english ? PawTheme.accent : PawTheme.mint)
                    .lineLimit(1).minimumScaleFactor(0.72).layoutPriority(1)
                    .padding(.horizontal, name == nil ? 0 : 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(name == nil ? .clear : (english ? PawTheme.accentSoft : PawTheme.mintSoft)))
                if let name {
                    Text(verbatim: name)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(PawTheme.ink)
                        .lineLimit(1).truncationMode(.middle)
                }
            }
            .padding(.horizontal, name == nil ? 8 : 10)
            .frame(minWidth: PawThoughtMetrics.width,
                   maxWidth: name == nil ? PawThoughtMetrics.width : maxWidth)
            .frame(height: name == nil ? PawThoughtMetrics.height : 34)
            .offset(y: name == nil ? 1 : 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("已切换到\(name ?? badge)"))
        .allowsHitTesting(false)
    }
}

private struct PawIMEHintView: View {
    let hint: PawIMEHint
    @ObservedObject var model: PawOverlayModel

    var body: some View {
        if model.showsInputThought, let badge = hint.badge {
            PawInputThought(badge: badge, name: hint.text.flatMap { $0.isEmpty ? nil : $0 },
                            tailOffset: model.tailOffset, direction: model.tailDirection, sideY: model.thoughtSideY)
        } else if hint.suggestions.isEmpty {
            compactLanguagePill
        } else {
            interactiveSuggestionPill
        }
    }

    private var badgeTint: (fg: Color, bg: Color) {
        let b = (hint.badge ?? hint.language ?? "").lowercased()
        if b.contains("en") || b == "a" || b == "abc" {
            return (PawTheme.accent, PawTheme.accentSoft)
        }
        return (PawTheme.mint, PawTheme.mintSoft)
    }

    private var compactLanguagePill: some View {
        let colors = badgeTint

        return PawStorybookBubble(
            cornerRadius: 13,
            tailOffset: model.tailOffset,
            tailDirection: model.tailDirection
        ) {
            HStack(spacing: 6) {
                if let badge = hint.badge, !badge.isEmpty {
                    Text(badge)
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(colors.fg)
                        .lineLimit(1)
                        .layoutPriority(1)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(colors.bg))
                } else {
                    Image(systemName: PawMood.ime.symbol)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(colors.fg)
                }

                if let text = hint.text, !text.isEmpty {
                    Text(text)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(PawTheme.ink)
                        .lineLimit(1)
                } else if let lang = hint.language, !lang.isEmpty, hint.badge == nil {
                    Text(lang)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(PawTheme.ink)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(maxWidth: model.cardWidth, alignment: .leading)
        }
    }

    private var interactiveSuggestionPill: some View {
        let colors = badgeTint

        return PawStorybookBubble(
            cornerRadius: 14,
            tailOffset: model.tailOffset,
            tailDirection: model.tailDirection
        ) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    if let badge = hint.badge, !badge.isEmpty {
                        Text(badge)
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(colors.fg)
                            .lineLimit(1)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(colors.bg))
                    } else {
                        Image(systemName: PawMood.ime.symbol)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(colors.fg)
                    }

                    Text(hint.source)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(PawTheme.muted)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(hint.source)

                    Spacer(minLength: 4)

                    Label(hint.copyOnPick ? "点选复制" : "点选回复", systemImage: hint.copyOnPick ? "doc.on.doc" : "arrowshape.turn.up.left")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(PawTheme.muted)
                        .fixedSize()
                    PawDismissButton {
                        guard model.mode == .ime(hint) else { return }
                        model.onDismissIME?()
                    }
                }

                PawCardBody(limit: max(72, model.cardHeight - 46)) {
                    VStack(alignment: .leading, spacing: 7) {
                        if let text = hint.text, !text.isEmpty {
                            Text(text)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(PawTheme.ink)
                        }
                        PawChoiceList(choices: hint.suggestions, compact: true) {
                            model.pick($0, in: hint)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8.5)
            .frame(width: model.cardWidth, alignment: .leading)
        }
    }
}

// MARK: - Mode 4A: Expressive Speech Bubble

private struct PawSpeechBubbleView: View {
    let bubble: PawBubbleItem
    @ObservedObject var model: PawOverlayModel

    private var hasEyebrow: Bool {
        let hasTitle = !(bubble.title?.isEmpty ?? true)
        let hasSource = !bubble.source.isEmpty
        return hasTitle || hasSource
    }

    var body: some View {
        let moodStyle = PawMoodStyle.forMood(bubble.mood)

        PawStorybookBubble(
            cornerRadius: 16,
            tailOffset: model.tailOffset,
            tailDirection: model.tailDirection
        ) {
            VStack(alignment: .leading, spacing: 6) {
                if hasEyebrow {
                    HStack(spacing: 5) {
                        if moodStyle.shouldPulse {
                            PawPulseDot(color: moodStyle.tint, active: true, size: 6)
                        } else {
                            Image(systemName: bubble.mood.symbol)
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(moodStyle.tint)
                        }

                        if !bubble.source.isEmpty {
                            Text(bubble.source)
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(PawTheme.muted)
                                .lineLimit(1)
                        }

                        if let title = bubble.title, !title.isEmpty, title != bubble.source {
                            if !bubble.source.isEmpty {
                                Text("·")
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundStyle(PawTheme.subtle)
                            }
                            Text(title)
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(moodStyle.tint)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }

                    Text(bubble.text)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(PawTheme.ink)
                        .lineSpacing(2)
                        .lineLimit(4)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    HStack(alignment: .top, spacing: 7) {
                        PawMoodBadgeIcon(mood: bubble.mood, compact: true)
                            .padding(.top, 1)
                        Text(bubble.text)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(PawTheme.ink)
                            .lineSpacing(2)
                            .lineLimit(4)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if let subtitle = bubble.subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundStyle(PawTheme.muted)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let progress = bubble.progress, progress.isFinite {
                    HStack(spacing: 7) {
                        PawSlimProgressBar(progress: progress, tint: moodStyle.tint)
                        Text("\(Int(round(min(max(progress, 0), 1) * 100)))%")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(PawTheme.muted)
                    }
                    .padding(.top, 1)
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 10)
            .frame(maxWidth: min(272, model.cardWidth), alignment: .leading)
        }
    }
}

// MARK: - Mode 4B: Ambient Agent Status Pill

private struct PawAmbientStatusPillView: View {
    let statuses: [PawAgentStatus]
    @ObservedObject var model: PawOverlayModel

    var body: some View {
        if let primary = model.primaryStatus {
            let task = model.desktopTask(for: primary.source)
            let name = task?.displayName ?? model.localTaskName?(primary.source) ?? primary.source
            let mood = primary.state.mood
            let style = PawMoodStyle.forMood(mood)

            PawStorybookBubble(
                cornerRadius: 13,
                tailOffset: model.tailOffset,
                tailDirection: model.tailDirection
            ) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        if style.shouldPulse {
                            PawPulseDot(color: style.tint, active: true, size: 6.5)
                        } else {
                            Image(systemName: mood.symbol)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(style.tint)
                        }

                        if !name.isEmpty {
                            Text(verbatim: name)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(PawTheme.muted)
                                .lineLimit(1)
                        }

                        Text(primary.label)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(PawTheme.ink)
                            .lineLimit(2)
                            .truncationMode(.tail)
                            .layoutPriority(1)

                        if let progress = primary.progress, progress.isFinite {
                            Text(min(1, max(0, progress)), format: .percent.precision(.fractionLength(0)))
                                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                .foregroundStyle(PawTheme.ink)
                                .fixedSize()
                                .accessibilityHidden(true)
                        }

                        if statuses.count > 1 {
                            Text("+\(statuses.count - 1)")
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .foregroundStyle(PawTheme.muted)
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(PawTheme.well))
                        }
                    }

                    if let progress = primary.progress {
                        PawSlimProgressBar(progress: progress, tint: style.tint, height: 2.5)
                    }
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .frame(maxWidth: min(264, model.cardWidth), alignment: .leading)
            }
        }
    }
}

// MARK: - Root SwiftUI Overlay Content

struct PawOverlayContentView: View {
    @ObservedObject var model: PawOverlayModel

    private func feedback(_ text: String, status: PawAgentRunState? = nil, receipt: PawTaskReceipt.State? = nil) -> some View {
        PawThoughtBubble(tailOffset: model.tailOffset, direction: model.tailDirection, sideY: model.thoughtSideY) {
            PawThoughtGlyph(status: status, receipt: receipt)
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .frame(width: PawThoughtMetrics.width, height: PawThoughtMetrics.height)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(text)
        }
    }

    var body: some View {
        Group {
            switch model.mode {
            case .quickCommand:
                PawQuickCommandView(model: model, session: model.commandSession)
                    .id(model.commandSession)
            case .listen(let receivers):
                if model.showsTaskCard {
                    PawTaskCard(receivers: receivers, model: model)
                } else {
                    PawInviteView(receivers: receivers, model: model)
                }
            case .ask(let ask):
                PawAskCardView(ask: ask, model: model)
                    .id("ask-\(ask.id)-\(ask.createdAt.timeIntervalSinceReferenceDate)")
            case .ime(let hint):
                PawIMEHintView(hint: hint, model: model)
                    .id("ime-\(hint.id)-\(hint.createdAt.timeIntervalSinceReferenceDate)")
            case .bubble(let bubble):
                PawSpeechBubbleView(bubble: bubble, model: model)
                    .id("bubble-\(bubble.id)")
            case .status(let statuses):
                if model.showsTaskCard {
                    PawTaskCard(receivers: [], model: model)
                } else if model.showsFinishedThought, let done = statuses.primaryStatus {
                    let name = model.localTaskName?(done.source) ?? "Codex"
                    PawThoughtBubble(tailOffset: model.tailOffset, direction: model.tailDirection, sideY: model.thoughtSideY) {
                        PawCodexGlance(id: done.id, title: name, status: .success)
                            .accessibilityLabel(name + "，" + done.label)
                    }
                } else {
                    PawAmbientStatusPillView(statuses: statuses, model: model)
                }
            case .receipt(let receipt):
                feedback(receipt.text, receipt: receipt.state)
            case .none:
                EmptyView()
            }
        }
        .padding(.leading, PawOverlayLayoutMetrics.shadowHorizontalPad)
        .padding(.trailing, PawOverlayLayoutMetrics.shadowHorizontalPad)
        .padding(.top, PawOverlayLayoutMetrics.shadowTopPad)
        .padding(.bottom, PawOverlayLayoutMetrics.shadowBottomPad)
        .fixedSize()
        .coordinateSpace(name: "pawPanel")
        .onPreferenceChange(PawTaskButtonBounds.self) { model.taskButtons = $0 }
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear {
                        model.onMeasuredSizeChanged?(geo.size)
                    }
                    .onChange(of: geo.size) { _, newSize in
                        model.onMeasuredSizeChanged?(newSize)
                    }
            }
        )
    }
}

// MARK: - Custom Non-Intrusive Floating Panel

final class PawOverlayPanel: NSPanel {
    var allowKeyFocus: Bool = false
    var onEscape: (() -> Void)?
    var onKey: ((NSEvent) -> Bool)?

    override var canBecomeKey: Bool { allowKeyFocus }
    override var canBecomeMain: Bool { false }

    /// Candidate confirmation and cancellation belong to the text input
    /// client. Some IMEs clear the marked range during the same key event.
    private var beganWithMarkedText = false
    private(set) var dispatchedEvent: NSEvent?
    private(set) var modifiedClick = false
    var isComposing: Bool {
        beganWithMarkedText || (firstResponder as? NSTextView)?.hasMarkedText() == true
    }

    override func sendEvent(_ event: NSEvent) {
        let previous = beganWithMarkedText
        let previousEvent = dispatchedEvent
        dispatchedEvent = event
        if event.type == .keyDown { beganWithMarkedText = isComposing }
        if event.type == .leftMouseDown {
            modifiedClick = isComposing || !event.modifierFlags.intersection([.option, .command, .control, .shift]).isEmpty
        }
        defer {
            beganWithMarkedText = previous
            dispatchedEvent = previousEvent
            if event.type == .leftMouseUp { modifiedClick = false }
        }
        super.sendEvent(event)
    }

    override func cancelOperation(_ sender: Any?) {
        if !isComposing { onEscape?() }
    }

    // A menu-bar application has no Edit menu. Route editing commands to
    // this panel's active field only, leaving the IME in charge of marked text.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if allowKeyFocus, !isComposing, let editor = firstResponder as? NSTextView {
            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            let key = event.charactersIgnoringModifiers?.lowercased()
            if flags == .command {
                switch key {
                case "a": editor.selectAll(nil)
                case "c": editor.copy(nil)
                case "x": editor.cut(nil)
                case "v": editor.paste(nil)
                case "z": editor.undoManager?.undo()
                default: return super.performKeyEquivalent(with: event)
                }
                return true
            }
            if flags == [.command, .shift], key == "z" {
                editor.undoManager?.redo()
                return true
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if onKey?(event) == true { return }
        if event.keyCode == 53 && !isComposing {
            onEscape?()
            return
        }
        super.keyDown(with: event)
    }
}

// MARK: - Embodied Pet Overlay Controller

@MainActor
final class PawPetOverlayController {
    private static let defaultLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.cursorWindow)) - 1)

    var onResolveAsk: ((String, String?, String?, String?) -> Bool)?
    var onDismissAsk: ((String) -> Void)?
    var onPickIME: ((String, PawAskAction) -> Void)?
    var onDismissIME: (() -> Void)?
    var onDismissPluginStatus: ((PawAgentStatus) -> Void)?
    var onSubmitQuickCommand: ((String) -> Bool)?
    var onComposeCommand: ((String) -> Void)?
    var onUnsentTaskDraft: ((String, String) -> Void)?
    var desktopTaskURL: ((String) -> URL?)? {
        get { model.desktopTaskURL }
        set { model.desktopTaskURL = newValue }
    }
    var localTaskName: ((String) -> String?)? {
        get { model.localTaskName }
        set { model.localTaskName = newValue }
    }

    private let model = PawOverlayModel()
    private let hostingView: NSHostingView<PawOverlayContentView>
    private let panel: PawOverlayPanel

    private var needsRemeasure: Bool = true
    private var measuredPanelSize: CGSize = .zero
    private var reportedPanelSize: CGSize = .zero
    private var currentVisualOrigin: CGPoint?
    private var fittedCrown: CGPoint?
    private var lastAnchorTime: CFTimeInterval?
    private var hasSnappedForCurrentVisibility: Bool = false
    private var pinnedAnchor: Anchor?
    private var replyHold: ReplyHold?
    private var composingReceiverID: String?
    private var presentedScreen: CGRect?
    private var compactHeight: CGFloat?
    private var recipient: String?
    private var recipientDeadline: Date?
    private var hiddenInvitations = Set<String>()
    private var desktopTasks: [PawCommandReceiver] { model.desktopTasks }
    private var desktopDrafts: [String: String] = [:]
    private var requestCommandFocus = false
    private var lastChoiceTime = -Double.infinity
    private var allowsReplies = true
    private var receiptExpiry: DispatchWorkItem?

    private struct Anchor {
        let point: CGPoint
        let scale: CGFloat
        let screen: CGRect
        var cursorGuard: CGRect?
    }

    /// Hold only the pet's position across a brief agent round trip. The
    /// receipt and progress remain passive, including their transparent edges.
    private struct ReplyHold {
        let source: String
        let taskID: String
        var until: CFTimeInterval
    }

    private static let minContentWidth: CGFloat = PawOverlayLayoutMetrics.shadowHorizontalPad * 2 + 24
    private static let minContentHeight: CGFloat = PawOverlayLayoutMetrics.shadowTopPad + PawOverlayLayoutMetrics.shadowBottomPad + 20

    init() {
        let rootView = PawOverlayContentView(model: model)
        hostingView = NSHostingView(rootView: rootView)
        hostingView.sizingOptions = [.intrinsicContentSize]
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor

        panel = PawOverlayPanel(
            contentRect: NSRect(x: 0, y: 0, width: 220, height: 80),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.contentView = hostingView
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.animationBehavior = .none
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = true
        panel.level = Self.defaultLevel
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        panel.onEscape = { [weak self] in
            self?.handleEscape()
        }

        wireModelCallbacks()
    }

    var usesThoughtCloud: Bool {
        model.showsTaskCard || model.showsFinishedThought || model.showsInputThought ||
            (model.mode == .quickCommand && model.commandTaskID != nil)
    }

    var isInteractiveVisible: Bool {
        panel.isVisible && model.isInteractive
    }

    var isHoldingPosition: Bool {
        panel.isVisible && ((model.isInteractive && (!model.showsTaskCard || pinnedAnchor != nil)) || hasReplyHold)
    }

    private var hasReplyHold: Bool {
        guard pinnedAnchor != nil, let hold = replyHold, hold.until > CACurrentMediaTime(),
              let status = model.primaryStatus, status.id == hold.taskID,
              status.expiresAt.map({ $0 > Date() }) ?? true else { return false }
        return status.state == .working || status.state == .waiting || status.state == .thinking
    }

    private func beginReplyHold(source: String) {
        guard allowsReplies, pinnedAnchor != nil, panel.isVisible,
              let task = model.activeStatuses.singleTask(for: source) else { return }
        replyHold = ReplyHold(source: source, taskID: task.id, until: CACurrentMediaTime() + 6)
    }

    private func continueReplyHold() -> Bool {
        guard allowsReplies, hasReplyHold, let hold = replyHold,
              model.activeStatuses.singleTask(for: hold.source)?.id == hold.taskID else { return false }
        switch model.mode {
        case .status, .receipt:
            return true
        case .bubble(let item):
            return item.anchor == .pet && item.progress != nil &&
                item.source.localizedCaseInsensitiveCompare(hold.source) == .orderedSame
        case .listen(let receivers):
            guard receivers.first?.source.localizedCaseInsensitiveCompare(hold.source) == .orderedSame
            else { return false }
            // A new button must not appear under the mouse after a passive
            // card. Keep the same pet, but recheck the pointer and IME.
            pinnedAnchor?.cursorGuard = pointerGuard
            replyHold = nil
            return true
        default:
            return false
        }
    }

    var isInteractive: Bool { model.isInteractive }
    var isEditing: Bool { panel.isKeyWindow && model.needsKeyFocus }
    var commandIsOpen: Bool { model.quickCommandOpen }
    var visibleReceivers: [PawCommandReceiver] {
        guard case .listen(let visible) = model.mode else { return [] }
        return visible
    }

    func contains(_ point: CGPoint) -> Bool {
        guard isInteractiveVisible, panel.frame.contains(point) else { return false }
        guard model.showsTaskCard else { return true }
        let local = CGPoint(x: point.x - panel.frame.minX, y: panel.frame.maxY - point.y)
        return model.taskButtons.contains { id, frame in
            guard frame.contains(local) else { return false }
            guard !model.tasksExpanded else { return true }
            if id == "disclosure" {
                let side: CGFloat = model.tailOffset > 0 ? -1 : 1
                return PawThoughtTarget(badgeSide: model.receivers.isEmpty && model.appUpdates.count > 1 ? side : 0)
                    .path(in: frame).contains(local)
            }
            return Path(ellipseIn: frame).contains(local)
        }
    }

    // Marked text may still be held by the IME and absent from the binding.
    private var editorHasText: Bool {
        panel.isComposing || (panel.firstResponder as? NSTextView)?.string.isEmpty == false
    }

    func setCommandRecipient(_ name: String?, expiresAt: Date? = nil) {
        recipient = name
        recipientDeadline = expiresAt
        // A draft belongs to the receiver that was shown at the time of
        // opening, even if another agent connects before the user sends it.
        if commandIsOpen && model.commandRecipient != name && !model.commandUnavailable {
            if model.quickCommandText.isEmpty && !editorHasText {
                closeQuickCommand()
                return
            }
            model.commandUnavailable = true
            needsRemeasure = true
        }
    }

    func sync(
        bubble: PawBubbleItem?,
        statuses: [PawAgentStatus],
        ask: PawAskRequest?,
        imeHint: PawIMEHint?,
        receivers: [PawCommandReceiver] = [],
        allowsReplies: Bool = true,
        allowsCodexTasks: Bool = true,
        quiet: Bool = false,
        askOutcome: (String) -> String? = { _ in nil }
    ) {
        let previousMode = model.mode
        // Focus and hiding only suspend the UI. Keep matching the live task
        // IDs while quiet so an ending task returns its draft exactly once.
        let keepTasks = allowsReplies && allowsCodexTasks
        self.allowsReplies = allowsReplies && !quiet
        // The input method may still own the last syllable. Preserve only
        // this panel's active editor as plain draft text before it resigns.
        if allowsReplies, isEditing, let editor = panel.firstResponder as? NSTextView,
           editor.hasMarkedText() {
            switch previousMode {
            case .quickCommand where keepTasks && !requestCommandFocus:
                if let id = model.commandTaskID, quiet || !receivers.contains(where: { $0.id == id }) {
                    model.quickCommandText = editor.string
                }
            case .ask(let question) where (quiet || ask != question) && (allowsCodexTasks || question.desktopTask != true):
                model.askReplyText = editor.string
            default: break
            }
        }
        if model.quiet != quiet { model.quiet = quiet }
        if quiet && model.editingAsk { model.editingAsk = false }
        if !self.allowsReplies || (!keepTasks && model.commandTaskID != nil) {
            replyHold = nil
            recipient = nil
            recipientDeadline = nil
            closeQuickCommand(keepingDraft: keepTasks)
        }
        if !keepTasks { desktopDrafts.removeAll() }
        let ask = allowsReplies && (allowsCodexTasks || ask?.desktopTask != true) ? ask : nil
        if case .ask(let previous) = previousMode, previous != ask,
           askOutcome(previous.id) == "answered" {
            beginReplyHold(source: previous.source)
        }
        let active = allowsReplies ? receivers.filter {
            $0.expiresAt > Date() && (allowsCodexTasks || !$0.isDesktopTask)
        } : []
        let previousTasks = desktopTasks
        let nextTasks = active.filter(\.isDesktopTask)
        if previousTasks != nextTasks { model.desktopTasks = nextTasks }
        if let id = model.failedTaskLink, !desktopTasks.contains(where: { $0.id == id }) {
            model.failedTaskLink = nil
        }
        // A late title, model switch or delivery upgrade changes presentation
        // only. Drafts and routing stay bound to this exact turn and source.
        func isLive(_ task: PawCommandReceiver) -> Bool {
            desktopTasks.contains { $0.id == task.id && $0.source == task.source }
        }
        if model.tasksExpanded {
            let keepsDesktop = self.allowsReplies && previousTasks.contains(where: isLive)
            let keepsPlugin = !quiet && model.activeStatuses.contains { old in
                old.pluginID != nil && statuses.contains { $0.pluginID == old.pluginID && $0.id == old.id }
            }
            if !keepsDesktop && !keepsPlugin { model.tasksExpanded = false }
        }
        for task in previousTasks where !isLive(task) {
            guard let text = desktopDrafts.removeValue(forKey: task.id),
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            onUnsentTaskDraft?(task.source, text)
        }
        if let id = model.commandTaskID {
            if let task = desktopTasks.first(where: { $0.id == id && $0.source == model.commandRecipient }) {
                if model.commandTask != task { model.commandTask = task }
            } else {
                setCommandRecipient(nil)
            }
        }
        hiddenInvitations.formIntersection(active.map(\.id))
        let offers = active.filter { !hiddenInvitations.contains($0.id) }
        if !self.allowsReplies || ask != nil || imeHint != nil || offers.contains(where: { !$0.isDesktopTask }) ||
            model.activeBubble != bubble || model.activeStatuses != statuses {
            clearReceipt()
        }
        if model.receivers != offers { model.receivers = offers }
        if model.activeBubble != bubble {
            model.activeBubble = bubble
        }
        if model.activeStatuses != statuses {
            model.activeStatuses = statuses
            if model.showsTaskCard { needsRemeasure = true }
        }
        let clearReply = !allowsReplies || (!allowsCodexTasks && model.displayedAsk?.desktopTask == true)
        if model.pendingAsk != ask || (clearReply && model.heldAsk != nil) {
            if clearReply {
                model.heldAsk = nil
            } else if model.heldAsk == nil, let previous = model.pendingAsk, previous.allowInput,
                      !model.askReplyText.isEmpty || (model.editingAsk && editorHasText),
                      let outcome = askOutcome(previous.id), outcome == "timeout" || outcome == "cancelled" {
                model.heldAsk = previous
            }
            if model.heldAsk == nil {
                model.editingAsk = false
                model.askReplyText = ""
            }
            model.pendingAsk = ask
            needsRemeasure = true
        }
        if model.activeIMEHint != imeHint {
            model.activeIMEHint = imeHint
        }

        if previousMode != model.mode {
            needsRemeasure = true
            if model.isInteractive || pinnedAnchor != nil {
                // Preserve the anchor when a title or receipt arrives.
                let sameTask: Bool
                if case .listen(let previous) = previousMode, model.showsTaskCard,
                   let lead = previous.first, let next = offers.first {
                    sameTask = lead.id == next.id && lead.source == next.source
                } else {
                    sameTask = false
                }
                if !sameTask && !continueReplyHold() { releaseAnchor() }
            } else if case .bubble(let previous) = previousMode, case .bubble(let next) = model.mode,
                      previous.anchor != next.anchor {
                releaseAnchor()
            }
            updatePanelInteractionState()
            if model.mode == .none {
                hidePanel()
            } else if previousMode == .none || model.isInteractive {
                hasSnappedForCurrentVisibility = false
            }
        }
    }

    func toggleQuickCommand(receiverID: String? = nil) {
        if model.quickCommandOpen {
            closeQuickCommand()
        } else {
            guard allowsReplies else { return }
            clearReceipt()
            // The first offer owns the current anchor. Choosing another
            // recipient must place its editor beside that task's own pet.
            if case .listen(let current) = model.mode, let lead = current.first,
               lead.source == recipient, lead.expiresAt == recipientDeadline,
               receiverID == nil || lead.id == receiverID {
                composingReceiverID = lead.id
            }
            if composingReceiverID == nil { releaseAnchor() }
            requestCommandFocus = true
            model.editingAsk = false
            model.commandSession &+= 1
            model.commandRecipient = recipient
            model.commandDeadline = recipientDeadline
            model.commandTask = desktopTasks.first {
                $0.id == (receiverID ?? composingReceiverID) && $0.source == recipient
            }
            model.quickCommandText = model.commandTaskID.flatMap { desktopDrafts.removeValue(forKey: $0) } ?? ""
            model.queueFailed = false
            model.commandUnavailable = recipient == nil
            model.quickCommandOpen = true
            needsRemeasure = true
            updatePanelInteractionState()
        }
    }

    func closeQuickCommand(keepingDraft: Bool = true) {
        guard model.quickCommandOpen else { return }
        if keepingDraft, let id = model.commandTaskID,
           !model.quickCommandText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if !model.commandUnavailable, desktopTasks.contains(where: { $0.id == id }) {
                desktopDrafts[id] = model.quickCommandText
            } else if let source = model.commandRecipient {
                onUnsentTaskDraft?(source, model.quickCommandText)
            }
        }
        requestCommandFocus = false
        model.quickCommandOpen = false
        model.quickCommandText = ""
        model.commandTask = nil
        model.queueFailed = false
        model.commandRecipient = nil
        model.commandDeadline = nil
        let returningToInvitation: Bool
        if case .listen(let current) = model.mode {
            returningToInvitation = current.first?.id == composingReceiverID
        } else {
            returningToInvitation = false
        }
        composingReceiverID = nil
        if !returningToInvitation && !continueReplyHold() { releaseAnchor() }
        needsRemeasure = true
        updatePanelInteractionState()
        if model.mode == .none {
            hidePanel()
        }
    }

    func updateAnchor(
        petPoint: CGPoint,
        petScale: Double,
        screen: CGRect,
        avoidRects: [CGRect],
        isTyping: Bool,
        hidden: Bool,
        caretRect: CGRect? = nil,
        crownOffset: CGPoint? = nil
    ) {
        let shouldShow = !hidden && model.mode != .none
        guard shouldShow else {
            hidePanel()
            return
        }

        // Keep candidate windows above the card, including in our own fields
        // and when input-source hints are enabled without key-count tracking.
        let underCandidates = isTyping || model.needsKeyFocus || model.activeIMEHint != nil
        let targetLevel: NSWindow.Level = underCandidates ? .normal : Self.defaultLevel
        if panel.level != targetLevel {
            panel.level = targetLevel
        }

        let thought = usesThoughtCloud
        if !thought {
            fittedCrown = nil
        } else if pinnedAnchor == nil || fittedCrown == nil {
            // Stabilize the small breathing / blink differences in the atlas.
            // Movement of the pet itself remains synchronous with its sprite.
            let raw = crownOffset ?? CGPoint(x: 0, y: 55)
            let target = CGPoint(x: raw.x * petScale, y: max(3, raw.y * petScale) + 2)
            if let old = fittedCrown, presentedScreen == screen, let lastAnchorTime,
               !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                let amount = 1 - exp(-min(0.1, CACurrentMediaTime() - lastAnchorTime) * 24)
                if hypot(old.x - target.x, old.y - target.y) > 1.1 {
                    fittedCrown = CGPoint(x: old.x + (target.x - old.x) * amount,
                                          y: old.y + (target.y - old.y) * amount)
                }
            } else {
                fittedCrown = target
            }
        }
        let anchor = anchor(for: petPoint, scale: petScale, screen: screen, caret: caretRect)
        let crown = fittedCrown.map { CGPoint(x: anchor.point.x + $0.x, y: anchor.point.y + $0.y) }
        let width = min(316, max(200, floor(anchor.screen.width - 32)))
        let height = min(compactHeight ?? 420, max(160, floor(anchor.screen.height - 48)))
        if model.cardWidth != width || model.cardHeight != height {
            model.cardWidth = width
            model.cardHeight = height
            needsRemeasure = true
        }
        remeasureFittingSize()
        guard hasValidMeasuredSize(measuredPanelSize) else {
            // Wait a frame for SwiftUI to commit the newly shown view before ordering front,
            // so we never flash a tiny empty clipped rectangle above the pet.
            hostingView.needsLayout = true
            hostingView.layoutSubtreeIfNeeded()
            return
        }

        let visualSize = CGSize(
            width: max(32, measuredPanelSize.width - PawOverlayLayoutMetrics.shadowHorizontalPad * 2),
            height: max(24, measuredPanelSize.height - PawOverlayLayoutMetrics.shadowTopPad - PawOverlayLayoutMetrics.shadowBottomPad)
        )

        var blocks = avoidRects
        if let caretRect { blocks.append(caretRect.insetBy(dx: -10, dy: -8)) }
        if let cursorGuard = anchor.cursorGuard { blocks.append(cursorGuard) }
        guard let placement = resolvePlacement(
            petPoint: anchor.point,
            petScale: anchor.scale,
            visualSize: visualSize,
            screen: anchor.screen,
            avoidRects: blocks,
            crown: crown
        ) else {
            // A document-wide editing line can split a small display in two.
            // Shorten the scrollable body first. If the IME occupies every
            // safe space, yield until it closes, keeping the reply in memory.
            if model.isInteractive, model.cardHeight > 160, visualSize.height > 175 {
                compactHeight = max(160, min(model.cardHeight - 48, floor(visualSize.height * 0.76)))
            }
            if panel.isVisible { panel.orderOut(nil) }
            return
        }

        if model.thoughtSideY != placement.sideY { model.thoughtSideY = placement.sideY }
        if model.tailDirection != placement.tailDirection {
            model.tailDirection = placement.tailDirection
        }

        let now = CACurrentMediaTime()
        let smoothedOrigin: CGPoint
        let travel = CGRect(origin: currentVisualOrigin ?? placement.visualOrigin, size: visualSize)
            .union(CGRect(origin: placement.visualOrigin, size: visualSize))
        let canGlide = hasSnappedForCurrentVisibility && pinnedAnchor == nil && !model.isInteractive && !thought &&
            presentedScreen == anchor.screen && anchor.screen.contains(travel) &&
            !blocks.contains(where: travel.intersects) &&
            !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if !canGlide || currentVisualOrigin == nil {
            smoothedOrigin = placement.visualOrigin
            hasSnappedForCurrentVisibility = true
        } else {
            let current = currentVisualOrigin!
            let dt = min(0.05, max(1.0 / 240.0, now - (lastAnchorTime ?? now)))
            let factor = CGFloat(1.0 - exp(-dt * 18.0))
            let dx = placement.visualOrigin.x - current.x
            let dy = placement.visualOrigin.y - current.y
            if hypot(dx, dy) < 0.25 {
                smoothedOrigin = placement.visualOrigin
            } else {
                smoothedOrigin = CGPoint(
                    x: current.x + dx * factor,
                    y: current.y + dy * factor
                )
            }
        }
        currentVisualOrigin = smoothedOrigin
        lastAnchorTime = now
        presentedScreen = anchor.screen

        // Keep speech tail pointing accurately at pet's head even when clamped or gliding.
        let maxTailOffset = max(0, visualSize.width / 2 - (thought ? 0 : 22))
        let rawTailOffset = (crown ?? anchor.point).x - (smoothedOrigin.x + visualSize.width / 2)
        let clampedTailOffset = min(max(rawTailOffset, -maxTailOffset), maxTailOffset)
        if abs(clampedTailOffset - model.tailOffset) > 0.5 {
            model.tailOffset = clampedTailOffset
        }

        let panelOrigin = CGPoint(
            x: round(smoothedOrigin.x - PawOverlayLayoutMetrics.shadowHorizontalPad),
            y: round(smoothedOrigin.y - PawOverlayLayoutMetrics.shadowBottomPad)
        )
        let targetFrame = NSRect(origin: panelOrigin, size: measuredPanelSize)
        if panel.frame.size != targetFrame.size {
            panel.setFrame(targetFrame, display: true)
            hostingView.needsLayout = true
            hostingView.layoutSubtreeIfNeeded()
            hostingView.needsDisplay = true
        } else if panel.frame.origin != targetFrame.origin {
            panel.setFrameOrigin(targetFrame.origin)
        }

        if !panel.isVisible {
            panel.orderFrontRegardless()
        }
        if model.showsTaskCard { updateTaskHitTesting(at: NSEvent.mouseLocation) }
        if requestCommandFocus && commandIsOpen {
            requestCommandFocus = false
            panel.makeKey()
        }
    }

    // MARK: - Private Helpers

    private var pointerGuard: CGRect {
        CGRect(origin: NSEvent.mouseLocation, size: .zero).insetBy(dx: -14, dy: -14)
    }

    private func anchor(for pet: CGPoint, scale: CGFloat, screen: CGRect, caret: CGRect?) -> Anchor {
        let pointer = NSEvent.mouseLocation
        if model.showsTaskCard, !model.tasksExpanded,
           !panel.isVisible || !panel.frame.insetBy(dx: -14, dy: -12).contains(pointer) {
            // Let the pet roam until the user approaches its controls.
            pinnedAnchor = nil
            replyHold = nil
            return Anchor(point: pet, scale: scale, screen: screen, cursorGuard: nil)
        }
        if let pinnedAnchor {
            if (model.isInteractive || hasReplyHold) && (pinnedAnchor.screen == screen ||
                NSScreen.screens.contains(where: { $0.visibleFrame == pinnedAnchor.screen })) {
                return pinnedAnchor
            }
            releaseAnchor()
        }
        if model.isInteractive {
            // Pin the *initial* position, including a small exclusion around
            // the cursor. Walking towards a button must not move it away.
            let fixed = Anchor(point: pet, scale: scale, screen: screen,
                               cursorGuard: model.showsTaskCard ? nil : pointerGuard)
            pinnedAnchor = fixed
            return fixed
        }
        if case .bubble(let bubble) = model.mode {
            let point: CGPoint
            switch bubble.anchor {
            case .cursor: point = pointer
            case .corner: point = CGPoint(x: screen.maxX - 35, y: screen.minY + 30)
            case .caret:
                guard let caret, !caret.isNull else { fallthrough }
                point = CGPoint(x: caret.midX, y: caret.midY)
            case .pet: return Anchor(point: pet, scale: scale, screen: screen, cursorGuard: nil)
            }
            let display = screen.contains(point) ? screen :
                NSScreen.screens.first(where: { $0.frame.contains(point) })?.visibleFrame ?? screen
            return Anchor(point: point, scale: 0.2, screen: display, cursorGuard: nil)
        }
        return Anchor(point: pet, scale: scale, screen: screen, cursorGuard: nil)
    }

    private func wireModelCallbacks() {
        model.canSubmit = { [weak self] in
            guard let self, self.isInteractiveVisible, !self.panel.isComposing, !self.panel.modifiedClick else { return false }
            guard let event = self.panel.dispatchedEvent ?? NSApp.currentEvent else { return true }
            switch event.type {
            case .leftMouseDown, .leftMouseUp:
                guard event.clickCount == 1,
                      event.timestamp - self.lastChoiceTime > 0.28 else { return false }
            case .keyDown:
                guard !event.isARepeat else { return false }
            default: return true
            }
            return event.modifierFlags.intersection([.option, .command, .control, .shift]).isEmpty
        }
        model.onBeginReply = { [weak self] in
            guard let self, self.isInteractiveVisible, self.model.displayedAsk?.allowInput == true,
                  !self.commandIsOpen, self.model.canSubmit?() == true else { return }
            self.model.editingAsk = true
            self.updatePanelInteractionState()
            self.panel.makeKey()
        }
        model.onResolveAsk = { [weak self] id, actionId, actionLabel, text in
            guard let self, self.allowsReplies, self.model.heldAsk == nil,
                  let ask = self.model.pendingAsk, ask.id == id else { return }
            self.lastChoiceTime = ProcessInfo.processInfo.systemUptime
            let background = self.model.ambientMode
            // The hub publishes its new state synchronously during delivery.
            self.beginReplyHold(source: ask.source)
            let recipient = self.model.askName
            if self.onResolveAsk?(id, actionId, actionLabel, text) == true {
                self.showReceipt(.init(state: .delivered, text: "已回复 \(recipient)"), over: background)
            } else {
                self.replyHold = nil
            }
        }
        model.onDismissAsk = { [weak self] id in
            guard let self, !self.panel.isComposing, self.model.displayedAsk?.id == id else { return }
            self.lastChoiceTime = ProcessInfo.processInfo.systemUptime
            if self.model.heldAsk == nil {
                self.onDismissAsk?(id)
            } else {
                // Closing a local draft must never dismiss the new queue head.
                if let held = self.model.heldAsk, held.desktopTask == true,
                   !self.model.askReplyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    self.onUnsentTaskDraft?(held.source, self.model.askReplyText)
                }
                self.model.askReplyText = ""
                self.model.editingAsk = false
                self.model.heldAsk = nil
                self.releaseAnchor()
                self.updatePanelInteractionState()
                if self.model.mode == .none { self.hidePanel() }
            }
        }
        model.onPickIME = { [weak self] hintId, action in
            guard let self else { return }
            self.lastChoiceTime = ProcessInfo.processInfo.systemUptime
            self.onPickIME?(hintId, action)
        }
        model.onDismissIME = { [weak self] in
            guard let self else { return }
            self.onDismissIME?()
        }
        model.onDismissPluginStatus = { [weak self] item in
            guard let self, item.pluginID != nil, self.model.activeStatuses.contains(item) else { return }
            self.onDismissPluginStatus?(item)
        }
        model.onComposeCommand = { [weak self] id in
            self?.onComposeCommand?(id)
        }
        model.onHideInvitations = { [weak self] in
            guard let self, case .listen(let visible) = self.model.mode else { return }
            if self.model.showsTaskCard { self.model.tasksExpanded = false }
            self.hiddenInvitations.formUnion(visible.map(\.id))
            self.model.receivers.removeAll { self.hiddenInvitations.contains($0.id) }
            self.releaseAnchor()
            self.updatePanelInteractionState()
            if self.model.mode == .none { self.hidePanel() }
        }
        model.onSubmitQuickCommand = { [weak self] text in
            guard let self, self.allowsReplies, self.commandIsOpen, !self.model.commandUnavailable,
                  let recipient = self.recipient, recipient == self.model.commandRecipient else { return }
            // Capture the destination before the hub publishes its updated
            // receiver list. Desktop tasks accept more than one supplement.
            let session = self.model.commandSession
            let taskID = self.model.commandTaskID
            let receipt = self.model.commandTask?.sendingReceipt
            let background = self.model.ambientMode
            self.lastChoiceTime = ProcessInfo.processInfo.systemUptime
            let delivered = self.onSubmitQuickCommand?(text) == true
            guard self.commandIsOpen, self.model.commandSession == session else { return }
            if let taskID {
                if delivered {
                    self.closeQuickCommand(keepingDraft: false)
                    // A visible task row shows its live queue status. For a
                    // collapsed row give a short, explicitly local receipt.
                    if let receipt { self.showReceipt(receipt, over: background) }
                } else if !self.model.commandUnavailable, self.desktopTasks.contains(where: { $0.id == taskID }) {
                    self.model.queueFailed = true
                    self.needsRemeasure = true
                } else {
                    self.setCommandRecipient(nil)
                }
            } else if delivered {
                self.beginReplyHold(source: recipient)
                self.closeQuickCommand()
                self.showReceipt(.init(state: .delivered, text: "已传给 \(recipient)"), over: background)
            } else {
                self.model.commandUnavailable = true
                self.needsRemeasure = true
            }
        }
        model.onCloseQuickCommand = { [weak self] in
            guard self?.panel.isComposing == false else { return }
            self?.closeQuickCommand()
        }
        model.onMeasuredSizeChanged = { [weak self] size in
            guard let self else { return }
            self.reportedPanelSize = size
            if self.hasValidMeasuredSize(size) {
                self.applyMeasuredSize(size)
            }
        }
    }

    private func hasValidMeasuredSize(_ size: CGSize) -> Bool {
        size.width >= Self.minContentWidth && size.height >= Self.minContentHeight
    }

    private func applyMeasuredSize(_ raw: CGSize) {
        let nextSize = CGSize(width: ceil(raw.width), height: ceil(raw.height))
        let oldWidth = measuredPanelSize.width
        if abs(nextSize.width - measuredPanelSize.width) > 0.5 || abs(nextSize.height - measuredPanelSize.height) > 0.5 {
            if oldWidth > 0, let current = currentVisualOrigin {
                let deltaW = nextSize.width - oldWidth
                // Preserve the edge nearest the pet as a question shrinks to
                // a receipt or grows back into a text field.
                let deltaH = pinnedAnchor != nil && model.tailDirection == .up
                    ? nextSize.height - measuredPanelSize.height : 0
                currentVisualOrigin = CGPoint(x: current.x - deltaW / 2, y: current.y - deltaH)
            }
            measuredPanelSize = nextSize
        }
        needsRemeasure = false
    }

    private func handleEscape() {
        if model.quickCommandOpen {
            closeQuickCommand()
        } else if let ask = model.displayedAsk {
            model.onDismissAsk?(ask.id)
        } else if model.showsTaskCard && model.tasksExpanded {
            model.tasksExpanded = false
        }
    }

    private func updatePanelInteractionState() {
        updateTaskHitTesting(at: NSEvent.mouseLocation)
        let needsKey = model.needsKeyFocus
        if panel.allowKeyFocus != needsKey {
            panel.allowKeyFocus = needsKey
            if !needsKey && panel.isKeyWindow {
                panel.resignKey()
            }
        }
    }

    private func updateTaskHitTesting(at point: CGPoint) {
        let interactive = model.showsTaskCard ? contains(point) : model.isInteractive
        // A transparent panel may stop receiving SwiftUI hover exits as
        // soon as its hit region is left. Use the same test as the clicks.
        let paused = interactive && model.showsTaskCard && !model.tasksExpanded && model.receivers.count > 1
        if model.glancePaused != paused { model.glancePaused = paused }
        if panel.ignoresMouseEvents != !interactive {
            panel.ignoresMouseEvents = !interactive
        }
        if panel.acceptsMouseMovedEvents != interactive {
            panel.acceptsMouseMovedEvents = interactive
        }
    }

    // A local acknowledgement may briefly cover unchanged background progress.
    // A newly arrived question, message or progress update always takes priority.
    private func showReceipt(_ message: PawTaskReceipt, over background: PawOverlayMode) {
        guard allowsReplies, model.mode == .none || model.mode == background else { return }
        model.receipt = message
        needsRemeasure = true
        let expiry = DispatchWorkItem { [weak self] in
            guard let self, case .receipt = self.model.mode else { return }
            self.clearReceipt()
            self.needsRemeasure = true
            if self.model.mode == .none { self.hidePanel() }
        }
        receiptExpiry = expiry
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: expiry)
    }

    private func clearReceipt() {
        guard model.receipt != nil else { return }
        receiptExpiry?.cancel()
        receiptExpiry = nil
        model.receipt = nil
    }

    private func hidePanel() {
        clearReceipt()
        if panel.isKeyWindow {
            panel.resignKey()
        }
        if panel.isVisible {
            panel.orderOut(nil)
        }
        releaseAnchor()
    }

    private func releaseAnchor() {
        currentVisualOrigin = nil
        fittedCrown = nil
        pinnedAnchor = nil
        replyHold = nil
        presentedScreen = nil
        compactHeight = nil
        lastAnchorTime = nil
        hasSnappedForCurrentVisibility = false
        measuredPanelSize = .zero
        reportedPanelSize = .zero
        needsRemeasure = true
    }

    private func remeasureFittingSize() {
        guard needsRemeasure || !hasValidMeasuredSize(measuredPanelSize) else { return }
        hostingView.invalidateIntrinsicContentSize()
        hostingView.layoutSubtreeIfNeeded()
        let fitting = hostingView.fittingSize
        if hasValidMeasuredSize(fitting) {
            applyMeasuredSize(fitting)
        } else if hasValidMeasuredSize(reportedPanelSize) {
            applyMeasuredSize(reportedPanelSize)
        } else {
            needsRemeasure = true
        }
    }

    private struct Placement {
        let visualOrigin: CGPoint
        let tailDirection: PawTailDirection
        var sideY: CGFloat?
    }

    private func resolvePlacement(
        petPoint: CGPoint,
        petScale: Double,
        visualSize: CGSize,
        screen: CGRect,
        avoidRects: [CGRect],
        crown: CGPoint? = nil
    ) -> Placement? {
        let visible = screen.insetBy(dx: 2, dy: 4)
        let safe = visible.insetBy(dx: 12, dy: 12)
        guard safe.width >= visualSize.width, safe.height >= visualSize.height else { return nil }

        // Include the visible sprite even if there are no typing obstacles.
        // Merely clamping an "above" slot to the screen would cover its face.
        let petFrame = CGRect(
            x: petPoint.x - petScale * 58 - 8,
            y: petPoint.y - petScale * 64 - 10,
            width: petScale * 116 + 16,
            height: petScale * 138 + 20
        )
        let obstacles = avoidRects.filter { $0.intersects(screen) }.map {
            // A transparent shadow is still part of an interactive NSPanel's
            // hit area. Keep even that margin clear of the native candidates.
            $0.insetBy(dx: -PawOverlayLayoutMetrics.shadowHorizontalPad - 1,
                       dy: -PawOverlayLayoutMetrics.shadowBottomPad - 1)
        }
        func fits(_ rect: CGRect) -> Bool {
            safe.contains(rect) && !rect.intersects(petFrame) && !obstacles.contains(where: rect.intersects)
        }
        func placement(_ rect: CGRect) -> Placement {
            Placement(visualOrigin: rect.origin, tailDirection: rect.midY > petPoint.y ? .down : .up)
        }
        if let crown {
            // Prefer the sky just off one ear. At the menu bar, slide the
            // cloud beside the head and turn the two puffs towards the ear.
            let w = visualSize.width, h = visualSize.height
            let reach = PawThoughtMetrics.offset
            let room = safe.maxX - crown.x
            let sky = safe.maxY - crown.y
            let priorLeft = model.tailOffset > 0 && presentedScreen == screen
            // Reserve the same side for the entire animation, including the
            // wider list. A small hysteresis keeps walking pets from flipping.
            let full = min(model.cardWidth, 288)
            let reachNeeded = sky < 310 ? full + 48 * petScale + 4 : full / 2 + reach
            let preferLeft = room < min(safe.width / 2, reachNeeded) + (priorLeft ? 16 : 0)
            let sides: [CGFloat] = preferLeft ? [-1, 1] : [1, -1]
            func clear(_ slot: CGRect) -> Bool {
                // A fractional animation frame ending on the menu bar can
                // otherwise miss containment by one floating point ULP.
                safe.insetBy(dx: -0.001, dy: -0.001).contains(slot) && !obstacles.contains(where: slot.intersects)
            }
            func edge(_ side: CGFloat) -> CGFloat {
                let padding = max(16, 27 * petScale) + 11
                return side > 0 ? max(crown.x + padding, petPoint.x + 48 * petScale + 3)
                                : min(crown.x - padding, petPoint.x - 48 * petScale - 3) - w
            }
            // Move towards the adjacent free column before the panel grows
            // past the top edge. Its top then stays flush with the safe area.
            let t = min(1, max(0, (h - sky + 44) / 58))
            let turn = t * t * (3 - 2 * t)
            for side in sides {
                let x = min(safe.maxX - w, max(safe.minX, crown.x + side * reach - w / 2))
                guard (x + w / 2 - crown.x) * side >= 0 else { continue }
                let sideX = edge(side)
                let hasRoom = sideX >= safe.minX && sideX + w <= safe.maxX
                if !hasRoom && h > sky { continue }
                let slot = CGRect(x: hasRoom ? x + (sideX - x) * turn : x,
                                  y: min(crown.y, safe.maxY - h), width: w, height: h)
                if clear(slot) {
                    let puff = h - max(0, h - sky) - 1
                    return Placement(visualOrigin: slot.origin, tailDirection: .down,
                                     sideY: turn > 0 && hasRoom ? max(10, puff) : nil)
                }
            }
            for side in sides {
                let y = min(safe.maxY - h, max(safe.minY, crown.y - h + 20))
                let beside = CGRect(x: edge(side), y: y, width: w, height: h)
                if clear(beside) {
                    let puff = (beside.maxY - crown.y - 1).rounded()
                    return Placement(visualOrigin: beside.origin, tailDirection: .down,
                                     sideY: min(h - PawThoughtMetrics.trail - 7, max(10, puff)))
                }
            }
        }
        if pinnedAnchor != nil, presentedScreen == screen, let origin = currentVisualOrigin {
            let slot = CGRect(origin: origin, size: visualSize)
            if fits(slot) { return placement(slot) }
        }

        let x = min(safe.maxX - visualSize.width, max(safe.minX, petPoint.x - visualSize.width * 0.5))
        for y in [petFrame.maxY, petFrame.minY - visualSize.height] {
            let slot = CGRect(origin: CGPoint(x: x, y: y), size: visualSize)
            if fits(slot) { return placement(slot) }
        }

        // Use the same gap search as the typing companions for side slots,
        // narrow displays, and stacked candidate windows on either side.
        if let gap = Perch.choose(visible: visible, size: visualSize,
                                  obstacles: obstacles + [petFrame], near: petPoint, previous: nil) {
            return placement(gap)
        }
        // On very small displays keep the controls usable even if a portion
        // of the pet has to be behind the bubble. Never cover the editor.
        return Perch.choose(visible: visible, size: visualSize,
                            obstacles: obstacles, near: petPoint, previous: nil).map(placement)
    }
}
