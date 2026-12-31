import AppKit
import CoreGraphics
import SwiftUI

struct WardrobePreset: Identifiable {
    let id: String
    let titles: (zh: String, en: String)
    let subtitles: (zh: String, en: String)
    var title: String { PawL10n.tr(titles.zh, titles.en) }
    var subtitle: String { PawL10n.tr(subtitles.zh, subtitles.en) }
    let icon: String
    let tint: Color
    let wardrobe: PetWardrobe

    static let all: [WardrobePreset] = [
        WardrobePreset(
            id: "teddy",
            titles: ("软萌小熊", "Teddy bear"),
            subtitles: ("羊羔绒衫 + 丝绒蝴蝶结 + 铃铛", "Fleece, velvet bow and bell"),
            icon: "teddybear.fill",
            tint: Color(red: 0.78, green: 0.56, blue: 0.34),
            wardrobe: PetWardrobe(hat: .bow, eyewear: .none, neck: .bellCollar, outfit: .sherpa)
        ),
        WardrobePreset(
            id: "scholar",
            titles: ("学院小学霸", "Scholar"),
            subtitles: ("格纹马甲 + 金丝眼镜 + 领结", "Plaid vest, gold frames and bow tie"),
            icon: "book.closed.fill",
            tint: Color(red: 0.58, green: 0.24, blue: 0.20),
            wardrobe: PetWardrobe(hat: .none, eyewear: .roundGold, neck: .bowtie, outfit: .tartanVest)
        ),
        WardrobePreset(
            id: "painter",
            titles: ("法式小画家", "Artist"),
            subtitles: ("贝雷帽 + 麻花毛衣 + 格纹围巾", "Beret, sweater and plaid scarf"),
            icon: "paintpalette.fill",
            tint: Color(red: 0.76, green: 0.34, blue: 0.20),
            wardrobe: PetWardrobe(hat: .beret, eyewear: .none, neck: .plaidScarf, outfit: .knitSweater)
        ),
        WardrobePreset(
            id: "sailor",
            titles: ("夏日航海家", "Sailor"),
            subtitles: ("草编帽 + 水手服 + 航海丝巾", "Straw hat, sailor suit and scarf"),
            icon: "sailboat.fill",
            tint: Color(red: 0.20, green: 0.38, blue: 0.62),
            wardrobe: PetWardrobe(hat: .strawHat, eyewear: .none, neck: .sailorTie, outfit: .sailor)
        ),
        WardrobePreset(
            id: "street",
            titles: ("街头酷盖", "Street style"),
            subtitles: ("酷黑墨镜 + 薄荷卫衣 + 铃铛圈", "Sunglasses, mint hoodie and bell"),
            icon: "sunglasses.fill",
            tint: Color(red: 0.18, green: 0.56, blue: 0.48),
            wardrobe: PetWardrobe(hat: .none, eyewear: .sunglasses, neck: .bellCollar, outfit: .hoodie)
        ),
        WardrobePreset(
            id: "royal",
            titles: ("皇家小殿下", "Royal"),
            subtitles: ("金丝皇冠 + 红斗篷 + 珍珠链", "Crown, red cape and pearls"),
            icon: "crown.fill",
            tint: Color(red: 0.80, green: 0.22, blue: 0.24),
            wardrobe: PetWardrobe(hat: .crown, eyewear: .none, neck: .pearl, outfit: .cape)
        ),
        WardrobePreset(
            id: "rainy",
            titles: ("雨天小可爱", "Rainy day"),
            subtitles: ("丝绒蝴蝶结 + 小黄鸭雨衣", "Velvet bow and duck raincoat"),
            icon: "cloud.rain.fill",
            tint: Color(red: 0.86, green: 0.64, blue: 0.10),
            wardrobe: PetWardrobe(hat: .bow, eyewear: .none, neck: .none, outfit: .raincoat)
        ),
        WardrobePreset(
            id: "aviator",
            titles: ("牛仔飞行员", "Pilot"),
            subtitles: ("毛线帽 + 飞行镜 + 牛仔背带装", "Beanie, goggles and overalls"),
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
    let titles: (zh: String, en: String)
    let subtitles: (zh: String, en: String)
    var title: String { PawL10n.tr(titles.zh, titles.en) }
    var subtitle: String { PawL10n.tr(subtitles.zh, subtitles.en) }
    let icon: String
    let tint: Color
    let looks: [PetWardrobe]

    static let all: [SquadWardrobeTheme] = [
        SquadWardrobeTheme(
            id: "sailors",
            titles: ("航海小分队", "Sailing crew"),
            subtitles: ("全员水手风 / 草帽丝巾齐出动", "Straw hats and sailor scarves"),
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
            titles: ("学院三剑客", "Study buddies"),
            subtitles: ("格纹马甲 + 金丝眼镜认真陪工", "Plaid vests and gold frames"),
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
            titles: ("暖绒毛衣团", "Cozy club"),
            subtitles: ("羊羔绒 + 麻花毛衣 + 连帽卫衣", "Fleece, sweaters and hoodies"),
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
            titles: ("皇家小卫队", "Royal guard"),
            subtitles: ("金丝皇冠 + 红丝绒斗篷 + 珍珠链", "Gold crowns, red capes and pearls"),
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

