import AppKit
import SwiftUI

// The standalone Command Line Tools may lack the SwiftUIMacros plugin.
// Name the SwiftUI property wrapper explicitly, even on SDKs with a State macro.
typealias PawViewState<Value> = SwiftUI.State<Value>

// MARK: - Meadow palette
enum PawTheme {
    private static func dynamicNS(_ light: Int, _ dark: Int, alphaLight: CGFloat = 1, alphaDark: CGFloat = 1) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let hex = isDark ? dark : light
            return NSColor(
                srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: isDark ? alphaDark : alphaLight
            )
        }
    }

    private static func dynamic(_ light: Int, _ dark: Int, alphaLight: CGFloat = 1, alphaDark: CGFloat = 1) -> Color {
        Color(nsColor: dynamicNS(light, dark, alphaLight: alphaLight, alphaDark: alphaDark))
    }

    // A near-opaque porcelain core keeps the tiny label legible over
    // wallpaper, a busy editor or either meadow. The rim uses the house light.
    static let thoughtTop = dynamic(0xFFFEFC, 0x423D38)
    static let thoughtBase = dynamic(0xEEEAE5, 0x292521)

    static let paperNS = dynamicNS(0xECE7DF, 0x221F1C, alphaLight: 0.94, alphaDark: 0.92)

    static let canvas = dynamic(0xDFEDF2, 0x101C2A)
    static let solid = dynamic(0xF8FCFF, 0x233443)
    static let paper = dynamic(0xF6FBFD, 0x1C2B3B, alphaLight: 0.62, alphaDark: 0.69)
    static let sidebar = dynamic(0xE3F2F6, 0x142737, alphaLight: 0.48, alphaDark: 0.50)
    static let card = dynamic(0xFBFDFF, 0x2A4055, alphaLight: 0.39, alphaDark: 0.55)
    static let surfaceHigh = dynamic(0xFFFFFF, 0x41576A, alphaLight: 0.80, alphaDark: 0.66)
    static let surfaceLow = dynamic(0xF0F7FC, 0x203143, alphaLight: 0.58, alphaDark: 0.55)
    static let well = dynamic(0xB1C9D4, 0x081626, alphaLight: 0.26, alphaDark: 0.36)
    static let hover = dynamic(0xFFFFFF, 0xBFD8ED, alphaLight: 0.52, alphaDark: 0.15)
    static let border = dynamic(0x476077, 0xC9E3F5, alphaLight: 0.21, alphaDark: 0.18)
    static let glassSelection = dynamic(0xFFFFFF, 0xD1EDFF, alphaLight: 0.76, alphaDark: 0.18)
    static let glassBase = dynamic(0xF9FDFF, 0x1D2E40, alphaLight: 0.58, alphaDark: 0.78)
    static let glassEdge = dynamic(0xFFFFFF, 0xE6F7FF, alphaLight: 0.92, alphaDark: 0.32)
    static let glassShade = dynamic(0x193850, 0x000A17, alphaLight: 0.18, alphaDark: 0.36)

    // Fine edges pick up the color of the window behind the controls.
    static let glassFill = dynamic(0xFFFFFF, 0xB8DEFF, alphaLight: 0.20, alphaDark: 0.22)
    static let glassFillStrong = dynamic(0xFFFFFF, 0x354D61, alphaLight: 0.42, alphaDark: 0.36)
    static let glassRimTop = dynamic(0xFFFFFF, 0xFFFFFF, alphaLight: 0.98, alphaDark: 0.52)
    static let glassPrismCool = dynamic(0xD8F1FF, 0xA8DCFF, alphaLight: 0.56, alphaDark: 0.24)
    static let glassRimMid = dynamic(0xFFF3E4, 0xF0DFCE, alphaLight: 0.34, alphaDark: 0.16)
    static let glassRimBottom = dynamic(0xFFFFFF, 0xFFFFFF, alphaLight: 0.72, alphaDark: 0.28)
    static let glassShadowRim = dynamic(0xB2A696, 0x050403, alphaLight: 0.34, alphaDark: 0.55)
    static let glassGlint = dynamic(0xFFFFFF, 0xFFF6EC, alphaLight: 0.68, alphaDark: 0.22)

    static let neuLight = dynamic(0xFFFFFF, 0x648399)
    static let neuDark = dynamic(0x607E92, 0x030E1C)
    static let neuBevelTop = dynamic(0xFFFFFF, 0x506063)
    static let neuBevelBottom = dynamic(0xBCCAC6, 0x0A1012)
    static let ink = dynamic(0x152F40, 0xF2F9FF)
    static let muted = dynamic(0x405769, 0xC1D4E3)
    static let subtle = dynamic(0x4C6576, 0xADC3D5)

    // Warm actions, cool live states. Keep small labels readable in dark mode.
    static let accent = dynamic(0xB54013, 0xFFB48B)
    static let accentPressed = dynamic(0x913210, 0xFFBE9D)
    static let accentSoft = dynamic(0xFFE4D5, 0x693320, alphaLight: 0.72, alphaDark: 0.55)
    static let onAccent = dynamic(0xFFFFFF, 0x2C170E)
    static let mint = dynamic(0x006B58, 0x69E6C6)
    static let mintSoft = dynamic(0xC7F0E4, 0x155A50, alphaLight: 0.65, alphaDark: 0.46)
    static let danger = dynamic(0xAE2C26, 0xFF998F)
    static let dangerSoft = dynamic(0xFFE2DD, 0x582021, alphaLight: 0.62, alphaDark: 0.62)
    static let gold = dynamic(0x8D5708, 0xFFCB6F)
    static let goldSoft = dynamic(0xFBE8C2, 0x503817, alphaLight: 0.64, alphaDark: 0.54)

    static func innerRadius(outer: CGFloat, padding: CGFloat) -> CGFloat {
        max(4, outer - padding)
    }
    static func outerRadius(inner: CGFloat, padding: CGFloat) -> CGFloat {
        inner + padding
    }
}

// MARK: - Subtle macOS Force Touch Haptics
enum PawHaptics {
    static func tick() {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }
    static func press() {
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
    }
}

/// The meadow continues behind the working panes, with less contrast for reading.
struct PawAtmosphericCanvas: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        PawTheme.canvas
            .overlay {
                if !opaque, contrast == .standard, let sky = NSImage(named: scheme == .dark ? "Night" : "Day") {
                    Image(nsImage: sky).resizable().scaledToFill()
                        .scaleEffect(1.05)
                        .blur(radius: 12, opaque: true)
                        .opacity(scheme == .dark ? 0.53 : 0.62)
                        .mask(LinearGradient(colors: [.white, .white.opacity(0.62), .white.opacity(0.22)],
                                             startPoint: .top, endPoint: .bottom))
                }
            }
            .overlay {
                LinearGradient(colors: [PawTheme.canvas.opacity(0.04), PawTheme.canvas.opacity(0.34),
                                        PawTheme.solid.opacity(0.15)], startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            .clipped().ignoresSafeArea().allowsHitTesting(false)
    }
}

struct NeuGrooveDivider: View {
    var vertical: Bool = false
    @Environment(\.displayScale) private var scale
    var body: some View {
        Rectangle().fill(PawTheme.border)
            .frame(width: vertical ? 1 / scale : nil, height: vertical ? nil : 1 / scale)
            .accessibilityHidden(true)
    }
}

// MARK: - Floating controls
// Only floating controls sample the live view. Never put one native glass
// layer on top of another. Content cards use the lighter reading surface below.
struct PawGlassGroup<Content: View>: View {
    var spacing: CGFloat = 6
    @ViewBuilder var content: () -> Content

    @ViewBuilder var body: some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content() }
        } else {
            content()
        }
        #else
        content()
        #endif
    }
}

private struct PawGlassControl<S: InsettableShape>: ViewModifier {
    let shape: S
    let tint: Color?
    let interactive: Bool
    let scenic: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast

    @ViewBuilder func body(content: Content) -> some View {
        if opaque || contrast == .increased {
            content.background(shape.fill(tint ?? .clear)).background(shape.fill(PawTheme.solid))
                .overlay(shape.strokeBorder(PawTheme.muted.opacity(0.6), lineWidth: 1).allowsHitTesting(false))
        } else {
            #if compiler(>=6.2)
            if #available(macOS 26.0, *) {
                if scenic {
                    content
                        .background(reflection)
                        // A sunlit meadow can appear under dark system controls.
                        .background(shape.fill(PawTheme.glassBase.opacity(scheme == .dark ? 0.92 : 0.76)))
                        .overlay(rim)
                        .glassEffect(.clear.tint(tint).interactive(interactive), in: shape)
                } else {
                    content
                        .overlay(rim)
                        .glassEffect(.regular.tint(tint).interactive(interactive), in: shape)
                }
            } else {
                fallback(content)
            }
            #else
            fallback(content)
            #endif
        }
    }

    // A container composites its member views together. Draw the optical edge
    // before glassEffect so inactive windows retain the highlight as well.
    private var reflection: some View {
        let dark = scheme == .dark
        return shape.fill(LinearGradient(stops: [
            .init(color: .white.opacity(dark ? 0.22 : 0.50), location: 0),
            .init(color: .white.opacity(dark ? 0.02 : 0.10), location: 0.34),
            .init(color: .clear, location: 0.66),
            .init(color: .white.opacity(dark ? 0.13 : 0.36), location: 1)
        ], startPoint: .top, endPoint: .bottom))
        .allowsHitTesting(false)
    }

    private var rim: some View {
        shape.strokeBorder(
            LinearGradient(colors: [PawTheme.glassRimTop, PawTheme.glassEdge.opacity(0.4),
                                    PawTheme.glassRimBottom],
                           startPoint: .top, endPoint: .bottom), lineWidth: scenic ? 1.1 : 0.8)
        .allowsHitTesting(false)
    }

    private func fallback(_ content: Content) -> some View {
        content.background {
            shape.fill(.ultraThinMaterial)
                .overlay(shape.fill(tint ?? PawTheme.glassBase.opacity(0.58)))
                .overlay { if scenic { reflection } }
                .overlay(rim)
                .shadow(color: .black.opacity(0.12), radius: 9, y: 4)
        }
    }
}

enum PawHintStyle { case system, floating, compact }

extension View {
    func pawGlass<S: InsettableShape>(in shape: S, tint: Color? = nil,
                                       interactive: Bool = false, scenic: Bool = false) -> some View {
        modifier(PawGlassControl(shape: shape, tint: tint, interactive: interactive, scenic: scenic))
    }

    @ViewBuilder func pawHint(_ label: String, shortcut: String? = nil, style: PawHintStyle = .system) -> some View {
        let labeled = accessibilityLabel(Text(verbatim: label))
        if style != .system {
            labeled.modifier(PawHoverHint(title: label, shortcut: shortcut, compact: style == .compact))
        } else {
            labeled.help(Text(verbatim: shortcut.map { "\(label)  \($0)" } ?? label))
        }
    }
}

// These short labels sit in the gap above the glass and stay out of hit testing.
private struct PawHoverHint: ViewModifier {
    let title: String
    let shortcut: String?
    let compact: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    @PawViewState private var hovering = false

    func body(content: Content) -> some View {
        content
            .accessibilityHint(Text(verbatim: shortcut ?? ""))
            .onHover { hovering = $0 }
            .overlay(alignment: .top) {
                if hovering {
                    HStack(spacing: 6) {
                        Text(verbatim: title).foregroundStyle(PawTheme.ink)
                        if let shortcut {
                            Text(verbatim: shortcut).foregroundStyle(PawTheme.muted)
                        }
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, compact ? 7 : 10)
                    .frame(height: compact ? 20 : 26)
                    .background(PawTheme.solid, in: Capsule())
                    .shadow(color: PawTheme.glassShade, radius: 4, y: 2)
                    .fixedSize().offset(y: compact ? -27 : -36)
                    .allowsHitTesting(false).accessibilityHidden(true)
                    .transition(.opacity)
                }
            }
            .animation(reduced ? nil : .easeOut(duration: 0.10), value: hovering)
    }
}

/// One press treatment for icon tools sharing a glass surface.
struct PawToolStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.isEnabled) private var enabled
    @PawViewState private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Capsule())
            .background {
                if configuration.isPressed {
                    NeuInsetSurface(radius: 100, depth: 2.6, fill: PawTheme.glassSelection)
                } else if hovering && enabled {
                    Capsule().fill(PawTheme.hover)
                }
            }
            .onHover { hovering = $0 }
            .scaleEffect(configuration.isPressed && !reduced ? 0.95 : 1)
            .opacity(enabled ? 1 : 0.40)
            .animation(reduced ? nil : .easeOut(duration: 0.13), value: hovering)
            .animation(reduced ? nil : .easeOut(duration: 0.09), value: configuration.isPressed)
    }
}

struct PawTool: View {
    let icon: String
    let label: String
    var size: CGFloat = 36
    var selected = false
    var tint: Color = PawTheme.accent
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size * 0.43, weight: .medium))
                .foregroundStyle(selected ? tint : PawTheme.ink)
                .frame(width: size, height: size)
                .background {
                    if selected {
                        NeuCircleInset(depth: 2.3, fill: PawTheme.glassSelection)
                    }
                }
        }
        .buttonStyle(PawToolStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
        .pawHint(label)
    }
}

// MARK: - Translucent content and inset controls
struct LiquidGlassSurface: View {
    var radius: CGFloat = 24
    var tint: Color? = nil
    var elevation: CGFloat = 12
    var dense: Bool = false
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let solid = opaque || contrast == .increased
        shape.fill(solid ? PawTheme.solid : (dense ? PawTheme.surfaceHigh : PawTheme.card))
            .overlay {
                if !solid {
                    shape.fill(LinearGradient(colors: [PawTheme.glassFillStrong.opacity(0.56), .clear,
                                                       PawTheme.glassFill.opacity(0.38)],
                                              startPoint: .topLeading, endPoint: .bottomTrailing))
                }
                shape.fill(tint ?? .clear)
            }
            .overlay(shape.strokeBorder(
                LinearGradient(colors: [solid ? PawTheme.muted : PawTheme.glassEdge,
                                        solid ? PawTheme.border : PawTheme.glassEdge.opacity(0.25),
                                        solid ? PawTheme.muted : PawTheme.glassRimBottom.opacity(0.72)],
                               startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
            .shadow(color: PawTheme.glassShade.opacity(solid ? 0 : 0.53), radius: elevation, y: elevation * 0.42)
            .allowsHitTesting(false)
    }
}

struct LiquidGlassCapsule: View {
    var tint: Color? = nil
    var elevation: CGFloat = 10

    var body: some View {
        LiquidGlassSurface(radius: 100, tint: tint, elevation: elevation, dense: true)
    }
}

// A single pair of directional shadows gives physical keys their travel.
struct NeuRaisedSurface: View {
    var radius: CGFloat = 18
    var depth: CGFloat = 5.0
    var tint: Color? = nil

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        shape.fill(LinearGradient(colors: [tint ?? PawTheme.surfaceHigh, tint ?? PawTheme.surfaceLow],
                                  startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(shape.strokeBorder(PawTheme.glassEdge.opacity(tint == nil ? 0.8 : 0.36), lineWidth: 0.85))
            .shadow(color: PawTheme.neuLight.opacity(0.38), radius: depth * 0.72, x: -depth * 0.4, y: -depth * 0.4)
            .shadow(color: PawTheme.neuDark.opacity(0.19), radius: depth * 0.88, x: depth * 0.5, y: depth * 0.58)
            .allowsHitTesting(false)
    }
}

struct NeuInsetSurface: View {
    var radius: CGFloat = 14
    var depth: CGFloat = 3.8
    var fill: Color = PawTheme.well

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        shape.fill(fill
            .shadow(.inner(color: PawTheme.neuDark.opacity(0.31), radius: depth * 0.9, x: depth * 0.4, y: depth * 0.5))
            .shadow(.inner(color: PawTheme.neuLight.opacity(0.7), radius: depth * 0.85, x: -depth * 0.36, y: -depth * 0.48)))
            .overlay(shape.strokeBorder(PawTheme.border.opacity(0.45), lineWidth: 0.8))
            .allowsHitTesting(false)
    }
}

struct NeuCircleInset: View {
    var depth: CGFloat = 3.8
    var fill: Color = PawTheme.well
    var body: some View { NeuInsetSurface(radius: 100, depth: depth, fill: fill) }
}

struct NeuCircleRaised: View {
    var depth: CGFloat = 4.2
    var tint: Color? = nil
    var body: some View { NeuRaisedSurface(radius: 100, depth: depth, tint: tint) }
}

struct NeuLED: View {
    var active: Bool
    var color: Color = PawTheme.mint
    var size: CGFloat = 7

    var body: some View {
        Circle()
            .fill(active ? color : PawTheme.neuDark.opacity(0.36))
            .frame(width: size, height: size)
            .shadow(color: active ? color.opacity(0.75) : .clear, radius: active ? 5 : 0)
            .overlay(
                Circle()
                    .fill(Color.white.opacity(active ? 0.68 : 0.18))
                    .frame(width: size * 0.44, height: size * 0.44)
                    .offset(x: -size * 0.15, y: -size * 0.15)
            )
    }
}

/// Keep full names available to VoiceOver and pointer users in every density.
struct NeuSegmentedPicker<Item: Identifiable & Hashable>: View {
    let items: [Item]
    @Binding var selection: Item
    let title: (Item) -> String
    var icon: ((Item) -> String?)? = nil
    var badge: ((Item) -> String?)? = nil
    var tint: Color = PawTheme.accent
    var compact: Bool = false
    var floatingGlass: Bool = false
    enum Labels { case all, selected, iconsOnly }
    var labels: Labels = .all
    var hint: ((Item) -> String)? = nil
    var enabled: (Item) -> Bool = { _ in true }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var shuttleNS
    @PawViewState private var hoveredID: Item.ID? = nil

    var body: some View {
        let pad: CGFloat = 4
        let innerR: CGFloat = floatingGlass ? 24 : (compact ? 11 : 16)
        let iconFirst = labels != .all
        let outerR = PawTheme.outerRadius(inner: innerR, padding: pad)

        HStack(spacing: 3) {
            ForEach(items) { item in
                let isSelected = selection == item
                let available = enabled(item)
                let isHovered = available && hoveredID == item.id && !isSelected
                Button {
                    guard selection != item else { return }
                    PawHaptics.tick()
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                        selection = item
                    }
                } label: {
                    HStack(spacing: 5) {
                        if let iconName = icon?(item) {
                            Image(systemName: iconName)
                                .font(.system(size: iconFirst ? 15 : compact ? 11 : 12.5, weight: .medium))
                        }
                        if labels == .all || (labels == .selected && isSelected) || icon?(item) == nil {
                            Text(title(item))
                                .font(.system(size: compact ? 12 : 13, weight: isSelected ? .semibold : .medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.9)
                                .layoutPriority(1)
                        }
                        if let b = badge?(item), !b.isEmpty {
                            Text(b)
                                .font(.system(size: 10, weight: .bold).monospacedDigit())
                                .foregroundStyle(isSelected ? tint : PawTheme.muted)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(PawTheme.well.opacity(0.85)))
                        }
                    }
                    .foregroundStyle(isSelected ? tint : (floatingGlass || isHovered ? PawTheme.ink : PawTheme.muted))
                    .padding(.horizontal, iconFirst ? 4 : compact ? 7 : 10)
                    .padding(.vertical, floatingGlass ? 0 : (compact ? 6 : 7.5))
                    .frame(height: floatingGlass ? 34 : nil)
                    // Selecting an item should never push its neighbours away from the cursor.
                    .frame(minWidth: iconFirst ? 0 : nil, maxWidth: .infinity)
                    .background {
                        if isSelected {
                            if floatingGlass {
                                Capsule().fill(PawTheme.glassSelection)
                                    .overlay(Capsule().strokeBorder(PawTheme.glassEdge.opacity(0.72), lineWidth: 0.8))
                                    .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
                                    .matchedGeometryEffect(id: "neu-glass-shuttle", in: shuttleNS)
                            } else {
                                NeuRaisedSurface(radius: innerR, depth: 2.8)
                                    .matchedGeometryEffect(id: "neu-glass-shuttle", in: shuttleNS)
                            }
                        } else if isHovered {
                            RoundedRectangle(cornerRadius: innerR, style: .continuous)
                                .fill(PawTheme.glassGlint.opacity(0.38))
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!available)
                .pawHint(hint?(item) ?? title(item), style: labels == .iconsOnly && available ? .compact : .system)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .onHover { over in hoveredID = over ? item.id : (hoveredID == item.id ? nil : hoveredID) }
            }
        }
        .padding(pad)
        .modifier(PickerSurface(floating: floatingGlass, radius: outerR))
        .accessibilityElement(children: .contain)
    }

    private struct PickerSurface: ViewModifier {
        let floating: Bool
        let radius: CGFloat
        func body(content: Content) -> some View {
            if floating {
                content.pawGlass(in: Capsule())
            } else {
                content.background(NeuInsetSurface(radius: radius, depth: 3.2))
            }
        }
    }
}

/// AppKit desaturates inactive switches. Tint the track from behind, preserving
/// the native thumb, drag behaviour, keyboard focus and accessibility settings.
struct PawSwitchStyle: ToggleStyle {
    var showsLabel = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduced

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            if showsLabel {
                Button { configuration.isOn.toggle() } label: {
                    configuration.label.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusable(false)
                .accessibilityHidden(true)
            }
            Toggle(configuration)
                .toggleStyle(.switch)
                .labelsHidden()
                .fixedSize()
                .tint(PawTheme.mint)
                .background {
                    Capsule().fill(PawTheme.mint)
                        .padding(1)
                        .opacity(enabled && configuration.isOn ? 0.85 : 0)
                        .animation(reduced ? nil : .easeOut(duration: 0.14), value: configuration.isOn)
                        .allowsHitTesting(false)
                }
        }
    }
}

// MARK: - Tactile Liquid-Ceramic Button Styles
struct PawPrimaryButtonStyle: ButtonStyle {
    var tint: Color = PawTheme.accent
    var fullWidth: Bool = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduced

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13.5, weight: .semibold))
            .foregroundStyle(enabled ? PawTheme.onAccent : PawTheme.muted)
            .padding(.horizontal, 16)
            .padding(.vertical, 9.5)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .contentShape(Capsule())
            // Native glass desaturates inactive windows. Retain a readable
            // contrast between an enabled action and a disabled control.
            .background(Capsule().fill(enabled ? tint.opacity(0.91) : Color.clear))
            .pawGlass(in: Capsule(), tint: enabled ? tint : PawTheme.well, interactive: enabled)
            .opacity(enabled ? (configuration.isPressed ? 0.86 : 1) : 0.68)
            .scaleEffect(!reduced && configuration.isPressed ? 0.98 : 1.0)
            .animation(reduced ? nil : .easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

struct PawSoftButtonStyle: ButtonStyle {
    var active: Bool = false
    var tint: Color = PawTheme.accent
    var softFill: Color = PawTheme.accentSoft
    var compact: Bool = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduced

    func makeBody(configuration: Configuration) -> some View {
        let depressed = active || configuration.isPressed
        let destructive = tint == PawTheme.danger
        configuration.label
            .font(.system(size: compact ? 12 : 13, weight: active ? .bold : .medium))
            .foregroundStyle(active || destructive ? tint : PawTheme.ink)
            .padding(.horizontal, compact ? 11 : 14)
            .padding(.vertical, compact ? 6.5 : 8.5)
            .background {
                if depressed {
                    NeuInsetSurface(radius: 100, depth: 2.4, fill: active ? softFill : PawTheme.well)
                } else {
                    LiquidGlassCapsule(elevation: 3)
                }
            }
            .contentShape(Capsule())
            .opacity(enabled ? 1 : 0.48)
            .scaleEffect(!reduced && configuration.isPressed ? 0.98 : 1.0)
            .animation(reduced ? nil : .easeOut(duration: 0.14), value: depressed)
    }
}

struct PawCard<Content: View>: View {
    var padding: CGFloat = 16
    var radius: CGFloat = 22
    var inset: Bool = false
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .background {
                if inset {
                    NeuInsetSurface(radius: radius, depth: 3.8)
                } else {
                    LiquidGlassSurface(radius: radius, elevation: 9, dense: false)
                }
            }
    }
}

// MARK: - Shared portraits and avatar alignment
@MainActor
final class PetAvatarCache: ObservableObject {
    static let shared = PetAvatarCache()
    struct Portrait {
        let head: NSImage
        let full: NSImage
    }
    // Synchronous lookups during body evaluation must not publish SwiftUI changes.
    private var residents: [Pet: Portrait] = [:]
    @Published private var portraits: [String: Portrait] = [:]
    private var loading: [String: UUID] = [:]
    private let queue = DispatchQueue(label: "local.pawtrio.swiftui.avatars", qos: .userInitiated)

    nonisolated static func alignPortrait(_ source: CGImage) -> NSImage {
        let w = source.width, h = source.height
        let outSize = 192
        guard w > 16, h > 16,
              let probe = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return NSImage(cgImage: source, size: NSSize(width: 96, height: 96))
        }
        probe.draw(source, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let bytes = probe.data?.assumingMemoryBound(to: UInt8.self) else {
            return NSImage(cgImage: source, size: NSSize(width: 96, height: 96))
        }

        var minY = h, maxY = 0, minX = w, maxX = 0
        for y in 0..<h {
            let row = y * w * 4
            for x in 0..<w where bytes[row + x * 4 + 3] > 96 {
                if y < minY { minY = y }
                if y > maxY { maxY = y }
                if x < minX { minX = x }
                if x > maxX { maxX = x }
            }
        }
        guard maxY > minY, maxX > minX else {
            return NSImage(cgImage: source, size: NSSize(width: 96, height: 96))
        }

        let bodyH = CGFloat(maxY - minY)
        let headEndY = min(maxY, minY + max(8, Int(bodyH * 0.36)))
        var headMinX = w, headMaxX = 0
        var headSumX = 0.0, headCount = 0.0
        for y in minY...headEndY {
            let row = y * w * 4
            for x in minX...maxX where bytes[row + x * 4 + 3] > 96 {
                if x < headMinX { headMinX = x }
                if x > headMaxX { headMaxX = x }
                headSumX += Double(x)
                headCount += 1
            }
        }
        let headCenterX = headCount > 0 ? CGFloat(headSumX / headCount) : CGFloat(minX + maxX) * 0.5
        let headWidth = max(bodyH * 0.32, CGFloat(headMaxX - headMinX))
        let eyeY = CGFloat(minY) + bodyH * 0.22

        let cropSpan = max(headWidth * 2.05, bodyH * 0.78)
        let cropX = headCenterX - cropSpan * 0.5
        let cropTopY = eyeY - cropSpan * 0.40

        guard let out = CGContext(
            data: nil, width: outSize, height: outSize, bitsPerComponent: 8, bytesPerRow: outSize * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return NSImage(cgImage: source, size: NSSize(width: 96, height: 96))
        }
        out.interpolationQuality = .high
        let scale = CGFloat(outSize) / cropSpan
        let drawW = CGFloat(w) * scale
        let drawH = CGFloat(h) * scale
        let drawX = -cropX * scale
        let drawY = CGFloat(outSize) - (CGFloat(h) - cropTopY) * scale
        out.draw(source, in: CGRect(x: drawX, y: drawY, width: drawW, height: drawH))
        if let cg = out.makeImage() {
            return NSImage(cgImage: cg, size: NSSize(width: 96, height: 96))
        }
        return NSImage(cgImage: source, size: NSSize(width: 96, height: 96))
    }

    private nonisolated static func portrait(_ source: CGImage, gecko: Bool = false) -> Portrait {
        // The full 320 px cell already shares a paw line with the meadow sprites.
        let full = NSImage(cgImage: source, size: NSSize(width: 160, height: 160))
        if gecko, let head = source.cropping(to: CGRect(x: 68, y: 12, width: 232, height: 232)) {
            return Portrait(head: NSImage(cgImage: head, size: NSSize(width: 96, height: 96)), full: full)
        }
        return Portrait(head: alignPortrait(source), full: full)
    }

    func builtin(_ pet: Pet) -> Portrait {
        if let cached = residents[pet] { return cached }
        let result: Portrait
        if Portraits.frames.indices.contains(pet.rawValue), let first = Portraits.frames[pet.rawValue].first {
            result = Self.portrait(first)
        } else {
            let image = NSImage(size: NSSize(width: 96, height: 96), flipped: true) { _ in
                saved {
                    translate(48, 52)
                    scale(0.84, 0.84)
                    drawPet(pet, Pose(t: 1.15), builtin: true)
                }
                return true
            }
            result = Portrait(head: image, full: image)
        }
        residents[pet] = result
        return result
    }

    func custom(_ record: PetRecord) -> Portrait? {
        if let cached = portraits[record.id] { return cached }
        guard loading[record.id] == nil else { return nil }
        let request = UUID()
        loading[record.id] = request
        let active = PhotoPet.slots.values.first { $0.record.id == record.id }
            ?? (PhotoPet.current?.record.id == record.id ? PhotoPet.current : nil)
        let liveFrame = active?.frames.first
        queue.async { [weak self] in
            let source = liveFrame ?? (try? record.thumbnail())
            let result = source.map { Self.portrait($0, gecko: record.isGecko) }
            DispatchQueue.main.async {
                guard let self, self.loading[record.id] == request else { return }
                self.loading.removeValue(forKey: record.id)
                if let result { self.portraits[record.id] = result }
            }
        }
        return nil
    }

    // Details, dressing and stickers all need the same 48 frames. Keep a single
    // off-stage decode, including in-flight work, separate from the live roster.
    private var preview: (record: PetRecord, task: Task<PhotoPet?, Never>)?

    func previewPet(_ record: PetRecord) async -> PhotoPet? {
        guard !Task.isCancelled else { return nil }
        if let live = PhotoPet.slots.values.first(where: { $0.record.id == record.id }) ??
            (PhotoPet.current?.record.id == record.id ? PhotoPet.current : nil) {
            return live
        }
        let task: Task<PhotoPet?, Never>
        if let preview, preview.record == record {
            task = preview.task
        } else {
            clearPreview()
            task = Task.detached(priority: .userInitiated) {
                guard !Task.isCancelled, let sheets = try? record.sheets(), !Task.isCancelled else { return nil }
                return try? PhotoPet(record, sheets: sheets)
            }
            preview = (record, task)
        }
        let pet = await task.value
        guard task == preview?.task else { return nil }
        if pet == nil { preview = nil }
        return pet
    }

    func clearPreview() {
        preview?.task.cancel()
        preview = nil
    }

    func invalidate(_ id: String) {
        if preview?.record.id == id { clearPreview() }
        loading.removeValue(forKey: id)
        portraits.removeValue(forKey: id)
    }
}

struct PetPortraitImage: View {
    let member: RosterMember
    let record: PetRecord?
    var fullLength = true
    @ObservedObject private var cache = PetAvatarCache.shared

    private var portrait: PetAvatarCache.Portrait? {
        switch member {
        case .builtin(let pet): return cache.builtin(pet)
        case .custom: return record.flatMap(cache.custom)
        }
    }

    var body: some View {
        if let portrait {
            Image(nsImage: fullLength ? portrait.full : portrait.head)
                .resizable().interpolation(.high).scaledToFit()
        } else {
            Image(systemName: record?.symbol ?? "pawprint.fill")
                .resizable().scaledToFit()
                .padding(fullLength ? 24 : 5)
                .foregroundStyle(PawTheme.muted.opacity(0.68))
        }
    }
}

struct PetAvatarView: View {
    let member: RosterMember
    let record: PetRecord?
    var size: CGFloat = 44

    var body: some View {
        ZStack {
            NeuCircleInset(depth: size > 56 ? 3.2 : 1.8)
            PetPortraitImage(member: member, record: record, fullLength: false)
                .scaleEffect(size <= 44 ? 1.2 : 1.0, anchor: .top)
                .clipShape(Circle())
            // Curved Liquid Glass watch-crystal dome sheen + prismatic rim over the portrait dish
            Circle()
                .fill(
                    LinearGradient(
                        colors: [PawTheme.glassGlint.opacity(size > 56 ? 0.42 : 0.30), Color.clear, Color.clear],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .allowsHitTesting(false)
            Circle()
                .strokeBorder(
                    LinearGradient(
                        colors: [PawTheme.glassRimTop.opacity(0.95), PawTheme.glassPrismCool.opacity(0.55), Color.clear, PawTheme.glassRimBottom.opacity(0.65)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: size > 56 ? 1.6 : 1.0
                )
        }
        .frame(width: size, height: size)
    }
}

struct PawBadge: View {
    let text: String
    var icon: String? = nil
    var tint: Color = PawTheme.accent
    var background: Color = PawTheme.well

    var body: some View {
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .semibold))
            }
            Text(text)
                .font(.system(size: 11, weight: .semibold))
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Capsule().fill(background))
        .overlay(Capsule().strokeBorder(tint.opacity(0.12), lineWidth: 0.8))
    }
}
