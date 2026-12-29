import AppKit
import CoreGraphics
import SwiftUI

// MARK: - Style Tags & Gameplay Metadata

enum WardrobeStyleTag: String, CaseIterable, Codable, Identifiable {
    case cozy, academic, cool, elegant, outdoor, royal
    var id: String { rawValue }
    var title: String {
        switch self {
        case .cozy: return "暖绒软萌"
        case .academic: return "学院乖巧"
        case .cool: return "街头酷盖"
        case .elegant: return "法式优雅"
        case .outdoor: return "元气出游"
        case .royal: return "皇家贵气"
        }
    }
}

// MARK: - Wardrobe Item Catalog (4 Independent Slots + Photorealistic Textures)

enum PawHat: String, CaseIterable, Codable, Identifiable {
    case none, beret, beanie, strawHat, crown, bow, chef, santa
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: return "不戴头饰"
        case .beret: return "法式贝雷帽"
        case .beanie: return "暖绒毛线帽"
        case .strawHat: return "夏日草编帽"
        case .crown: return "金丝小皇冠"
        case .bow: return "丝绒蝴蝶结"
        case .chef: return "主厨小高帽"
        case .santa: return "冬日小红帽"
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
        case .none: return "不戴眼镜"
        case .roundGold: return "金丝圆框镜"
        case .sunglasses: return "酷黑墨镜"
        case .heartShades: return "桃心粉墨镜"
        case .goggles: return "复古飞行镜"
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
        case .none: return "不戴颈饰"
        case .plaidScarf: return "苏格兰围巾"
        case .bowtie: return "英伦丝绒领结"
        case .bellCollar: return "金铃铛项圈"
        case .sailorTie: return "航海红领巾"
        case .pearl: return "奶油珍珠链"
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
        case .none: return "脱下衣服"
        case .knitSweater: return "焦糖麻花毛衣"
        case .sherpa: return "羊羔绒小熊衫"
        case .sailor: return "海军水手服"
        case .hoodie: return "薄荷连帽卫衣"
        case .overalls: return "牛仔背带装"
        case .cape: return "丝绒小红斗篷"
        case .tartanVest: return "学院格纹马甲"
        case .raincoat: return "小黄鸭雨衣"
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
        return items.isEmpty ? "原生态" : items.joined(separator: " · ")
    }

    func reactionLine(petName: String, isDog: Bool) -> String {
        if isEmpty { return "\(petName)抖了抖毛：「还是裸奔最凉快！」" }
        if outfit == .raincoat { return "\(petName)：「下雨也不怕淋湿蓬松毛毛啦！」" }
        if hat == .crown || outfit == .cape { return "\(petName)抬起小下巴：「优雅，实在太优雅了～」" }
        if eyewear == .sunglasses { return "\(petName)酷酷回头：「今日出街气场全开！」" }
        if eyewear == .roundGold || outfit == .tartanVest { return "\(petName)推推眼镜：「今天也要陪你认真写代码！」" }
        if outfit == .sherpa || outfit == .knitSweater { return "\(petName)蹭蹭你：「软乎乎的，好暖和呀～」" }
        if outfit == .sailor || hat == .strawHat { return "\(petName)：「准备好一起出海吹海风了吗？」" }
        if hat == .beret { return "\(petName)：「左岸咖啡馆首席模特已就位！」" }
        if outfit == .overalls || eyewear == .goggles { return "\(petName)：「背带扣好，准备去草坪探险！」" }
        return isDog ? "\(petName)开心摇尾巴：「新衣服真合身，汪！」" : "\(petName)眯眼呼噜：「勉强满意，再摸摸头吧～」"
    }
}

struct WardrobePreset: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let icon: String
    let tint: Color
    let wardrobe: PetWardrobe

    static let all: [WardrobePreset] = [
        WardrobePreset(
            id: "teddy",
            title: "软萌小熊",
            subtitle: "羊羔绒衫 + 丝绒蝴蝶结 + 铃铛",
            icon: "teddybear.fill",
            tint: Color(red: 0.78, green: 0.56, blue: 0.34),
            wardrobe: PetWardrobe(hat: .bow, eyewear: .none, neck: .bellCollar, outfit: .sherpa)
        ),
        WardrobePreset(
            id: "scholar",
            title: "学院小学霸",
            subtitle: "格纹马甲 + 金丝眼镜 + 领结",
            icon: "book.closed.fill",
            tint: Color(red: 0.58, green: 0.24, blue: 0.20),
            wardrobe: PetWardrobe(hat: .none, eyewear: .roundGold, neck: .bowtie, outfit: .tartanVest)
        ),
        WardrobePreset(
            id: "painter",
            title: "法式小画家",
            subtitle: "贝雷帽 + 麻花毛衣 + 格纹围巾",
            icon: "paintpalette.fill",
            tint: Color(red: 0.76, green: 0.34, blue: 0.20),
            wardrobe: PetWardrobe(hat: .beret, eyewear: .none, neck: .plaidScarf, outfit: .knitSweater)
        ),
        WardrobePreset(
            id: "sailor",
            title: "夏日航海家",
            subtitle: "草编帽 + 水手服 + 航海丝巾",
            icon: "sailboat.fill",
            tint: Color(red: 0.20, green: 0.38, blue: 0.62),
            wardrobe: PetWardrobe(hat: .strawHat, eyewear: .none, neck: .sailorTie, outfit: .sailor)
        ),
        WardrobePreset(
            id: "street",
            title: "街头酷盖",
            subtitle: "酷黑墨镜 + 薄荷卫衣 + 铃铛圈",
            icon: "sunglasses.fill",
            tint: Color(red: 0.18, green: 0.56, blue: 0.48),
            wardrobe: PetWardrobe(hat: .none, eyewear: .sunglasses, neck: .bellCollar, outfit: .hoodie)
        ),
        WardrobePreset(
            id: "royal",
            title: "皇家小殿下",
            subtitle: "金丝皇冠 + 红斗篷 + 珍珠链",
            icon: "crown.fill",
            tint: Color(red: 0.80, green: 0.22, blue: 0.24),
            wardrobe: PetWardrobe(hat: .crown, eyewear: .none, neck: .pearl, outfit: .cape)
        ),
        WardrobePreset(
            id: "rainy",
            title: "雨天小可爱",
            subtitle: "丝绒蝴蝶结 + 小黄鸭雨衣",
            icon: "cloud.rain.fill",
            tint: Color(red: 0.86, green: 0.64, blue: 0.10),
            wardrobe: PetWardrobe(hat: .bow, eyewear: .none, neck: .none, outfit: .raincoat)
        ),
        WardrobePreset(
            id: "aviator",
            title: "牛仔飞行员",
            subtitle: "毛线帽 + 飞行镜 + 牛仔背带装",
            icon: "airplane",
            tint: Color(red: 0.28, green: 0.44, blue: 0.64),
            wardrobe: PetWardrobe(hat: .beanie, eyewear: .goggles, neck: .none, outfit: .overalls)
        )
    ]
}

// MARK: - Rich Gameplay: Daily OOTD Runway Challenge & Coordinated Squad Themes

struct OOTDTheme: Identifiable, Equatable {
    let id: String
    let title: String
    let brief: String
    let primaryTag: WardrobeStyleTag
    let secondaryTag: WardrobeStyleTag
    let icon: String
    let tint: Color

    static let catalog: [OOTDTheme] = [
        OOTDTheme(id: "cafe", title: "法式咖啡馆漫步", brief: "搭配「法式优雅」与「暖绒软萌」元素，拿满 S 级评价！", primaryTag: .elegant, secondaryTag: .cozy, icon: "cup.and.saucer.fill", tint: Color(red: 0.74, green: 0.34, blue: 0.20)),
        OOTDTheme(id: "library", title: "图书馆学霸陪工", brief: "用「学院乖巧」风打造最靠谱的写代码搭子！", primaryTag: .academic, secondaryTag: .elegant, icon: "books.vertical.fill", tint: Color(red: 0.54, green: 0.24, blue: 0.22)),
        OOTDTheme(id: "seaside", title: "夏日海风露营派对", brief: "穿上清爽「元气出游」装备，去草坪阳光下撒欢！", primaryTag: .outdoor, secondaryTag: .cozy, icon: "sun.max.fill", tint: Color(red: 0.20, green: 0.48, blue: 0.68)),
        OOTDTheme(id: "street", title: "潮流街头出片日", brief: "主打「街头酷盖」气场，墨镜与卫衣必不可少！", primaryTag: .cool, secondaryTag: .outdoor, icon: "sparkles", tint: Color(red: 0.18, green: 0.56, blue: 0.48)),
        OOTDTheme(id: "palace", title: "皇家下午茶舞会", brief: "尽显「皇家贵气」与「法式优雅」，闪耀全场！", primaryTag: .royal, secondaryTag: .elegant, icon: "crown.fill", tint: Color(red: 0.82, green: 0.24, blue: 0.28)),
        OOTDTheme(id: "winter", title: "雪夜壁炉暖冬夜", brief: "把「暖绒软萌」拉满，毛衣围巾一起安排上！", primaryTag: .cozy, secondaryTag: .royal, icon: "snowflake", tint: Color(red: 0.80, green: 0.44, blue: 0.22))
    ]

    static func forToday(offset: Int = 0) -> OOTDTheme {
        let day = Calendar.current.ordinality(of: .day, in: .year, for: Date()) ?? 1
        let idx = abs(day + offset) % catalog.count
        return catalog[idx]
    }
}

struct RunwayResult: Equatable {
    let grade: String   // "S+", "S", "A", "B"
    let score: Int      // 0..100
    let pointsEarned: Int
    let comment: String

    static func evaluate(wardrobe: PetWardrobe, theme: OOTDTheme, petName: String) -> RunwayResult {
        if wardrobe.isEmpty {
            return RunwayResult(grade: "B", score: 58, pointsEarned: 5, comment: "\(petName)本色出演也很可爱，但穿上主题穿搭分更高哦！")
        }
        let tags = wardrobe.allTags
        let primaryHits = tags.filter { $0 == theme.primaryTag }.count
        let secondaryHits = tags.filter { $0 == theme.secondaryTag }.count
        let completeness = min(3, wardrobe.equippedCount)
        let raw = 56 + primaryHits * 14 + secondaryHits * 7 + completeness * 4
        let score = min(100, raw)
        if score >= 95 {
            return RunwayResult(grade: "S+", score: score, pointsEarned: 35, comment: "惊艳全场！\(petName)简直是「\(theme.title)」的封面大明星！")
        } else if score >= 85 {
            return RunwayResult(grade: "S", score: score, pointsEarned: 25, comment: "太会搭啦！配色与风格完美契合「\(theme.title)」！")
        } else if score >= 74 {
            return RunwayResult(grade: "A", score: score, pointsEarned: 15, comment: "很亮眼的日常穿搭，再补一件「\(theme.primaryTag.title)」单品就能冲 S！")
        } else {
            return RunwayResult(grade: "B", score: score, pointsEarned: 10, comment: "很有个性！试试「\(theme.primaryTag.title)」风格的衣服或配饰吧～")
        }
    }
}

struct SquadWardrobeTheme: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let icon: String
    let tint: Color
    let looks: [PetWardrobe]

    static let all: [SquadWardrobeTheme] = [
        SquadWardrobeTheme(
            id: "sailors",
            title: "航海小分队",
            subtitle: "全员水手风 / 草帽丝巾齐出动",
            icon: "sailboat.fill",
            tint: Color(red: 0.20, green: 0.38, blue: 0.64),
            looks: [
                PetWardrobe(hat: .strawHat, eyewear: .none, neck: .sailorTie, outfit: .sailor),
                PetWardrobe(hat: .none, eyewear: .sunglasses, neck: .sailorTie, outfit: .sailor),
                PetWardrobe(hat: .beret, eyewear: .none, neck: .bowtie, outfit: .sailor)
            ]
        ),
        SquadWardrobeTheme(
            id: "academy",
            title: "学院三剑客",
            subtitle: "格纹马甲 + 金丝眼镜认真陪工",
            icon: "graduationcap.fill",
            tint: Color(red: 0.58, green: 0.24, blue: 0.20),
            looks: [
                PetWardrobe(hat: .beret, eyewear: .roundGold, neck: .bowtie, outfit: .tartanVest),
                PetWardrobe(hat: .none, eyewear: .roundGold, neck: .plaidScarf, outfit: .knitSweater),
                PetWardrobe(hat: .bow, eyewear: .roundGold, neck: .bowtie, outfit: .tartanVest)
            ]
        ),
        SquadWardrobeTheme(
            id: "cozy",
            title: "暖绒毛衣团",
            subtitle: "羊羔绒 + 麻花毛衣 + 连帽卫衣",
            icon: "flame.fill",
            tint: Color(red: 0.80, green: 0.44, blue: 0.22),
            looks: [
                PetWardrobe(hat: .beanie, eyewear: .none, neck: .plaidScarf, outfit: .knitSweater),
                PetWardrobe(hat: .bow, eyewear: .none, neck: .bellCollar, outfit: .sherpa),
                PetWardrobe(hat: .none, eyewear: .none, neck: .bellCollar, outfit: .hoodie)
            ]
        ),
        SquadWardrobeTheme(
            id: "royal",
            title: "皇家小卫队",
            subtitle: "金丝皇冠 + 红丝绒斗篷 + 珍珠链",
            icon: "crown.fill",
            tint: Color(red: 0.82, green: 0.22, blue: 0.26),
            looks: [
                PetWardrobe(hat: .crown, eyewear: .none, neck: .pearl, outfit: .cape),
                PetWardrobe(hat: .beret, eyewear: .heartShades, neck: .bowtie, outfit: .cape),
                PetWardrobe(hat: .crown, eyewear: .none, neck: .plaidScarf, outfit: .sherpa)
            ]
        )
    ]
}

// MARK: - Persistent Per-Pet Wardrobe Store + Focus Smart-Glasses Overlay

final class PawWardrobeStore {
    static let shared = PawWardrobeStore()
    static let prefsKey = "PawWardrobeStoreV1"
    static let stylePointsKey = "PawWardrobeStylePointsV1"
    static let autoFocusGlassesKey = "PawWardrobeAutoFocusGlassesV1"

    private let lock = NSLock()
    private var map: [String: PetWardrobe] = [:]
    private var _focusSmartActive: Bool = false
    private var _autoFocusGlasses: Bool = true
    private var _stylePoints: Int = 0

    private init() {
        loadFromPrefs()
    }

    private func loadFromPrefs() {
        if let data = prefs.data(forKey: Self.prefsKey),
           let decoded = try? JSONDecoder().decode([String: PetWardrobe].self, from: data) {
            lock.lock()
            map = decoded
            lock.unlock()
        }
        let autoFocus = prefs.object(forKey: Self.autoFocusGlassesKey) as? Bool ?? true
        let pts = prefs.integer(forKey: Self.stylePointsKey)
        lock.lock()
        _autoFocusGlasses = autoFocus
        _stylePoints = pts
        lock.unlock()
    }

    private func saveToPrefs(_ snapshot: [String: PetWardrobe]) {
        if let data = try? JSONEncoder().encode(snapshot) {
            prefs.set(data, forKey: Self.prefsKey)
        }
    }

    static func key(for member: RosterMember) -> String { member.id }

    static func key(pet: Pet, custom: PhotoPet?) -> String {
        if let custom { return "custom-\(custom.record.id)" }
        return "builtin-\(pet.rawValue)"
    }

    var autoFocusGlasses: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _autoFocusGlasses }
        set {
            lock.lock(); _autoFocusGlasses = newValue; lock.unlock()
            prefs.set(newValue, forKey: Self.autoFocusGlassesKey)
        }
    }

    var focusSmartActive: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _focusSmartActive }
        set { lock.lock(); _focusSmartActive = newValue; lock.unlock() }
    }

    var stylePoints: Int {
        lock.lock(); defer { lock.unlock() }; return _stylePoints
    }

    func addStylePoints(_ delta: Int) -> Int {
        lock.lock()
        _stylePoints += max(0, delta)
        let total = _stylePoints
        lock.unlock()
        prefs.set(total, forKey: Self.stylePointsKey)
        return total
    }

    func wardrobe(for member: RosterMember) -> PetWardrobe {
        wardrobe(forKey: Self.key(for: member), includeFocusBonus: false)
    }

    func wardrobe(pet: Pet, custom: PhotoPet?) -> PetWardrobe {
        wardrobe(forKey: Self.key(pet: pet, custom: custom), includeFocusBonus: true)
    }

    func wardrobe(forKey key: String, includeFocusBonus: Bool = false) -> PetWardrobe {
        lock.lock()
        var result = map[key] ?? .empty
        let focusBonus = includeFocusBonus && _focusSmartActive && _autoFocusGlasses
        lock.unlock()
        if focusBonus && result.eyewear == .none {
            result.eyewear = .roundGold
        }
        return result
    }

    func set(_ wardrobe: PetWardrobe, for member: RosterMember) {
        let key = Self.key(for: member)
        lock.lock()
        if wardrobe == .empty {
            map.removeValue(forKey: key)
        } else {
            map[key] = wardrobe
        }
        let snapshot = map
        lock.unlock()
        saveToPrefs(snapshot)
    }
}

// MARK: - Cached Procedural Photorealistic Fabric Textures (Tileable CGImages)

private enum PawFabricTextures {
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

private final class PetShadingCache {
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

// Projected from the gecko rig before building the four atlases. Points use
// Atlas.decode's 320-point canvas, with the feet on the same baseline.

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
        ],
        .custom(id: PetRecord.example.id): [
            10:(96,186,46,0.05), 13:(274,98,32,-0.12), 21:(275,225,26,-0.11),
            0:(151,85,38,0.06), 1:(150,87,38,0.06), 2:(147,86,38,0.06), 3:(153,88,37,0.18),
            8:(165,98,45,0.05), 9:(165,98,45,0.02), 12:(219,77,29,-0.10), 14:(144,57,32,-0.18),
            15:(161,83,35,-0.10), 36:(176,118,29,0), 37:(219,114,29,-0.05)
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
        ],
        .custom(id: PetRecord.example.id): [
              4:(289,180,55,  7, 232,170,252,213,130,206),
              5:(289,181,55,  7, 232,170,252,213,130,206),
              6:(284,183,55,  7, 231,174,251,218,130,210),
              7:(287,186,55,  7, 232,176,252,219,130,212),
             13:(274, 98,82, -7, 201, 99,244,155,130,147),
             16:(287,182,55,  6, 230,181,252,219,153,207),
             17:(267,193,52,  3, 219,188,243,227,126,217),
             18:(273,207,47,  5, 228,197,246,232,133,232),
             19:(278,190,58,  7, 226,189,249,228,137,217),
             20:(218,228,69, -5, 158,214,165,268,100,172),
             21:(275,225,69, -8, 217,198,232,262,151,212),
             22:(192, 43,56,-29, 166, 76,214, 70,171,156),
             24:(252,159,75, 32, 201,109,219,175,111,156),
             25:(264,235,66, 28, 217,182,230,240,130,193),
             26:(253,160,74, 32, 201,104,217,171,111,151),
             27:(244,241,61, 29, 206,191,207,241,119,201),
             28:(267,271,62, 21, 226,228,229,278,164,249),
             29:(258,237,59, 23, 219,194,227,237,112,224),
             30:(246,254,78, 29, 198,192,204,257,125,195),
             31:(253,276,74, 36, 212,216,206,270,122,198),
             32:(267, 51,62,-24, 218, 84,276, 97,127,153),
             33:(224,141,54,-21, 180,160,220,177,103,204),
             34:(194, 41,56,-24, 148, 74,195, 88,121,164),
             35:(214, 62,55,-24, 170, 92,218,100,122,172),
             37:(219,114,72, -3, 166,109,194,157,122,164),
             38:(256,104,69,  5, 204,101,233,138,118,157),
             39:(287,117,59,  5, 224,116,256,158,122,172),
             40:(282,163,67,  6, 223,148,249,193,134,191),
             41:(284,174,56,  4, 232,155,248,202,121,197),
             42:(272,221,57,  9, 226,188,232,234,122,171),
             43:(284, 83,64,  4, 219, 83,252,121,141,174),
             44:(258,195,67, 30, 210,135,220,198,123,172),
             45:(261,249,76, 34, 203,185,211,252,122,198),
             46:(260,167,75,  9, 201,173,239,210,118,229),
             47:(252, 69,84,  8, 176, 89,232,120,161,166)
        ],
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
