import Foundation

// The two apps each keep their own journal. Persist transitions, never one write per second.
struct PawFocus: Codable, Hashable {
    private(set) var id = UUID()
    let minutes: Int
    private(set) var deadline: Date
    private(set) var frozen: TimeInterval?
    fileprivate(set) var credited = false

    enum CodingKeys: String, CodingKey { case id, minutes, deadline, frozen, credited }
    init(minutes: Int, now: Date) {
        self.minutes = min(180, max(1, minutes))
        deadline = now.addingTimeInterval(TimeInterval(self.minutes * 60))
    }

    var paused: Bool { frozen != nil }
    func remaining(_ now: Date) -> TimeInterval {
        credited ? 0 : max(0, min(frozen ?? deadline.timeIntervalSince(now), TimeInterval(minutes * 60)))
    }
    func clock(_ now: Date) -> String {
        let seconds = Int(ceil(remaining(now)))
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
    mutating func pauseOrResume(_ now: Date) {
        let seconds = remaining(now)
        guard seconds > 0 else { return }
        if paused {
            deadline = now.addingTimeInterval(seconds)
            frozen = nil
        } else {
            frozen = seconds
        }
    }
}

struct PawDay: Codable, Hashable, Identifiable {
    var id: Date
    var pets = 0
    var snacks = 0
    var catches = 0
    var rounds = 0
    var minutes = 0
    var playCount: Int { pets + snacks + catches }
}

struct PawJournal: Codable, Equatable {
    private static let key = "Paws.local.journal.v1"
    private(set) var days: [PawDay] = []
    private(set) var focus: PawFocus?

    static func load(_ defaults: UserDefaults = .standard) -> PawJournal {
        guard let data = defaults.data(forKey: key),
              let saved = try? JSONDecoder().decode(PawJournal.self, from: data) else { return PawJournal() }
        return saved
    }
    func save(_ defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.key) }
    }
    func day(_ date: Date) -> PawDay {
        let start = Calendar.current.startOfDay(for: date)
        return days.first { $0.id == start } ?? PawDay(id: start)
    }
    func week(_ now: Date) -> [PawDay] {
        (-6...0).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: now) }.map(day)
    }
    mutating func record(_ field: WritableKeyPath<PawDay, Int>, at now: Date, count: Int = 1) {
        let start = Calendar.current.startOfDay(for: now)
        if let index = days.firstIndex(where: { $0.id == start }) {
            days[index][keyPath: field] += count
        } else {
            var d = PawDay(id: start)
            d[keyPath: field] = count
            days.append(d)
            days.sort { $0.id > $1.id }
            days = Array(days.prefix(7))
        }
    }
    // Credit a finished round once, on the day it actually ended, including after sleep.
    @discardableResult
    mutating func settle(_ now: Date) -> Bool {
        guard let timer = focus, !timer.credited, !timer.paused, timer.deadline <= now else { return false }
        record(\.rounds, at: timer.deadline)
        record(\.minutes, at: timer.deadline, count: timer.minutes)
        focus?.credited = true
        return true
    }
    mutating func begin(_ minutes: Int, at now: Date) {
        settle(now)
        guard focus?.credited != false else { return }
        focus = PawFocus(minutes: minutes, now: now)
    }
    mutating func toggle(_ now: Date) {
        settle(now)
        focus?.pauseOrResume(now)
    }
    mutating func end(_ now: Date) {
        settle(now)
        focus = nil
    }
}
