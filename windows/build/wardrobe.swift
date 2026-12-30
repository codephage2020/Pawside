import AppKit
import ImageIO
import SwiftUI

// The build target links the production fitter and fabric renderer directly.
// These are the only app types it needs. It must never load a user's wardrobe.
enum PawTheme { static let muted = Color.gray }
// Atlas cells contain pixels only. Resolve shared UI labels deterministically
// without linking the app's language preference store into this renderer.
enum PawL10n {
    static func tr(_ zh: String, _ en: String) -> String { zh }
}
enum Pet: Int, CaseIterable { case bai, liu, fan }
struct PetRecord {
    let id: String
}
struct PhotoPet { let record: PetRecord }
enum RosterMember: Hashable {
    case builtin(Pet), custom(id: String)
    var id: String {
        switch self {
        case .builtin(let pet): return String(pet.rawValue)
        case .custom(let id): return id
        }
    }
}
var prefs: UserDefaults { fatalError("The atlas exporter must not read desktop preferences") }

@main
private enum ExportWardrobe {
    // Each transparent cell covers the original unmirrored 320-point square.
    // These dimensions and IDs are shared with win/wardrobe.hpp and the WebView.
    static let edge = 192
    static let padding = 96
    static let sourceEdge = 320
    static let side = sourceEdge + 2 * padding
    static let rect = CGRect(x: padding, y: padding, width: sourceEdge, height: sourceEdge)

    struct Failure: Error, CustomStringConvertible {
        let description: String
        init(_ message: String) { description = message }
    }

    static func bitmap(_ width: Int, _ height: Int) throws -> CGContext {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                  bytesPerRow: width * 4, space: space,
                  bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)
        else { throw Failure("Cannot allocate wardrobe bitmap") }
        context.interpolationQuality = .high
        return context
    }

    static func masks(_ pet: Pet) throws -> [CGImage] {
        var frames = [CGImage]()
        for suffix in ["", "-motion", "-hunt", "-flow", "-between"] {
            let name = "\(pet)\(suffix).png"
            let path = URL(fileURLWithPath: "work/Portraits").appendingPathComponent(name)
            guard let source = CGImageSourceCreateWithURL(path as CFURL, nil),
                  let sheet = CGImageSourceCreateImageAtIndex(source, 0,
                      [kCGImageSourceShouldCacheImmediately: true] as CFDictionary),
                  sheet.width == 1280, sheet.height == 960 else { throw Failure("Invalid portrait \(name)") }
            for index in 0..<12 {
                let cell = CGRect(x: (index % 4) * 320, y: (index / 4) * 320, width: 320, height: 320)
                guard let frame = sheet.cropping(to: cell) else { throw Failure("Invalid cell in \(name)") }
                frames.append(frame)
            }
        }
        return frames
    }

    // A desktop sheet has a fixed crop. Some tall hats extend beyond it on
    // the Mac's larger canvas. Fit only those accessories about their anchor.
    static func placement(_ context: CGContext, anchor: CGPoint) -> CGRect {
        let pixels = context.data!.assumingMemoryBound(to: UInt32.self)
        var loX = side, hiX = 0, loY = side, hiY = 0
        for y in 0..<side {
            let row = pixels.advanced(by: y * side)
            var left = 0, right = side
            while left < right && row[left] >> 24 < 16 { left += 1 }
            if left == right { continue }
            while row[right - 1] >> 24 < 16 { right -= 1 }
            loX = min(loX, left); hiX = max(hiX, right)
            loY = min(loY, y); hiY = y + 1
        }
        let margin = padding + 3
        let normal = CGRect(x: -padding, y: -padding, width: side, height: side)
        guard loX < hiX && (min(loX, loY) < margin || max(hiX, hiY) > side - margin) else { return normal }
        let left = CGFloat(loX - padding), top = CGFloat(loY - padding)
        let right = CGFloat(hiX - padding), bottom = CGFloat(hiY - padding)
        func ratio(_ available: CGFloat, _ extent: CGFloat) -> CGFloat {
            extent > 0 ? available / extent : 1
        }
        let scale = max(0.72, min(1, ratio(anchor.x - 3, anchor.x - left),
            ratio(317 - anchor.x, right - anchor.x), ratio(anchor.y - 3, anchor.y - top),
            ratio(317 - anchor.y, bottom - anchor.y)))
        let dx = min(317 - right * scale, max(3 - left * scale, (1 - scale) * anchor.x))
        let dy = min(317 - bottom * scale, max(3 - top * scale, (1 - scale) * anchor.y))
        // The mask coordinates above count downward, Quartz counts upward.
        return CGRect(x: dx - CGFloat(padding) * scale, y: 320 - dy - CGFloat(side - padding) * scale,
                      width: CGFloat(side) * scale, height: CGFloat(side) * scale)
    }

    static func render(_ pet: Pet, masks: [CGImage], item: PetWardrobe, destination: URL) throws {
        let atlas = try bitmap(edge * 8, edge * 8)
        let source = try bitmap(side, side)
        let member = RosterMember.builtin(pet)
        for (index, mask) in masks.enumerated() {
            let frame = index < 48 ? index : index + 2
            // Match PhotoMotion's unadorned sleep and belly poses.
            if frame == 11 || frame == 23 { continue }
            try autoreleasepool {
                source.clear(CGRect(x: 0, y: 0, width: side, height: side))
                PawWardrobeRenderer.draw(in: source, spriteRect: rect, maskImage: mask, member: member,
                    cellID: frame, isDog: pet == .bai, wardrobe: item)
                guard let image = source.makeImage() else { throw Failure("Cannot render \(destination.lastPathComponent)") }
                let fit = PawWardrobeRenderer.anatomy(for: member, cell: frame, mask: mask, isDog: pet == .bai)
                let anchor = item.hat != .none ? fit.crown : item.eyewear != .none ? fit.eyeCenter : fit.neckCenter
                let target = CGRect(x: (frame % 8) * edge, y: (7 - frame / 8) * edge, width: edge, height: edge)
                atlas.saveGState()
                atlas.clip(to: target)
                atlas.translateBy(x: target.minX, y: target.minY)
                atlas.scaleBy(x: CGFloat(edge) / 320, y: CGFloat(edge) / 320)
                atlas.draw(image, in: placement(source, anchor: anchor))
                atlas.restoreGState()
            }
        }
        let png = NSMutableData()
        guard let image = atlas.makeImage(),
              let output = CGImageDestinationCreateWithData(png, "public.png" as CFString, 1, nil)
        else { throw Failure("Cannot encode \(destination.lastPathComponent)") }
        CGImageDestinationAddImage(output, image, nil)
        guard CGImageDestinationFinalize(output) else { throw Failure("PNG encoding failed") }
        try (png as Data).write(to: destination, options: .atomic)
    }

    static func main() throws {
        guard CommandLine.arguments.count == 2 else { throw Failure("Expected an output directory") }
        let target = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        let outfits = PawOutfit.allCases.dropFirst().map { PetWardrobe(outfit: $0) }
        let neck = PawNeckwear.allCases.dropFirst().map { PetWardrobe(neck: $0) }
        let eyewear = PawEyewear.allCases.dropFirst().map { PetWardrobe(eyewear: $0) }
        let hats = PawHat.allCases.dropFirst().map { PetWardrobe(hat: $0) }
        guard [outfits.count, neck.count, eyewear.count, hats.count] == [8, 5, 4, 7]
        else { throw Failure("Update the Windows item ranges for the new Mac catalog") }
        let items = outfits + neck + eyewear + hats
        for pet in Pet.allCases {
            let frames = try masks(pet)
            for (index, item) in items.enumerated() {
                let file = target.appendingPathComponent("\(pet.rawValue)-\(index + 1).png")
                try autoreleasepool { try render(pet, masks: frames, item: item, destination: file) }
            }
            print("\(pet): \(items.count) transparent wardrobe atlases, \(edge * 8) × \(edge * 8)")
        }
    }
}
