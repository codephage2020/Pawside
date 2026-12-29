import AppKit
import CoreText

// Coordinates for facial details use the same 320 pt, top-down rig as the wardrobe.
extension PawStickerScene.Mood {
    func draw(in g: CGContext, face: PetCellAnatomy, isGecko: Bool) {
        guard self != .plain, face.posture != .sleeping, face.posture != .belly else { return }
        let side = face.posture == .profile
        let spacing = face.lensSpacing ?? face.headWidth * (side ? 0.34 : 0.38)
        guard spacing.isFinite, spacing > 3 else { return }
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: face.eyeCenter.x, y: face.eyeCenter.y)
        g.rotate(by: face.headTilt)
        g.scaleBy(x: spacing, y: spacing)
        g.setLineCap(.round)
        g.setLineJoin(.round)
        let eyeY: CGFloat = isGecko ? 0.24 : 0.145
        let sides: [CGFloat] = side ? [0] : [-1, 1]
        func ellipse(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ tint: Int, _ opacity: CGFloat = 1) {
            g.setFillColor(PawSticker.color(tint, opacity))
            g.fillEllipse(in: CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h))
        }
        for sign in sides {
            let x = sign / 2
            let out = sign == 0 ? -1 : sign
            switch self {
            case .shy, .loving, .joy, .cheeky, .proud:
                let cx = x + out * (isGecko ? -0.055 : 0.19)
                let cy = eyeY + (isGecko ? 0.025 : 0.13)
                if isGecko {
                    g.saveGState()
                    g.translateBy(x: cx, y: cy)
                    g.scaleBy(x: 0.78, y: 0.74)
                    g.translateBy(x: -cx, y: -cy)
                }
                let strength: CGFloat = self == .shy ? 0.72 : (self == .joy ? 0.38 : 0.5)
                ellipse(cx, cy, 0.56, 0.25, 0xff5573, strength * 0.25)
                ellipse(cx, cy, 0.46, 0.21, 0xff5979, strength)
                g.setLineWidth(0.036)
                g.setStrokeColor(PawSticker.color(0xfff6e9, 0.88))
                for dx: CGFloat in [-0.10, 0, 0.10] {
                    g.move(to: CGPoint(x: cx + dx - 0.026, y: cy + 0.044))
                    g.addLine(to: CGPoint(x: cx + dx + 0.026, y: cy - 0.044))
                }
                g.strokePath()
                if isGecko { g.restoreGState() }
                if self == .loving {
                    g.saveGState()
                    g.translateBy(x: x, y: 0)
                    g.scaleBy(x: 1, y: -1)
                    StickerInk.heart(in: g, x: 0, y: 0, r: isGecko ? 0.24 : 0.176, angle: out * 0.12)
                    g.restoreGState()
                }
            case .sad, .cry:
                let cx = x + out * 0.05
                let h: CGFloat = self == .cry ? 0.50 : 0.31
                let y = eyeY - 0.045
                g.move(to: CGPoint(x: cx, y: y - 0.04))
                g.addCurve(
                    to: CGPoint(x: cx, y: y + h), control1: CGPoint(x: cx - 0.07, y: y + 0.09),
                    control2: CGPoint(x: cx - 0.30, y: y + h - 0.04))
                g.addCurve(
                    to: CGPoint(x: cx, y: y - 0.04), control1: CGPoint(x: cx + 0.30, y: y + h - 0.04),
                    control2: CGPoint(x: cx + 0.07, y: y + 0.09))
                g.setFillColor(PawSticker.color(0x56c9ff, 0.91))
                g.setStrokeColor(PawSticker.color(0xffffff, 0.96))
                g.setLineWidth(0.025)
                g.drawPath(using: .fillStroke)
                ellipse(cx - 0.052, y + h - 0.11, 0.059, 0.08, 0xffffff)
                ellipse(x - 0.038, -0.025, 0.077, 0.077, 0xffffff, 0.93)
            case .angry, .confused, .nervous, .shocked, .dizzy:
                let y = -eyeY - 0.075
                if self == .dizzy {
                    g.setStrokeColor(PawSticker.color(0x402a53))
                    g.setLineWidth(0.058)
                    for i in 0...32 {
                        let t = CGFloat(i) / 32
                        let a = t * 4 * .pi
                        let p = CGPoint(x: x + cos(a) * t * 0.25, y: sin(a) * t * 0.25)
                        if i == 0 { g.move(to: p) } else { g.addLine(to: p) }
                    }
                    g.strokePath()
                    continue
                }
                let slope: CGFloat = self == .angry ? 0.16 : (self == .nervous ? -0.11 : 0)
                let dy: CGFloat = self == .confused && out == 1 ? -0.15 : 0
                let arch: CGFloat = self == .angry ? 0 : 0.13
                for (thick, tint) in [(0.104, 0xffffff), (0.061, 0x422734)] {
                    g.setStrokeColor(PawSticker.color(tint))
                    g.setLineWidth(thick)
                    g.move(to: CGPoint(x: x - out * 0.21, y: y + dy + slope * 0.62))
                    g.addQuadCurve(
                        to: CGPoint(x: x + out * 0.21, y: y + dy - slope * 0.62), control: CGPoint(x: x, y: y + dy - arch))
                    g.strokePath()
                }
                if self == .shocked { ellipse(x - 0.035, -0.035, 0.10, 0.10, 0xffffff) }
            case .tired:
                ellipse(x, eyeY + 0.025, 0.36, 0.085, 0x4c4d9a, 0.43)
            default: break
            }
        }
    }
}

extension PawStickerScene.Move {
    // Each pass cycles through distinct poses from the four source atlases.
    // Start on an expressive key pose for a useful still and chat thumbnail.
    fileprivate var poses: [Int] {
        switch self {
        case .wave: return [3, 2, 3, 2, 0, 1, 0, 2]
        case .wink: return [1, 1, 0, 0, 0, 0, 1, 0]
        case .tilt: return [0, 0, 1, 0, 0, 0, 1, 0]
        case .nod: return [1, 0, 0, 1, 1, 0, 0, 0]
        case .shake: return [0, 0, 1, 0, 0, 0, 1, 0]
        case .bow: return [40, 40, 21, 13, 39, 13, 40, 40]
        case .clap: return [2, 3, 2, 0, 2, 3, 2, 0]
        case .dance: return [3, 2, 0, 14, 3, 2, 0, 14]
        case .spin: return [37, 38, 39, 4, 5, 38, 37, 36]
        case .heart: return [3, 3, 2, 0, 1, 0, 2, 3]
        case .kiss: return [15, 15, 0, 1, 0, 1, 0, 15]
        case .lick: return [15, 15, 0, 0, 1, 0, 14, 15]
        case .beg: return [43, 43, 45, 2, 1, 0, 2, 43]
        case .call: return [14, 14, 0, 1, 14, 0, 0, 14]
        case .type: return [8, 9, 8, 9, 8, 9, 8, 9]
        case .sprint: return [17, 18, 19, 16, 17, 18, 19, 16]
        case .stroll: return [5, 6, 7, 4, 5, 6, 7, 4]
        case .leap: return [22, 22, 42, 40, 21, 28, 41, 22]
        case .pounce: return [29, 30, 31, 24, 25, 28, 41, 29]
        case .fly: return [35, 34, 35, 29, 35, 34, 35, 29]
        case .stretch: return [20, 20, 20, 13, 39, 40, 21, 20]
        case .roll: return [23, 23, 46, 10, 46, 23, 23, 23]
        case .belly: return [23, 23, 23, 23, 23, 23, 23, 23]
        case .sleep: return [11, 11, 11, 11, 11, 11, 11, 11]
        case .lie: return [10, 10, 46, 46, 21, 46, 10, 10]
        case .sneak: return [25, 24, 25, 26, 27, 24, 25, 24]
        case .bat: return [26, 27, 24, 26, 27, 44, 45, 24]
        case .sniff: return [31, 30, 31, 24, 31, 31, 24, 30]
        case .peek: return [0, 1, 0, 0, 1, 0, 0, 0]
        case .stare: return [0, 0, 0, 1, 0, 0, 0, 0]
        case .stomp: return [36, 36, 3, 36, 36, 36, 3, 36]
        case .shiver: return [0, 0, 1, 0, 0, 1, 0, 0]
        case .eat: return [15, 14, 15, 0, 1, 0, 14, 15]
        case .sit: return [0, 0, 1, 0, 36, 0, 0, 0]
        case .lookUp: return [32, 32, 33, 34, 32, 47, 12, 32]
        }
    }
}

private struct StickerMotion {
    var x: CGFloat = 0, y: CGFloat = 0, angle: CGFloat = 0, zoom: CGFloat = 1
    var mirror = false
    init(_ move: PawStickerScene.Move, step: Int, phase: CGFloat) {
        let beat = cos(phase)
        let swing = sin(phase)
        let fast = cos(2 * phase)
        switch move {
        case .spin:
            // A running turn on an ellipse, with the far poses smaller than the near arc.
            x = 36 * swing
            y = 24 - beat * 23
            zoom = 0.84 + 0.12 * beat
            mirror = (4...6).contains(step)
            angle = -swing * 0.08
        case .leap, .pounce:
            let t = CGFloat((step + 2) % 8) / 4
            y = (move == .leap ? 68 : 49) * max(0, 4 * t * (1 - t)) - 14
            zoom = 0.88
            x = move == .leap ? 0 : 44 * sin(phase)
        case .fly:
            x = 38 * swing
            y = 18 * beat
            zoom = 0.90
            angle = -0.09 * swing
        case .dance, .clap:
            x = 24 * beat
            y = 7 + 11 * fast
            angle = -0.15 * beat
            mirror = step >= 4
            zoom = 0.93
        case .roll:
            angle = -phase
            zoom = 0.78
            x = -30 * swing
        case .belly:
            angle = beat * 0.13
            x = 12 * beat
        case .tilt:
            angle = 0.23 * beat
            x = -14 * beat
            zoom = 0.91
        case .nod, .beg:
            y = -12 * fast
            angle = 0.036 * fast
            zoom = 0.95 + 0.03 * fast
        case .stomp:
            y = 12 - 14 * fast
            angle = 0.065 * beat
            zoom = 0.92
        case .shake:
            x = 15 * fast
            angle = fast * 0.09
        case .shiver:
            x = step.isMultiple(of: 2) ? 6 : -6
            angle = 0.025 * fast
        case .peek:
            x = 78 - 50 * beat
            y = -28 + 36 * beat
            angle = 0.21
            zoom = 0.89
        case .sprint, .stroll, .sneak:
            x = (move == .sprint ? 25 : 15) * swing
            y = 4 * fast
            zoom = 0.92
        case .sniff, .bat:
            x = 13 * fast
            y = 5 * fast
        case .bow, .stretch:
            angle = -0.08 * beat
            y = -6 * beat
        case .lie, .sleep: zoom = 0.975 + 0.025 * beat
        case .call, .kiss, .stare, .heart:
            zoom = 0.946 + 0.054 * beat
            y = 5 * beat
        case .eat, .lick:
            y = 6 * fast
            angle = 0.044 * fast
        case .wink, .sit, .wave, .type, .lookUp:
            y = 4 * swing
            angle = move == .wink ? 0.1 * beat : 0
        }
    }
}

extension PawStickerScene {
    private struct SpriteKey: Hashable {
        let cell: Int
        let mood: Mood
    }

    func render(source: PawPortraitSource, look: PetWardrobe, caption: String, animated: Bool) throws -> [CGImage] {
        guard (1...3).contains(beats.count) else { throw PetFailure("这组动作不完整，请重新生成。") }
        var cache: [SpriteKey: CGImage] = [:]
        var frames: [CGImage] = []
        for beat in beats {
            let cells = beat.move.poses
            var wardrobe = look
            if beat.mood == .cool && wardrobe.eyewear == .none { wardrobe.eyewear = .sunglasses }
            for (i, cell) in cells.enumerated() {
                try Task.checkCancellation()
                let key = SpriteKey(cell: cell, mood: beat.mood)
                let image: CGImage
                if let cached = cache[key] {
                    image = cached
                } else {
                    image = try source.portrait(cell: cell, look: wardrobe, outline: true, mood: beat.mood)
                    cache[key] = image
                }
                let frame = try autoreleasepool {
                    try renderFrame(image, beat: beat, step: i, count: cells.count, caption: PawSticker.clean(caption))
                }
                frames.append(frame)
                if !animated { return frames }
            }
        }
        return frames
    }

    private func renderFrame(_ image: CGImage, beat: Beat, step: Int, count: Int, caption: String) throws -> CGImage {
        guard let g = PawSticker.context(480) else { throw PetFailure("无法创建表情画布。") }
        let phase = CGFloat(step) * 2 * .pi / CGFloat(count)
        let motion = StickerMotion(beat.move, step: step, phase: phase)
        let ink = StickerInk(g: g, phase: phase, palette: palette)
        ink.background()
        ink.particles(effect)
        g.interpolationQuality = .high
        let w = CGFloat(image.width)
        let h = CGFloat(image.height)
        let room: CGFloat = caption.isEmpty ? 392 : 326
        let scale = min(404 / w, room / h) * motion.zoom
        let cx: CGFloat = 240 + (left ? -motion.x : motion.x)
        let cy: CGFloat = (caption.isEmpty ? 240 : 275) + motion.y
        let mirror = motion.mirror != left
        g.saveGState()
        g.clip(to: CGRect(x: 0, y: caption.isEmpty ? 0 : 95, width: 480, height: 480))
        g.translateBy(x: cx, y: cy)
        if mirror { g.scaleBy(x: -1, y: 1) }
        g.rotate(by: motion.angle)
        g.setShadow(offset: CGSize(width: 0, height: -6), blur: 8, color: PawSticker.color(0x392035, 0.22))
        g.draw(image, in: CGRect(x: -w * scale / 2, y: -h * scale / 2, width: w * scale, height: h * scale))
        g.restoreGState()
        ink.foreground(beat: beat, prop: prop, left: left, centerX: cx)
        if !caption.isEmpty { PawSticker.drawLabel(caption, in: g) }
        guard let result = g.makeImage() else { throw PetFailure("无法生成表情。") }
        return result
    }
}

extension PawStickerScene.Palette {
    var inks: (Int, Int, Int) {
        switch self {
        case .honey: return (0xffefce, 0xffce94, 0xe35c24)
        case .pink: return (0xffe9f0, 0xffbad3, 0xde306b)
        case .mint: return (0xe1faea, 0x94e2cb, 0x067c70)
        case .ice: return (0xe4f7ff, 0x9acbff, 0x356cce)
        case .lilac: return (0xf3eaff, 0xc9b5ff, 0x7c46c6)
        case .cherry: return (0xffeedb, 0xff8f80, 0xb62c3d)
        case .lemon: return (0xfffac5, 0xffda58, 0xd45710)
        case .night: return (0x292855, 0x71629f, 0xffda73)
        case .white: return (0xffffff, 0xffffff, 0x8861b6)
        case .dark: return (0x191628, 0x080911, 0xffc774)
        }
    }
}

private struct StickerInk {
    let g: CGContext
    let phase: CGFloat
    let palette: PawStickerScene.Palette
    private var accent: Int { palette.inks.2 }

    func background() {
        let (a, b, _) = palette.inks
        let tones = [PawSticker.color(a), PawSticker.color(b)] as CFArray
        if let wash = CGGradient(colorsSpace: g.colorSpace, colors: tones, locations: nil) {
            g.drawLinearGradient(wash, start: CGPoint(x: 240, y: 480), end: CGPoint(x: 240, y: 0), options: [])
        }
    }

    static func heart(in g: CGContext, x: CGFloat, y: CGFloat, r: CGFloat, angle: CGFloat) {
        g.saveGState()
        g.translateBy(x: x, y: y)
        g.rotate(by: angle)
        g.scaleBy(x: r, y: r)
        g.move(to: CGPoint(x: 0, y: -0.95))
        g.addCurve(to: CGPoint(x: 0, y: 0.46), control1: CGPoint(x: 2.03, y: 0.39), control2: CGPoint(x: 0.53, y: 1.43))
        g.addCurve(to: CGPoint(x: 0, y: -0.95), control1: CGPoint(x: -0.53, y: 1.43), control2: CGPoint(x: -2.03, y: 0.39))
        g.closePath()
        g.setFillColor(PawSticker.color(0xf03167))
        g.setStrokeColor(PawSticker.color(0xffffff))
        g.setLineWidth(0.11)
        g.drawPath(using: .fillStroke)
        g.setFillColor(PawSticker.color(0xffffff, 0.80))
        g.fillEllipse(in: CGRect(x: -0.65, y: 0.34, width: 0.22, height: 0.16))
        g.restoreGState()
    }

    private func symbol(_ text: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ tilt: CGFloat = 0, emoji: Bool = false) {
        let face = CTFontCreateWithName((emoji ? "AppleColorEmoji" : "AvenirNext-Heavy") as CFString, size, nil)
        let string = NSAttributedString(string: text, attributes: [.font: face, .foregroundColor: PawSticker.color(accent)])
        let line = CTLineCreateWithAttributedString(string)
        let box = CTLineGetBoundsWithOptions(line, emoji ? [] : [.useGlyphPathBounds])
        g.saveGState()
        g.translateBy(x: x, y: y)
        g.rotate(by: tilt)
        g.textMatrix = .identity
        g.setLineJoin(.round)
        if !emoji {
            g.setLineWidth(max(4, size * 0.12))
            g.setStrokeColor(PawSticker.color(0xffffff))
            g.setTextDrawingMode(.stroke)
            g.textPosition = CGPoint(x: -box.midX, y: -box.midY)
            CTLineDraw(line, g)
            g.setTextDrawingMode(.fill)
        }
        g.textPosition = CGPoint(x: -box.midX, y: -box.midY)
        CTLineDraw(line, g)
        g.restoreGState()
    }

    private func sparkle(_ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ color: Int) {
        let c = CGPoint(x: x, y: y)
        g.setFillColor(PawSticker.color(color))
        g.move(to: CGPoint(x: x, y: y + size))
        for p in [
            CGPoint(x: x + size * 0.8, y: y), CGPoint(x: x, y: y - size), CGPoint(x: x - size * 0.8, y: y),
            CGPoint(x: x, y: y + size),
        ] {
            g.addQuadCurve(to: p, control: c)
        }
        g.fillPath()
    }

    func particles(_ effect: PawStickerScene.Effect) {
        let pulse = cos(phase)
        let t = phase / (2 * .pi)
        g.saveGState()
        defer { g.restoreGState() }
        g.setLineCap(.round)
        g.setLineJoin(.round)
        switch effect {
        case .none: break
        case .hearts:
            for (x, y, r) in [(70.0, 354.0, 34.0), (394.0, 402.0, 24.0), (428.0, 347.0, 14.0), (54.0, 205.0, 18.0)] {
                Self.heart(in: g, x: x, y: y + sin(phase + x) * 9, r: r * (1 + 0.12 * pulse), angle: x < 240 ? 0.22 : -0.24)
            }
        case .stars:
            for i in 0..<9 {
                let a = CGFloat(i)
                let x: CGFloat = (i % 2 == 0 ? 66 : 414) + sin(a * 3.4) * 36
                let y: CGFloat = 127 + a * 38
                sparkle(x, y, 18 + 8 * sin(phase + a), i % 3 == 0 ? accent : 0xffffff)
            }
        case .party, .petals, .snow, .rain, .bubbles:
            for i in 0..<32 {
                let k = CGFloat(i)
                let fraction = (k * 0.317 + t).truncatingRemainder(dividingBy: 1)
                let x = 28 + (k * 95.3).truncatingRemainder(dividingBy: 427) + sin(phase + 3 * k) * 14
                let y = 105 + (effect == .bubbles ? fraction : (1 - fraction)) * 356
                g.saveGState()
                g.translateBy(x: x, y: y)
                g.setAlpha(min(1, sin(.pi * fraction) * 2.5))
                switch effect {
                case .party:
                    g.rotate(by: phase + k)
                    g.setFillColor(PawSticker.color([0xf15c75, 0x16877e, 0xffffff, 0xffb100, accent][i % 5]))
                    g.fill(CGRect(x: -4, y: -10, width: 8, height: 20))
                case .petals:
                    g.rotate(by: phase + k)
                    g.setFillColor(PawSticker.color(i % 3 == 0 ? 0xffffff : 0xff78aa))
                    g.fillEllipse(in: CGRect(x: -6, y: -13, width: 12, height: 26))
                case .snow:
                    let r = CGFloat(3 + i % 7)
                    g.setFillColor(PawSticker.color(0xffffff, 0.9))
                    g.fillEllipse(in: CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r))
                case .rain:
                    g.setLineWidth(4)
                    g.setStrokeColor(PawSticker.color(i % 2 == 0 ? 0xffffff : 0x528ddb, 0.84))
                    g.move(to: .zero)
                    g.addLine(to: CGPoint(x: 7, y: 18))
                    g.strokePath()
                default:
                    let r = CGFloat(5 + (i * 3) % 19)
                    let rect = CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r)
                    g.setLineWidth(2.3)
                    g.setFillColor(PawSticker.color(0xffffff, 0.26))
                    g.fillEllipse(in: rect)
                    g.setStrokeColor(PawSticker.color(0xffffff, 0.87))
                    g.strokeEllipse(in: rect)
                    g.setFillColor(PawSticker.color(0xffffff))
                    g.fillEllipse(in: CGRect(x: -r * 0.6, y: r * 0.21, width: r * 0.38, height: r * 0.38))
                }
                g.restoreGState()
            }
        case .speed:
            for i in 0..<9 {
                let k = CGFloat(i)
                let y = 148 + k * 34
                let x = (i % 2 == 0 ? 30.0 : 350.0) + 13 * cos(k + phase)
                g.setLineWidth(i % 3 == 0 ? 7 : 4)
                g.setStrokeColor(PawSticker.color(i % 3 == 1 ? accent : 0xffffff, 0.83))
                g.move(to: CGPoint(x: x, y: y))
                g.addLine(to: CGPoint(x: x + CGFloat(60 + i % 4 * 12), y: y + 6))
                g.strokePath()
            }
        case .question, .surprise:
            let mark = effect == .question ? "?" : "!"
            symbol(mark, 77, 370 + 10 * pulse, 91, 0.24)
            symbol(mark, 395, 399 - 10 * pulse, 64, -0.19)
            symbol(mark, 432, 338 + 7 * pulse, 39, -0.38)
        case .sleep:
            symbol("z", 337, 312 + 6 * pulse, 42, 0.2)
            symbol("Z", 376, 356 + 9 * pulse, 54, 0.14)
            symbol("Z", 409, 414 + 10 * pulse, 67, -0.04)
            symbol("🌙", 75, 387, 68, 0, emoji: true)
        case .music:
            symbol("♫", 82, 348 + 16 * pulse, 78, 0.13)
            symbol("♪", 391, 386 - 13 * pulse, 84, -0.24)
            symbol("♪", 424, 190 + 16 * pulse, 51, -0.16)
        case .fire, .lightning:
            let icon = effect == .fire ? "🔥" : "⚡️"
            for sign: CGFloat in [-1, 1] {
                symbol(icon, 240 + sign * 164, 354 + 17 * sign * pulse, 82 + 8 * pulse, -sign * 0.25, emoji: true)
                symbol(icon, 240 + sign * 192, 192 - 9 * sign * pulse, 53 - 6 * pulse, sign * 0.17, emoji: true)
            }
        }
    }

    func foreground(beat: PawStickerScene.Beat, prop: PawStickerScene.Prop, left: Bool, centerX: CGFloat) {
        let pulse = cos(phase)
        if beat.move == .spin {
            g.saveGState()
            g.setLineCap(.round)
            g.setStrokeColor(PawSticker.color(0xffffff, 0.90))
            g.setLineWidth(5)
            g.setLineDash(phase: -phase * 14, lengths: [35, 9, 7, 9])
            g.move(to: CGPoint(x: 52, y: 232))
            g.addCurve(to: CGPoint(x: 428, y: 252), control1: CGPoint(x: 40, y: 126), control2: CGPoint(x: 456, y: 165))
            g.strokePath()
            g.restoreGState()
            sparkle(420, 240 + 8 * pulse, 23, accent)
        }
        if beat.move == .heart {
            Self.heart(in: g, x: centerX, y: 209 + 8 * pulse, r: 47 + 7 * pulse, angle: 0.12 * sin(phase))
        } else if beat.move == .kiss {
            let t = phase / (2 * .pi)
            Self.heart(in: g, x: 314 + 112 * t, y: 308 + 88 * t, r: 26 + 14 * t, angle: -0.18)
        } else if beat.move == .clap {
            for sign: CGFloat in [-1, 1] {
                sparkle(240 + sign * 82, 232 + 12 * pulse, 20 + 9 * cos(phase * 2), 0xffc600)
            }
        }
        if beat.mood == .angry { symbol("💢", 365, 372 + 6 * pulse, 54, 0, emoji: true) }
        if beat.mood == .nervous { symbol("💦", 365, 376 + 9 * pulse, 63, 0, emoji: true) }
        let icon: String
        switch prop {
        case .none: return
        case .ball: icon = "🎾"
        case .fish: icon = "🐟"
        case .cake: icon = "🎂"
        case .flower: icon = "🌹"
        case .envelope: icon = "🧧"
        case .coffee: icon = "☕️"
        case .gift: icon = "🎁"
        case .star: icon = "🪄"
        }
        let sign: CGFloat = left ? -1 : 1
        let x: CGFloat = prop == .ball ? 240 + sign * (145 + 40 * sin(phase)) : centerX + sign * 65
        let y: CGFloat = prop == .ball ? 141 + 86 * (1 - pulse) : (beat.move == .eat ? 253 : 188) + 8 * pulse
        symbol(icon, x, y, prop == .ball ? 70 : 92, 0.1 * pulse, emoji: true)
    }
}
