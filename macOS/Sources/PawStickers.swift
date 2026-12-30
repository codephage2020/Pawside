import AppKit
import CoreText
import ImageIO
import UniformTypeIdentifiers

/// Immutable snapshot. Encoding a set never changes the actor playing on the desktop.
struct PawPortraitSource {
    let member: RosterMember
    private let customFrames: [CGImage]?
    private let dog: Bool

    init?(member: RosterMember, custom: PhotoPet?) {
        if let pet = member.builtinPet {
            guard Portraits.available else { return nil }
            customFrames = nil
            dog = pet.dog
        } else {
            guard let custom, custom.record.id == member.customID else { return nil }
            customFrames = custom.frames
            dog = custom.record.dog
        }
        self.member = member
    }

    func cells(for item: PawSticker) -> [Int] {
        // Xiaobai raises opposite paws in atlas frames 2 and 3.
        if member == .builtin(.bai), item == .hello { return [3, 3, 0, 3, 3, 0, 1, 0] }
        return item.cells
    }

    // Reserve space above the atlas for a tall hat. Crop to visible pixels after
    // compositing so a sleepy animal and an upright one both fill their card.
    func portrait(cell: Int, look: PetWardrobe, outline: Bool, mood: PawStickerScene.Mood = .plain) throws -> CGImage {
        let failure = PetFailure(PawL10n.tr("这帧动作读取失败，请重新选择伙伴。", "Choose this pet again to reload its poses."))
        guard (0..<48).contains(cell) else { throw failure }
        let mask: CGImage
        if let frames = customFrames { mask = frames[cell] }
        else if let pet = member.builtinPet { mask = Portraits.plainImage(pet: pet, cellID: cell) }
        else { throw failure }
        let width = 512
        guard let g = PawSticker.context(width), let pixels = g.data?.assumingMemoryBound(to: UInt8.self) else { throw failure }
        let rect = CGRect(x: 96, y: 38, width: 320, height: 320)
        g.draw(mask, in: rect)
        if mood != .plain {
            let face = PawWardrobeRenderer.anatomy(for: member, cell: cell, mask: mask, isDog: dog)
            g.saveGState()
            g.translateBy(x: rect.minX, y: rect.maxY)
            g.scaleBy(x: 1, y: -1)
            mood.draw(in: g, face: face)
            g.restoreGState()
        }
        PawWardrobeRenderer.draw(in: g, spriteRect: rect, maskImage: mask, member: member,
                                 cellID: cell, isDog: dog, wardrobe: look)
        g.flush()
        var l = width, r = 0, t = width, b = 0
        for y in 0..<width {
            let row = pixels + y * g.bytesPerRow
            for x in 0..<width where row[x * 4 + 3] > 40 {
                l = min(l,x); r = max(r,x); t = min(t,y); b = max(b,y)
            }
        }
        guard l < r, t < b, let composite = g.makeImage() else { throw failure }
        let crop = CGRect(x: l, y: t, width: r-l+1, height: b-t+1).insetBy(dx: -10, dy: -10)
        let image = outline ? Portraits.outlineImage(composite) : composite
        return image.cropping(to: crop) ?? image
    }
}

enum PawSticker: Int, CaseIterable, Identifiable, Sendable, Codable {
    case hello, love, typing, cheer, rush, sleep
    var id: Int { rawValue }
    var caption: String {
        PawL10n.isEnglish ? ["Got it!", "Hugs", "Typing…", "Yay!", "Gotta go", "Good night"][rawValue]
            : ["收到！", "贴贴", "在敲了", "好耶！", "我先溜了", "晚安啦"][rawValue]
    }
    var cells: [Int] {
        switch self {
        case .hello: return [3, 2, 3, 2, 0, 1, 0, 2]
        case .love: return [15, 0, 1, 0, 15, 0]
        case .typing: return [8, 9, 8, 9, 8, 9]
        case .cheer: return [14, 14, 0, 1, 0, 14]
        case .rush: return [17,18,19,16,17,18,19,16]
        case .sleep: return Array(repeating: 11, count: 8)
        }
    }
    var delay: Double { [0.17,0.21,0.14,0.17,0.11,0.26][rawValue] }
    private var colors: (Int, Int, Int) {
        switch self {
        case .hello: return (0xfff0ce, 0xffd59d, 0xd35820)
        case .love: return (0xffe6ed, 0xffbfd3, 0xd32c58)
        case .typing: return (0xe0f8eb, 0xa0e3d4, 0x136e67)
        case .cheer: return (0xfff6bf, 0xffd761, 0xd74520)
        case .rush: return (0xe1f7ff, 0xa9d8fa, 0x255da6)
        case .sleep: return (0x34315f, 0x746ab0, 0xffdb87)
        }
    }

    static func clean(_ text: String) -> String {
        let line = text.components(separatedBy: .newlines).joined(separator: " ")
        return String(line.prefix(12)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func context(_ side: Int) -> CGContext? {
        CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side*4,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
    }

    static func color(_ value: Int, _ alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat((value >> 16) & 255)/255, green: CGFloat((value >> 8) & 255)/255,
                blue: CGFloat(value & 255)/255, alpha: alpha)
    }

    private func color(_ value: Int, _ alpha: CGFloat = 1) -> CGColor { Self.color(value,alpha) }

    func frame(_ image: CGImage, step: Int, text: String) throws -> CGImage {
        guard let g = Self.context(480) else { throw PetFailure(PawL10n.tr("生成表情时内存不足。", "Pawside ran out of memory making the sticker.")) }
        g.interpolationQuality = .high
        let (top, bottom, accent) = colors
        let phase = CGFloat(step) * 2 * .pi / CGFloat(cells.count)
        let wash = CGGradient(colorsSpace: g.colorSpace, colors: [color(top),color(bottom)] as CFArray, locations: nil)!
        g.drawLinearGradient(wash, start: CGPoint(x: 240, y: 480), end: CGPoint(x: 240, y: 0), options: [])
        drawAccents(in: g, phase: phase, accent: accent)

        let message = Self.clean(text)
        let maxWidth: CGFloat = self == .rush || self == .sleep ? 431 : 396
        let maxHeight: CGFloat = self == .sleep ? 220 : 333
        let fit = min(maxWidth / CGFloat(image.width), maxHeight / CGFloat(image.height))
        let w = CGFloat(image.width) * fit, h = CGFloat(image.height) * fit
        let lift: CGFloat
        switch self {
        case .cheer: lift = 22 * max(0, cos(phase))
        case .typing, .sleep: lift = 0
        default: lift = 5 * sin(phase)
        }
        let shift: CGFloat = self == .rush ? 10 * sin(phase) : 0
        let baseline = (message.isEmpty ? 72 : 109) + (maxHeight-h) * 0.36
        g.saveGState()
        g.setShadow(offset: CGSize(width: 0, height: -6), blur: 8, color: color(0x36213c,0.23))
        g.draw(image, in: CGRect(x: 240 - w/2 + shift, y: baseline + lift, width: w, height: h))
        g.restoreGState()
        if !message.isEmpty { Self.drawLabel(message, in: g) }
        guard let result = g.makeImage() else { throw PetFailure(PawL10n.tr("无法生成这张表情。", "Could not make the sticker.")) }
        return result
    }

    static func drawLabel(_ text: String, in g: CGContext) {
        let font = CTFontCreateWithName("PingFangSC-Semibold" as CFString, 60, nil)
        let string = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color(0x342337)])
        let line = CTLineCreateWithAttributedString(string)
        // Color emoji can be bitmap glyphs, with no outline bounds.
        let glyphs = CTLineGetBoundsWithOptions(line, [.useGlyphPathBounds])
        let box = glyphs.isEmpty ? CTLineGetBoundsWithOptions(line, []) : glyphs
        guard box.width > 0 else { return }
        g.saveGState()
        g.translateBy(x: 240, y: 55)
        let factor = min(1, 406 / box.width, 76 / max(1, box.height))
        g.scaleBy(x: factor, y: factor)
        g.setLineJoin(.round)
        g.setTextDrawingMode(.fillStroke)
        for (width, ink) in [(16, 0xffffff), (3, 0x342337)] {
            g.textPosition = CGPoint(x: -box.midX, y: -box.midY)
            g.setStrokeColor(color(ink))
            g.setLineWidth(CGFloat(width))
            CTLineDraw(line,g)
        }
        g.restoreGState()
    }

    private func drawAccents(in g: CGContext, phase: CGFloat, accent: Int) {
        func star(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ tint: Int) {
            g.setFillColor(color(tint))
            g.move(to: CGPoint(x: x, y: y+r))
            for (dx,dy) in [(1,0),(0,-1),(-1,0),(0,1)] {
                g.addQuadCurve(to: CGPoint(x: x+r*CGFloat(dx)*0.8, y: y+r*CGFloat(dy)), control: CGPoint(x: x,y:y))
            }
            g.fillPath()
        }
        func line(_ x: CGFloat, _ y: CGFloat, _ dx: CGFloat, _ dy: CGFloat) {
            g.move(to: CGPoint(x:x,y:y))
            g.addLine(to: CGPoint(x:x+dx,y:y+dy))
            g.strokePath()
        }
        func heart(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ tilt: CGFloat) {
            g.saveGState()
            g.translateBy(x: x, y: y)
            g.rotate(by: tilt)
            g.scaleBy(x: r,y: r)
            g.move(to: CGPoint(x: 0,y: -1))
            for sign: CGFloat in [1,-1] {
                if sign == -1 { g.move(to: CGPoint(x: 0,y: -1)) }
                g.addCurve(to: CGPoint(x: 0,y: 0.51), control1: CGPoint(x: 1.98*sign,y: 0.48),
                           control2: CGPoint(x: 0.55*sign,y: 1.32))
            }
            g.setFillColor(color(accent)); g.fillPath()
            g.restoreGState()
        }
        g.setStrokeColor(color(accent))
        g.setLineCap(.round)
        g.setLineJoin(.round)
        g.setLineWidth(10)
        let pulse = sin(phase)
        switch self {
        case .hello:
            for i in 0...2 {
                let angle = CGFloat(i)*0.55 + 0.16
                line(349+cos(angle)*46,348+sin(angle)*46,cos(angle)*(27+6*pulse),sin(angle)*(27+6*pulse))
            }
            star(72,355,26+5*pulse,accent)
            star(48,310,15,0xffffff)
        case .love:
            heart(75,366+9*pulse,36+3*pulse,0.26)
            heart(404,323-8*pulse,27-4*pulse,-0.25)
            heart(374,405+10*pulse,17,-0.38)
            star(48,274,15,0xffffff)
        case .typing:
            for sign: CGFloat in [-1,1] {
                let x = 240 + sign * (154 + pulse*6)
                line(x,368,sign*27,-25)
                line(x+sign*27,343,-sign*27,-25)
            }
            for i in 0...2 {
                let x = CGFloat(i)*29+350
                g.setFillColor(color(accent, 0.45+0.4*cos(phase-CGFloat(i)*1.2)))
                g.fillEllipse(in: CGRect(x:x,y:200,width:15,height:15))
            }
        case .cheer:
            for i in 0..<12 {
                let y = CGFloat((i%6)*49+145) + 9*sin(phase+CGFloat(i))
                let x = (i<6 ? 51.0 : 400.0) + 23 * sin(CGFloat(i)*2.41)
                g.setStrokeColor(color([accent,0xffffff,0x198e83][i%3]))
                line(x,y,13*cos(CGFloat(i)+phase),16)
            }
            star(100,423,22+3*pulse,0xffffff)
            star(375,394,26-3*pulse,accent)
        case .rush:
            for i in 0...2 {
                line(46+10*sin(phase+CGFloat(i)), 389-CGFloat(i)*27, [111,64,88][i], 0)
            }
            star(414,389,19+4*pulse,0xffffff)
        case .sleep:
            g.setFillColor(color(accent))
            g.addArc(center: CGPoint(x: 372,y:382),radius:44,startAngle:0.02,endAngle:1.46,clockwise:true)
            g.addQuadCurve(to: CGPoint(x:416,y:383),control:CGPoint(x:356,y:369))
            g.fillPath()
            star(78,385,24+6*pulse,accent)
            star(289,370,15-3*pulse,0xffffff)
            // Stagger two rising sleep marks above the curled-up silhouette.
            g.setStrokeColor(color(0xfff1c9))
            for offset in [0.0, 0.5] {
                let t = (phase / (2 * .pi) + offset).truncatingRemainder(dividingBy: 1)
                let x = 125 + 93*t, y = 343 + 84*t, side = 11 + 22*t
                g.setLineWidth(4 + 3*t)
                g.setAlpha(sin(.pi*t))
                g.move(to: CGPoint(x: x, y: y+side))
                g.addLine(to: CGPoint(x: x+side, y: y+side))
                g.addLine(to: CGPoint(x: x, y: y))
                g.addLine(to: CGPoint(x: x+side, y: y))
                g.strokePath()
            }
            g.setAlpha(1)
        }
    }
}

enum PawStickerFormat: String, CaseIterable, Identifiable {
    case gif = "GIF", jpg = "JPG"
    var id: String { rawValue }
    var type: UTType { self == .gif ? .gif : .jpeg }
    var suffix: String { rawValue.lowercased() }
}

/// The preview and both encoders use the same cells, layout and first frame.
struct PawStickerPack {
    let source: PawPortraitSource
    let look: PetWardrobe
    var captions = PawSticker.allCases.map(\.caption)

    private func card(for item: PawSticker) -> PawStickerCard {
        PawStickerCard(item, caption: captions[item.id])
    }

    func fileTitle(for item: PawSticker) -> String { card(for: item).fileTitle }

    func frames(for card: PawStickerCard, animated: Bool) throws -> [CGImage] {
        switch card.art {
        case .scene(let scene):
            return try scene.render(source: source, look: look, caption: card.caption, animated: animated)
        case .classic(let item):
            var portraits: [Int: CGImage] = [:]
            let cells = source.cells(for: item)
            return try cells.prefix(animated ? cells.count : 1).enumerated().map { step, cell in
                try Task.checkCancellation()
                let image: CGImage
                if let cached = portraits[cell] { image = cached }
                else {
                    image = try source.portrait(cell: cell, look: look, outline: true)
                    portraits[cell] = image
                }
                return try item.frame(image, step: step, text: card.caption)
            }
        }
    }

    func encoded(_ item: PawSticker, format: PawStickerFormat) throws -> Data {
        try encoded(card(for:item),format:format)
    }

    func encoded(_ item: PawStickerCard, format: PawStickerFormat) throws -> Data {
        let images = try frames(for: item, animated: format == .gif)
        let buffer = NSMutableData()
        let failure = PetFailure(PawL10n.tr("表情编码失败，请重试。", "Could not encode this sticker. Try again."))
        guard let writer = CGImageDestinationCreateWithData(buffer, format.type.identifier as CFString, images.count, nil) else { throw failure }
        if format == .gif {
            CGImageDestinationSetProperties(writer, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        }
        for frame in images {
            if format == .gif {
                let timing = [kCGImagePropertyGIFDelayTime: item.delay, kCGImagePropertyGIFUnclampedDelayTime: item.delay]
                CGImageDestinationAddImage(writer, frame, [kCGImagePropertyGIFDictionary: timing] as CFDictionary)
            } else {
                CGImageDestinationAddImage(writer, frame, [kCGImageDestinationLossyCompressionQuality: 0.94] as CFDictionary)
            }
        }
        guard CGImageDestinationFinalize(writer) else { throw failure }
        return buffer as Data
    }

    func saveSet(in parent: URL, format: PawStickerFormat, cards: [PawStickerCard]? = nil) throws -> URL {
        let selected = cards ?? PawSticker.allCases.map(card(for:))
        guard !selected.isEmpty else { throw PetFailure(PawL10n.tr("请先选择一张表情。", "Choose a sticker first.")) }
        let fm = FileManager.default
        let name = "爪爪表情包-" + format.rawValue
        let folder = parent.appendingPathComponent(".paw-" + UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: folder) }
        for (index, item) in selected.enumerated() {
            try autoreleasepool {
                let file = "\(index + 1)-\(item.fileTitle).\(format.suffix)"
                try encoded(item, format: format).write(to: folder.appendingPathComponent(file), options: .atomic)
            }
        }
        // Publish only a complete set. Never merge with an earlier export.
        var index = 1
        while true {
            let destination = parent.appendingPathComponent(index == 1 ? name : "\(name) \(index)", isDirectory: true)
            do {
                try fm.moveItem(at: folder, to: destination)
                return destination
            } catch CocoaError.fileWriteFileExists { index += 1 }
        }
    }
}
