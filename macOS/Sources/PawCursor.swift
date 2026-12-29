import AppKit

/// A custom pet can occupy a slot of another species. Resolve its own portrait
/// before falling back to the lead's seat, just like the wardrobe.
enum PawCursorStyle: Hashable {
    case bai, liu, fan
    static let allCases: [Self] = [.bai, .liu, .fan]

    init(_ lead: RosterSlot?) {
        if let record = lead?.record {
            self = record.dog ? .bai : .liu
        } else {
            switch lead?.slot ?? .bai {
            case .bai: self = .bai
            case .liu: self = .liu
            case .fan: self = .fan
            case .guest(_, let dog): self = dog ? .bai : .liu
            }
        }
    }

    var hotSpot: NSPoint {
        return NSPoint(x: 1, y: 1)
    }

    var pointSize: NSSize {
        return NSSize(width: 26, height: 26)
    }

    private static var cache = [Self: NSCursor]()
    private static func bitmap(_ edge: Int) -> CGContext? {
        CGContext(data: nil, width: edge, height: edge, bitsPerComponent: 8, bytesPerRow: edge * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    private static func asset(_ name: String) -> CGImage? {
        guard let url = Bundle.main.url(forResource: name + "-paw", withExtension: "png", subdirectory: "Portraits"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }


    fileprivate var artwork: CGImage? {
        switch self {
        case .bai: return Self.asset("bai")
        case .liu: return Self.asset("liu")
        case .fan: return Self.asset("fan")
        }
    }

    // Render the tip at each native backing resolution. It shares its apex
    // with the AppKit hotspot. The original bitmap is shared with Windows.
    private func representation(_ paw: CGImage, scale: Int) -> NSBitmapImageRep? {
        let side = pointSize.width
        guard let g = Self.bitmap(Int(side) * scale) else { return nil }
        g.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        g.interpolationQuality = .high
        let inset: CGFloat = 3
        g.draw(paw, in: CGRect(x: inset, y: 0, width: side - inset, height: side - inset))
        if inset > 0 {
            g.translateBy(x: 0, y: side)
            g.scaleBy(x: 1, y: -1)
            let tip = CGMutablePath()
            tip.addLines(between: [hotSpot, CGPoint(x: 8.2, y: 4.3),
                                   CGPoint(x: 4.4, y: 4.9), CGPoint(x: 2.3, y: 8.2)])
            tip.closeSubpath()
            g.setLineJoin(.round)
            g.setLineWidth(2)
            g.setStrokeColor(CGColor(gray: 1, alpha: 1))
            g.addPath(tip)
            g.strokePath()
            g.setFillColor(CGColor(red: 0.12, green: 0.09, blue: 0.095, alpha: 1))
            g.addPath(tip)
            g.fillPath()
        }
        guard let image = g.makeImage() else { return nil }
        let rep = NSBitmapImageRep(cgImage: image)
        rep.size = pointSize
        return rep
    }

    var cursor: NSCursor? {
        if let result = Self.cache[self] { return result }
        guard let paw = artwork else { return nil }
        let image = NSImage(size: pointSize)
        for scale in [1, 2, 4] {
            if let rep = representation(paw, scale: scale) { image.addRepresentation(rep) }
        }
        guard image.isValid else { return nil }
        let cursor = NSCursor(image: image, hotSpot: hotSpot)
        Self.cache[self] = cursor
        return cursor
    }
}

/// Substitute only the normal arrow. The native cursor keeps its hardware
/// tracking and click position, including while another app is frontmost.
final class PawCursor {
    static let preferenceKey = "pawCursorEnabled"
    private var installed: (cursor: NSCursor, window: Int)?
    private var requested: PawCursorStyle?
    private var lastSeed: Int32?
    private var lastStyle: PawCursorStyle?
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var dragging = false
    private var pending = false
    private var handoff: Handoff?

    // Some windows continually restore their arrow. Leave that arrow in
    // charge of hit testing and attach just the paw, with no second tip.
    // Reuse the desktop's click-through viewport and existing frame clock.
    final class Handoff {
        private let icon = NSImageView(frame: NSRect(x: 0, y: 0, width: 19, height: 19))
        let viewport: MotionViewport
        private(set) var window: Int?
        private(set) var following = false
        private var style: PawCursorStyle?
        private var lastPoint: NSPoint?
        private var checkedPoint: NSPoint?
        private var checkAfter: TimeInterval = 0

        init() {
            viewport = MotionViewport(icon)
        }

        func attach(_ style: PawCursorStyle, window: Int, at point: NSPoint) {
            if self.style != style {
                guard let paw = style.artwork else { hide(); return }
                icon.image = NSImage(cgImage: paw, size: icon.bounds.size)
                self.style = style
            }
            self.window = window
            checkedPoint = point
            following = true
            place(at: point)
        }

        // Crossing a window doesn't always change the arrow's seed. Check
        // during movement only, at most 20 times per second.
        func needsWindowCheck(at point: NSPoint, time: TimeInterval) -> Bool {
            guard point != checkedPoint, time >= checkAfter else { return false }
            checkedPoint = point
            checkAfter = time + 0.05
            return true
        }

        func place(at point: NSPoint) {
            let panel = viewport.panel
            if CursorConnection.visible?() == 0 {
                if panel.isVisible { panel.orderOut(nil) }
                return
            }
            guard point != lastPoint || !panel.isVisible else { return }
            lastPoint = point
            let center = NSPoint(x: point.x + 8 + icon.bounds.midX, y: point.y - 5 - icon.bounds.midY)
            viewport.place(at: center, centered: !panel.isVisible)
            if !panel.isVisible { panel.orderFrontRegardless() }
        }

        func hide() {
            following = false
            if viewport.panel.isVisible { viewport.panel.orderOut(nil) }
        }

        deinit { viewport.panel.close() }
    }

    private func window(at point: NSPoint) -> Int {
        let number = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)
        guard number > 0, number == handoff?.viewport.panel.windowNumber else { return number }
        return NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: number)
    }

    func update(_ style: PawCursorStyle?) {
        guard style != nil || requested != nil || installed != nil else { return }
        if (style == nil) != (requested == nil) {
            if style == nil { stopObserving() } else { observe() }
        }
        requested = style
        // Mouse-up can be consumed by a menu's nested tracking loop.
        if dragging && NSEvent.pressedMouseButtons == 0 { dragging = false }
        refresh()
    }

    // Coalesce input into the next run-loop turn so the target view can set
    // its own cursor first. Keep the frame callback as a fallback for cursor
    // changes under a motionless mouse. No second display link or idle timer.
    private func observe() {
        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
                                             .leftMouseUp, .rightMouseUp, .otherMouseUp]
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: events) { [weak self] in self?.moved($0.type) }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: events.union(.cursorUpdate)) { [weak self] event in
            self?.moved(event.type)
            return event
        }
    }

    private func moved(_ event: NSEvent.EventType) {
        guard requested != nil else { return }
        switch event {
        case .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            guard !dragging else { return }
            dragging = true
        case .cursorUpdate: break
        default: dragging = false
        }
        guard !pending else { return }
        pending = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.pending = false
            if self.requested != nil { self.refresh() }
        }
    }

    private func stopObserving() {
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        handoff = nil
        globalMonitor = nil
        localMonitor = nil
        dragging = false
    }

    deinit { stopObserving() }

    private func refresh() {
        let style = dragging ? nil : requested
        if style == nil { handoff?.hide() }
        guard style != nil || installed != nil else { lastStyle = nil; return }
        let seed = CursorConnection.seed?()
        if let seed, seed == lastSeed, style == lastStyle {
            guard let handoff, handoff.following else { return }
            let point = NSEvent.mouseLocation
            if !handoff.needsWindowCheck(at: point, time: ProcessInfo.processInfo.systemUptime)
                || window(at: point) == handoff.window {
                handoff.place(at: point)
                return
            }
        }
        lastSeed = seed
        lastStyle = style
        let current = NSCursor.currentSystem ?? (NSApp.isActive ? NSCursor.current : nil)
        guard let current else { handoff?.hide(); lastSeed = nil; return }
        let previous = installed
        let ours = previous.map { Self.matches(current, $0.cursor) } ?? false
        if !ours {
            installed = nil
            guard style != nil, Self.matches(current, .arrow) else {
                handoff?.hide()
                return
            }
        }
        let next = style?.cursor
        guard installed?.cursor !== next else { return }
        let point = NSEvent.mouseLocation
        let target = next == nil ? 0 : window(at: point)
        // The cursor might have changed while loading the first representation.
        guard seed == CursorConnection.seed?() else { handoff?.hide(); return }
        if !ours, let style, previous?.window == target || handoff?.window == target {
            attach(style, window: target, at: point)
            return
        }
        handoff?.hide()
        if CursorConnection.set(next ?? .arrow) {
            installed = next.map { ($0, target) }
        } else if !ours, let style {
            attach(style, window: target, at: point)
        }
    }

    private func attach(_ style: PawCursorStyle, window: Int, at point: NSPoint) {
        if handoff == nil { handoff = Handoff() }
        handoff?.attach(style, window: window, at: point)
    }

    // currentSystem returns a fresh object and may change pixel byte order.
    // Cache only the small reference masks, never another app's cursors.
    private static let masks: NSCache<NSCursor, NSArray> = {
        let cache = NSCache<NSCursor, NSArray>()
        cache.countLimit = 6
        return cache
    }()

    static func matches(_ cursor: NSCursor, _ expected: NSCursor) -> Bool {
        if cursor === expected { return true }
        guard cursor.hotSpot == expected.hotSpot, cursor.image.size == expected.image.size,
              let cg = cursor.image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let mask = silhouette(cg) else { return false }
        if let known = masks.object(forKey: expected) { return known.contains(mask) }
        // A display switch may return just the active backing scale. Compare
        // native samples, without loosening the match for other cursor shapes.
        let samples = expected.image.representations.compactMap { rep in
            rep.cgImage(forProposedRect: nil, context: nil, hints: nil).flatMap(silhouette)
        } as NSArray
        masks.setObject(samples, forKey: expected)
        return samples.contains(mask)
    }

    private static func silhouette(_ cg: CGImage) -> NSData? {
        guard let context = CGContext(data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 16,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue),
              let data = context.data else { return nil }
        context.interpolationQuality = .high
        context.draw(cg, in: CGRect(x: 0, y: 0, width: 16, height: 16))
        return NSData(bytes: data, length: 256)
    }
}

/// Optional WindowServer SPI for the directly distributed Mac app. Scope the
/// flag to one set() on our own connection. Foreground use works without it.
private enum CursorConnection {
    typealias ReadInt = @convention(c) () -> Int32
    private typealias Write = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32
    private typealias Read = @convention(c) (Int32, Int32, CFString, UnsafeMutablePointer<Unmanaged<CFTypeRef>?>) -> Int32

    private static func symbol<T>(_ name: String, as: T.Type) -> T? {
        guard let address = dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) else { return nil }
        return unsafeBitCast(address, to: T.self)
    }

    // Avoid fetching a cursor bitmap on every frame while the shape is steady.
    static let seed = symbol("CGSCurrentCursorSeed", as: ReadInt.self)
    static let visible = symbol("CGCursorIsVisible", as: ReadInt.self)
    private static let connection = symbol("CGSMainConnectionID", as: ReadInt.self)
    private static let read = symbol("CGSCopyConnectionProperty", as: Read.self)
    private static let write = symbol("CGSSetConnectionProperty", as: Write.self)

    @discardableResult static func set(_ cursor: NSCursor) -> Bool {
        if NSApp.isActive { cursor.set(); return true }
        guard let id = connection?(), id != 0, let read, let write else { return false }
        let key = "SetsCursorInBackground" as CFString
        var value: Unmanaged<CFTypeRef>?
        guard read(id, id, key, &value) == 0 else { return false }
        let previous = value?.takeRetainedValue() ?? kCFBooleanFalse!
        guard write(id, id, key, kCFBooleanTrue) == 0 else { return false }
        defer { _ = write(id, id, key, previous) }
        cursor.set()
        return true
    }
}
