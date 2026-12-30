import Foundation

/// Cosmetic identity only. Raw thread identifiers, app names from the window
/// server and message contents never become part of a wardrobe preference.
struct PawLookTarget: Equatable, Identifiable {
    let id: String
    let title: String
    static let codex = Self(id: "agent:codex", title: "Codex")
    static let claude = Self(id: "agent:claude-code", title: "Claude Code")

    static func named(_ source: String) -> Self? {
        let name = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.unicodeScalars.count <= 48,
              name.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        let key = name.lowercased()
        switch key {
        case "codex", "codex desktop", "codex-cli", "codex-mcp-client": return .codex
        case "claude", "claude-code", "claude code": return .claude
        default: return .init(id: "agent:" + key, title: name)
        }
    }

    // Tasks and cursor surfaces have independent lifetimes. They share
    // a palette, and their first slot follows the user's named Codex look.
    static func codexSlot(_ number: Int) -> Self {
        number <= 1 ? .codex : Self(id: "pointer:\(number)", title: PawL10n.tr("第 \(number) 套", "Outfit \(number)"))
    }
}

struct PawAgentLooks: Codable, Equatable {
    enum Choice: Codable, Equatable {
        case automatic, daily, fixed(PetWardrobe)
    }

    var enabled = true
    private(set) var names: [String] = []
    private var choices: [String: Choice] = [:]

    static let palette: [WardrobePreset] = ["painter", "sailor", "street", "royal", "aviator", "rainy", "scholar", "teddy"]
        .compactMap { id in WardrobePreset.all.first { $0.id == id } }

    var agents: [PawLookTarget] { [.codex, .claude] + names.compactMap(PawLookTarget.named) }

    mutating func add(_ target: PawLookTarget) {
        guard target.id.hasPrefix("agent:"), !agents.contains(where: { $0.id == target.id }) else { return }
        names.append(target.title)
    }

    mutating func remove(_ target: PawLookTarget) {
        names.removeAll { PawLookTarget.named($0)?.id == target.id }
        choices.removeValue(forKey: target.id)
    }

    subscript(_ target: PawLookTarget) -> Choice {
        get { choices[target.id] ?? .automatic }
        set {
            add(target)
            choices[target.id] = newValue == .automatic ? nil : newValue
        }
    }

    /// Reserve explicit choices first, then assign remaining presets in a
    /// stable order. A frontmost-window change cannot reorder these slots.
    private func automatic(for target: PawLookTarget, daily: PetWardrobe) -> PetWardrobe {
        let palette = Self.palette.map(\.wardrobe)
        guard !palette.isEmpty else { return daily }
        var group = agents
        var available = palette
        if target.id.hasPrefix("pointer:") {
            group = (1...palette.count).dropFirst().map(PawLookTarget.codexSlot)
            let first = wardrobe(for: .codex, daily: daily).defaultFit
            available.removeAll { $0 == first }
            // Use the remaining looks before repeating a named agent's outfit.
            let reserved = agents.dropFirst().prefix(palette.count).map {
                wardrobe(for: $0, daily: daily).defaultFit
            }
            available = available.filter { !reserved.contains($0) } + available.filter { reserved.contains($0) }
        }
        for item in group {
            switch self[item] {
            case .automatic: continue
            case .daily: available.removeAll { $0 == daily.defaultFit }
            case .fixed(let look): available.removeAll { $0 == look.defaultFit }
            }
        }
        if available.isEmpty { available = palette }
        if let index = group.filter({ self[$0] == .automatic }).firstIndex(where: { $0.id == target.id }) {
            return available[index % available.count]
        }
        // A source can appear before the user adds it. Keep it repeatable
        // across launches without retaining a history of incoming sources.
        let offset = target.id.utf8.reduce(0) { ($0 * 31 + Int($1)) % 65521 }
        let reserved = group.filter { self[$0] == .automatic }.count
        let start = reserved < available.count ? reserved : 0
        return available[start + offset % (available.count - start)]
    }

    func wardrobe(for target: PawLookTarget, daily: PetWardrobe) -> PetWardrobe {
        guard enabled else { return daily }
        switch self[target] {
        case .daily: return daily
        case .fixed(let pieces): return daily.wearing(pieces)
        case .automatic: return daily.wearing(automatic(for: target, daily: daily))
        }
    }

    private static func key(_ member: RosterMember) -> String { "PawAgentLooksV1." + member.id }

    static func load(_ member: RosterMember, from defaults: UserDefaults = prefs) -> Self {
        guard let data = defaults.data(forKey: key(member)),
              let result = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return result
    }

    func save(_ member: RosterMember, to defaults: UserDefaults = prefs) {
        if self == Self() { defaults.removeObject(forKey: Self.key(member)) }
        else if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.key(member)) }
    }
}
