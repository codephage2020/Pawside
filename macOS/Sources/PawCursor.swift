import AppKit

/// Use the same lead as the wardrobe and sticker picker. A custom pet can
/// occupy a slot of another species, so prefer its record over the slot.
enum PawCursorStyle: String, CaseIterable {
    case bai, liu, fan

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
        return NSPoint(x: 4, y: 4)
    }

    var cursor: NSCursor? { Self.cursors[self] }

    private static let cursors: [Self: NSCursor] = {
        var cursors = [Self: NSCursor]()
        for style in allCases {
            guard let url = Bundle.main.url(forResource: style.rawValue + "-paw", withExtension: "png", subdirectory: "Portraits"),
                  let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { continue }
            let image = NSImage(size: NSSize(width: 32, height: 32))
            for edge in [32, 64, 128] {
                let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                               kCGImageSourceThumbnailMaxPixelSize: edge]
                guard let bitmap = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { continue }
                let rep = NSBitmapImageRep(cgImage: bitmap)
                rep.size = image.size
                image.addRepresentation(rep)
            }
            if image.isValid { cursors[style] = NSCursor(image: image, hotSpot: style.hotSpot) }
        }
        return cursors
    }()
}

/// Substitute only the normal arrow. The native cursor keeps its hardware
/// tracking and click position, including while another app is frontmost.
final class PawCursor {
    static let preferenceKey = "pawCursorEnabled"
    private var installed: NSCursor?
    private var lastSeed: Int32?
    private var lastStyle: PawCursorStyle?

    func update(_ style: PawCursorStyle?) {
        guard style != nil || installed != nil else { lastStyle = nil; return }
        let seed = CursorConnection.seed?()
        if let seed, seed == lastSeed, style == lastStyle { return }
        lastSeed = seed
        lastStyle = style
        let current = NSCursor.currentSystem ?? (NSApp.isActive ? NSCursor.current : nil)
        guard let current else { lastSeed = nil; return }
        let ours = installed.map { Self.matches(current, $0) } ?? false
        if !ours { installed = nil }
        let next = style?.cursor
        guard installed !== next, ours || Self.matches(current, .arrow) else { return }
        // Another application may have changed the cursor during the image lookup.
        guard seed == CursorConnection.seed?() else { return }
        if CursorConnection.set(next ?? .arrow) { installed = next }
    }

    // currentSystem returns a fresh object and may change pixel byte order.
    // Verify the silhouette as well as the hotspot before replacing a cursor.
    static func matches(_ cursor: NSCursor, _ expected: NSCursor) -> Bool {
        if cursor === expected { return true }
        guard cursor.hotSpot == expected.hotSpot, cursor.image.size == expected.image.size,
              let mask = silhouette(cursor) else { return false }
        return mask == silhouette(expected)
    }

    private static func silhouette(_ cursor: NSCursor) -> [UInt8]? {
        guard let cg = cursor.image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let context = CGContext(data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 16,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue),
              let data = context.data else { return nil }
        context.interpolationQuality = .high
        context.draw(cg, in: CGRect(x: 0, y: 0, width: 16, height: 16))
        return Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: 256))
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
