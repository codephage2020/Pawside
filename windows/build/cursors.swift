import AppKit
import ImageIO

// Render the same point geometry and top-left hotspot as the Mac. Each output
// is a native RT_CURSOR image (two little-endian WORDs followed by an RGBA PNG).
@main
private enum ExportCursors {
    static func bitmap(_ source: CGImage, side: CGFloat, edge: Int) -> CGImage {
        if source.width == edge && side == 32 { return source }
        let context = CGContext(data: nil, width: edge, height: edge, bitsPerComponent: 8,
                                bytesPerRow: edge * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let length = CGFloat(edge) * side / 32
        // Pad the 26-point arrow on the bottom and right. Keep its tip fixed.
        context.interpolationQuality = .high
        context.draw(source, in: CGRect(x: 0, y: CGFloat(edge) - length, width: length, height: length))
        return context.makeImage()!
    }

    static func main() throws {
        let args = CommandLine.arguments
        let root = URL(fileURLWithPath: args[1], isDirectory: true)
        let sizes = args[2].split(separator: ",").map { Int($0)! }
        for name in ["bai", "liu", "fan"] {
            let url = URL(fileURLWithPath: "work/Portraits/\(name)-paw.png")
            let image = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(url as CFURL, nil)!, 0, nil)!
            for raw in args.dropFirst(3) {
                let role = PawCursorRole(rawValue: raw)!
                for frame in 0..<(role == .busy || role == .appStarting ? 8 : 1) {
                    for edge in sizes {
                        try autoreleasepool {
                            // Fractional DPI uses an exact integer multiple of the destination.
                            var scale = edge
                            while scale.isMultiple(of: 2) && scale * 32 > edge { scale /= 2 }
                            let part = PawCursorArt.render(role, paw: image, scale: scale, frame: frame)!
                            let output = bitmap(part.image, side: part.size.width, edge: edge)
                            let png = NSMutableData()
                            let dest = CGImageDestinationCreateWithData(png, "public.png" as CFString, 1, nil)!
                            CGImageDestinationAddImage(dest, output, nil)
                            precondition(CGImageDestinationFinalize(dest))
                            var data = Data()
                            for coord in [part.hotSpot.x, part.hotSpot.y] {
                                let pixel = UInt16((coord * CGFloat(edge) / 32).rounded())
                                precondition(pixel < edge)
                                withUnsafeBytes(of: pixel.littleEndian) { data.append(contentsOf: $0) }
                            }
                            data.append(png as Data)
                            try data.write(to: root.appendingPathComponent("\(name)-\(raw)-\(frame)-\(edge)"))
                        }
                    }
                }
            }
        }
    }
}
