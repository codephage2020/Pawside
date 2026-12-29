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


    private var artwork: CGImage? {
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
    private var installed: NSCursor?
    private var requested: PawCursorStyle?
    private var lastSeed: Int32?
    private var lastStyle: PawCursorStyle?
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var dragging = false
    private var pending = false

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
        globalMonitor = nil
        localMonitor = nil
        dragging = false
    }

    deinit { stopObserving() }

    private func refresh() {
        let style = dragging ? nil : requested
        guard style != nil || installed != nil else { lastStyle = nil; return }
        let seed = CursorConnection.seed?()
        if let seed, seed == lastSeed, style == lastStyle { return }
        lastSeed = seed
        lastStyle = style
        let current = NSCursor.currentSystem ?? (NSApp.isActive ? NSCursor.current : nil)
        guard let current else { lastSeed = nil; return }
        let ours = installed.map { Self.matches(current, $0) } ?? false
        if !ours { installed = nil }
        guard ours || (style != nil && Self.matches(current, .arrow)) else { return }
        let next = style?.cursor
        guard installed !== next else { return }
        // The cursor might have changed while loading the first representation.
        guard seed == CursorConnection.seed?() else { return }
        if CursorConnection.set(next ?? .arrow) { installed = next }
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
