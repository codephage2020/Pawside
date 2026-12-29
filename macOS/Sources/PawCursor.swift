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
    private static func asset(_ name: String) -> CGImage? {
        guard let url = Bundle.main.url(forResource: name + "-paw", withExtension: "png", subdirectory: "Portraits"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    var artwork: CGImage? {
        switch self {
        case .bai: return Self.asset("bai")
        case .liu: return Self.asset("liu")
        case .fan: return Self.asset("fan")
        }
    }

    var cursor: NSCursor? {
        if let result = Self.cache[self] { return result }
        guard let paw = artwork else { return nil }
        let image = NSImage(size: pointSize)
        for scale in [1, 2, 5, 10] {
            guard let drawing = PawCursorArt.render(.arrow, paw: paw, scale: scale) else { return nil }
            let rep = NSBitmapImageRep(cgImage: drawing.image)
            rep.size = pointSize
            image.addRepresentation(rep)
        }
        guard image.isValid, image.representations.count == 4 else { return nil }
        let cursor = NSCursor(image: image, hotSpot: hotSpot)
        Self.cache[self] = cursor
        return cursor
    }
}
