import Foundation

enum RosterMember: Codable, Hashable, Identifiable {
    case builtin(Pet)
    case custom(id: String)

    var id: String {
        switch self {
        case .builtin(let pet): return "builtin-\(pet.rawValue)"
        case .custom(let id): return "custom-\(id)"
        }
    }

    var isCustom: Bool {
        if case .custom = self { return true }
        return false
    }

    var customID: String? {
        if case .custom(let id) = self { return id }
        return nil
    }

    var builtinPet: Pet? {
        if case .builtin(let pet) = self { return pet }
        return nil
    }

    private enum CodingKeys: String, CodingKey { case kind, pet, id }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try c.decode(String.self, forKey: .kind)
        if kind == "builtin" {
            let raw = try c.decode(Int.self, forKey: .pet)
            guard let pet = Pet(rawValue: raw) else { throw DecodingError.dataCorruptedError(forKey: .pet, in: c, debugDescription: "Invalid Pet") }
            self = .builtin(pet)
        } else {
            let id = try c.decode(String.self, forKey: .id)
            self = .custom(id: id)
        }
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .builtin(let pet):
            try c.encode("builtin", forKey: .kind)
            try c.encode(pet.rawValue, forKey: .pet)
        case .custom(let id):
            try c.encode("custom", forKey: .kind)
            try c.encode(id, forKey: .id)
        }
    }
}

struct RosterSlot: Equatable {
    let slot: Pet
    let member: RosterMember
    let record: PetRecord?

    var displayName: String {
        record?.name ?? slot.name
    }
    var subtitle: String {
        if let record {
            return record.speciesTitle
        }
        return slot.breed
    }
    var isDog: Bool {
        record?.dog ?? slot.dog
    }
}

struct ActiveRoster: Equatable {
    static let prefsKey = "PawActiveRosterV2"

    var members: [RosterMember]

    static let trio = ActiveRoster(members: [.builtin(.bai), .builtin(.liu), .builtin(.fan)])

    var isBuiltInTrio: Bool {
        Set(members) == Set([RosterMember.builtin(.bai), .builtin(.liu), .builtin(.fan)]) && members.count == 3
    }

    /// Preserve existing assignments for saved squads. Additional members get independent live seats.
    func assign(records: [PetRecord]) -> [RosterSlot] {
        let byID = Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0) })
        var valid = [RosterMember]()
        var seen = Set<RosterMember>()
        for m in members {
            guard seen.insert(m).inserted else { continue }
            if case .custom(let id) = m, byID[id] == nil { continue }
            valid.append(m)
        }
        if valid.isEmpty { valid = [.builtin(.bai)] }

        var available: [Pet] = [.bai, .liu, .fan]
        var result = [RosterSlot]()

        // 1. Built-in pets claim their own physical slot first.
        for m in valid {
            if case .builtin(let pet) = m, let idx = available.firstIndex(of: pet) {
                available.remove(at: idx)
                result.append(RosterSlot(slot: pet, member: m, record: nil))
            }
        }
        // 2. Match the first few custom pets to native seats by species.
        // Choose in seat order so restoring a squad of cats keeps their order
        // even when the dog seat is the only remaining space.
        let custom = valid.compactMap { $0.customID.flatMap { byID[$0] } }
        var seated = Array(custom.prefix(available.count))
        for (index, seat) in available.enumerated() where !seated.isEmpty {
            let matching = seated.firstIndex { $0.dog == seat.dog }
            if matching == nil && seated.count < available.count - index &&
                available.dropFirst(index + 1).contains(where: { $0.dog == seated[0].dog }) { continue }
            let rec = seated.remove(at: matching ?? 0)
            result.append(RosterSlot(slot: seat, member: .custom(id: rec.id), record: rec))
        }
        for rec in custom.dropFirst(available.count) {
            let seat = Pet.guest(index: result.count, dog: rec.dog)
            result.append(RosterSlot(slot: seat, member: .custom(id: rec.id), record: rec))
        }
        return result.sorted { $0.slot.rawValue < $1.slot.rawValue }
    }

    func title(records: [PetRecord]) -> String {
        let slots = assign(records: records)
        if isBuiltInTrio { return "三只一起" }
        if slots.count == 1 { return slots[0].displayName }
        return slots.map(\.displayName).joined(separator: " · ")
    }

    func save(to defaults: UserDefaults = prefs) {
        if let data = try? JSONEncoder().encode(members) {
            defaults.set(data, forKey: Self.prefsKey)
        }
    }

    static func load(from defaults: UserDefaults = prefs, records: [PetRecord], welcome: Bool) -> ActiveRoster {
        if let data = defaults.data(forKey: prefsKey),
           let decoded = try? JSONDecoder().decode([RosterMember].self, from: data),
           !decoded.isEmpty {
            let candidate = ActiveRoster(members: decoded)
            let assigned = candidate.assign(records: records)
            if !assigned.isEmpty { return ActiveRoster(members: assigned.map(\.member)) }
        }
        // Migrate legacy selection seamlessly.
        if let savedID = defaults.string(forKey: "selectedPhotoPet"),
           records.contains(where: { $0.id == savedID }) {
            return ActiveRoster(members: [.custom(id: savedID)])
        }
        if welcome && PetRecord.hasExample && records.contains(where: { $0.id == PetRecord.example.id }) {
            return ActiveRoster(members: [.custom(id: PetRecord.example.id)])
        }
        let legacyMode = defaults.object(forKey: "mode") as? Int ?? (welcome ? 1 : 0)
        if legacyMode == 0 { return .trio }
        if let pet = Pet(rawValue: legacyMode - 1) { return ActiveRoster(members: [.builtin(pet)]) }
        return .trio
    }
}
