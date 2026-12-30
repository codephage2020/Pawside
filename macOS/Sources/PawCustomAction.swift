import Foundation

/// Frame numbers are one-based in the editor, clipboard JSON and portable file.
/// The native renderer reserves two extra slots after the first 48 drawings.
struct PawCustomAction: Codable, Equatable, Identifiable {
    struct Beat: Codable, Equatable {
        var frame: Int
        var ms: Int
        var mirror: Bool? = nil

        // Sheet-local numbers stay stable when the owner adds or removes
        // the optional 12 inbetweens. The web exporter remaps them to its atlas.
        var paintedIndex: Int? { (61...72).contains(frame) ? frame - 61 : nil }
        var cell: Int { paintedIndex == nil ? frame - 1 + (frame > 48 ? 2 : 0) : 0 }
        func label(in poses: [String]) -> String {
            if let paintedIndex { return PawL10n.tr("新画 · \(paintedIndex + 1)", "New · \(paintedIndex + 1)") }
            return frame > 0 && frame <= poses.count ? poses[frame - 1] : PawL10n.tr("缺少原画", "Missing frame")
        }
    }

    var name: String
    var beats: [Beat]
    var sheet: UUID? = nil
    var id: String { name }
    var duration: Int { beats.reduce(0) { $0 + $1.ms } }
    var usesExtraFrames: Bool { beats.contains { (49...60).contains($0.frame) } }
    var usesSheet: Bool { beats.contains { $0.paintedIndex != nil } }
    static let limit = 24
    static let beatLimit = 60
    static let blank = Self(name: "", beats: [])
    static let highFive = Self(name: "击掌", beats: [
        Beat(frame: 1, ms: 150), Beat(frame: 3, ms: 150), Beat(frame: 4, ms: 450),
        Beat(frame: 3, ms: 150), Beat(frame: 1, ms: 200)
    ])

    private static let reserved: Set<String> = [
        "idle","greet","jump","stretch","nap","belly","chase","lick","snack","petting","type","walk","run","reach",
        "待着","挥爪","跳跃","伸懒腰","打盹","露肚皮","扑抓","舔鼻子","吃零食","摸摸头","打字","散步","奔跑","够一够",
        "custom","__proto__","prototype","constructor"
    ]

    static func nameIssue(_ name: String) -> String? {
        guard !name.isEmpty else { return PawL10n.tr("给动作起个名字", "Name the action") }
        guard name.unicodeScalars.count <= 16, name == name.trimmingCharacters(in: .whitespaces),
              name.first?.isLetter == true,
              name.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) || " -_".unicodeScalars.contains($0) })
        else { return PawL10n.tr("名字用文字开头，限 16 个字，可加数字、空格、- 和 _", "Start with a letter. Use up to 16 letters, digits, spaces, hyphens or underscores.") }
        guard !Self.reserved.contains(name.lowercased()) else { return PawL10n.tr("这个名字已被占用，换一个试试", "This name is taken. Try another.") }
        return nil
    }

    func issue(frameCount: Int) -> String? {
        if let reason = Self.nameIssue(name) { return reason }
        guard (1...Self.beatLimit).contains(beats.count) else { return PawL10n.tr("从原画里选 1–60 帧", "Choose 1–60 frames") }
        guard beats.allSatisfy({ ($0.frame >= 1 && $0.frame <= min(60, frameCount)) ||
            (sheet != nil && $0.paintedIndex != nil) }) else { return PawL10n.tr("缺少原画，请移除缺失的帧或恢复扩帧", "Remove missing frames or turn on 60-Frame Artwork") }
        guard beats.allSatisfy({ (50...3000).contains($0.ms) }) else { return PawL10n.tr("每帧停留 50–3000 毫秒", "Hold each frame for 50–3000 ms") }
        guard (400...10000).contains(duration) else { return PawL10n.tr("请把总时长调到 0.4–10 秒", "Keep the total between 0.4 and 10 seconds") }
        return nil
    }

    func index(at phase: Double) -> Int {
        let time = phase * Double(duration)
        var end = 0
        for (i, beat) in beats.enumerated() {
            end += beat.ms
            if time < Double(end) { return i }
        }
        return max(0, beats.count - 1)
    }

    static func valid(_ actions: [Self], frameCount: Int) -> Bool {
        actions.count <= limit &&
        actions.allSatisfy { $0.issue(frameCount: frameCount) == nil } &&
        Set(actions.map { $0.name.lowercased() }).count == actions.count
    }

    static var groups: [String] {
        return PawL10n.isEnglish ? ["Daily", "Move", "Play", "Turn", "Extra", "New"] : ["日常", "跑跳", "互动", "转身", "扩帧", "新画"]
    }

    static var poses: [String] { PawL10n.isEnglish ? posesEN : posesZH }
    private static let posesEN = [
        "Sit","Blink","Paw up","Wave","Walk 1","Walk 2","Walk 3","Walk 4","Type left","Type right","Lie down","Sleep",
        "Look back","Stand","Open mouth","Lick nose","Run 1","Run 2","Run 3","Run 4","Stretch","Squat","Jump","Belly up",
        "Crouch","Stalk","Reach","Tap","Wind up","Pounce","Hold","Sniff","Rear up","Bat","Reach high","Leap",
        "Face front","Half turn","Turn","Side view","Bend","Push off","Land","Stand tall","Swipe","Paw in","Lie low","Sit back",
        "Walk 1–2","Walk 2–3","Walk 3–4","Walk 4–1","Run 1–2","Run 2–3","Run 3–4","Run 4–1","Stop","Pivot","Lean","Face front"
    ]
    private static let posesZH = [
        "坐好","眨眼","抬爪","挥爪","迈步一","迈步二","迈步三","迈步四","左爪打字","右爪打字","趴下","睡觉",
        "回头","站起","张嘴","舔鼻子","跑步一","跑步二","跑步三","跑步四","伸腰","下蹲","腾空","翻肚皮",
        "压低身子","潜行","伸爪","拍打","蓄力","扑出","按住","低头闻","立起","拨弄","够高处","跃起",
        "朝前","微转","转身","侧身","弯腰","蹬地","落地","后腿站立","挥拍","收爪","伏下","坐回",
        "步伐一二之间","步伐二三之间","步伐三四之间","步伐四一之间","跑步一二之间","跑步二三之间",
        "跑步三四之间","跑步四一之间","刹步","转向","斜身","转回正面"
    ]

    static func prompt(poses: [String]) -> String {
        let list = poses.enumerated().map { "\($0.offset + 1) \($0.element)" }.joined(separator: PawL10n.tr("、", ", "))
        if PawL10n.isEnglish {
            return """
            Use the Pawside frames below to create an action matching my next description. Reply with JSON only.
            {"name":"Hello","beats":[{"frame":1,"ms":200},{"frame":2,"ms":100},{"frame":1,"ms":250}]}
            Start the name with a letter and use up to 16 letters or digits. Choose 1–60 beats in order. Use the listed frame numbers and integer ms values from 50 to 3000. The total duration must be 400–10000 ms. Set mirror to true to flip a frame horizontally. Hold frames longer for pauses.
            Available frames are \(list).
            """
        }
        return """
        请根据我接下来的描述，用爪爪的原画编排一个动作。只返回 JSON，格式示例为
        {"name":"打招呼","beats":[{"frame":1,"ms":200},{"frame":2,"ms":100},{"frame":1,"ms":250}]}
        name 是 1–16 字的动作名，文字开头，可用中英文和数字。按顺序使用 1–60 帧，frame 为下面的原画编号，ms 为 50–3000 的整数毫秒，总时长 400–10000 毫秒。可选 mirror 为 true 表示左右翻转这一帧。让起落自然，需要停顿时增加 ms。
        可用原画为 \(list)。
        """
    }

    enum ImportError: LocalizedError {
        case format, invalid(String)
        var errorDescription: String? {
            switch self {
            case .format: return PawL10n.tr("请复制完整的动作 JSON，包含 name 和 beats", "Copy the complete action JSON with name and beats")
            case .invalid(let reason): return reason
            }
        }
    }

    static func parse(_ text: String, frameCount: Int) throws -> Self {
        guard text.utf8.count <= 16384 else { throw ImportError.format }
        var lines = text.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: .newlines)
        if lines.count >= 3, ["```","```json"].contains(lines[0].lowercased()), lines.last == "```" {
            lines.removeFirst()
            lines.removeLast()
        }
        let data = Data(lines.joined(separator: "\n").utf8)
        guard let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              Set(raw.keys) == ["name", "beats"], let beats = raw["beats"] as? [[String: Any]],
              beats.allSatisfy({ Set($0.keys).isSubset(of: ["frame","ms","mirror"]) }),
              let action = try? JSONDecoder().decode(Self.self, from: data) else { throw ImportError.format }
        if let error = action.issue(frameCount: frameCount) { throw ImportError.invalid(error) }
        return action
    }

    // Keep a valid motion editable after the optional fifth sheet is removed.
    // Only play or export the subset whose drawings still exist.
    private static func key(_ memberID: String) -> String { "PawCustomActions.v1." + memberID }

    static func load(_ memberID: String, from defaults: UserDefaults) -> [Self] {
        guard let data = defaults.data(forKey: key(memberID)),
              let saved = try? JSONDecoder().decode([Self].self, from: data),
              valid(saved, frameCount: 60) else { return [] }
        return saved
    }

    @discardableResult
    static func save(_ actions: [Self], for memberID: String, to defaults: UserDefaults) -> Bool {
        guard valid(actions, frameCount: 60), let data = try? JSONEncoder().encode(actions) else { return false }
        if actions.isEmpty { defaults.removeObject(forKey: key(memberID)) }
        else { defaults.set(data, forKey: key(memberID)) }
        return true
    }
}
