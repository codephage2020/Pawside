import AppKit
import CoreGraphics
import SwiftUI

enum PawFabricTextures {
    private static let cs = CGColorSpace(name: CGColorSpace.sRGB)!

    private static func col(_ hex: Int, _ a: CGFloat = 1.0) -> CGColor {
        CGColor(colorSpace: cs, components: [
            CGFloat((hex >> 16) & 0xFF) / 255.0,
            CGFloat((hex >> 8) & 0xFF) / 255.0,
            CGFloat(hex & 0xFF) / 255.0,
            a
        ])!
    }

    private static func makeTile(size: Int, draw: (CGContext, CGFloat) -> Void) -> CGImage? {
        guard let ctx = CGContext(
            data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        draw(ctx, CGFloat(size))
        return ctx.makeImage()
    }

    // 1. Real Cable-Knit Caramel Wool Yarn Texture (interlocking V-stitches + warm fuzz!)
    static let knitWool: CGImage? = makeTile(size: 48) { g, s in
        g.setFillColor(col(0xC96734, 1.0))
        g.fill(CGRect(x: 0, y: 0, width: s, height: s))
        // Interlocking knit V-loops
        for row in stride(from: 0, to: Int(s), by: 8) {
            for colIdx in stride(from: 0, to: Int(s), by: 12) {
                let x = CGFloat(colIdx), y = CGFloat(row)
                // Dark recess shadow of knit stitch
                g.setStrokeColor(col(0x7E3210, 0.42))
                g.setLineWidth(2.1)
                g.setLineCap(.round)
                g.move(to: CGPoint(x: x + 2, y: y + 1))
                g.addLine(to: CGPoint(x: x + 6, y: y + 6.5))
                g.addLine(to: CGPoint(x: x + 10, y: y + 1))
                g.strokePath()
                // Warm sunlit yarn crest highlight
                g.setStrokeColor(col(0xF0A676, 0.48))
                g.setLineWidth(1.5)
                g.move(to: CGPoint(x: x + 1.5, y: y + 2.2))
                g.addLine(to: CGPoint(x: x + 5.5, y: y + 7.2))
                g.move(to: CGPoint(x: x + 10.5, y: y + 2.2))
                g.addLine(to: CGPoint(x: x + 6.5, y: y + 7.2))
                g.strokePath()
            }
        }
    }

    // 2. Ultra-Fine Cozy Creamy Lambskin Sherpa Fleece (micro-fuzzy plush grain, never big polka dots!)
    static let sherpaFleece: CGImage? = makeTile(size: 32) { g, s in
        g.setFillColor(col(0xF0E6D6, 1.0))
        g.fill(CGRect(x: 0, y: 0, width: s, height: s))
        // Micro fluffy fleece curls with gentle low-contrast warmth
        for row in stride(from: 0, to: Int(s), by: 4) {
            for colIdx in stride(from: 0, to: Int(s), by: 4) {
                let h = (colIdx * 31 + row * 17) % 13
                let px = CGFloat(colIdx) + CGFloat(h % 3) * 0.7
                let py = CGFloat(row) + CGFloat((h / 3) % 3) * 0.7
                let r: CGFloat = 2.4 + CGFloat(h % 3) * 0.6
                let hex = h < 5 ? 0xFFFBF2 : (h < 9 ? 0xE2D3BC : 0xD6C3A8)
                g.setFillColor(col(hex, 0.52))
                g.fillEllipse(in: CGRect(x: px - r, y: py - r, width: r * 2, height: r * 2))
            }
        }
    }

    // 3. Brushed Indigo Denim Twill Weave
    static let denimTwill: CGImage? = makeTile(size: 32) { g, s in
        g.setFillColor(col(0x3E5E88, 1.0))
        g.fill(CGRect(x: 0, y: 0, width: s, height: s))
        g.setStrokeColor(col(0x6D90BA, 0.34))
        g.setLineWidth(1.2)
        for i in stride(from: -Int(s), to: Int(s) * 2, by: 4) {
            g.move(to: CGPoint(x: CGFloat(i), y: 0))
            g.addLine(to: CGPoint(x: CGFloat(i) + s, y: s))
        }
        g.strokePath()
        g.setStrokeColor(col(0x1E3454, 0.32))
        g.setLineWidth(1.0)
        for i in stride(from: -Int(s) + 2, to: Int(s) * 2, by: 4) {
            g.move(to: CGPoint(x: CGFloat(i), y: 0))
            g.addLine(to: CGPoint(x: CGFloat(i) + s, y: s))
        }
        g.strokePath()
    }

    // 4. Authentic Woven Scottish Tartan Wool
    static let tartanWool: CGImage? = makeTile(size: 48) { g, s in
        g.setFillColor(col(0x882924, 1.0))
        g.fill(CGRect(x: 0, y: 0, width: s, height: s))
        // Deep forest green plaid bands
        g.setFillColor(col(0x1B4638, 0.72))
        g.fill(CGRect(x: 0, y: 12, width: s, height: 14))
        g.fill(CGRect(x: 12, y: 0, width: 14, height: s))
        // Subtle navy cross threads
        g.setFillColor(col(0x162438, 0.45))
        g.fill(CGRect(x: 0, y: 17, width: s, height: 4))
        g.fill(CGRect(x: 17, y: 0, width: 4, height: s))
        // Fine warm gold overcheck lines
        g.setStrokeColor(col(0xECC662, 0.82))
        g.setLineWidth(1.6)
        g.move(to: CGPoint(x: 0, y: 36)); g.addLine(to: CGPoint(x: s, y: 36))
        g.move(to: CGPoint(x: 36, y: 0)); g.addLine(to: CGPoint(x: 36, y: s))
        g.strokePath()
        // Fine diagonal wool twill grain
        g.setStrokeColor(col(0xFFFFFF, 0.08))
        g.setLineWidth(0.9)
        for i in stride(from: -Int(s), to: Int(s) * 2, by: 4) {
            g.move(to: CGPoint(x: CGFloat(i), y: 0))
            g.addLine(to: CGPoint(x: CGFloat(i) + s, y: s))
        }
        g.strokePath()
    }

    // 5. Heather Sage-Mint Cotton Hoodie Fleece
    static let mintFleece: CGImage? = makeTile(size: 36) { g, s in
        g.setFillColor(col(0x499E8B, 1.0))
        g.fill(CGRect(x: 0, y: 0, width: s, height: s))
        // Subtle heather cotton micro-flecks
        for y in stride(from: 1, to: Int(s), by: 4) {
            for x in stride(from: 1, to: Int(s), by: 5) {
                let hash = (x * 37 + y * 17) % 11
                g.setFillColor(hash < 5 ? col(0x88DAC6, 0.22) : col(0x225E50, 0.20))
                g.fill(CGRect(x: CGFloat(x + (y % 3)), y: CGFloat(y), width: 2.2, height: 1.4))
            }
        }
    }

    // 6. Woven Natural Straw Hat Texture
    static let strawWeave: CGImage? = makeTile(size: 24) { g, s in
        g.setFillColor(col(0xE6C682, 1.0))
        g.fill(CGRect(x: 0, y: 0, width: s, height: s))
        g.setStrokeColor(col(0xB89042, 0.48))
        g.setLineWidth(1.3)
        for y in stride(from: 2, to: Int(s), by: 5) {
            g.move(to: CGPoint(x: 0, y: CGFloat(y)))
            g.addLine(to: CGPoint(x: s, y: CGFloat(y)))
        }
        g.strokePath()
        g.setStrokeColor(col(0xFFF3CC, 0.45))
        g.setLineWidth(1.0)
        for x in stride(from: 2, to: Int(s), by: 6) {
            g.move(to: CGPoint(x: CGFloat(x), y: 0))
            g.addLine(to: CGPoint(x: CGFloat(x), y: s))
        }
        g.strokePath()
    }
}

// MARK: - Self-Normalized Photographic Shading Transfer Map (Preserves Real 3D Fur Lighting!)

final class PetShadingCache {
    static let shared = PetShadingCache()
    private let lock = NSLock()
    private var maps: [String: CGImage] = [:]
    private static let cs = CGColorSpace(name: CGColorSpace.sRGB)!

    /// Builds a gentle grayscale 3D lighting map normalized around the pet's own mean fur brightness,
    /// so dark cats & white dogs both transfer ONLY their real studio curvature/shadows onto clothing fabric!
    func shadingMap(cacheKey: String, source: CGImage) -> CGImage? {
        lock.lock()
        if let hit = maps[cacheKey] {
            lock.unlock()
            return hit
        }
        lock.unlock()

        let S = 128
        guard let ctx = CGContext(
            data: nil, width: S, height: S, bitsPerComponent: 8, bytesPerRow: S * 4,
            space: Self.cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(source, in: CGRect(x: 0, y: 0, width: S, height: S))
        guard let ptr = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return nil }

        // Pass 1: mean & spread of opaque body luminance
        var sum = 0.0, sumSq = 0.0, count = 0.0
        for i in 0..<(S * S) {
            let a = Double(ptr[i * 4 + 3])
            guard a > 160 else { continue }
            let invA = 255.0 / a
            let r = min(255.0, Double(ptr[i * 4]) * invA)
            let g = min(255.0, Double(ptr[i * 4 + 1]) * invA)
            let b = min(255.0, Double(ptr[i * 4 + 2]) * invA)
            let lum = (0.299 * r + 0.587 * g + 0.114 * b) / 255.0
            sum += lum
            sumSq += lum * lum
            count += 1
        }
        let mean = count > 10 ? sum / count : 0.55
        let variance = max(0.015, (count > 10 ? (sumSq / count - mean * mean) : 0.04))
        let std = sqrt(variance)

        // Pass 2: write gentle self-normalized shading (range 0.72..1.00) so dark fur never muddies light clothes
        for i in 0..<(S * S) {
            let a = ptr[i * 4 + 3]
            if a < 10 {
                ptr[i * 4] = 0; ptr[i * 4 + 1] = 0; ptr[i * 4 + 2] = 0; ptr[i * 4 + 3] = 0
                continue
            }
            let invA = 255.0 / Double(a)
            let r = min(255.0, Double(ptr[i * 4]) * invA)
            let g = min(255.0, Double(ptr[i * 4 + 1]) * invA)
            let b = min(255.0, Double(ptr[i * 4 + 2]) * invA)
            let lum = (0.299 * r + 0.587 * g + 0.114 * b) / 255.0
            let z = max(-1.6, min(1.4, (lum - mean) / std))
            let shade = max(0.70, min(1.00, 0.87 + z * 0.10))
            let premul = UInt8(max(0, min(255, Int((shade * Double(a)).rounded()))))
            ptr[i * 4] = premul
            ptr[i * 4 + 1] = premul
            ptr[i * 4 + 2] = premul
            ptr[i * 4 + 3] = a
        }

        guard let out = ctx.makeImage() else { return nil }
        lock.lock()
        maps[cacheKey] = out
        lock.unlock()
        return out
    }
}

// MARK: - Per-Cell Real Pixel Silhouette Anatomy Fitter

enum WardrobePosture {
    case front          // Upright front-facing (sit, blink, wave, typing, voice, lick, forward)
    case threeQuarter   // Upright turned head (turn, quarter, seated)
    case profile        // Side-on facing RIGHT in raw PNG (step0-3, run0-3, stand, bow, crouch, leap, hunt)
    case lying          // Lying down awake (lie, rest)
    case sleeping       // Curled asleep (sleep, sideSleep)
    case belly          // Upside-down on back (belly, backSleep)

    static func classify(cellID: Int) -> WardrobePosture {
        switch cellID {
        case 0, 1, 2, 3, 8, 9, 14, 15, 36: return .front
        case 12, 37, 47, 61: return .threeQuarter
        case 10, 46: return .lying
        case 11, 49: return .sleeping
        case 23, 48: return .belly
        default: return .profile
        }
    }

    static func isTyping(cellID: Int) -> Bool { cellID == 8 || cellID == 9 }
    static func isWaving(cellID: Int) -> Bool { cellID == 2 || cellID == 3 }
}

struct PetCellAnatomy {
    var posture: WardrobePosture
    let isTyping: Bool
    let isWaving: Bool
    let bounds: CGRect
    var crown: CGPoint
    var eyeCenter: CGPoint
    var headWidth: CGFloat
    var headTilt: CGFloat
    let headFacesRight: Bool
    var neckLeft: CGPoint
    var neckRight: CGPoint
    var neckCenter: CGPoint
    var neckWidth: CGFloat
    var torsoRect: CGRect
    // Actual dorsal spine heights sampled across torso (for ultra-natural curved lying/profile back drape!)
    let spinePoints: [CGPoint]
    var lensSpacing: CGFloat? = nil
    var lensWidth: CGFloat? = nil
    var backCenter: CGPoint? = nil
}

// Eye landmarks for the bundled portraits. The silhouettes alone cannot
// distinguish a tilted muzzle, a raised paw and the tip of an ear.
private enum PortraitFit {
    typealias Eyes = (x: CGFloat, y: CGFloat, spacing: CGFloat, tilt: CGFloat)
    static let landmarks: [RosterMember: [Int: Eyes]] = [
        .builtin(.bai): [
            10:(104,206,44,-0.22), 13:(240,84,31,-0.22), 21:(244,200,24,-0.18),
            0:(181,89,37,-0.23), 1:(181,90,37,-0.23), 2:(176,88,37,-0.23), 3:(172,86,37,-0.23),
            8:(169,94,41,-0.24), 9:(164,94,41,-0.24), 12:(221,81,29,-0.26), 14:(176,55,36,-0.17),
            15:(174,77,37,-0.18), 36:(172,116,28,0), 37:(219,111,24,-0.08),
            60:(261,76,23,-0.13), 61:(185,75,28,-0.04)
        ],
        .builtin(.liu): [
            10:(88,238,43,-0.16), 13:(274,106,33,-0.11), 21:(277,230,23,-0.14),
            0:(124,79,38,-0.08), 1:(124,80,38,-0.08), 2:(127,83,38,-0.18), 3:(125,82,38,-0.18),
            8:(159,95,46,-0.09), 9:(154,97,46,-0.09), 12:(225,75,28,-0.11), 14:(151,54,31,-0.17),
            15:(166,77,36,-0.13), 36:(174,118,29,0), 37:(227,114,27,-0.08),
            59:(288,147,18,-0.11), 60:(255,118,25,-0.11), 61:(206,117,27,-0.07)
        ],
        .builtin(.fan): [
            10:(227,179,52,-0.13), 13:(268,104,35,-0.05), 21:(257,228,29,-0.14),
            0:(198,93,46,-0.11), 1:(188,96,46,-0.11), 2:(186,94,46,-0.11), 3:(177,92,46,-0.15),
            8:(183,102,51,-0.11), 9:(176,100,51,-0.02), 12:(230,80,32,-0.14), 14:(173,56,35,-0.11),
            15:(170,86,40,-0.11), 36:(170,122,27,0), 37:(222,118,25,-0.09),
            60:(245,96,26,-0.06), 61:(192,111,27,-0.05)
        ]
    ]

    // The bundled atlases also include turns, crouches and jumps where a
    // raised paw or curled tail can be above the ears. Coordinates are in
    // 320-point sprite space. The neck and back define the coat's own axis.
    private typealias Profile = (eyeX: CGFloat, eyeY: CGFloat, width: CGFloat, degrees: CGFloat,
                                 napeX: CGFloat, napeY: CGFloat, throatX: CGFloat, throatY: CGFloat,
                                 backX: CGFloat, backY: CGFloat)
    private static let profiles: [RosterMember: [Int: Profile]] = [
        .builtin(.bai): [
              4:(267,138,86,  3, 211,125,252,195,121,188),
              5:(266,135,86,  3, 211,120,252,193,121,188),
              6:(267,144,86,  3, 211,130,252,201,121,190),
              7:(266,136,86,  3, 211,121,252,194,121,188),
             13:(240, 84,94,-10, 170, 89,243,151,109,151),
             16:(268,138,84,  0, 205,125,249,196,119,183),
             17:(269,136,82, -5, 206,126,250,192,112,192),
             18:(260,171,76,  0, 208,155,241,219,117,220),
             19:(269,153,82,  2, 213,138,251,211,112,195),
             20:(220,235,77,  8, 170,205,173,274,103,194),
             21:(244,200,82, -9, 174,178,211,254,108,203),
             22:(153, 37,68,-34, 123, 79,188, 81,145,173),
             24:(257,160,83, 39, 194, 95,225,183,111,153),
             25:(261,209,79, 37, 197,144,229,219,111,191),
             26:(255,171,83, 42, 192,102,222,188,113,155),
             27:(243,222,74, 35, 182,149,213,223,105,196),
             28:(270,265,72, 35, 217,209,241,271,134,248),
             29:(250,203,75, 29, 187,161,211,224,113,218),
             30:(253,253,85, 47, 201,157,218,238,113,175),
             31:(261,269,84, 43, 213,182,221,259,112,165),
             32:(247, 44,82,-24, 188, 94,276, 99,139,166),
             33:(201,106,67,-19, 155,130,210,164,101,194),
             34:(190, 43,69,-20, 135, 73,207, 92,109,181),
             35:(203, 44,69,-23, 146, 78,206,100,106,177),
             37:(219,111,76, -4, 157,103,198,165,115,159),
             38:(246, 99,84, 11, 183, 78,240,160,124,165),
             39:(274,114,77,  8, 215, 88,255,166,116,175),
             40:(275,187,84, 20, 211,145,246,224,116,209),
             41:(277,156,76, 12, 219,127,251,200,110,192),
             42:(278,209,73, 31, 218,155,237,232,123,186),
             43:(269, 56,80, -6, 202, 51,250,120,131,173),
             44:(253,192,79, 41, 193,125,216,205,109,156),
             45:(260,249,80, 42, 202,170,220,241,118,194),
             46:(260,183,80,  7, 196,173,246,247,118,248),
             47:(255, 77,91,  9, 167, 67,241,138,153,174),
             50:(267,131,86,  2, 209,118,251,190,120,182),
             51:(267,133,86,  2, 209,120,251,192,120,182),
             52:(267,130,86,  3, 209,117,251,189,120,182),
             53:(267,136,83,  2, 209,123,251,192,120,188),
             54:(265,123,90,  2, 200,110,243,186,121,177),
             55:(262,152,78,  0, 207,144,244,201,132,206),
             56:(260,137,81,  2, 205,126,243,192,120,192),
             57:(266,119,90,  1, 207,109,247,180,123,173),
             58:(272,140,81,  5, 215,124,255,191,122,188),
             59:(265, 96,84,  5, 202, 82,245,149,124,158),
             60:(250, 77,85,  4, 187, 70,239,136,120,148),
             61:(185, 75,83,  0, 139,114,211,118,148,145)
        ],
        .builtin(.liu): [
              4:(287,181,54,  6, 236,184,260,217,145,211),
              5:(287,181,54,  6, 236,184,260,217,145,211),
              6:(287,181,54,  6, 236,184,260,217,145,211),
              7:(287,181,54,  6, 236,184,260,217,145,211),
             13:(274,106,86, -6, 204,105,245,158,136,147),
             16:(287,187,52,  5, 233,192,255,218,151,211),
             17:(268,190,52, -1, 227,186,241,218,124,215),
             18:(273,205,47,  7, 232,198,245,233,128,232),
             19:(282,194,54,  6, 231,198,249,230,133,219),
             20:(224,231,68, -4, 163,225,174,277,102,179),
             21:(277,230,65, -9, 218,204,236,265,155,213),
             22:(193, 36,54,-29, 169, 70,216, 64,179,156),
             24:(257,165,73, 34, 213,117,222,173,128,162),
             25:(264,231,63, 24, 224,182,230,232,144,189),
             26:(255,165,74, 34, 213,113,222,172,129,161),
             27:(250,240,57, 28, 210,197,213,246,127,201),
             28:(268,277,60, 22, 233,242,229,280,168,251),
             29:(256,230,56, 26, 219,193,227,240,115,224),
             30:(246,256,75, 27, 200,198,207,257,135,201),
             31:(253,275,72, 34, 216,216,208,269,124,198),
             32:(275, 56,64,-24, 226, 91,273, 99,137,164),
             33:(220,139,51,-16, 184,158,216,178,111,204),
             34:(190, 34,54,-25, 151, 70,192, 77,124,164),
             35:(213, 47,56,-30, 172, 79,214, 89,125,165),
             37:(227,114,69, -4, 166,112,198,156,126,163),
             38:(264,103,67,  8, 212, 97,242,136,121,157),
             39:(287,117,54,  4, 233,119,263,151,131,171),
             40:(285,171,63, 12, 226,161,251,201,143,201),
             41:(289,174,53,  5, 235,158,247,203,131,198),
             42:(276,225,55,  4, 234,194,226,230,126,173),
             43:(282, 85,60,  2, 226, 94,258,123,140,182),
             44:(264,196,66, 27, 219,144,221,200,126,172),
             45:(266,249,73, 30, 217,191,218,248,128,201),
             46:(264,173,72, 10, 206,179,250,213,119,226),
             47:(255, 68,81, 14, 178, 87,240,112,163,164),
             50:(287,186,54,  6, 237,189,260,222,145,216),
             51:(287,186,54,  6, 237,189,260,222,145,216),
             52:(287,186,54,  6, 237,189,260,222,145,216),
             53:(287,186,54,  6, 237,189,260,222,145,216),
             54:(284,196,53,  6, 231,194,255,226,144,216),
             55:(259,203,49,  3, 215,201,236,229,131,224),
             56:(277,210,49,  5, 231,207,248,239,136,230),
             57:(284,206,51,  5, 237,204,256,235,145,220),
             58:(280,159,58,  5, 224,159,254,196,143,184),
             59:(280,149,59,  5, 216,146,249,185,125,188),
             60:(243,120,68,  6, 199,115,223,155,124,165),
             61:(206,117,70,  4, 159,127,192,161,139,166)
        ],
        .builtin(.fan): [
              4:(281,180,68,  9, 221,167,252,224,138,208),
              5:(281,176,68,  9, 221,164,252,221,138,207),
              6:(271,182,66,  8, 212,168,247,225,136,209),
              7:(281,179,68,  9, 221,167,252,224,138,209),
             13:(268,104,92, -3, 198, 85,244,153,128,141),
             16:(284,177,61,  5, 230,170,254,213,146,201),
             17:(283,178,61,  2, 229,167,247,212,124,204),
             18:(270,196,50,  8, 223,187,244,221,122,232),
             19:(284,184,60,  8, 230,175,249,219,128,205),
             20:(207,204,68, -5, 149,208,170,254, 97,167),
             21:(257,228,84, -9, 190,194,206,260,133,207),
             22:(192, 48,53,-25, 162, 75,208, 80,160,163),
             24:(258,166,73, 34, 207,112,226,175,107,159),
             25:(266,224,64, 32, 222,171,232,233,118,193),
             26:(253,168,72, 41, 208,111,223,174,110,155),
             27:(242,231,57, 32, 201,178,212,233,118,201),
             28:(270,278,58, 34, 227,239,237,282,169,259),
             29:(262,211,56, 23, 219,172,224,234,122,214),
             30:(248,256,79, 35, 199,187,203,258,131,198),
             31:(259,276,73, 34, 210,210,213,270,130,197),
             32:(273, 56,61,-24, 220, 88,275,102,136,158),
             33:(218,120,55,-22, 178,147,218,161,104,199),
             34:(192, 35,54,-23, 152, 66,195, 77,124,164),
             35:(208, 45,57,-25, 164, 73,206, 87,120,166),
             37:(222,118,68, -5, 159,115,192,156,125,162),
             38:(264,109,68, 11, 208,100,238,142,117,157),
             39:(284,118,63, 12, 228,115,257,159,125,173),
             40:(282,156,60,  7, 224,141,252,190,136,193),
             41:(284,167,55,  3, 231,157,249,204,123,197),
             42:(274,209,55, 16, 227,186,237,233,122,171),
             43:(275, 62,66,  5, 213, 69,252,107,143,167),
             44:(253,194,72, 34, 204,127,220,195,115,168),
             45:(257,246,76, 36, 202,192,211,259,129,203),
             46:(270,182,68, 10, 209,187,244,221,121,246),
             47:(250, 71,77, 15, 172, 92,232,115,158,162),
             50:(284,180,66,  8, 225,171,255,220,141,207),
             51:(284,180,66,  8, 225,171,255,220,141,207),
             52:(284,180,66,  8, 225,171,255,220,141,207),
             53:(284,180,66,  8, 225,171,255,220,141,207),
             54:(282,177,63,  5, 228,169,249,212,147,202),
             55:(281,194,59,  4, 230,186,249,222,129,218),
             56:(270,195,58,  6, 218,187,240,225,130,217),
             57:(282,197,58,  6, 232,187,251,227,136,215),
             58:(282,167,62,  9, 229,156,253,202,134,195),
             59:(279,110,65,  6, 222,103,244,143,122,164),
             60:(232, 96,75,  5, 179, 91,217,143,113,154),
             61:(192,111,73,  0, 146,142,211,157,149,163)
        ]
    ]

    static func adjust(_ a: inout PetCellAnatomy, member: RosterMember, cell: Int) {
        let profile = profiles[member]?[cell]
        let front = landmarks[member]?[cell]
        if let pose = profile {
            a.posture = .profile
            a.headWidth = pose.width
            a.headTilt = pose.degrees * .pi / 180
            a.eyeCenter = CGPoint(x: pose.eyeX, y: pose.eyeY)
            let dx = -pose.width * 0.19, dy = -pose.width * 0.34
            a.crown = CGPoint(x: pose.eyeX + dx * cos(a.headTilt) - dy * sin(a.headTilt),
                              y: pose.eyeY + dx * sin(a.headTilt) + dy * cos(a.headTilt))
            a.neckLeft = CGPoint(x: pose.napeX, y: pose.napeY)
            a.neckRight = CGPoint(x: pose.throatX, y: pose.throatY)
            a.neckCenter = CGPoint(x: (pose.napeX + pose.throatX)/2, y: (pose.napeY + pose.throatY)/2)
            a.neckWidth = hypot(pose.throatX - pose.napeX, pose.throatY - pose.napeY)
            a.backCenter = CGPoint(x: pose.backX, y: pose.backY)
        }
        guard let eyes = front else { return }
        a.eyeCenter = CGPoint(x: eyes.x, y: eyes.y)
        a.headTilt = eyes.tilt
        a.lensSpacing = eyes.spacing
        a.lensWidth = eyes.spacing * 0.80
        let top = cell == 14 ? eyes.y - 23 : eyes.y - eyes.spacing * 1.03
        a.crown = CGPoint(x: eyes.x + sin(eyes.tilt)*(eyes.y - top), y: top)
        if cell == 10 {
            a.headWidth = eyes.spacing * 2.57
            let y = min(274, eyes.y + eyes.spacing * 1.37)
            a.neckWidth = a.headWidth * 0.71
            a.neckCenter = CGPoint(x: eyes.x, y: y)
            a.neckLeft = CGPoint(x: eyes.x - a.neckWidth/2, y: y)
            a.neckRight = CGPoint(x: eyes.x + a.neckWidth/2, y: y)
        } else if cell == 36 || cell == 61 {
            a.posture = .threeQuarter
            a.headWidth = eyes.spacing * 2.7
            a.neckCenter = CGPoint(x: eyes.x, y: eyes.y + 42)
            a.neckWidth = a.headWidth * 0.89
            a.neckLeft = CGPoint(x: a.neckCenter.x - a.neckWidth/2, y: a.neckCenter.y)
            a.neckRight = CGPoint(x: a.neckCenter.x + a.neckWidth/2, y: a.neckCenter.y)
            a.torsoRect = CGRect(x: a.neckLeft.x-7, y: a.neckCenter.y-3, width: a.neckWidth+14, height: 61)
        }
    }
}

final class PetAnatomyCache {
    static let shared = PetAnatomyCache()
    private let lock = NSLock()
    private var cache: [String: PetCellAnatomy] = [:]

    func anatomy(cacheKey: String, image: CGImage, cellID: Int, isDog: Bool, member: RosterMember? = nil) -> PetCellAnatomy {
        lock.lock()
        if let hit = cache[cacheKey] {
            lock.unlock()
            return hit
        }
        lock.unlock()
        var computed = Self.analyze(image: image, cellID: cellID, isDog: isDog)
        if let member { PortraitFit.adjust(&computed, member: member, cell: cellID) }
        lock.lock()
        cache[cacheKey] = computed
        lock.unlock()
        return computed
    }

    static func analyze(image: CGImage, cellID: Int, isDog: Bool) -> PetCellAnatomy {
        let posture = WardrobePosture.classify(cellID: cellID)
        let isTyping = WardrobePosture.isTyping(cellID: cellID)
        let isWaving = WardrobePosture.isWaving(cellID: cellID)

        let G = 80
        let scale: CGFloat = 320.0 / CGFloat(G)
        var alpha = [UInt8](repeating: 0, count: G * G)
        if let ctx = CGContext(
            data: nil, width: G, height: G, bitsPerComponent: 8, bytesPerRow: G * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) {
            ctx.interpolationQuality = .medium
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: G, height: G))
            if let ptr = ctx.data?.assumingMemoryBound(to: UInt8.self) {
                for i in 0..<(G * G) { alpha[i] = ptr[i * 4 + 3] }
            }
        }

        @inline(__always) func opaque(_ gx: Int, _ gy: Int) -> Bool {
            guard gx >= 0, gx < G, gy >= 0, gy < G else { return false }
            return alpha[gy * G + gx] > 115
        }

        var minX = G, maxX = 0, minY = G, maxY = 0
        var colTop = [Int](repeating: G, count: G)
        var colBot = [Int](repeating: -1, count: G)
        var rowLeft = [Int](repeating: G, count: G)
        var rowRight = [Int](repeating: -1, count: G)

        for y in 0..<G {
            for x in 0..<G where opaque(x, y) {
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                if y > maxY { maxY = y }
                if y < colTop[x] { colTop[x] = y }
                if y > colBot[x] { colBot[x] = y }
                if x < rowLeft[y] { rowLeft[y] = x }
                if x > rowRight[y] { rowRight[y] = x }
            }
        }

        guard maxX > minX, maxY > minY else {
            return PetCellAnatomy(
                posture: posture, isTyping: isTyping, isWaving: isWaving,
                bounds: CGRect(x: 60, y: 40, width: 200, height: 260),
                crown: CGPoint(x: 160, y: 66), eyeCenter: CGPoint(x: 160, y: 108),
                headWidth: 105, headTilt: 0, headFacesRight: true,
                neckLeft: CGPoint(x: 118, y: 158), neckRight: CGPoint(x: 202, y: 158),
                neckCenter: CGPoint(x: 160, y: 158), neckWidth: 84,
                torsoRect: CGRect(x: 96, y: 152, width: 128, height: 96),
                spinePoints: []
            )
        }

        let bMinX = CGFloat(minX) * scale
        let bMaxX = CGFloat(maxX + 1) * scale
        let bMinY = CGFloat(minY) * scale
        let bMaxY = CGFloat(maxY + 1) * scale
        let bw = bMaxX - bMinX
        let bh = bMaxY - bMinY
        let bounds = CGRect(x: bMinX, y: bMinY, width: bw, height: bh)

        func spanAround(pxY: CGFloat, centerX: CGFloat, maxHalfSpan: CGFloat) -> (CGFloat, CGFloat) {
            let gy = max(minY, min(maxY, Int((pxY / scale).rounded())))
            let gcx = max(minX, min(maxX, Int((centerX / scale).rounded())))
            let maxG = max(4, Int((maxHalfSpan / scale).rounded()))
            var l = gcx, r = gcx
            if !opaque(gcx, gy) {
                var found = false
                for d in 1...min(10, maxG) {
                    if opaque(gcx - d, gy) { l = gcx - d; r = gcx - d; found = true; break }
                    if opaque(gcx + d, gy) { l = gcx + d; r = gcx + d; found = true; break }
                }
                if !found {
                    let rl = rowLeft[gy] < G ? CGFloat(rowLeft[gy]) * scale : centerX - maxHalfSpan * 0.5
                    let rr = rowRight[gy] >= 0 ? CGFloat(rowRight[gy] + 1) * scale : centerX + maxHalfSpan * 0.5
                    return (max(centerX - maxHalfSpan, rl), min(centerX + maxHalfSpan, rr))
                }
            }
            while l > max(minX, gcx - maxG) && (opaque(l - 1, gy) || (l - 2 >= minX && opaque(l - 2, gy))) { l -= 1 }
            while r < min(maxX, gcx + maxG) && (opaque(r + 1, gy) || (r + 2 <= maxX && opaque(r + 2, gy))) { r += 1 }
            return (CGFloat(l) * scale, CGFloat(r + 1) * scale)
        }

        switch posture {
        case .front, .threeQuarter:
            let headBandEnd = min(maxY, minY + max(4, Int(round(CGFloat(maxY - minY) * 0.26))))
            var sumX: CGFloat = 0, cnt: CGFloat = 0
            for y in minY...headBandEnd {
                for x in minX...maxX where opaque(x, y) { sumX += CGFloat(x); cnt += 1 }
            }
            let roughCX = cnt > 0 ? (sumX / cnt) * scale : bounds.midX

            let earSearchMaxY = min(maxY, minY + max(6, Int(round(CGFloat(maxY - minY) * 0.30))))
            let gRoughCX = Int((roughCX / scale).rounded())
            let halfEarRange = max(5, Int(round(CGFloat(maxX - minX) * 0.34)))

            var earLX = max(minX, gRoughCX - 5), earLY = earSearchMaxY
            for x in max(minX, gRoughCX - halfEarRange)..<max(minX + 1, gRoughCX - 1) {
                if colTop[x] < earLY { earLY = colTop[x]; earLX = x }
            }
            var earRX = min(maxX, gRoughCX + 5), earRY = earSearchMaxY
            for x in min(maxX, gRoughCX + 2)...min(maxX, gRoughCX + halfEarRange) {
                if colTop[x] < earRY { earRY = colTop[x]; earRX = x }
            }

            let eLX = (CGFloat(earLX) + 0.5) * scale, eLY = CGFloat(earLY) * scale
            let eRX = (CGFloat(earRX) + 0.5) * scale, eRY = CGFloat(earRY) * scale
            let earSpan = max(32, eRX - eLX)
            let headCX = (eLX + eRX) * 0.5
            let headTilt = max(-0.20, min(0.20, atan2(eRY - eLY, earSpan)))

            let valleyL = max(minX, earLX + max(1, Int(round(CGFloat(earRX - earLX) * 0.26))))
            let valleyR = min(maxX, earRX - max(1, Int(round(CGFloat(earRX - earLX) * 0.26))))
            var valleyY = min(earLY, earRY)
            if valleyR >= valleyL {
                var deepest = min(earLY, earRY)
                for x in valleyL...valleyR where colTop[x] < G { if colTop[x] > deepest { deepest = colTop[x] } }
                valleyY = deepest
            }
            let minEarY = min(eLY, eRY)
            let crownY = min(minEarY + bh * 0.145, max(minEarY + bh * 0.045, CGFloat(valleyY) * scale))

            let probeEyeY = crownY + bh * (isDog ? 0.125 : 0.115)
            let (hl, hr) = spanAround(pxY: probeEyeY, centerX: headCX, maxHalfSpan: earSpan * 0.85)
            let headW = max(56, min(146, (hr - hl) * 0.65 + earSpan * 1.40 * 0.35))

            let eyeY = crownY + headW * (isDog ? 0.35 : 0.33)
            let eyeCX = (hl + hr) * 0.5 - sin(headTilt) * (headW * 0.11)

            let neckMult: CGFloat = isTyping ? (isDog ? 0.78 : 0.72) : (isDog ? 0.84 : 0.77)
            let clampedNeckY = min(bMaxY - bh * 0.36, max(eyeY + headW * 0.36, crownY + headW * neckMult))
            let (nl, nr) = spanAround(pxY: clampedNeckY, centerX: headCX, maxHalfSpan: headW * 0.58)
            let neckW = max(headW * 0.52, min(headW * 1.00, nr - nl))
            let neckCX = (nl + nr) * 0.5

            // Natural tailored pet sweater torso: measure FULL upper-mid chest/shoulder width so asymmetric 3/4 poses
            // (like Bengal 66!) wrap 100% edge-to-edge across the entire ribcage & back, while staying above low curled tails!
            let torsoTopY = clampedNeckY - headW * 0.04
            let pawClearance = bh * (isTyping ? 0.405 : 0.275)
            let torsoBotY = max(torsoTopY + 34, bMaxY - pawClearance)
            let upperChestY = torsoTopY + (torsoBotY - torsoTopY) * 0.34
            let (ul, ur) = spanAround(pxY: upperChestY, centerX: neckCX, maxHalfSpan: bw * 0.58)
            // Keep lower tail out only when it sticks out way wider than the upper shoulder
            let midTorsoY = torsoTopY + (torsoBotY - torsoTopY) * 0.62
            let (ml, mr) = spanAround(pxY: midTorsoY, centerX: (ul + ur) * 0.5, maxHalfSpan: bw * 0.58)
            let safeL = max(ml, ul - headW * 0.22)
            let safeR = min(mr, ur + headW * 0.22)
            let leftBound = max(neckCX - headW * 0.61, min(ul, safeL) - 4)
            let rightBound = min(neckCX + headW * 0.61, max(ur, safeR) + 4)
            let torsoRect = CGRect(
                x: leftBound,
                y: torsoTopY,
                width: max(neckW * 1.04, rightBound - leftBound),
                height: torsoBotY - torsoTopY
            )

            return PetCellAnatomy(
                posture: posture, isTyping: isTyping, isWaving: isWaving, bounds: bounds,
                crown: CGPoint(x: headCX, y: crownY),
                eyeCenter: CGPoint(x: eyeCX, y: eyeY),
                headWidth: headW, headTilt: headTilt, headFacesRight: true,
                neckLeft: CGPoint(x: neckCX - neckW * 0.48, y: clampedNeckY),
                neckRight: CGPoint(x: neckCX + neckW * 0.48, y: clampedNeckY),
                neckCenter: CGPoint(x: neckCX, y: clampedNeckY),
                neckWidth: neckW,
                torsoRect: torsoRect,
                spinePoints: []
            )

        case .profile:
            let headZoneStart = max(minX, maxX - Int(round(CGFloat(maxX - minX) * 0.34)))
            var earX = maxX - 6, earY = maxY
            for x in headZoneStart...maxX where colTop[x] < earY { earY = colTop[x]; earX = x }
            let eX = (CGFloat(earX) + 0.5) * scale, eY = CGFloat(earY) * scale

            let headW = max(46, min(108, max(24, bMaxX - eX) * 1.46))
            let crown = CGPoint(x: eX + headW * 0.07, y: eY + headW * 0.14)
            let eyeCenter = CGPoint(x: eX + headW * 0.30, y: eY + headW * 0.38)

            let neckTop = CGPoint(x: eX - headW * 0.24, y: eY + headW * 0.54)
            let neckBot = CGPoint(x: eX + headW * 0.15, y: eY + headW * 1.00)
            let neckCenter = CGPoint(x: (neckTop.x + neckBot.x) * 0.5, y: (neckTop.y + neckBot.y) * 0.5)
            let neckW = max(34, hypot(neckBot.x - neckTop.x, neckBot.y - neckTop.y))

            let backLeftX = bMinX + bw * (isDog ? 0.39 : 0.33)
            let backRightX = min(bMaxX - headW * 0.18, eX + headW * 0.16)
            let midGX = max(minX, min(maxX, Int(((backLeftX + backRightX) * 0.5 / scale).rounded())))
            var topSum: CGFloat = 0, botSum: CGFloat = 0, sampleN: CGFloat = 0
            for dx in -2...2 {
                let gx = max(minX, min(maxX, midGX + dx))
                if colTop[gx] < G && colBot[gx] >= 0 {
                    topSum += CGFloat(colTop[gx]) * scale
                    botSum += CGFloat(colBot[gx] + 1) * scale
                    sampleN += 1
                }
            }
            let backTopY = sampleN > 0 ? topSum / sampleN : bMinY + bh * 0.24
            let bellyBotY = sampleN > 0 ? botSum / sampleN : bMaxY - bh * 0.36
            let safeBellyY = min(bMaxY - bh * (isDog ? 0.34 : 0.40), bellyBotY - (isDog ? 2 : 5))
            let safeBackY = max(bMinY, min(backTopY - 4, safeBellyY - 30))

            // Sample smooth spine curve from rump to shoulder
            var spine = [CGPoint]()
            for step in 0...5 {
                let fx = backLeftX + (backRightX - backLeftX) * CGFloat(step) / 5.0
                let gx = max(minX, min(maxX, Int((fx / scale).rounded())))
                let fy = colTop[gx] < G ? CGFloat(colTop[gx]) * scale : safeBackY
                spine.append(CGPoint(x: fx, y: fy))
            }

            let torsoRect = CGRect(
                x: backLeftX, y: safeBackY,
                width: max(46, backRightX - backLeftX),
                height: max(34, safeBellyY - safeBackY)
            )
            return PetCellAnatomy(
                posture: posture, isTyping: false, isWaving: false, bounds: bounds,
                crown: crown, eyeCenter: eyeCenter,
                headWidth: headW, headTilt: 0.08, headFacesRight: true,
                neckLeft: neckTop, neckRight: neckBot,
                neckCenter: neckCenter, neckWidth: neckW,
                torsoRect: torsoRect, spinePoints: spine
            )

        case .lying, .sleeping, .belly:
            let spanX = max(1, maxX - minX)
            var leftTop = G
            for x in minX...(minX + Int(Double(spanX) * 0.46)) where colTop[x] < leftTop { leftTop = colTop[x] }
            var rightTop = G
            for x in (maxX - Int(Double(spanX) * 0.46))...maxX where colTop[x] < rightTop { rightTop = colTop[x] }

            let headOnLeft = leftTop <= rightTop
            let hzL = headOnLeft ? minX : (maxX - Int(Double(spanX) * 0.49))
            let hzR = headOnLeft ? (minX + Int(Double(spanX) * 0.49)) : maxX
            let hzMid = (hzL + hzR) / 2

            var ear1X = hzL, ear1Y = G
            for x in hzL...hzMid where colTop[x] < ear1Y { ear1Y = colTop[x]; ear1X = x }
            var ear2X = hzR, ear2Y = G
            for x in min(hzR, hzMid + 1)...hzR where colTop[x] < ear2Y { ear2Y = colTop[x]; ear2X = x }

            let e1X = (CGFloat(ear1X) + 0.5) * scale, e2X = (CGFloat(ear2X) + 0.5) * scale
            let headCX = (e1X + e2X) * 0.5
            let earSpan = max(24, e2X - e1X)
            let headW = max(56, min(106, earSpan * 1.42))
            let headTilt = max(-0.14, min(0.14, atan2(CGFloat(ear2Y - ear1Y) * scale, earSpan)))

            let vL = min(ear1X, ear2X) + max(1, abs(ear2X - ear1X) / 4)
            let vR = max(ear1X, ear2X) - max(1, abs(ear2X - ear1X) / 4)
            var crownGY = min(ear1Y, ear2Y)
            if vR >= vL {
                for x in vL...vR where colTop[x] < G { if colTop[x] > crownGY { crownGY = colTop[x] } }
            }
            let minEarPxY = CGFloat(min(ear1Y, ear2Y)) * scale
            let crownY = min(minEarPxY + bh * 0.22, max(minEarPxY + bh * 0.08, CGFloat(crownGY) * scale))
            let eyeY = crownY + headW * 0.34
            let neckY = min(bMaxY - bh * 0.14, crownY + headW * 0.76)
            let neckW = headW * 0.68

            // Lying cozy back blanket region following actual spine curve strictly behind the head
            let tMinX = headOnLeft ? (headCX + headW * 0.54) : (bMinX + bw * 0.08)
            let tMaxX = headOnLeft ? (bMaxX - bw * 0.08) : (headCX - headW * 0.54)
            let loX = min(tMinX, tMaxX), hiX = max(tMinX, tMaxX)
            var spine = [CGPoint]()
            if hiX > loX + 16 {
                for step in 0...4 {
                    let fx = loX + (hiX - loX) * CGFloat(step) / 4.0
                    let gx = max(minX, min(maxX, Int((fx / scale).rounded())))
                    let fy = colTop[gx] < G ? CGFloat(colTop[gx]) * scale : bMinY + bh * 0.20
                    spine.append(CGPoint(x: fx, y: fy))
                }
            }
            let torsoRect = CGRect(x: loX, y: bMinY + bh * 0.12, width: max(32, hiX - loX), height: bh * 0.62)

            return PetCellAnatomy(
                posture: posture, isTyping: false, isWaving: false, bounds: bounds,
                crown: CGPoint(x: headCX, y: crownY),
                eyeCenter: CGPoint(x: headCX, y: eyeY),
                headWidth: headW, headTilt: headTilt,
                headFacesRight: !headOnLeft,
                neckLeft: CGPoint(x: headCX - neckW * 0.48, y: neckY),
                neckRight: CGPoint(x: headCX + neckW * 0.48, y: neckY),
                neckCenter: CGPoint(x: headCX, y: neckY),
                neckWidth: neckW,
                torsoRect: torsoRect, spinePoints: spine
            )
        }
    }
}

// MARK: - Photorealistic Silhouette-Clipped Wardrobe Renderer (With Lighting Transfer!)

