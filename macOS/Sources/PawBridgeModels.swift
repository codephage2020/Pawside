import Foundation

// MARK: - AI-Native Embodied Pet Protocol Models (v1)

enum PawMood: String, Codable, CaseIterable {
    case neutral, happy, thinking, working, alert, success, error, sleepy, curious, ime

    var label: String {
        switch self {
        case .neutral: return "日常"
        case .happy: return "开心"
        case .thinking: return "思考中"
        case .working: return "执行中"
        case .alert: return "需要确认"
        case .success: return "已完成"
        case .error: return "出错了"
        case .sleepy: return "打盹"
        case .curious: return "好奇"
        case .ime: return "输入助手"
        }
    }

    var symbol: String {
        switch self {
        case .neutral: return "pawprint.fill"
        case .happy: return "sparkles"
        case .thinking: return "brain.head.profile"
        case .working: return "gearshape.2.fill"
        case .alert: return "exclamationmark.bubble.fill"
        case .success: return "checkmark.circle.fill"
        case .error: return "xmark.octagon.fill"
        case .sleepy: return "moon.zzz.fill"
        case .curious: return "questionmark.circle.fill"
        case .ime: return "character.bubble.fill"
        }
    }
}

enum PawAnchorMode: String, Codable, CaseIterable {
    case pet, caret, cursor, corner
}

enum PawAgentRunState: String, Codable, CaseIterable {
    case idle, thinking, working, waiting, success, error

    var mood: PawMood {
        switch self {
        case .idle: return .neutral
        case .thinking: return .thinking
        case .working: return .working
        case .waiting: return .alert
        case .success: return .success
        case .error: return .error
        }
    }

    var isActive: Bool {
        self != .idle
    }
}

enum PawActionStyle: String, Codable {
    case primary, secondary, destructive
}

struct PawAskAction: Identifiable, Codable, Equatable {
    let id: String
    let label: String
    var style: PawActionStyle = .secondary
    var shortcut: String? = nil

    enum CodingKeys: String, CodingKey { case id, label, style, shortcut }

    init(id: String, label: String, style: PawActionStyle = .secondary, shortcut: String? = nil) {
        self.id = id
        self.label = label
        self.style = style
        self.shortcut = shortcut
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        label = try c.decode(String.self, forKey: .label)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? label
        style = try c.decodeIfPresent(PawActionStyle.self, forKey: .style) ?? .secondary
        shortcut = try c.decodeIfPresent(String.self, forKey: .shortcut)
    }
}

struct PawBubbleItem: Identifiable, Codable, Equatable {
    let id: String
    var pet: String?
    var source: String
    var title: String?
    var text: String
    var subtitle: String?
    var mood: PawMood
    var progress: Double?
    var ttl: Double?
    var sound: Bool
    var anchor: PawAnchorMode
    var createdAt: Date
    var updatedAt: Date
    var expiresAt: Date?
}

struct PawAgentStatus: Identifiable, Codable, Equatable {
    let id: String
    var source: String
    var sessionId: String?
    var state: PawAgentRunState
    var label: String
    var detail: String?
    var progress: Double?
    var pet: String?
    var updatedAt: Date
    var expiresAt: Date?
    // Set by the local plugin dispatcher. Never infer origin from a display name.
    var pluginID: String? = nil
}

extension Array where Element == PawAgentStatus {
    // An assistant's display name may be shared by several sessions. Use
    // a unique match for presentation only. Delivery always uses the wait ID.
    func singleTask(for source: String) -> Element? {
        var result: Element?
        for item in self where item.source.localizedCaseInsensitiveCompare(source) == .orderedSame {
            guard result == nil else { return nil }
            result = item
        }
        return result
    }

    // Keep the menu, the panel and the pet that carries it in sync.
    var primaryStatus: Element? {
        func rank(_ state: PawAgentRunState) -> Int {
            switch state {
            case .waiting: return 5
            case .error: return 4
            case .working: return 3
            case .thinking: return 2
            case .success: return 1
            case .idle: return 0
            }
        }
        return self.max { lhs, rhs in
            let a = rank(lhs.state), b = rank(rhs.state)
            return a == b ? lhs.updatedAt < rhs.updatedAt : a < b
        }
    }
}

struct PawAskRequest: Identifiable, Codable, Equatable {
    let id: String
    var source: String
    var pet: String?
    var title: String?
    var prompt: String
    var detail: String?
    var mood: PawMood
    var actions: [PawAskAction]
    var allowInput: Bool
    var inputPlaceholder: String?
    var timeout: Double
    var sound: Bool
    var createdAt: Date
    var expiresAt: Date
    var desktopTask: Bool? = nil
}

struct PawAskResponse: Codable, Equatable {
    let id: String
    let status: String // "answered", "dismissed", "timeout", "cancelled"
    let actionId: String?
    let actionLabel: String?
    let text: String?
    let respondedAt: Date
}

// Local presentation only. Conversation titles are intentionally absent from
// all activity events, API snapshots, command receipts and saved preferences.
struct PawTaskContext: Equatable, Sendable {
    var title: String? = nil
    var model: String? = nil
    var mode: String? = nil

    var details: String {
        [model, mode].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    static func codex(title: String?, model: String?, effort: String?) -> Self {
        func singleLine(_ raw: String?, _ limit: Int) -> String? {
            guard let raw, raw.utf8.count <= 4096 else { return nil }
            let clean = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard !clean.isEmpty, !clean.unicodeScalars.contains(where: {
                $0.properties.isBidiControl || CharacterSet.controlCharacters.contains($0)
            }) else { return nil }
            return clean.count <= limit ? clean : String(clean.prefix(limit - 1)) + "…"
        }
        let model = singleLine(model, 60).map { raw in
            guard raw.lowercased().hasPrefix("gpt-") else { return raw }
            let parts = raw.dropFirst(4).split(separator: "-")
            guard let family = parts.first else { return raw }
            let suffix = parts.dropFirst().map { $0 == "astra" ? "Astra" : String($0) }
            return (["GPT-" + family] + suffix).joined(separator: " ")
        }
        let modes = [
            "persistent": "持续模式", "plan": "计划模式", "default": "默认模式", "fast": "快速模式",
            "none": "关闭推理", "minimal": "最少推理", "low": "低推理", "medium": "中等推理",
            "high": "高推理", "xhigh": "超高推理", "max": "最大推理", "ultra": "极高推理"
        ]
        let mode = singleLine(effort, 24).map { modes[$0.lowercased()] ?? $0 }
        return Self(title: singleLine(title, 100), model: model, mode: mode)
    }
}

enum PawTaskDelivery: Sendable {
    case queue, direct, push
}

// Only the local delivery path can turn the thinking dots into a receipt.
// An arbitrary progress label from an agent must never look like an ACK.
struct PawTaskReceipt: Equatable, Sendable {
    enum State: Sendable { case sending, queued, delivered, unconfirmed }
    let state: State
    let text: String
    // The pet can acknowledge a message without replacing the task's progress.
    var stage: String?
}

// Waiting listeners own a single connection. Neither the address of that
// connection nor the eventual message belongs in a snapshot or event stream.
struct PawCommandReceiver: Identifiable, Equatable {
    let id: String
    let source: String
    let expiresAt: Date
    let desktop: Bool
    var isDesktopTask: Bool { desktop }
    var context: PawTaskContext?
    var disambiguate = false
    var deliveryMode: PawTaskDelivery = .queue
    var receipt: PawTaskReceipt?
    var activeReceipt: String? { receipt?.text }

    var displayName: String {
        guard let name = context?.title, !name.isEmpty else { return desktop && !disambiguate ? "Codex" : source }
        if disambiguate, let code = source.split(separator: " ").last { return name + " · " + code }
        return name
    }

    var displayDetails: String { context?.details ?? "" }
    var sendingReceipt: PawTaskReceipt {
        switch deliveryMode {
        case .queue: return .init(state: .queued, text: "补充已排队，等 Codex 取走")
        case .direct, .push: return .init(state: .sending, text: "正在发送到当前任务")
        }
    }
    var sendingLabel: String { sendingReceipt.text }
    var deliveryNote: String {
        switch deliveryMode {
        case .queue: return "只发给这一轮任务。Codex 会在下次检查时取走，可连续补充。"
        case .direct: return "直接发给正在执行的这一轮。Codex 接收后会显示回执。"
        case .push: return "后台推送给当前任务，Codex 可在执行中收到补充。"
        }
    }

    init(id: String, source: String, expiresAt: Date, desktop: Bool = false, context: PawTaskContext? = nil) {
        self.id = id
        self.source = source
        self.expiresAt = expiresAt
        self.desktop = desktop
        self.context = context
    }
}

struct PawCommandReply: Codable, Equatable {
    let status: String
    let text: String?
}

struct PawPendingInfo: Codable, Equatable {
    let id: String
    let source: String
    let expiresAt: Date
}

struct PawIMEHint: Identifiable, Codable, Equatable {
    let id: String
    var source: String
    var language: String?
    var badge: String?
    var text: String?
    var suggestions: [PawAskAction]
    var copyOnPick: Bool
    var ttl: Double
    var createdAt: Date
    var expiresAt: Date
}

/// New drawings are private exchanges between the desktop and an opted-in
/// local client. Only the names of successfully installed actions are public.
struct PawDrawingRequest: Codable, Sendable {
    var pet: String?
    var name: String?
    var prompt: String?
    var provider: String?
    var ticket: String?
    var cancel: Bool?
}

struct PawDrawingReceipt: Codable, Sendable {
    var status: String
    var name: String?
    var ticket: String?
    var reference: String?
    var output: String?
    var imagePrompt: String?
    var message: String?
    var played: Bool?
}

/// An agent can request a native approval or read its own receipt. It cannot approve,
/// enumerate, redirect, resume or revoke another connection via the bridge.
struct PawLinkRequest: Codable, Sendable {
    var pet: String?
    var target: String?
    var project: String?
    var github: Bool?
    var ticket: String?
    var cancel: Bool?
}

struct PawLinkReceipt: Codable, Sendable {
    var status: String
    var ticket: String?
    var url: String?
    var script: String?
    var webView: String?
    var message: String?
}

struct PawActRequest: Codable, Equatable {
    var action: String
    var pet: String?
    var value: String?
    var source: String?
}

struct PawBridgeEvent: Identifiable, Codable, Equatable {
    var id: Int { seq }
    let seq: Int
    let type: String
    let source: String
    let timestamp: Date
    let payload: [String: String]
}

struct PawPetDescriptor: Identifiable, Codable, Equatable {
    let id: String
    let name: String
    let kind: String // "dog" or "cat"
    let slot: String // "bai", "liu", "fan"
    let isCustom: Bool
    var customActions: [String]? = nil
}

struct PawRuntimeInfo: Codable, Equatable {
    let pid: Int32
    let version: String
    let protocolVersion: Int
    let socketPath: String
    let httpUrl: String
    let token: String
    let cliPath: String
    let startedAt: Date
    let capabilities: [String]
}

struct PawStateSnapshot: Codable, Equatable {
    let version: String
    let protocolVersion: Int
    let hidden: Bool
    let corner: String
    let size: String
    let focusing: Bool
    let focusRemaining: Int?
    let roster: [PawPetDescriptor]
    let activeStatuses: [PawAgentStatus]
    let pendingAsk: PawPendingInfo?
    let pendingAskCount: Int
    let receivers: [String]
    let interactive: Bool
    let controls: Bool
    let quiet: Bool
    let activeBubble: PawBubbleItem?
    let imeLanguage: String?
    let imeBadge: String?
    let frontmostApp: String?
    let recentEventsCount: Int
    var actionCreation: Bool = false
}

struct PawBridgeSettings: Codable, Equatable {
    // Opt in to a shared, same-user local bridge. Preserve explicit settings
    // from earlier installs, including all previously disabled permissions.
    var enabled: Bool = false
    var allowInteractiveAsk: Bool = true
    var allowCodexTasks = false
    var showIMESwitchBadge: Bool = true
    var shareFrontmostApp: Bool = false
    var enableSoundCues: Bool = false
    var preferredPort: UInt16 = 47621
    var allowControls = false
    var allowActionCreation = false
    var allowShortcuts = false
    var quietDuringFocus = true

    init() {}

    init(from decoder: Decoder) throws {
        self.init()
        let values = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try values.decodeIfPresent(Bool.self, forKey: .enabled) ?? enabled
        allowInteractiveAsk = try values.decodeIfPresent(Bool.self, forKey: .allowInteractiveAsk) ?? allowInteractiveAsk
        allowCodexTasks = try values.decodeIfPresent(Bool.self, forKey: .allowCodexTasks) ?? allowCodexTasks
        showIMESwitchBadge = try values.decodeIfPresent(Bool.self, forKey: .showIMESwitchBadge) ?? showIMESwitchBadge
        shareFrontmostApp = try values.decodeIfPresent(Bool.self, forKey: .shareFrontmostApp) ?? shareFrontmostApp
        enableSoundCues = try values.decodeIfPresent(Bool.self, forKey: .enableSoundCues) ?? enableSoundCues
        preferredPort = try values.decodeIfPresent(UInt16.self, forKey: .preferredPort) ?? preferredPort
        allowControls = try values.decodeIfPresent(Bool.self, forKey: .allowControls) ?? allowControls
        allowActionCreation = try values.decodeIfPresent(Bool.self, forKey: .allowActionCreation) ?? allowActionCreation
        allowShortcuts = try values.decodeIfPresent(Bool.self, forKey: .allowShortcuts) ?? allowShortcuts
        quietDuringFocus = try values.decodeIfPresent(Bool.self, forKey: .quietDuringFocus) ?? quietDuringFocus
    }

    private static let key = "pawBridgeSettingsV1"

    static func load(from defaults: UserDefaults = prefs) -> PawBridgeSettings {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode(PawBridgeSettings.self, from: data) else {
            return PawBridgeSettings()
        }
        return decoded
    }

    func save(to defaults: UserDefaults = prefs) {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: Self.key)
        }
    }
}

enum PawBridgePaths {
    static func acceptsScheme(_ scheme: String?) -> Bool {
        guard let scheme = scheme?.lowercased() else { return false }
        return scheme == "pawside" || scheme == "pawtrio"
    }

    static var supportDir: URL {
        if let custom = ProcessInfo.processInfo.environment["PAW_BRIDGE_DIR"], !custom.isEmpty {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        return base.appendingPathComponent("Pawside", isDirectory: true)
    }

    static var socketURL: URL {
        supportDir.appendingPathComponent("bridge.sock")
    }

    static var runtimeURL: URL {
        supportDir.appendingPathComponent("runtime.json")
    }

    static var dshPluginInstallURL: URL {
        supportDir.appendingPathComponent("dsh/pawside-dsh", isDirectory: true)
    }

    static var thinClientURL: URL {
        supportDir.appendingPathComponent("bin/paw")
    }

    static var credentialsDir: URL {
        supportDir.appendingPathComponent("credentials", isDirectory: true)
    }

    static var hostPluginsDir: URL {
        supportDir.appendingPathComponent("plugins/host", isDirectory: true)
    }

    static var bundledCLIPath: String {
        let exec = Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("paw").path
        if let exec, FileManager.default.isExecutableFile(atPath: exec) {
            return exec
        }
        return "/Applications/爪爪.app/Contents/MacOS/paw"
    }

    static var bundledDshPluginURL: URL? {
        guard let resources = Bundle.main.resourceURL else { return nil }
        let directory = resources.appendingPathComponent("Integrations/dsh/pawside-dsh", isDirectory: true)
        let files = ["package.json", "cordis.patch.yml", "index.js"]
        let fm = FileManager.default
        guard files.allSatisfy({ name in
            var isDirectory: ObjCBool = false
            let path = directory.appendingPathComponent(name).path
            return fm.fileExists(atPath: path, isDirectory: &isDirectory) && !isDirectory.boolValue
        }) else { return nil }
        return directory
    }
}

enum PawBridgeJSON {
    static func validContent(_ value: String, limit: Int) -> Bool {
        guard value.utf8.count <= limit * 12 && value.count <= limit else { return false }
        return !value.unicodeScalars.contains { scalar in
            switch scalar.value {
            case 0...9, 11...31, 127...159, 0x202a...0x202e, 0x2066...0x2069: return true
            default: return false
            }
        }
    }

    static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.withoutEscapingSlashes]
        return e
    }

    static func prettyEncoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return e
    }

    static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}
