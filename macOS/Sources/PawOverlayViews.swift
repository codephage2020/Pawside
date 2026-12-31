import AppKit
import QuartzCore
import SwiftUI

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
struct PawThoughtTarget: Shape {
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
        if receivers.isEmpty { return PawL10n.tr("应用动态", "App Activity") }
        if !updates.isEmpty { return PawL10n.tr("任务与应用动态", "Tasks & Activity") }
        return receivers.count == 1 ? "Codex" : PawL10n.tr("Codex · \(receivers.count) 个任务", "Codex · \(receivers.count) tasks")
    }

    // Give a newly pending decision the next slot immediately. Ordinary
    // progress, model refreshes and renamed threads never reset the clock.
    private var priority: String? {
        model.priorityTask(in: receivers)?.id
    }

    private var lead: PawCommandReceiver? {
        model.leadingTask(in: receivers)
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
                        Text(PawL10n.tr("请到 Codex 确认", "Confirm in Codex"))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(PawTheme.muted)
                    }
                    if model.failedTaskLink == receiver.id {
                        Text(PawL10n.tr("打开失败，请手动进入 Codex", "Could not open; switch to Codex manually"))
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
        let recipient = model.commandRecipient ?? PawL10n.tr("本机接收端", "Local Receiver")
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
                    PawCardSource(name: PawL10n.tr("发给 \(name)", "To \(name)"), progress: model.commandUnavailable ? nil : model.progress(for: recipient), wrap: !desktop)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(PawTheme.ink)
                    Spacer(minLength: 4)
                    if let deadline = model.commandDeadline, !desktop, !model.commandUnavailable {
                        PawRemainingTime(until: deadline)
                    }
                    PawDismissButton(label: desktop && !model.commandUnavailable ? PawL10n.tr("收起，保留草稿（Esc）", "Close & keep draft (Esc)") : PawL10n.tr("关闭（Esc）", "Close (Esc)")) {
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
                    placeholder: desktop ? PawL10n.tr("输入新指令，按回车发送…", "Type a follow-up, press Return…") : PawL10n.tr("说点什么，按回车发送…", "Say something, press Return…"),
                    text: Binding(
                        get: { isCurrent ? model.quickCommandText : "" },
                        set: { if isCurrent { model.quickCommandText = $0 } }
                    ),
                    limit: 240,
                    sendTitle: model.commandUnavailable ? PawL10n.tr("未发送的传话草稿", "Unsent draft") : PawL10n.tr("发送给 \(name)", "Send to \(name)"),
                    enabled: !model.commandUnavailable,
                    onSend: submit,
                    onEscape: { if isCurrent { model.onCloseQuickCommand?() } }
                )

                if model.commandUnavailable {
                    PawUnsentNote(nextQuestion: model.displayedAsk != nil, taskEnded: desktop)
                } else if model.queueFailed {
                    Text(PawL10n.tr("暂时无法发送，草稿已保留，请稍后重试。", "Unable to send right now. Draft saved; try again shortly."))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(PawTheme.danger)
                        .fixedSize(horizontal: false, vertical: true)
                } else if let task {
                    // Keep the field and its candidate window stationary while
                    // the bridge negotiates a faster delivery path.
                    let note = switch task.deliveryMode {
                    case .queue: PawL10n.tr("只发给本轮，等 Codex 下次检查时取走。", "Queued for this turn; Codex will collect it at the next check.")
                    case .direct: PawL10n.tr("直接发给本轮，送达后显示回执。", "Sent directly to this turn with delivery confirmation.")
                    case .push: PawL10n.tr("后台发给本轮，Codex 执行中也能收到。", "Delivered in the background while Codex is running.")
                    }
                    Text(verbatim: current?.state == .waiting ? PawL10n.tr("在这里发指令，在 Codex 确认选择。", "Send follow-ups here; confirm choices in Codex.") : note)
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
        if taskEnded || desktopReply { return PawL10n.tr("关闭后，草稿会在 AI 互联保留 5 分钟。", "After closing, the draft stays in AI Hub for 5 minutes.") }
        return nextQuestion ? PawL10n.tr("按 ⌘A、⌘C 复制，关闭后查看下一题。", "Press ⌘A, ⌘C to copy, then close for the next question.") : PawL10n.tr("按 ⌘A、⌘C 复制，关闭后清除草稿。", "Press ⌘A, ⌘C to copy; closing clears the draft.")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(taskEnded ? PawL10n.tr("任务已结束，草稿未发送。", "Task ended; draft not sent.") : PawL10n.tr("等待已结束，草稿未发送。", "Wait timed out; draft not sent."))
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
        let prompt = ask.inputPlaceholder ?? (ask.actions.isEmpty ? PawL10n.tr("输入回复…", "Type a reply…") : PawL10n.tr("也可以直接回复…", "Or type a reply…"))
        if model.editingAsk {
            PawReplyField(
                placeholder: prompt,
                text: Binding(
                    get: { model.displayedAsk == ask ? model.askReplyText : "" },
                    set: { if model.editingAsk && model.displayedAsk == ask { model.askReplyText = $0 } }
                ),
                limit: 500,
                sendTitle: held ? PawL10n.tr("未发送的回复草稿", "Unsent reply draft") : PawL10n.tr("只发送文字回复", "Send text reply"),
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
            .accessibilityLabel(PawL10n.tr("输入文字回复", "Type text reply"))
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

                    Label(hint.copyOnPick ? PawL10n.tr("点选复制", "Click to copy") : PawL10n.tr("点选回复", "Click to reply"), systemImage: hint.copyOnPick ? "doc.on.doc" : "arrowshape.turn.up.left")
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

