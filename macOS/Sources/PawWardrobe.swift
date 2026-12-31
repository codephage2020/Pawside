import AppKit
import CoreGraphics
import SwiftUI

// MARK: - Style Tags & Gameplay Metadata

enum WardrobeStyleTag: String, CaseIterable, Codable, Identifiable {
    case cozy, academic, cool, elegant, outdoor, royal
    var id: String { rawValue }
    var title: String {
        switch self {
        case .cozy: return PawL10n.tr("暖绒软萌", "Cozy")
        case .academic: return PawL10n.tr("学院乖巧", "Preppy")
        case .cool: return PawL10n.tr("街头酷盖", "Street style")
        case .elegant: return PawL10n.tr("法式优雅", "Chic")
        case .outdoor: return PawL10n.tr("元气出游", "Outdoors")
        case .royal: return PawL10n.tr("皇家贵气", "Royal")
        }
    }
}

// MARK: - Wardrobe Item Catalog (4 Independent Slots + Photorealistic Textures)

enum PawHat: String, CaseIterable, Codable, Identifiable {
    case none, beret, beanie, strawHat, crown, bow, chef, santa
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: return PawL10n.tr("不戴头饰", "No hat")
        case .beret: return PawL10n.tr("法式贝雷帽", "Red beret")
        case .beanie: return PawL10n.tr("暖绒毛线帽", "Knit beanie")
        case .strawHat: return PawL10n.tr("夏日草编帽", "Straw hat")
        case .crown: return PawL10n.tr("金丝小皇冠", "Gold crown")
        case .bow: return PawL10n.tr("丝绒蝴蝶结", "Velvet bow")
        case .chef: return PawL10n.tr("主厨小高帽", "Chef’s hat")
        case .santa: return PawL10n.tr("冬日小红帽", "Santa hat")
        }
    }
    var tags: [WardrobeStyleTag] {
        switch self {
        case .none: return []
        case .beret: return [.elegant, .academic]
        case .beanie: return [.cozy, .outdoor]
        case .strawHat: return [.outdoor, .elegant]
        case .crown: return [.royal, .elegant]
        case .bow: return [.cozy, .elegant]
        case .chef: return [.cozy, .academic]
        case .santa: return [.cozy, .royal]
        }
    }
    var accentColor: Color {
        switch self {
        case .none: return PawTheme.muted
        case .beret: return Color(red: 0.72, green: 0.24, blue: 0.20)
        case .beanie: return Color(red: 0.84, green: 0.44, blue: 0.25)
        case .strawHat: return Color(red: 0.84, green: 0.67, blue: 0.35)
        case .crown: return Color(red: 0.88, green: 0.66, blue: 0.16)
        case .bow: return Color(red: 0.82, green: 0.26, blue: 0.32)
        case .chef: return Color(red: 0.76, green: 0.74, blue: 0.70)
        case .santa: return Color(red: 0.78, green: 0.16, blue: 0.18)
        }
    }
}

enum PawEyewear: String, CaseIterable, Codable, Identifiable {
    case none, roundGold, sunglasses, heartShades, goggles
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: return PawL10n.tr("不戴眼镜", "No glasses")
        case .roundGold: return PawL10n.tr("金丝圆框镜", "Gold frames")
        case .sunglasses: return PawL10n.tr("酷黑墨镜", "Sunglasses")
        case .heartShades: return PawL10n.tr("桃心粉墨镜", "Heart shades")
        case .goggles: return PawL10n.tr("复古飞行镜", "Aviator goggles")
        }
    }
    var tags: [WardrobeStyleTag] {
        switch self {
        case .none: return []
        case .roundGold: return [.academic, .elegant]
        case .sunglasses: return [.cool, .outdoor]
        case .heartShades: return [.cool, .elegant]
        case .goggles: return [.outdoor, .cool]
        }
    }
    var accentColor: Color {
        switch self {
        case .none: return PawTheme.muted
        case .roundGold: return Color(red: 0.78, green: 0.58, blue: 0.20)
        case .sunglasses: return Color(red: 0.20, green: 0.20, blue: 0.22)
        case .heartShades: return Color(red: 0.86, green: 0.34, blue: 0.48)
        case .goggles: return Color(red: 0.28, green: 0.56, blue: 0.72)
        }
    }
}

enum PawNeckwear: String, CaseIterable, Codable, Identifiable {
    case none, plaidScarf, bowtie, bellCollar, sailorTie, pearl
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: return PawL10n.tr("不戴颈饰", "No neckwear")
        case .plaidScarf: return PawL10n.tr("苏格兰围巾", "Plaid scarf")
        case .bowtie: return PawL10n.tr("英伦丝绒领结", "Velvet bow tie")
        case .bellCollar: return PawL10n.tr("金铃铛项圈", "Bell collar")
        case .sailorTie: return PawL10n.tr("航海红领巾", "Sailor scarf")
        case .pearl: return PawL10n.tr("奶油珍珠链", "Pearls")
        }
    }
    var tags: [WardrobeStyleTag] {
        switch self {
        case .none: return []
        case .plaidScarf: return [.cozy, .elegant]
        case .bowtie: return [.academic, .royal]
        case .bellCollar: return [.cozy, .cool]
        case .sailorTie: return [.outdoor, .academic]
        case .pearl: return [.royal, .elegant]
        }
    }
    var accentColor: Color {
        switch self {
        case .none: return PawTheme.muted
        case .plaidScarf: return Color(red: 0.74, green: 0.20, blue: 0.18)
        case .bowtie: return Color(red: 0.22, green: 0.34, blue: 0.54)
        case .bellCollar: return Color(red: 0.82, green: 0.50, blue: 0.20)
        case .sailorTie: return Color(red: 0.80, green: 0.22, blue: 0.22)
        case .pearl: return Color(red: 0.84, green: 0.80, blue: 0.72)
        }
    }
}

enum PawOutfit: String, CaseIterable, Codable, Identifiable {
    case none, knitSweater, sherpa, sailor, hoodie, overalls, cape, tartanVest, raincoat
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: return PawL10n.tr("脱下衣服", "No outfit")
        case .knitSweater: return PawL10n.tr("焦糖麻花毛衣", "Knit sweater")
        case .sherpa: return PawL10n.tr("羊羔绒小熊衫", "Teddy fleece")
        case .sailor: return PawL10n.tr("海军水手服", "Sailor suit")
        case .hoodie: return PawL10n.tr("薄荷连帽卫衣", "Mint hoodie")
        case .overalls: return PawL10n.tr("牛仔背带装", "Overalls")
        case .cape: return PawL10n.tr("丝绒小红斗篷", "Velvet cape")
        case .tartanVest: return PawL10n.tr("学院格纹马甲", "Plaid vest")
        case .raincoat: return PawL10n.tr("小黄鸭雨衣", "Duck raincoat")
        }
    }
    var tags: [WardrobeStyleTag] {
        switch self {
        case .none: return []
        case .knitSweater: return [.cozy, .elegant]
        case .sherpa: return [.cozy, .outdoor]
        case .sailor: return [.outdoor, .academic]
        case .hoodie: return [.cool, .cozy]
        case .overalls: return [.outdoor, .cool]
        case .cape: return [.royal, .elegant]
        case .tartanVest: return [.academic, .elegant]
        case .raincoat: return [.outdoor, .cozy]
        }
    }
    var accentColor: Color {
        switch self {
        case .none: return PawTheme.muted
        case .knitSweater: return Color(red: 0.78, green: 0.42, blue: 0.22)
        case .sherpa: return Color(red: 0.82, green: 0.70, blue: 0.54)
        case .sailor: return Color(red: 0.20, green: 0.34, blue: 0.56)
        case .hoodie: return Color(red: 0.22, green: 0.58, blue: 0.50)
        case .overalls: return Color(red: 0.27, green: 0.42, blue: 0.62)
        case .cape: return Color(red: 0.76, green: 0.19, blue: 0.20)
        case .tartanVest: return Color(red: 0.58, green: 0.24, blue: 0.20)
        case .raincoat: return Color(red: 0.90, green: 0.70, blue: 0.12)
        }
    }
}

struct PetWardrobe: Codable, Equatable {
    var hat: PawHat = .none
    var eyewear: PawEyewear = .none
    var neck: PawNeckwear = .none
    var outfit: PawOutfit = .none
    // Optional per-pet fine-fit calibration (in 320px sprite space)
    var hatOffsetY: Double = 0.0
    var outfitLength: Double = 0.0
    var glassesOffsetY = 0.0
    var glassesScale = 1.0
    var neckOffsetY = 0.0

    /// Keep this pet's fit when changing individual items or the whole set.
    func wearing(_ pieces: PetWardrobe) -> Self {
        var result = self
        result.hat = pieces.hat
        result.eyewear = pieces.eyewear
        result.neck = pieces.neck
        result.outfit = pieces.outfit
        return result
    }

    var defaultFit: Self { Self.empty.wearing(self) }

    static let empty = PetWardrobe()

    init(
        hat: PawHat = .none,
        eyewear: PawEyewear = .none,
        neck: PawNeckwear = .none,
        outfit: PawOutfit = .none,
        hatOffsetY: Double = 0.0,
        outfitLength: Double = 0.0
    ) {
        self.hat = hat
        self.eyewear = eyewear
        self.neck = neck
        self.outfit = outfit
        self.hatOffsetY = hatOffsetY
        self.outfitLength = outfitLength
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hat = try c.decodeIfPresent(PawHat.self, forKey: .hat) ?? .none
        eyewear = try c.decodeIfPresent(PawEyewear.self, forKey: .eyewear) ?? .none
        neck = try c.decodeIfPresent(PawNeckwear.self, forKey: .neck) ?? .none
        outfit = try c.decodeIfPresent(PawOutfit.self, forKey: .outfit) ?? .none
        func fit(_ key: CodingKeys, _ range: ClosedRange<Double>, fallback: Double = 0) throws -> Double {
            let value = try c.decodeIfPresent(Double.self, forKey: key) ?? fallback
            return min(range.upperBound, max(range.lowerBound, value))
        }
        hatOffsetY = try fit(.hatOffsetY, -18...18)
        outfitLength = try fit(.outfitLength, -12...14)
        glassesOffsetY = try fit(.glassesOffsetY, -16...16)
        glassesScale = try fit(.glassesScale, 0.7...1.3, fallback: 1)
        neckOffsetY = try fit(.neckOffsetY, -14...14)
    }

    var isEmpty: Bool {
        hat == .none && eyewear == .none && neck == .none && outfit == .none
    }

    var equippedCount: Int {
        (hat != .none ? 1 : 0) + (eyewear != .none ? 1 : 0) + (neck != .none ? 1 : 0) + (outfit != .none ? 1 : 0)
    }

    var allTags: [WardrobeStyleTag] {
        hat.tags + eyewear.tags + neck.tags + outfit.tags
    }

    var summary: String {
        let items = [
            outfit != .none ? outfit.title : nil,
            hat != .none ? hat.title : nil,
            eyewear != .none ? eyewear.title : nil,
            neck != .none ? neck.title : nil
        ].compactMap { $0 }
        return items.isEmpty ? PawL10n.tr("原生态", "Natural") : items.joined(separator: " · ")
    }

    func reactionLine(petName: String, isDog: Bool) -> String {
        if isEmpty { return PawL10n.tr("\(petName)抖了抖毛：「还是裸奔最凉快！」", "\(petName) shakes out their fur. “Ah, a little breeze!”") }
        if outfit == .raincoat { return PawL10n.tr("\(petName)：「下雨也不怕淋湿蓬松毛毛啦！」", "\(petName) says, “Let’s go splash in puddles!”") }
        if hat == .crown || outfit == .cape { return PawL10n.tr("\(petName)抬起小下巴：「优雅，实在太优雅了～」", "\(petName) lifts their chin. “Your Highness has arrived.”") }
        if eyewear == .sunglasses { return PawL10n.tr("\(petName)酷酷回头：「今日出街气场全开！」", "\(petName) looks over their shoulder. “See you downtown!”") }
        if eyewear == .roundGold || outfit == .tartanVest { return PawL10n.tr("\(petName)推推眼镜：「今天也要陪你认真写代码！」", "\(petName) adjusts their glasses. “Ready to code?”") }
        if outfit == .sherpa || outfit == .knitSweater { return PawL10n.tr("\(petName)蹭蹭你：「软乎乎的，好暖和呀～」", "\(petName) snuggles up. “So soft and warm.”") }
        if outfit == .sailor || hat == .strawHat { return PawL10n.tr("\(petName)：「准备好一起出海吹海风了吗？」", "\(petName) asks, “Ready to set sail?”") }
        if hat == .beret { return PawL10n.tr("\(petName)：「左岸咖啡馆首席模特已就位！」", "\(petName) strikes a pose. “Meet you at the café.”") }
        if outfit == .overalls || eyewear == .goggles { return PawL10n.tr("\(petName)：「背带扣好，准备去草坪探险！」", "\(petName) says, “Buckle up. We’re off to the meadow!”") }
        return isDog ? PawL10n.tr("\(petName)开心摇尾巴：「新衣服真合身，汪！」", "\(petName) wags their tail. “A perfect fit!”") : PawL10n.tr("\(petName)眯眼呼噜：「勉强满意，再摸摸头吧～」", "\(petName) purrs. “That’ll do. More pats, please.”")
    }
}


enum PawWardrobeRenderer {
    private static let cs = CGColorSpace(name: CGColorSpace.sRGB)!

    private static func cgColor(_ hex: Int, _ a: CGFloat = 1.0) -> CGColor {
        CGColor(colorSpace: cs, components: [
            CGFloat((hex >> 16) & 0xFF) / 255.0,
            CGFloat((hex >> 8) & 0xFF) / 255.0,
            CGFloat(hex & 0xFF) / 255.0,
            a
        ])!
    }

    private static func grad(_ stops: [(CGFloat, Int, CGFloat)]) -> CGGradient {
        CGGradient(colorsSpace: cs, colors: stops.map { cgColor($0.1, $0.2) } as CFArray, locations: stops.map { $0.0 })!
    }

    static func anatomy(for member: RosterMember, cell cellID: Int, mask maskImage: CGImage, isDog: Bool) -> PetCellAnatomy {
        let cacheKey = "\(member.id)-\(cellID)"
        return PetAnatomyCache.shared.anatomy(cacheKey: cacheKey, image: maskImage, cellID: cellID, isDog: isDog, member: member)
    }

    static func draw(
        in g: CGContext,
        spriteRect: CGRect,
        maskImage: CGImage,
        member: RosterMember,
        cellID: Int,
        isDog: Bool,
        wardrobe: PetWardrobe
    ) {
        guard !wardrobe.isEmpty else { return }
        let cacheKey = "\(member.id)-\(cellID)"
        let a = anatomy(for: member, cell: cellID, mask: maskImage, isDog: isDog)

        // 1. PHOTOREALISTIC TAILORED BODY OUTFIT
        // Clipped strictly to BOTH the pet's real fur mask AND the tailored garment silhouette,
        // with self-normalized studio lighting transfer (.multiply) touching ONLY the fabric!
        if wardrobe.outfit != .none && a.posture != .sleeping && a.posture != .belly {
            let shadingMap = PetShadingCache.shared.shadingMap(cacheKey: cacheKey, source: maskImage)
            let (garmentPath, bounds) = buildGarmentPath(anatomy: a, lengthAdjust: CGFloat(wardrobe.outfitLength))

            g.saveGState()
            g.clip(to: spriteRect, mask: maskImage)

            // Draw garment in 320x320 top-down coordinates
            g.saveGState()
            g.translateBy(x: spriteRect.minX, y: spriteRect.maxY)
            g.scaleBy(x: spriteRect.width / 320.0, y: -spriteRect.height / 320.0)
            drawOutfit(wardrobe.outfit, in: g, anatomy: a, path: garmentPath, bounds: bounds)
            g.restoreGState()

            // Transfer the pet's ACTUAL 3D studio lighting strictly INSIDE garmentPath (ZERO effect on head, paws, or tail!)
            if let shadingMap {
                g.saveGState()
                // Clip to garmentPath in 320x320 space, then restore transform to draw shadingMap in spriteRect
                let toSprite = CGAffineTransform(translationX: spriteRect.minX, y: spriteRect.maxY)
                    .scaledBy(x: spriteRect.width / 320.0, y: -spriteRect.height / 320.0)
                if let transformedGarment = garmentPath.copy(using: [toSprite]) {
                    g.addPath(transformedGarment)
                    g.clip()
                    g.setBlendMode(.multiply)
                    g.setAlpha(0.62)
                    g.draw(shadingMap, in: spriteRect)
                }
                g.restoreGState()
            }
            g.restoreGState()
        }

        // Switch into 320x320 top-down coords for dimensional textured accessories
        g.saveGState()
        g.translateBy(x: spriteRect.minX, y: spriteRect.maxY)
        g.scaleBy(x: spriteRect.width / 320.0, y: -spriteRect.height / 320.0)

        // 2. NECKWEAR (with soft fur-nestled contact shadow)
        if wardrobe.neck != .none && a.posture != .sleeping && a.posture != .belly {
            g.saveGState()
            g.translateBy(x: 0, y: wardrobe.neckOffsetY)
            drawNeckwear(wardrobe.neck, in: g, anatomy: a)
            g.restoreGState()
        }

        // 3. EYEWEAR (sleek translucent Liquid Glass lenses + subtle bridge shadow on fur)
        if wardrobe.eyewear != .none && a.posture != .sleeping && a.posture != .belly {
            g.saveGState()
            g.translateBy(x: a.eyeCenter.x, y: a.eyeCenter.y + wardrobe.glassesOffsetY)
            g.scaleBy(x: wardrobe.glassesScale, y: wardrobe.glassesScale)
            g.translateBy(x: -a.eyeCenter.x, y: -a.eyeCenter.y)
            drawEyewear(wardrobe.eyewear, in: g, anatomy: a)
            g.restoreGState()
        }

        // 4. HEADWEAR (textured wool/straw/metal + soft forehead cast shadow onto fur!)
        if wardrobe.hat != .none && a.posture != .sleeping && a.posture != .belly {
            drawHat(wardrobe.hat, in: g, anatomy: a, offsetY: CGFloat(wardrobe.hatOffsetY))
        }

        g.restoreGState()
    }

    // MARK: - 1. Tailored Silhouettes & Textured Fabrics

    private static func buildGarmentPath(anatomy a: PetCellAnatomy, lengthAdjust: CGFloat) -> (CGPath, CGRect) {
        var r = a.torsoRect
        r.size.height = max(28, r.size.height + lengthAdjust)
        let p = CGMutablePath()

        if let back = a.backCenter {
            // Cut the coat along the body, keeping the face and paws clear
            // when an animal leans down, stretches or stands on its hind feet.
            let dx = a.neckCenter.x - back.x, dy = a.neckCenter.y - back.y
            let span = max(1, hypot(dx,dy))
            func point(_ along: CGFloat, _ depth: CGFloat) -> CGPoint {
                CGPoint(x: back.x + (dx*along - dy*depth)/span, y: back.y + (dy*along + dx*depth)/span)
            }
            let radius = a.headWidth * 0.54
            p.move(to: a.neckLeft)
            p.addQuadCurve(to: a.neckRight, control: point(span + 8, 0))
            p.addQuadCurve(to: point(-lengthAdjust, radius * 0.83), control: point(span * 0.45, radius * 1.07))
            p.addQuadCurve(to: point(-lengthAdjust, -radius), control: point(-lengthAdjust - 22, 0))
            p.addQuadCurve(to: a.neckLeft, control: point(span * 0.46, -radius * 1.45))
            p.closeSubpath()
            r = p.boundingBoxOfPath
        } else if a.posture == .profile {
            let topBack = CGPoint(x: r.minX + 14, y: r.minY - 5)
            let collarTop = CGPoint(x: a.neckLeft.x + 2, y: a.neckLeft.y - 4)
            let chestFront = CGPoint(x: a.neckRight.x + 6, y: min(r.maxY - 2, a.neckRight.y + 6))
            // Armhole arch sweeping cleanly UP & BEHIND the front elbow so front leg swings 100% freely!
            let armholeTop = CGPoint(x: a.neckRight.x - 14, y: a.neckRight.y - 4)
            let bellyFront = CGPoint(x: r.maxX - 20, y: r.maxY)
            let bellyMid = CGPoint(x: r.midX, y: r.maxY + 1)
            let rumpHem = CGPoint(x: r.minX + 12, y: r.maxY - r.height * 0.24)
            let rumpCurve = CGPoint(x: r.minX - 6, y: r.midY - 2)

            p.move(to: topBack)
            p.addQuadCurve(to: collarTop, control: CGPoint(x: r.midX + 6, y: r.minY - 8))
            p.addQuadCurve(to: chestFront, control: CGPoint(x: a.neckCenter.x + 10, y: a.neckCenter.y + 2))
            p.addQuadCurve(to: bellyFront, control: armholeTop)
            p.addQuadCurve(to: rumpHem, control: bellyMid)
            p.addQuadCurve(to: topBack, control: rumpCurve)
            p.closeSubpath()
        } else if a.posture == .lying {
            // Smooth cozy back sweater hugging the curved dorsal arch behind the shoulders (leaves lower paws & tail free!)
            let leftX = r.minX + 6
            let rightX = r.maxX - 6
            let topY = r.minY - 2
            let botY = r.maxY - r.height * 0.14
            p.move(to: CGPoint(x: leftX, y: topY + r.height * 0.24))
            p.addQuadCurve(to: CGPoint(x: rightX, y: topY + r.height * 0.24), control: CGPoint(x: r.midX, y: topY - 12))
            p.addQuadCurve(to: CGPoint(x: rightX - 6, y: botY), control: CGPoint(x: rightX + 6, y: topY + (botY - topY) * 0.55))
            p.addQuadCurve(to: CGPoint(x: leftX + 6, y: botY), control: CGPoint(x: r.midX, y: botY + 6))
            p.addQuadCurve(to: CGPoint(x: leftX, y: topY + r.height * 0.24), control: CGPoint(x: leftX - 6, y: topY + (botY - topY) * 0.55))
            p.closeSubpath()
        } else {
            // Front / ThreeQuarter: scooped ribbed collar + full shoulder-to-back wrap (clipped cleanly by maskImage!)
            let neckDip = a.neckWidth * 0.22
            let topY = a.neckCenter.y - 2
            let botY = r.maxY
            let shoulderL = CGPoint(x: r.minX - 6, y: topY + 2)
            let shoulderR = CGPoint(x: r.maxX + 6, y: topY + 2)
            let inset = min(16, r.width * 0.14)
            let hemL = CGPoint(x: r.minX + inset, y: botY - 7)
            let hemR = CGPoint(x: r.maxX - inset, y: botY - 7)

            p.move(to: shoulderL)
            p.addQuadCurve(to: shoulderR, control: CGPoint(x: a.neckCenter.x, y: topY + neckDip))
            p.addCurve(to: hemR, control1: CGPoint(x: r.maxX - inset, y: topY + (botY - topY) * 0.36),
                       control2: CGPoint(x: r.maxX - 2, y: botY - 14))
            p.addQuadCurve(to: hemL, control: CGPoint(x: r.midX, y: botY + 10))
            p.addCurve(to: shoulderL, control1: CGPoint(x: r.minX + 2, y: botY - 14),
                       control2: CGPoint(x: r.minX + inset, y: topY + (botY - topY) * 0.36))
            p.closeSubpath()
        }
        return (p, r)
    }

    private static func drawOutfit(_ outfit: PawOutfit, in g: CGContext, anatomy original: PetCellAnatomy,
                                   path garmentPath: CGPath, bounds: CGRect) {
        // Soft ambient-occlusion shadow cast by the garment hem onto the pet's fur right beneath it!
        g.saveGState()
        g.setShadow(offset: CGSize(width: 0, height: 4.0), blur: 7.0, color: cgColor(0x1E120A, 0.38))
        g.addPath(garmentPath)
        g.setFillColor(cgColor(0x000000, 0.25))
        g.fillPath()
        g.restoreGState()

        g.saveGState()
        g.addPath(garmentPath)
        g.clip()

        // Keep the weave, stripes and hem aligned with the spine through a jump.
        var a = original, r = bounds
        if let back = a.backCenter {
            let angle = atan2(a.neckCenter.y - back.y, a.neckCenter.x - back.x)
            let transform = CGAffineTransform(translationX: back.x, y: back.y).rotated(by: angle)
            var inverse = transform.inverted()
            if let local = garmentPath.copy(using: &inverse) {
                g.concatenate(transform)
                r = local.boundingBoxOfPath
                a.neckLeft = a.neckLeft.applying(inverse)
                a.neckRight = a.neckRight.applying(inverse)
                a.neckCenter = a.neckCenter.applying(inverse)
            }
        }

        switch outfit {
        case .none: break
        case .knitSweater: drawKnitSweater(in: g, rect: r, anatomy: a)
        case .sherpa: drawSherpaVest(in: g, rect: r, anatomy: a)
        case .sailor: drawSailorSuit(in: g, rect: r, anatomy: a)
        case .hoodie: drawHoodie(in: g, rect: r, anatomy: a)
        case .overalls: drawOveralls(in: g, rect: r, anatomy: a)
        case .cape: drawCape(in: g, rect: r, anatomy: a)
        case .tartanVest: drawTartanVest(in: g, rect: r, anatomy: a)
        case .raincoat: drawRaincoat(in: g, rect: r, anatomy: a)
        }

        // Natural soft fabric drapery folds + 3D studio cylindrical falloff
        if a.posture == .profile {
            let wrap = grad([(0.0, 0xFFFBF5, 0.18), (0.32, 0x000000, 0.00), (0.76, 0x24140A, 0.16), (1.0, 0x160C05, 0.36)])
            g.drawLinearGradient(wrap, start: CGPoint(x: r.midX, y: r.minY), end: CGPoint(x: r.midX, y: r.maxY), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        } else {
            let cyl = grad([(0.0, 0x22140B, 0.32), (0.22, 0x000000, 0.00), (0.48, 0xFFF9F0, 0.16), (0.78, 0x000000, 0.00), (1.0, 0x22140B, 0.34)])
            g.drawLinearGradient(cyl, start: CGPoint(x: r.minX, y: r.midY), end: CGPoint(x: r.maxX, y: r.midY), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            // Realistic soft chin-fur shadow falling right onto the upper collar/chest!
            let chinShade = grad([(0.0, 0x24140A, 0.44), (0.38, 0x24140A, 0.10), (1.0, 0x24140A, 0.00)])
            g.drawLinearGradient(chinShade, start: CGPoint(x: a.neckCenter.x, y: a.neckCenter.y - 2), end: CGPoint(x: a.neckCenter.x, y: a.neckCenter.y + 30), options: [])
        }
        g.restoreGState()

        // Tailored Ribbed Collar Trim hugging the scooped neckline
        drawCollarTrim(outfit, in: g, rect: bounds, anatomy: original)
    }

    private static func drawCollarTrim(_ outfit: PawOutfit, in g: CGContext, rect r: CGRect, anatomy a: PetCellAnatomy) {
        guard a.posture != .lying else { return }
        let trimCol: CGColor
        switch outfit {
        case .knitSweater: trimCol = cgColor(0xF2DEC4, 0.96)
        case .sherpa: trimCol = cgColor(0xC28B56, 0.96)
        case .sailor: trimCol = cgColor(0xFFFFFF, 0.96)
        case .hoodie: trimCol = cgColor(0x22705E, 0.96)
        case .overalls: trimCol = cgColor(0xFBF6EE, 0.96)
        case .cape: trimCol = cgColor(0xFFFBF2, 0.98)
        case .tartanVest: trimCol = cgColor(0xFAF3E6, 0.96)
        case .raincoat: trimCol = cgColor(0xD69408, 0.96)
        case .none: return
        }
        g.saveGState()
        g.setLineCap(.round)
        if a.posture == .profile {
            g.setShadow(offset: CGSize(width: -2, height: 1), blur: 3, color: cgColor(0x221208, 0.34))
            g.setStrokeColor(trimCol)
            g.setLineWidth(6.5)
            g.move(to: CGPoint(x: a.neckLeft.x + 2, y: a.neckLeft.y - 3))
            g.addQuadCurve(to: CGPoint(x: a.neckRight.x + 10, y: min(r.maxY, a.neckRight.y + 10)), control: CGPoint(x: a.neckCenter.x + 12, y: a.neckCenter.y + 3))
            g.strokePath()
        } else {
            // Plush sherpa fluff collar for cape; stitched knit rib collar for sweaters
            if outfit == .cape {
                let steps = 9
                for i in 0...steps {
                    let t = CGFloat(i) / CGFloat(steps)
                    let mt = 1 - t
                    let x0 = r.minX + 4, x1 = r.maxX - 4
                    let y0 = a.neckCenter.y + 2, yc = a.neckCenter.y + a.neckWidth * 0.22
                    let px = mt * mt * x0 + 2 * mt * t * a.neckCenter.x + t * t * x1
                    let py = mt * mt * y0 + 2 * mt * t * yc + t * t * y0
                    g.setFillColor(cgColor(0xFFFBF4, 0.96))
                    g.fillEllipse(in: CGRect(x: px - 6.5, y: py - 5.5, width: 13, height: 11))
                }
            } else {
                g.setShadow(offset: CGSize(width: 0, height: 2), blur: 3.5, color: cgColor(0x221208, 0.32))
                g.setStrokeColor(trimCol)
                g.setLineWidth(6.5)
                g.move(to: CGPoint(x: r.minX + 2, y: a.neckCenter.y + 2))
                g.addQuadCurve(to: CGPoint(x: r.maxX - 2, y: a.neckCenter.y + 2), control: CGPoint(x: a.neckCenter.x, y: a.neckCenter.y + a.neckWidth * 0.22))
                g.strokePath()
            }
        }
        g.restoreGState()
    }

    private static func drawKnitSweater(in g: CGContext, rect r: CGRect, anatomy a: PetCellAnatomy) {
        if let tile = PawFabricTextures.knitWool {
            g.draw(tile, in: CGRect(x: 0, y: 0, width: 32, height: 32), byTiling: true)
        } else {
            g.setFillColor(cgColor(0xC6622E, 1.0))
            g.fill(r.insetBy(dx: -30, dy: -30))
        }
        // Nordic Fair-Isle cream diamond band across upper chest
        let bandY = r.minY + r.height * 0.30
        g.setStrokeColor(cgColor(0xFAF0DC, 0.78))
        g.setLineWidth(2.4)
        g.move(to: CGPoint(x: r.minX - 20, y: bandY - 5)); g.addLine(to: CGPoint(x: r.maxX + 20, y: bandY - 5))
        g.move(to: CGPoint(x: r.minX - 20, y: bandY + 5)); g.addLine(to: CGPoint(x: r.maxX + 20, y: bandY + 5))
        g.strokePath()
        // Little diamond motif
        g.setFillColor(cgColor(0xFFF6E6, 0.85))
        var dx = r.minX - 10
        while dx < r.maxX + 16 {
            let d = CGMutablePath()
            d.move(to: CGPoint(x: dx, y: bandY - 3.5))
            d.addLine(to: CGPoint(x: dx + 3.5, y: bandY))
            d.addLine(to: CGPoint(x: dx, y: bandY + 3.5))
            d.addLine(to: CGPoint(x: dx - 3.5, y: bandY))
            d.closeSubpath()
            g.addPath(d); g.fillPath()
            dx += 11
        }
        // Cream ribbed knit bottom cuff with vertical rib lines
        let cuffRect = CGRect(x: r.minX - 30, y: r.maxY - 12, width: r.width + 60, height: 18)
        g.setFillColor(cgColor(0xF2E2CA, 0.96))
        g.fill(cuffRect)
        g.setStrokeColor(cgColor(0xBDA282, 0.45))
        g.setLineWidth(1.4)
        var rx = r.minX - 20
        while rx < r.maxX + 20 {
            g.move(to: CGPoint(x: rx, y: cuffRect.minY)); g.addLine(to: CGPoint(x: rx, y: cuffRect.maxY))
            rx += 5
        }
        g.strokePath()
    }

    private static func drawSherpaVest(in g: CGContext, rect r: CGRect, anatomy a: PetCellAnatomy) {
        if let tile = PawFabricTextures.sherpaFleece {
            g.draw(tile, in: CGRect(x: 0, y: 0, width: 22, height: 22), byTiling: true)
        } else {
            g.setFillColor(cgColor(0xF0E6D6, 1.0))
            g.fill(r.insetBy(dx: -30, dy: -30))
        }
        // Caramel suede hem piping
        g.setFillColor(cgColor(0xB8824D, 0.94))
        g.fill(CGRect(x: r.minX - 30, y: r.maxY - 9, width: r.width + 60, height: 14))
        // Subtle stitched teddy-bear patch centered over chest
        if a.posture == .front || a.posture == .threeQuarter {
            let pw: CGFloat = min(28, r.width * 0.28), ph: CGFloat = 20
            let px = a.neckCenter.x - pw * 0.5, py = r.minY + r.height * 0.36
            let pocket = CGPath(roundedRect: CGRect(x: px, y: py, width: pw, height: ph), cornerWidth: 5, cornerHeight: 5, transform: nil)
            g.setFillColor(cgColor(0xC28B56, 0.90))
            g.addPath(pocket); g.fillPath()
            g.fillEllipse(in: CGRect(x: a.neckCenter.x - 8.5, y: py - 4, width: 7, height: 7))
            g.fillEllipse(in: CGRect(x: a.neckCenter.x + 1.5, y: py - 4, width: 7, height: 7))
            g.setFillColor(cgColor(0x4E2E16, 0.9))
            g.fillEllipse(in: CGRect(x: a.neckCenter.x - 4.2, y: py + 6, width: 2.2, height: 2.2))
            g.fillEllipse(in: CGRect(x: a.neckCenter.x + 2.0, y: py + 6, width: 2.2, height: 2.2))
            g.fillEllipse(in: CGRect(x: a.neckCenter.x - 1.8, y: py + 9.5, width: 3.6, height: 2.6))
        }
    }

    private static func drawSailorSuit(in g: CGContext, rect r: CGRect, anatomy a: PetCellAnatomy) {
        let ivory = grad([(0.0, 0xFFFDF8, 0.98), (1.0, 0xE7DFCE, 0.98)])
        g.drawLinearGradient(ivory, start: CGPoint(x: r.midX, y: r.minY), end: CGPoint(x: r.midX, y: r.maxY), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])

        let collarH = max(24, r.height * 0.46)
        let navy = cgColor(0x1E3A63, 0.96)
        if a.posture == .profile {
            g.setFillColor(navy)
            g.fill(CGRect(x: r.minX - 10, y: r.minY - 10, width: r.width + 40, height: collarH * 0.80))
            g.setStrokeColor(cgColor(0xFFFFFF, 0.94))
            g.setLineWidth(2.2)
            for dy in [collarH * 0.58, collarH * 0.70] {
                g.move(to: CGPoint(x: r.minX - 10, y: r.minY - 10 + dy))
                g.addLine(to: CGPoint(x: r.maxX + 30, y: r.minY - 10 + dy))
            }
            g.strokePath()
        } else {
            let bib = CGMutablePath()
            bib.move(to: CGPoint(x: a.neckCenter.x - r.width * 0.48, y: a.neckCenter.y - 4))
            bib.addLine(to: CGPoint(x: a.neckCenter.x + r.width * 0.48, y: a.neckCenter.y - 4))
            bib.addLine(to: CGPoint(x: a.neckCenter.x, y: a.neckCenter.y + collarH))
            bib.closeSubpath()
            g.setFillColor(navy)
            g.addPath(bib); g.fillPath()

            g.setStrokeColor(cgColor(0xFFFFFF, 0.94))
            g.setLineWidth(2.0)
            g.move(to: CGPoint(x: a.neckCenter.x - r.width * 0.40, y: a.neckCenter.y + 1))
            g.addLine(to: CGPoint(x: a.neckCenter.x, y: a.neckCenter.y + collarH - 7))
            g.addLine(to: CGPoint(x: a.neckCenter.x + r.width * 0.40, y: a.neckCenter.y + 1))
            g.strokePath()

            let knotY = a.neckCenter.y + collarH * 0.62
            g.setFillColor(cgColor(0xD42E2E, 0.98))
            g.fillEllipse(in: CGRect(x: a.neckCenter.x - 5.5, y: knotY - 4.5, width: 11, height: 9))
            let tails = CGMutablePath()
            tails.move(to: CGPoint(x: a.neckCenter.x - 2.5, y: knotY + 3))
            tails.addLine(to: CGPoint(x: a.neckCenter.x - 11, y: knotY + 21))
            tails.addLine(to: CGPoint(x: a.neckCenter.x - 2.5, y: knotY + 17))
            tails.move(to: CGPoint(x: a.neckCenter.x + 2.5, y: knotY + 3))
            tails.addLine(to: CGPoint(x: a.neckCenter.x + 11, y: knotY + 21))
            tails.addLine(to: CGPoint(x: a.neckCenter.x + 2.5, y: knotY + 17))
            g.addPath(tails); g.fillPath()
        }
        g.setFillColor(navy)
        g.fill(CGRect(x: r.minX - 30, y: r.maxY - 10, width: r.width + 60, height: 16))
    }

    private static func drawHoodie(in g: CGContext, rect r: CGRect, anatomy a: PetCellAnatomy) {
        if let tile = PawFabricTextures.mintFleece {
            g.draw(tile, in: CGRect(x: 0, y: 0, width: 28, height: 28), byTiling: true)
        } else {
            g.setFillColor(cgColor(0x459A88, 1.0))
            g.fill(r.insetBy(dx: -30, dy: -30))
        }
        if a.posture != .profile && a.posture != .lying {
            g.setStrokeColor(cgColor(0xFFFDF8, 0.94))
            g.setLineWidth(3.0)
            g.setLineCap(.round)
            for s in [-1.0, 1.0] as [CGFloat] {
                g.move(to: CGPoint(x: a.neckCenter.x + s * 9, y: a.neckCenter.y + 6))
                g.addQuadCurve(to: CGPoint(x: a.neckCenter.x + s * 11, y: a.neckCenter.y + 32), control: CGPoint(x: a.neckCenter.x + s * 14, y: a.neckCenter.y + 19))
            }
            g.strokePath()
            let pw = r.width * 0.52, ph = max(20, r.height * 0.28)
            let pRect = CGRect(x: a.neckCenter.x - pw * 0.5, y: r.maxY - ph - 11, width: pw, height: ph)
            let pocket = CGPath(roundedRect: pRect, cornerWidth: 7, cornerHeight: 7, transform: nil)
            g.setFillColor(cgColor(0x287867, 0.72))
            g.addPath(pocket); g.fillPath()
            g.setStrokeColor(cgColor(0xA6ECDC, 0.42))
            g.setLineWidth(1.5)
            g.addPath(pocket); g.strokePath()
        } else if a.posture == .profile {
            // Folded plush hood resting behind neck
            let hood = CGPath(roundedRect: CGRect(x: a.neckLeft.x - 26, y: r.minY - 6, width: 32, height: 22), cornerWidth: 10, cornerHeight: 10, transform: nil)
            g.setFillColor(cgColor(0x277766, 0.92))
            g.addPath(hood); g.fillPath()
        }
        g.setFillColor(cgColor(0x236E5E, 0.95))
        g.fill(CGRect(x: r.minX - 30, y: r.maxY - 9, width: r.width + 60, height: 15))
    }

    private static func drawOveralls(in g: CGContext, rect r: CGRect, anatomy a: PetCellAnatomy) {
        g.setFillColor(cgColor(0xFAF5EC, 0.98))
        g.fill(CGRect(x: r.minX - 30, y: r.minY - 10, width: r.width + 60, height: r.height + 30))

        let bibTopY = r.minY + r.height * 0.28
        g.saveGState()
        g.clip(to: CGRect(x: r.minX - 30, y: bibTopY, width: r.width + 60, height: r.height + 20))
        if let tile = PawFabricTextures.denimTwill {
            g.draw(tile, in: CGRect(x: 0, y: 0, width: 24, height: 24), byTiling: true)
        } else {
            g.setFillColor(cgColor(0x3C5D88, 1.0))
            g.fill(r.insetBy(dx: -30, dy: -30))
        }
        g.restoreGState()

        if a.posture != .profile && a.posture != .lying {
            for s in [-1.0, 1.0] as [CGFloat] {
                let sx = a.neckCenter.x + s * (r.width * 0.23) - 5.5
                g.setFillColor(cgColor(0x385882, 0.98))
                g.fill(CGRect(x: sx, y: r.minY - 6, width: 11, height: bibTopY - r.minY + 12))
                g.setFillColor(cgColor(0xE8B442, 1.0))
                g.fillEllipse(in: CGRect(x: sx + 1.8, y: bibTopY + 2, width: 7.4, height: 7.4))
            }
            g.setStrokeColor(cgColor(0xE8B654, 0.84))
            g.setLineWidth(1.6)
            g.setLineDash(phase: 0, lengths: [3.5, 2.5])
            g.stroke(CGRect(x: a.neckCenter.x - 16, y: bibTopY + 14, width: 32, height: 21))
            g.setLineDash(phase: 0, lengths: [])
        } else if a.posture == .profile {
            g.setFillColor(cgColor(0x385882, 0.98))
            g.fill(CGRect(x: r.maxX - 24, y: r.minY - 6, width: 13, height: bibTopY - r.minY + 12))
            g.setFillColor(cgColor(0xE8B442, 1.0))
            g.fillEllipse(in: CGRect(x: r.maxX - 21.5, y: bibTopY + 2, width: 7.4, height: 7.4))
        }
    }

    private static func drawCape(in g: CGContext, rect r: CGRect, anatomy a: PetCellAnatomy) {
        let velvet = grad([(0.0, 0xD63638, 0.97), (0.48, 0xA81D22, 0.98), (1.0, 0x721116, 0.99)])
        g.drawLinearGradient(velvet, start: CGPoint(x: r.midX, y: r.minY), end: CGPoint(x: r.midX, y: r.maxY), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])

        // Soft velvet specular fold lines
        g.setStrokeColor(cgColor(0xFF8A88, 0.22))
        g.setLineWidth(3.5)
        for dx in [-18.0, 18.0] as [CGFloat] {
            g.move(to: CGPoint(x: r.midX + dx * 0.4, y: r.minY + 8))
            g.addQuadCurve(to: CGPoint(x: r.midX + dx, y: r.maxY - 12), control: CGPoint(x: r.midX + dx * 0.85, y: r.midY))
        }
        g.strokePath()

        // Fluffy organic sherpa fur trim puffs along bottom hem (NEVER a flat beige bar!)
        let yHem = r.maxY - 8
        var fx = r.minX - 18
        while fx <= r.maxX + 22 {
            g.setFillColor(cgColor(0xFFFBF2, 0.98))
            g.fillEllipse(in: CGRect(x: fx - 7, y: yHem - 6, width: 14, height: 13))
            fx += 9
        }
        g.setStrokeColor(cgColor(0xE4AE40, 0.92))
        g.setLineWidth(2.0)
        g.move(to: CGPoint(x: r.minX - 24, y: yHem - 7)); g.addLine(to: CGPoint(x: r.maxX + 24, y: yHem - 7))
        g.strokePath()

        if a.posture == .front || a.posture == .threeQuarter {
            let cy = a.neckCenter.y + 15
            g.setFillColor(cgColor(0xF5C64C, 1.0))
            g.fillEllipse(in: CGRect(x: a.neckCenter.x - 7.5, y: cy - 5.5, width: 15, height: 11))
            g.setStrokeColor(cgColor(0x96630C, 0.92))
            g.setLineWidth(1.5)
            g.strokeEllipse(in: CGRect(x: a.neckCenter.x - 7.5, y: cy - 5.5, width: 15, height: 11))
        }
    }

    private static func drawTartanVest(in g: CGContext, rect r: CGRect, anatomy a: PetCellAnatomy) {
        if let tile = PawFabricTextures.tartanWool {
            g.draw(tile, in: CGRect(x: 0, y: 0, width: 34, height: 34), byTiling: true)
        } else {
            g.setFillColor(cgColor(0x842824, 1.0))
            g.fill(r.insetBy(dx: -30, dy: -30))
        }
        if a.posture == .front || a.posture == .threeQuarter {
            // Tailored center placket + brass buttons
            g.setStrokeColor(cgColor(0x3D120F, 0.45))
            g.setLineWidth(1.6)
            g.move(to: CGPoint(x: a.neckCenter.x, y: a.neckCenter.y + 6))
            g.addLine(to: CGPoint(x: a.neckCenter.x, y: r.maxY - 4))
            g.strokePath()
            for i in 0..<3 {
                let by = a.neckCenter.y + 18 + CGFloat(i) * 16
                if by < r.maxY - 8 {
                    g.setFillColor(cgColor(0xEAC058, 1.0))
                    g.fillEllipse(in: CGRect(x: a.neckCenter.x - 3.6, y: by - 3.6, width: 7.2, height: 7.2))
                }
            }
        }
    }

    private static func drawRaincoat(in g: CGContext, rect r: CGRect, anatomy a: PetCellAnatomy) {
        let yellow = grad([(0.0, 0xFFDF40, 0.94), (0.55, 0xF2B812, 0.94), (1.0, 0xD29206, 0.96)])
        g.drawLinearGradient(yellow, start: CGPoint(x: r.midX, y: r.minY), end: CGPoint(x: r.midX, y: r.maxY), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        // Glossy vinyl specular sheen
        let sheen = grad([(0.0, 0xFFFFFF, 0.50), (0.45, 0xFFFFFF, 0.08), (1.0, 0xFFFFFF, 0.0)])
        g.drawLinearGradient(sheen, start: CGPoint(x: r.minX, y: r.minY), end: CGPoint(x: r.maxX, y: r.midY), options: [])
        if a.posture == .front || a.posture == .threeQuarter {
            g.setStrokeColor(cgColor(0xB57904, 0.52))
            g.setLineWidth(1.8)
            g.move(to: CGPoint(x: a.neckCenter.x, y: a.neckCenter.y + 4))
            g.addLine(to: CGPoint(x: a.neckCenter.x, y: r.maxY - 4))
            g.strokePath()
            for i in 0..<3 {
                let by = a.neckCenter.y + 16 + CGFloat(i) * 16
                if by < r.maxY - 8 {
                    g.setFillColor(cgColor(0xFFFFFF, 0.95))
                    g.fillEllipse(in: CGRect(x: a.neckCenter.x - 4, y: by - 4, width: 8, height: 8))
                    g.setStrokeColor(cgColor(0xB87D06, 0.85))
                    g.setLineWidth(1.2)
                    g.strokeEllipse(in: CGRect(x: a.neckCenter.x - 4, y: by - 4, width: 8, height: 8))
                }
            }
        }
    }

    // MARK: - 2. Photorealistic Neckwear (Nestled Softly Into Neck Fur!)

    private static func drawNeckwear(_ neck: PawNeckwear, in g: CGContext, anatomy a: PetCellAnatomy) {
        let isProfile = a.posture == .profile
        let w = a.neckWidth
        let pL = a.neckLeft
        let pR = a.neckRight
        let mid = a.neckCenter
        let sag = isProfile ? CGPoint(x: mid.x + 11, y: mid.y + 5) : CGPoint(x: mid.x, y: mid.y + w * 0.21)
        let knotPt = isProfile ? CGPoint(x: pR.x + 2, y: pR.y + 2) : CGPoint(x: mid.x, y: mid.y + w * 0.14)

        g.saveGState()
        // Soft fur-indentation contact shadow right under the collar/scarf
        g.setShadow(offset: CGSize(width: 0, height: 3.5), blur: 6.0, color: cgColor(0x1E120A, 0.42))

        switch neck {
        case .none: break

        case .plaidScarf:
            let thickness = max(12, min(20, w * 0.22))
            // Hanging fringed scarf tail with real woven tartan texture!
            let tail = CGMutablePath()
            let tx = isProfile ? pR.x - 3 : mid.x + w * 0.14
            let ty = knotPt.y
            tail.move(to: CGPoint(x: tx - thickness * 0.42, y: ty))
            tail.addLine(to: CGPoint(x: tx + thickness * 0.46, y: ty))
            tail.addLine(to: CGPoint(x: tx + thickness * 0.66, y: ty + thickness * 1.85))
            tail.addLine(to: CGPoint(x: tx - thickness * 0.34, y: ty + thickness * 1.75))
            tail.closeSubpath()
            g.saveGState()
            g.addPath(tail); g.clip()
            if let tile = PawFabricTextures.tartanWool {
                g.draw(tile, in: CGRect(x: 0, y: 0, width: 26, height: 26), byTiling: true)
            } else {
                g.setFillColor(cgColor(0xC22D28, 1.0)); g.fill(tail.boundingBoxOfPath)
            }
            g.restoreGState()
            // Fringe tassels at scarf bottom
            g.setStrokeColor(cgColor(0xD8B892, 0.90))
            g.setLineWidth(1.4)
            for f in 0..<5 {
                let fx = tx - thickness * 0.26 + CGFloat(f) * (thickness * 0.21)
                g.move(to: CGPoint(x: fx, y: ty + thickness * 1.76))
                g.addLine(to: CGPoint(x: fx + 0.8, y: ty + thickness * 2.15))
            }
            g.strokePath()

            // Main curved scarf wrap clipped to thick rounded stroke & filled with woven tartan!
            let wrap = CGMutablePath()
            wrap.move(to: pL); wrap.addQuadCurve(to: pR, control: sag)
            let strokedWrap = wrap.copy(strokingWithWidth: thickness, lineCap: .round, lineJoin: .round, miterLimit: 4)
            g.saveGState()
            g.addPath(strokedWrap); g.clip()
            if let tile = PawFabricTextures.tartanWool {
                g.draw(tile, in: CGRect(x: 0, y: 0, width: 26, height: 26), byTiling: true)
            } else {
                g.setFillColor(cgColor(0xC8322B, 1.0)); g.fill(strokedWrap.boundingBoxOfPath)
            }
            // Soft cylindrical sheen on wrapped scarf
            let scarfShade = grad([(0.0, 0x26140A, 0.32), (0.35, 0xFFFFFF, 0.14), (0.75, 0x000000, 0.00), (1.0, 0x26140A, 0.36)])
            g.drawLinearGradient(scarfShade, start: CGPoint(x: mid.x, y: mid.y - thickness), end: CGPoint(x: mid.x, y: mid.y + thickness * 1.4), options: [])
            g.restoreGState()

        case .bowtie:
            let strap = CGMutablePath()
            strap.move(to: pL); strap.addQuadCurve(to: pR, control: sag)
            g.setStrokeColor(cgColor(0x23385C, 0.95))
            g.setLineWidth(max(4.5, w * 0.075))
            g.setLineCap(.round)
            g.addPath(strap); g.strokePath()

            let bw = max(26, min(42, w * 0.44)), bh = bw * 0.54
            let bow = CGMutablePath()
            bow.move(to: knotPt)
            bow.addCurve(to: CGPoint(x: knotPt.x - bw * 0.5, y: knotPt.y - bh * 0.46), control1: CGPoint(x: knotPt.x - bw * 0.22, y: knotPt.y - bh * 0.44), control2: CGPoint(x: knotPt.x - bw * 0.44, y: knotPt.y - bh * 0.55))
            bow.addCurve(to: CGPoint(x: knotPt.x - bw * 0.5, y: knotPt.y + bh * 0.46), control1: CGPoint(x: knotPt.x - bw * 0.55, y: knotPt.y - bh * 0.14), control2: CGPoint(x: knotPt.x - bw * 0.55, y: knotPt.y + bh * 0.14))
            bow.addCurve(to: knotPt, control1: CGPoint(x: knotPt.x - bw * 0.44, y: knotPt.y + bh * 0.55), control2: CGPoint(x: knotPt.x - bw * 0.22, y: knotPt.y + bh * 0.44))
            bow.addCurve(to: CGPoint(x: knotPt.x + bw * 0.5, y: knotPt.y - bh * 0.46), control1: CGPoint(x: knotPt.x + bw * 0.22, y: knotPt.y - bh * 0.44), control2: CGPoint(x: knotPt.x + bw * 0.44, y: knotPt.y - bh * 0.55))
            bow.addCurve(to: CGPoint(x: knotPt.x + bw * 0.5, y: knotPt.y + bh * 0.46), control1: CGPoint(x: knotPt.x + bw * 0.55, y: knotPt.y - bh * 0.14), control2: CGPoint(x: knotPt.x + bw * 0.55, y: knotPt.y + bh * 0.14))
            bow.addCurve(to: knotPt, control1: CGPoint(x: knotPt.x + bw * 0.44, y: knotPt.y + bh * 0.55), control2: CGPoint(x: knotPt.x + bw * 0.22, y: knotPt.y + bh * 0.44))
            bow.closeSubpath()
            g.saveGState()
            g.addPath(bow); g.clip()
            let velvet = grad([(0.0, 0xDF423B, 1.0), (0.5, 0xB3221F, 1.0), (1.0, 0x7A1312, 1.0)])
            g.drawLinearGradient(velvet, start: CGPoint(x: knotPt.x, y: knotPt.y - bh * 0.5), end: CGPoint(x: knotPt.x, y: knotPt.y + bh * 0.5), options: [])
            g.restoreGState()
            let kRect = CGRect(x: knotPt.x - bh * 0.26, y: knotPt.y - bh * 0.28, width: bh * 0.52, height: bh * 0.56)
            g.setFillColor(cgColor(0x8E1917, 1.0))
            g.addPath(CGPath(roundedRect: kRect, cornerWidth: 3.5, cornerHeight: 3.5, transform: nil)); g.fillPath()

        case .bellCollar:
            let strap = CGMutablePath()
            strap.move(to: pL); strap.addQuadCurve(to: pR, control: sag)
            g.setStrokeColor(cgColor(0xB8461C, 1.0))
            g.setLineWidth(max(6.5, min(10, w * 0.10)))
            g.setLineCap(.round)
            g.addPath(strap); g.strokePath()
            g.setShadow(offset: .zero, blur: 0, color: nil)
            g.setStrokeColor(cgColor(0xF6C98E, 0.72))
            g.setLineWidth(1.3)
            g.setLineDash(phase: 0, lengths: [3, 4])
            g.addPath(strap); g.strokePath()
            g.setLineDash(phase: 0, lengths: [])

            let bellR = max(7.0, min(10.5, w * 0.115))
            let bellCenter = CGPoint(x: knotPt.x, y: knotPt.y + bellR * 0.85)
            let bellRect = CGRect(x: bellCenter.x - bellR, y: bellCenter.y - bellR, width: bellR * 2, height: bellR * 2)
            g.saveGState()
            g.addEllipse(in: bellRect); g.clip()
            let gold = grad([(0.0, 0xFFF8CC, 1.0), (0.36, 0xF2BF38, 1.0), (0.82, 0xAD720B, 1.0), (1.0, 0xFFE38A, 1.0)])
            g.drawRadialGradient(gold, startCenter: CGPoint(x: bellCenter.x - bellR * 0.3, y: bellCenter.y - bellR * 0.3), startRadius: 0, endCenter: bellCenter, endRadius: bellR * 1.1, options: [])
            g.restoreGState()
            g.setStrokeColor(cgColor(0x784B04, 0.9))
            g.setLineWidth(1.4)
            g.strokeEllipse(in: bellRect)
            g.move(to: CGPoint(x: bellCenter.x - bellR * 0.48, y: bellCenter.y + bellR * 0.28))
            g.addLine(to: CGPoint(x: bellCenter.x + bellR * 0.48, y: bellCenter.y + bellR * 0.28))
            g.strokePath()
            g.setFillColor(cgColor(0x5A3402, 0.95))
            g.fillEllipse(in: CGRect(x: bellCenter.x - 2.0, y: bellCenter.y + bellR * 0.14, width: 4.0, height: 4.0))

        case .sailorTie:
            let band = CGMutablePath()
            band.move(to: pL)
            band.addQuadCurve(to: pR, control: sag)
            band.addQuadCurve(to: CGPoint(x: knotPt.x, y: knotPt.y + max(22, w * 0.35)), control: CGPoint(x: (pR.x + knotPt.x) * 0.5, y: knotPt.y + w * 0.22))
            band.addQuadCurve(to: pL, control: CGPoint(x: (pL.x + knotPt.x) * 0.5, y: knotPt.y + w * 0.22))
            band.closeSubpath()
            g.saveGState()
            g.addPath(band); g.clip()
            let silk = grad([(0.0, 0xDE3D38, 1.0), (0.55, 0xB82522, 1.0), (1.0, 0x8F1816, 1.0)])
            g.drawLinearGradient(silk, start: CGPoint(x: mid.x, y: mid.y), end: CGPoint(x: mid.x, y: knotPt.y + w * 0.36), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            g.restoreGState()
            g.setStrokeColor(cgColor(0xFFFFFF, 0.88))
            g.setLineWidth(1.8)
            g.move(to: CGPoint(x: pL.x + 7, y: pL.y + 4))
            g.addLine(to: CGPoint(x: knotPt.x, y: knotPt.y + max(16, w * 0.28)))
            g.addLine(to: CGPoint(x: pR.x - 7, y: pR.y + 4))
            g.strokePath()

        case .pearl:
            let count = isProfile ? 6 : 9
            let beadR = max(3.8, min(5.6, w * 0.062))
            for i in 0..<count {
                let t = CGFloat(i) / CGFloat(max(1, count - 1))
                let mt = 1 - t
                let bx = mt * mt * pL.x + 2 * mt * t * sag.x + t * t * pR.x
                let by = mt * mt * pL.y + 2 * mt * t * sag.y + t * t * pR.y
                let bRect = CGRect(x: bx - beadR, y: by - beadR, width: beadR * 2, height: beadR * 2)
                g.saveGState()
                g.addEllipse(in: bRect); g.clip()
                let pearlGrad = grad([(0.0, 0xFFFFFF, 1.0), (0.45, 0xFAF2E6, 1.0), (1.0, 0xC4B59E, 1.0)])
                g.drawRadialGradient(pearlGrad, startCenter: CGPoint(x: bx - beadR * 0.32, y: by - beadR * 0.32), startRadius: 0, endCenter: CGPoint(x: bx, y: by), endRadius: beadR * 1.1, options: [])
                g.restoreGState()
            }
        }
        g.restoreGState()
    }

    // MARK: - 3. Refined Translucent Liquid Glass Eyewear (Eyes Clearly Visible!)

    private static func drawEyewear(_ eyewear: PawEyewear, in g: CGContext, anatomy a: PetCellAnatomy) {
        g.saveGState()
        g.translateBy(x: a.eyeCenter.x, y: a.eyeCenter.y)
        g.rotate(by: a.headTilt)
        g.setShadow(offset: CGSize(width: 0, height: 2.2), blur: 3.5, color: cgColor(0x20140A, 0.32))

        let hw = a.headWidth
        let isProfile = a.posture == .profile && a.lensSpacing == nil

        let frameColor: CGColor = {
            switch eyewear {
            case .roundGold: return cgColor(0xCFA032, 0.98)
            case .sunglasses: return cgColor(0x1E1D21, 0.98)
            case .heartShades: return cgColor(0xDE4C74, 0.98)
            case .goggles: return cgColor(0x694226, 0.98)
            case .none: return cgColor(0x000000, 0)
            }
        }()

        if isProfile {
            let lr = a.lensWidth.map { $0 / 1.44 } ?? max(8.5, min(14.5, hw * 0.175))
            g.setStrokeColor(frameColor)
            g.setLineWidth(eyewear == .goggles ? 4.8 : 2.2)
            g.setLineCap(.round)
            g.move(to: CGPoint(x: -lr * 0.5, y: 0))
            g.addLine(to: CGPoint(x: -hw * 0.40, y: -lr * 0.22))
            g.strokePath()
            let lensRect = CGRect(x: -lr * 0.72, y: -lr * 0.90, width: lr * 1.44, height: lr * 1.80)
            drawSingleLens(eyewear, in: g, rect: lensRect, isHeart: eyewear == .heartShades)
            g.restoreGState()
            return
        }

        let sep = (a.lensSpacing ?? (hw * 0.43)) * 0.5
        let lensW = a.lensWidth ?? (hw * 0.30)
        let lensH = eyewear == .sunglasses ? lensW * 0.74 : lensW * 0.92

        if eyewear == .goggles {
            g.setStrokeColor(cgColor(0x5E381E, 0.94))
            g.setLineWidth(4.8)
            g.move(to: CGPoint(x: -hw * 0.48, y: 0)); g.addLine(to: CGPoint(x: hw * 0.48, y: 0))
            g.strokePath()
        }

        g.setStrokeColor(frameColor)
        g.setLineWidth(eyewear == .sunglasses ? 2.6 : 2.0)
        g.move(to: CGPoint(x: -sep + lensW * 0.44, y: -lensH * 0.08))
        g.addQuadCurve(to: CGPoint(x: sep - lensW * 0.44, y: -lensH * 0.08), control: CGPoint(x: 0, y: -lensH * 0.22))
        g.strokePath()

        for side in [-1.0, 1.0] as [CGFloat] {
            let cx = side * sep
            drawSingleLens(eyewear, in: g, rect: CGRect(x: cx - lensW * 0.5, y: -lensH * 0.5, width: lensW, height: lensH), isHeart: eyewear == .heartShades)
        }
        g.restoreGState()
    }

    private static func drawSingleLens(_ eyewear: PawEyewear, in g: CGContext, rect: CGRect, isHeart: Bool) {
        let path: CGPath
        if isHeart {
            let p = CGMutablePath()
            let cx = rect.midX, cy = rect.midY, w = rect.width, h = rect.height
            p.move(to: CGPoint(x: cx, y: cy + h * 0.48))
            p.addCurve(to: CGPoint(x: cx - w * 0.52, y: cy - h * 0.10), control1: CGPoint(x: cx - w * 0.48, y: cy + h * 0.24), control2: CGPoint(x: cx - w * 0.56, y: cy + h * 0.05))
            p.addCurve(to: CGPoint(x: cx, y: cy - h * 0.20), control1: CGPoint(x: cx - w * 0.48, y: cy - h * 0.52), control2: CGPoint(x: cx - w * 0.06, y: cy - h * 0.48))
            p.addCurve(to: CGPoint(x: cx + w * 0.52, y: cy - h * 0.10), control1: CGPoint(x: cx + w * 0.06, y: cy - h * 0.48), control2: CGPoint(x: cx + w * 0.48, y: cy - h * 0.52))
            p.addCurve(to: CGPoint(x: cx, y: cy + h * 0.48), control1: CGPoint(x: cx + w * 0.56, y: cy + h * 0.05), control2: CGPoint(x: cx + w * 0.48, y: cy + h * 0.24))
            p.closeSubpath()
            path = p
        } else if eyewear == .sunglasses {
            path = CGPath(roundedRect: rect, cornerWidth: rect.height * 0.34, cornerHeight: rect.height * 0.34, transform: nil)
        } else {
            path = CGPath(ellipseIn: rect, transform: nil)
        }

        g.saveGState()
        g.addPath(path); g.clip()
        let fillGrad: CGGradient
        switch eyewear {
        case .roundGold: fillGrad = grad([(0.0, 0xE6F7FF, 0.26), (0.5, 0xFFFFFF, 0.06), (1.0, 0xFFF3E0, 0.20)])
        case .sunglasses: fillGrad = grad([(0.0, 0x3D3A46, 0.84), (0.55, 0x16141C, 0.88), (1.0, 0x2C2836, 0.84)])
        case .heartShades: fillGrad = grad([(0.0, 0xFF94B6, 0.62), (0.6, 0xE03A70, 0.68), (1.0, 0xFFA2C4, 0.65)])
        case .goggles: fillGrad = grad([(0.0, 0xA8ECFF, 0.56), (0.5, 0x4EAAD4, 0.48), (1.0, 0xD2F5FF, 0.62)])
        case .none: fillGrad = grad([(0.0, 0xFFFFFF, 0)])
        }
        g.drawLinearGradient(fillGrad, start: CGPoint(x: rect.minX, y: rect.minY), end: CGPoint(x: rect.maxX, y: rect.maxY), options: [])
        g.setStrokeColor(cgColor(0xFFFFFF, eyewear == .roundGold ? 0.24 : 0.42))
        g.setLineWidth(rect.width * 0.115)
        g.move(to: CGPoint(x: rect.minX + rect.width * 0.18, y: rect.minY))
        g.addLine(to: CGPoint(x: rect.minX + rect.width * 0.48, y: rect.maxY))
        g.strokePath()
        g.restoreGState()

        let rimColor: CGColor
        let rimW: CGFloat
        switch eyewear {
        case .roundGold: rimColor = cgColor(0xD8A22B, 1.0); rimW = 2.0
        case .sunglasses: rimColor = cgColor(0x18171C, 1.0); rimW = 2.6
        case .heartShades: rimColor = cgColor(0xF55E8A, 1.0); rimW = 2.2
        case .goggles: rimColor = cgColor(0xC6923A, 1.0); rimW = 3.2
        case .none: rimColor = cgColor(0x000000, 0); rimW = 0
        }
        g.setStrokeColor(rimColor)
        g.setLineWidth(rimW)
        g.addPath(path); g.strokePath()
    }

    // MARK: - 4. Textured Photorealistic Headwear (With Soft Forehead Fur Shadow!)

    private static func drawHat(_ hat: PawHat, in g: CGContext, anatomy a: PetCellAnatomy, offsetY: CGFloat) {
        g.saveGState()
        g.translateBy(x: a.crown.x, y: a.crown.y + offsetY)
        g.rotate(by: a.headTilt)

        let hw = a.headWidth * (a.posture == .profile ? 0.84 : 0.96)

        // Realistic soft elliptical contact shadow falling onto the forehead fur beneath every hat!
        if hat != .bow {
            let shadowW = hw * 0.68, shadowH = hw * 0.16
            let shGrad = grad([(0.0, 0x1E120A, 0.36), (0.6, 0x1E120A, 0.14), (1.0, 0x1E120A, 0.0)])
            g.saveGState()
            g.translateBy(x: 0, y: 2)
            g.scaleBy(x: 1.0, y: shadowH / max(1, shadowW))
            g.drawRadialGradient(shGrad, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: shadowW * 0.55, options: [])
            g.restoreGState()
        }

        g.setShadow(offset: CGSize(width: 0, height: 3.0), blur: 5.0, color: cgColor(0x22140A, 0.32))

        switch hat {
        case .none: break

        case .beret:
            g.saveGState()
            g.rotate(by: -0.14)
            let w = hw * 0.84, h = hw * 0.36
            let beretRect = CGRect(x: -w * 0.50, y: -h * 0.80, width: w, height: h)
            let beretPath = CGPath(ellipseIn: beretRect, transform: nil)
            g.saveGState()
            g.addPath(beretPath); g.clip()
            let wool = grad([(0.0, 0xDF5246, 1.0), (0.55, 0xB52B25, 1.0), (1.0, 0x761714, 1.0)])
            g.drawLinearGradient(wool, start: CGPoint(x: -w * 0.2, y: beretRect.minY), end: CGPoint(x: w * 0.2, y: beretRect.maxY), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            // Subtle wool felt crown sheen
            let sheen = grad([(0.0, 0xFFCCC4, 0.34), (1.0, 0xFFFFFF, 0.0)])
            g.drawRadialGradient(sheen, startCenter: CGPoint(x: -w * 0.14, y: beretRect.minY + h * 0.30), startRadius: 0, endCenter: CGPoint(x: -w * 0.14, y: beretRect.minY + h * 0.30), endRadius: w * 0.40, options: [])
            g.restoreGState()
            g.setStrokeColor(cgColor(0x701613, 1.0))
            g.setLineWidth(3.0); g.setLineCap(.round)
            g.move(to: CGPoint(x: 0, y: beretRect.minY + 2))
            g.addQuadCurve(to: CGPoint(x: 5, y: beretRect.minY - 7), control: CGPoint(x: 0, y: beretRect.minY - 5))
            g.strokePath()
            g.restoreGState()

        case .beanie:
            let w = hw * 0.74, h = hw * 0.50
            let dome = CGMutablePath()
            dome.move(to: CGPoint(x: -w * 0.5, y: 3))
            dome.addCurve(to: CGPoint(x: w * 0.5, y: 3), control1: CGPoint(x: -w * 0.46, y: -h * 1.12), control2: CGPoint(x: w * 0.46, y: -h * 1.12))
            dome.closeSubpath()
            g.saveGState()
            g.addPath(dome); g.clip()
            if let tile = PawFabricTextures.knitWool {
                g.draw(tile, in: CGRect(x: 0, y: 0, width: 26, height: 26), byTiling: true)
            } else {
                g.setFillColor(cgColor(0xCC5222, 1.0)); g.fill(dome.boundingBoxOfPath)
            }
            let domeShade = grad([(0.0, 0x261208, 0.28), (0.35, 0xFFF5E6, 0.16), (0.75, 0x000000, 0.0), (1.0, 0x261208, 0.34)])
            g.drawLinearGradient(domeShade, start: CGPoint(x: -w * 0.5, y: -h * 0.5), end: CGPoint(x: w * 0.5, y: -h * 0.5), options: [])
            g.restoreGState()
            // Ribbed cream wool cuff
            let cuffRect = CGRect(x: -w * 0.53, y: -h * 0.24, width: w * 1.06, height: h * 0.32)
            let cuff = CGPath(roundedRect: cuffRect, cornerWidth: 6, cornerHeight: 6, transform: nil)
            g.saveGState()
            g.addPath(cuff); g.clip()
            g.setFillColor(cgColor(0xF6EAD8, 1.0)); g.fill(cuffRect)
            g.setStrokeColor(cgColor(0xC2AE92, 0.45)); g.setLineWidth(1.3)
            var rx = cuffRect.minX + 4
            while rx < cuffRect.maxX { g.move(to: CGPoint(x: rx, y: cuffRect.minY)); g.addLine(to: CGPoint(x: rx, y: cuffRect.maxY)); rx += 4.5 }
            g.strokePath()
            g.restoreGState()
            // Multi-tuft fluffy pom-pom!
            let pomR = hw * 0.115
            let py = -h * 0.90
            for (dx, dy, s) in [(-4.0, 1.0, 0.78), (4.0, 1.0, 0.78), (0.0, -3.0, 0.84), (0.0, 0.0, 1.0)] as [(CGFloat, CGFloat, CGFloat)] {
                let rr = pomR * s
                g.setFillColor(cgColor(0xFFFBF2, 0.98))
                g.fillEllipse(in: CGRect(x: dx - rr, y: py + dy - rr, width: rr * 2, height: rr * 2))
            }

        case .strawHat:
            let brimW = hw * 1.12, brimH = hw * 0.25
            let crownW = hw * 0.62, crownH = hw * 0.32
            let brimRect = CGRect(x: -brimW * 0.5, y: -brimH * 0.50, width: brimW, height: brimH)
            g.saveGState()
            g.addEllipse(in: brimRect); g.clip()
            if let tile = PawFabricTextures.strawWeave {
                g.draw(tile, in: CGRect(x: 0, y: 0, width: 18, height: 18), byTiling: true)
            } else {
                g.setFillColor(cgColor(0xE8C882, 1.0)); g.fill(brimRect)
            }
            g.restoreGState()
            g.setStrokeColor(cgColor(0xBA9248, 0.85)); g.setLineWidth(1.6)
            g.strokeEllipse(in: brimRect)

            let crownRect = CGRect(x: -crownW * 0.5, y: -crownH - brimH * 0.08, width: crownW, height: crownH + 4)
            let crownPath = CGPath(roundedRect: crownRect, cornerWidth: crownW * 0.28, cornerHeight: crownH * 0.48, transform: nil)
            g.saveGState()
            g.addPath(crownPath); g.clip()
            if let tile = PawFabricTextures.strawWeave {
                g.draw(tile, in: CGRect(x: 0, y: 0, width: 18, height: 18), byTiling: true)
            } else {
                g.setFillColor(cgColor(0xF2D79A, 1.0)); g.fill(crownRect)
            }
            let cShade = grad([(0.0, 0x6B4B16, 0.24), (0.4, 0xFFFBF0, 0.18), (1.0, 0x6B4B16, 0.28)])
            g.drawLinearGradient(cShade, start: CGPoint(x: crownRect.minX, y: crownRect.midY), end: CGPoint(x: crownRect.maxX, y: crownRect.midY), options: [])
            g.restoreGState()
            g.setFillColor(cgColor(0xD4422D, 1.0))
            g.fill(CGRect(x: -crownW * 0.5, y: -brimH * 0.32, width: crownW, height: 6.5))

        case .crown:
            let w = hw * 0.52, h = hw * 0.34
            let cPath = CGMutablePath()
            cPath.move(to: CGPoint(x: -w * 0.44, y: 2))
            cPath.addLine(to: CGPoint(x: -w * 0.52, y: -h * 0.82))
            cPath.addLine(to: CGPoint(x: -w * 0.20, y: -h * 0.34))
            cPath.addLine(to: CGPoint(x: 0, y: -h * 1.05))
            cPath.addLine(to: CGPoint(x: w * 0.20, y: -h * 0.34))
            cPath.addLine(to: CGPoint(x: w * 0.52, y: -h * 0.82))
            cPath.addLine(to: CGPoint(x: w * 0.44, y: 2))
            cPath.closeSubpath()
            g.saveGState()
            g.addPath(cPath); g.clip()
            let gold = grad([(0.0, 0xFFF7C2, 1.0), (0.35, 0xF2C23E, 1.0), (0.72, 0xB87A0A, 1.0), (1.0, 0xFFE690, 1.0)])
            g.drawLinearGradient(gold, start: CGPoint(x: -w * 0.5, y: -h), end: CGPoint(x: w * 0.5, y: 4), options: [])
            g.restoreGState()
            g.setStrokeColor(cgColor(0x8F5E06, 0.92)); g.setLineWidth(1.5)
            g.addPath(cPath); g.strokePath()
            g.setShadow(offset: .zero, blur: 0, color: nil)
            g.setFillColor(cgColor(0xDF263D, 1.0))
            g.fillEllipse(in: CGRect(x: -3.8, y: -h * 0.32, width: 7.6, height: 7.6))
            g.setFillColor(cgColor(0x1EB490, 1.0))
            g.fillEllipse(in: CGRect(x: -w * 0.28 - 2.8, y: -h * 0.24, width: 5.6, height: 5.6))
            g.fillEllipse(in: CGRect(x: w * 0.28 - 2.8, y: -h * 0.24, width: 5.6, height: 5.6))

        case .bow:
            g.saveGState()
            g.translateBy(x: hw * 0.16, y: -hw * 0.05)
            g.rotate(by: 0.24)
            let w = hw * 0.46, h = hw * 0.25
            let bow = CGMutablePath()
            bow.move(to: .zero)
            bow.addCurve(to: CGPoint(x: -w * 0.5, y: -h * 0.54), control1: CGPoint(x: -w * 0.24, y: -h * 0.54), control2: CGPoint(x: -w * 0.45, y: -h * 0.62))
            bow.addCurve(to: CGPoint(x: -w * 0.5, y: h * 0.54), control1: CGPoint(x: -w * 0.58, y: -h * 0.15), control2: CGPoint(x: -w * 0.58, y: h * 0.15))
            bow.addCurve(to: .zero, control1: CGPoint(x: -w * 0.45, y: h * 0.62), control2: CGPoint(x: -w * 0.24, y: h * 0.54))
            bow.addCurve(to: CGPoint(x: w * 0.5, y: -h * 0.54), control1: CGPoint(x: w * 0.24, y: -h * 0.54), control2: CGPoint(x: w * 0.45, y: -h * 0.62))
            bow.addCurve(to: CGPoint(x: w * 0.5, y: h * 0.54), control1: CGPoint(x: w * 0.58, y: -h * 0.15), control2: CGPoint(x: w * 0.58, y: h * 0.15))
            bow.addCurve(to: .zero, control1: CGPoint(x: w * 0.45, y: h * 0.62), control2: CGPoint(x: w * 0.24, y: h * 0.54))
            bow.closeSubpath()
            g.saveGState()
            g.addPath(bow); g.clip()
            let satin = grad([(0.0, 0xF0566A, 1.0), (0.5, 0xC82C42, 1.0), (1.0, 0x8F182A, 1.0)])
            g.drawLinearGradient(satin, start: CGPoint(x: 0, y: -h * 0.6), end: CGPoint(x: 0, y: h * 0.6), options: [])
            g.restoreGState()
            g.setFillColor(cgColor(0xA61E32, 1.0))
            g.fillEllipse(in: CGRect(x: -h * 0.24, y: -h * 0.24, width: h * 0.48, height: h * 0.48))
            g.restoreGState()

        case .chef:
            let w = hw * 0.64, h = hw * 0.52
            g.setFillColor(cgColor(0xFFFEFA, 1.0))
            let r1 = h * 0.34
            g.fillEllipse(in: CGRect(x: -w * 0.38 - r1 * 0.5, y: -h * 0.84, width: r1 * 1.9, height: r1 * 1.55))
            g.fillEllipse(in: CGRect(x: w * 0.38 - r1 * 1.4, y: -h * 0.84, width: r1 * 1.9, height: r1 * 1.55))
            g.fillEllipse(in: CGRect(x: -r1 * 1.05, y: -h * 1.00, width: r1 * 2.1, height: r1 * 1.75))
            let band = CGPath(roundedRect: CGRect(x: -w * 0.38, y: -h * 0.30, width: w * 0.76, height: h * 0.36), cornerWidth: 4, cornerHeight: 4, transform: nil)
            g.setFillColor(cgColor(0xF1ECE4, 1.0)); g.addPath(band); g.fillPath()
            g.setStrokeColor(cgColor(0xC9C0B4, 0.85)); g.setLineWidth(1.4); g.addPath(band); g.strokePath()

        case .santa:
            let w = hw * 0.76, h = hw * 0.60
            let cone = CGMutablePath()
            cone.move(to: CGPoint(x: -w * 0.46, y: -2))
            cone.addCurve(to: CGPoint(x: w * 0.50, y: -h * 0.56), control1: CGPoint(x: -w * 0.24, y: -h * 1.15), control2: CGPoint(x: w * 0.28, y: -h * 1.02))
            cone.addCurve(to: CGPoint(x: w * 0.44, y: -2), control1: CGPoint(x: w * 0.42, y: -h * 0.34), control2: CGPoint(x: w * 0.48, y: -h * 0.14))
            cone.closeSubpath()
            g.saveGState()
            g.addPath(cone); g.clip()
            let velvet = grad([(0.0, 0xDF3438, 1.0), (0.6, 0xB21D22, 1.0), (1.0, 0x7A1014, 1.0)])
            g.drawLinearGradient(velvet, start: CGPoint(x: -w * 0.4, y: -h), end: CGPoint(x: w * 0.5, y: 0), options: [])
            g.restoreGState()
            // Multi-puff snowy sherpa fur brim!
            for i in 0..<8 {
                let px = -w * 0.46 + CGFloat(i) * (w * 0.92 / 7.0)
                g.setFillColor(cgColor(0xFFFDF8, 0.98))
                g.fillEllipse(in: CGRect(x: px - 7, y: -h * 0.20, width: 14, height: 13))
            }
            let pr = hw * 0.115
            g.setFillColor(cgColor(0xFFFDF8, 1.0))
            g.fillEllipse(in: CGRect(x: w * 0.50 - pr, y: -h * 0.56 - pr * 0.5, width: pr * 2, height: pr * 2))
        }

        g.restoreGState()
    }
}
