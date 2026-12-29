import AppKit
import Carbon
import SwiftUI

// MARK: - Lightweight Carbon Global HotKey (no Accessibility permission required)

final class PawGlobalHotKey {
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private let action: () -> Void

    init(keyCode: UInt32, modifiers: UInt32, id: UInt32 = 1, action: @escaping () -> Void) {
        self.action = action
        var eventSpec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData -> OSStatus in
                guard let userData, let event else { return noErr }
                var hotID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotID
                )
                if status == noErr, hotID.signature == OSType(0x50415750) { // 'PAWP'
                    let me = Unmanaged<PawGlobalHotKey>.fromOpaque(userData).takeUnretainedValue()
                    DispatchQueue.main.async { me.action() }
                }
                return noErr
            },
            1,
            &eventSpec,
            selfPtr,
            &handlerRef
        )
        let hotKeyID = EventHotKeyID(signature: OSType(0x50415750), id: id)
        RegisterEventHotKey(keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &hotKeyRef)
    }

    deinit {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
    }
}

// A transparent panel can sit over pure black even in light mode. Keep
// contrast under the shortcuts and let both edges pick up more light.
private let playPanelFill = LinearGradient(stops: [
    .init(color: PawTheme.surfaceHigh, location: 0),
    .init(color: PawTheme.glassBase, location: 0.34),
    .init(color: PawTheme.glassBase, location: 0.70),
    .init(color: PawTheme.surfaceHigh, location: 1)
], startPoint: .top, endPoint: .bottom)

// MARK: - Active toy dock

@MainActor
private final class PawPlayDockModel: ObservableObject {
    @Published var activeToy: ActiveToy = .none
    var onSelectToy: ((ActiveToy) -> Void)?
    var onStop: (() -> Void)?
}

private struct PawPlayDockView: View {
    @ObservedObject var model: PawPlayDockModel

    var body: some View {
        HStack(spacing: 3) {
            ForEach(ActiveToy.choices, id: \.self) { toy in
                let active = model.activeToy == toy
                PawTool(icon: toy.icon, label: active ? "停止\(toy.title)" : toy.title,
                        size: 38, selected: active, tint: PawTheme.mint) {
                    PawHaptics.tick()
                    if active { model.onStop?() }
                    else { model.onSelectToy?(toy) }
                }
                .accessibilityIdentifier("dock.toy.\(toy)")
            }
            NeuGrooveDivider(vertical: true).frame(height: 18).padding(.horizontal, 3)
            PawTool(icon: "xmark", label: "收起玩具 · 按 Esc 或右键点桌面", size: 38) {
                PawHaptics.tick()
                model.onStop?()
            }
        }
        .padding(5)
        .background(playPanelFill, in: Capsule())
        .pawGlass(in: Capsule())
        .padding(10)
        .fixedSize()
    }
}

@MainActor
final class PawPlayDockController {
    var onSelectToy: ((ActiveToy) -> Void)?
    var onStop: (() -> Void)?

    private let model = PawPlayDockModel()
    private let panel: PawOverlayPanel
    private let hosting: NSHostingView<PawPlayDockView>
    private var lastToy: ActiveToy = .none
    private var lastScreen: CGRect?

    var isVisible: Bool { panel.isVisible }

    init() {
        hosting = NSHostingView(rootView: PawPlayDockView(model: model))
        hosting.sizingOptions = [.intrinsicContentSize]
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor

        panel = PawOverlayPanel(
            contentRect: NSRect(origin: .zero, size: hosting.fittingSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.contentView = hosting
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = false
        panel.allowKeyFocus = false
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.cursorWindow)) - 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        model.onSelectToy = { [weak self] toy in self?.onSelectToy?(toy) }
        model.onStop = { [weak self] in self?.onStop?() }
    }

    func contains(_ point: CGPoint) -> Bool {
        panel.isVisible && panel.frame.contains(point)
    }

    func sync(activeToy: ActiveToy, screen: CGRect?) {
        guard activeToy != .none else {
            lastToy = .none
            lastScreen = nil
            model.activeToy = .none
            if panel.isVisible { panel.orderOut(nil) }
            return
        }
        let rect = screen ?? NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
        if panel.isVisible && lastToy == activeToy && lastScreen == rect { return }
        lastToy = activeToy
        lastScreen = rect
        model.activeToy = activeToy
        hosting.layoutSubtreeIfNeeded()
        let size = hosting.fittingSize
        let origin = CGPoint(
            x: round(rect.midX - size.width / 2),
            y: round(rect.minY + 18)
        )
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        if !panel.isVisible {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.16
                panel.animator().alphaValue = 1
            }
        }
    }

    func hide() {
        lastToy = .none
        lastScreen = nil
        model.activeToy = .none
        if panel.isVisible { panel.orderOut(nil) }
    }
}

// MARK: - 2. Quick Play Launcher Panel (summoned at cursor via ⌥P)

// Keyboard order and clickable positions share a single list.
private enum QuickPlayAction: Hashable {
    case toy(ActiveToy)
    case gesture(PhotoActivity)
    case shift

    static let choices = ActiveToy.choices.map(QuickPlayAction.toy) + [
        .gesture(.petting), .gesture(.snack), .gesture(.stretch), .shift
    ]

    var title: String {
        switch self {
        case .toy(let toy): return toy.title
        case .gesture(let gesture): return gesture.title
        case .shift: return "换班或编辑桌面小队"
        }
    }
}

@MainActor
private final class PawQuickPlayModel: ObservableObject {
    @Published var activeToy: ActiveToy = .none
    var onPickToy: ((ActiveToy) -> Void)?
    var onPickActivity: ((PhotoActivity) -> Void)?
    var onShiftNext: (() -> Void)?
    var onDismiss: (() -> Void)?

    func pick(_ action: QuickPlayAction) {
        switch action {
        case .toy(let toy): onPickToy?(toy)
        case .gesture(let gesture): onPickActivity?(gesture)
        case .shift: onShiftNext?()
        }
    }
}

private struct PawQuickPlayView: View {
    @ObservedObject var model: PawQuickPlayModel
    @PawViewState private var hovered: QuickPlayAction?

    var body: some View {
        let plate = RoundedRectangle(cornerRadius: 28, style: .continuous)
        return VStack(spacing: 5) {
            HStack(spacing: 7) {
                Image(systemName: "pawprint.fill")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(PawTheme.accent)
                Text(hovered.map { title($0) } ?? "快捷玩耍")
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 0)
                Button { model.onDismiss?() } label: {
                    HStack(spacing: 6) {
                        Text("Esc").font(.system(size: 11.5, weight: .medium))
                        Image(systemName: "xmark").font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(PawTheme.muted)
                    .padding(.horizontal, 9).frame(height: 28)
                }
                .buttonStyle(PawToolStyle())
                .pawHint("收起玩耍盘", shortcut: "Esc")
            }
            .padding(.leading, 12).padding(.trailing, 3)

            HStack(spacing: 3) {
                ForEach(Array(QuickPlayAction.choices.enumerated()), id: \.element) { index, action in
                    if index == ActiveToy.choices.count {
                        NeuGrooveDivider(vertical: true).frame(height: 30)
                            .padding(.horizontal, 4)
                    }
                    key(action, number: index + 1)
                }
            }
        }
        .foregroundStyle(PawTheme.ink)
        .padding(10)
        .background(playPanelFill, in: plate)
        .pawGlass(in: plate)
        .padding(12)
        .fixedSize()
        .onDisappear { hovered = nil }
    }

    private func title(_ action: QuickPlayAction) -> String {
        action == .toy(model.activeToy) ? "停止\(action.title)" : action.title
    }

    private func key(_ action: QuickPlayAction, number: Int) -> some View {
        let active = action == .toy(model.activeToy)
        return Button {
            PawHaptics.tick()
            model.pick(action)
        } label: {
            VStack(spacing: 4) {
                Group {
                    switch action {
                    case .toy(let toy):
                        Image(systemName: active ? "stop.fill" : toy.icon)
                    case .gesture(.stretch):
                        PetGestureGlyph(gesture: .stretch)
                            .stroke(style: StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round))
                    case .gesture(let gesture):
                        Image(systemName: gesture.icon)
                    case .shift:
                        Image(systemName: "arrow.left.arrow.right")
                    }
                }
                .frame(width: 24, height: 24)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(active ? PawTheme.mint : PawTheme.ink)
                Text("\(number)")
                    .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(hovered == action ? PawTheme.accentPressed : PawTheme.muted)
            }
            .frame(width: 42, height: 56)
            .background {
                if active {
                    NeuInsetSurface(radius: 21, depth: 2.5, fill: PawTheme.glassSelection)
                }
            }
        }
        .buttonStyle(PawToolStyle())
        .onHover { over in
            if over { hovered = action }
            else if hovered == action { hovered = nil }
        }
        .pawHint(title(action), shortcut: "\(number)")
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("quickPlay.\(number)")
    }
}

@MainActor
final class PawQuickPlayController: NSObject, NSWindowDelegate {
    var onSelectToy: ((ActiveToy) -> Void)?
    var onSelectActivity: ((PhotoActivity) -> Void)?
    var onShiftNext: (() -> Void)?

    private let model = PawQuickPlayModel()
    private let panel: PawOverlayPanel
    private let hosting: NSHostingView<PawQuickPlayView>
    private var outsideClickMonitor: Any?

    var isVisible: Bool { panel.isVisible }

    override init() {
        hosting = NSHostingView(rootView: PawQuickPlayView(model: model))
        hosting.sizingOptions = [.intrinsicContentSize]
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor

        panel = PawOverlayPanel(
            contentRect: NSRect(origin: .zero, size: hosting.fittingSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        super.init()
        panel.delegate = self
        panel.contentView = hosting
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.isReleasedWhenClosed = false
        panel.allowKeyFocus = true
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.cursorWindow)) - 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        panel.onEscape = { [weak self] in
            self?.hide()
        }
        panel.onKey = { [weak self] event in
            self?.handleKey(event) ?? false
        }
        model.onPickToy = { [weak self] toy in
            self?.hide()
            self?.onSelectToy?(toy)
        }
        model.onPickActivity = { [weak self] act in
            self?.hide()
            self?.onSelectActivity?(act)
        }
        model.onShiftNext = { [weak self] in
            self?.hide()
            self?.onShiftNext?()
        }
        model.onDismiss = { [weak self] in
            self?.hide()
        }
    }

    deinit {
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
    }

    func toggle(at cursor: CGPoint, activeToy: ActiveToy) {
        if panel.isVisible {
            hide()
            return
        }
        show(at: cursor, activeToy: activeToy)
    }

    func show(at cursor: CGPoint, activeToy: ActiveToy) {
        model.activeToy = activeToy
        hosting.layoutSubtreeIfNeeded()
        let size = hosting.fittingSize
        let screen = NSScreen.screens.first(where: { $0.frame.contains(cursor) })?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
        let x = min(screen.maxX - size.width, max(screen.minX, cursor.x - size.width / 2))
        let y = min(screen.maxY - size.height, max(screen.minY, cursor.y + 14))
        panel.setFrame(NSRect(origin: CGPoint(x: round(x), y: round(y)), size: size), display: true)
        panel.alphaValue = 0
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.14
            panel.animator().alphaValue = 1
        }
        installOutsideMonitor()
    }

    func hide() {
        removeOutsideMonitor()
        if panel.isVisible { panel.orderOut(nil) }
    }

    func windowDidResignKey(_ notification: Notification) {
        hide()
    }

    private func installOutsideMonitor() {
        removeOutsideMonitor()
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            DispatchQueue.main.async { self?.hide() }
        }
    }

    private func removeOutsideMonitor() {
        if let monitor = outsideClickMonitor {
            NSEvent.removeMonitor(monitor)
            outsideClickMonitor = nil
        }
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        if event.keyCode == 53 {
            hide()
            return true
        }
        guard let input = event.charactersIgnoringModifiers, let key = Int(input),
              (1...QuickPlayAction.choices.count).contains(key) else { return false }
        model.pick(QuickPlayAction.choices[key - 1])
        return true
    }
}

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
