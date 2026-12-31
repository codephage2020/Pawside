import AppKit
import Combine
import CryptoKit
import Foundation

// A plugin is data. The application that owns the event runs its own code,
// outside Pawside. The pet only interprets these finite, reviewable actions.
struct PawPlugin: Codable, Equatable, Identifiable, Sendable {
    enum Action: String, Codable, CaseIterable, Sendable {
        case type, greet, jump, stretch, lick, belly, snack, petting, nap, chase, think
        case say, thinking, working, waiting, success, error, clear, ask

        var status: PawAgentRunState? {
            self == .clear ? .idle : PawAgentRunState(rawValue: rawValue)
        }
        var isMotion: Bool { status == nil && self != .say && self != .ask }
        var title: String {
            switch self {
            case .type: return "跟着敲键盘"
            case .greet: return "挥挥爪"
            case .jump: return "跳一下"
            case .stretch: return "伸懒腰"
            case .lick: return "舔爪子"
            case .belly: return "翻肚皮"
            case .snack: return "吃零食"
            case .petting: return "蹭蹭手"
            case .nap: return "打个盹"
            case .chase: return "向前扑"
            case .think: return "好奇地看"
            case .say: return "捎句话"
            case .thinking: return "思考中"
            case .working: return "报进度"
            case .waiting: return "提醒查看"
            case .success: return "庆祝完成"
            case .error: return "提醒出错"
            case .clear: return "收起进度"
            case .ask: return "请你选择"
            }
        }
    }

    enum Trigger: String, Codable, Sendable {
        case activate, typing, inputSource, codex
        var title: String {
            switch self {
            case .activate: return "切到应用时"
            case .typing: return "打字时"
            case .inputSource: return "切换输入法时"
            case .codex: return "Codex 任务"
            }
        }
    }

    struct Rule: Codable, Equatable, Identifiable, Sendable {
        var event: String
        var trigger: Trigger? = nil  // absent = event from the authenticated local bridge
        var label: String? = nil
        var action: Action
        var text: String? = nil
        var choices: [String]? = nil
        var language: String? = nil
        var id: String { event }
        var canMuteCodexProgress: Bool {
            trigger == .codex && ["preModelRequest", "postModelRequest", "preCompact", "postCompact",
                                  "subagentStart", "subagentStop"].contains(event)
        }
        var triggerDisplayName: String? {
            if trigger == .codex { return label ?? Trigger.codex.title }
            guard trigger == .inputSource, let language else { return trigger?.title }
            if language == "*" { return "切到其他语言时" }
            let names = ["zh": "中文", "en": "英文", "ja": "日文", "ko": "韩文"]
            let name = names[language] ?? Locale(identifier: "zh-Hans").localizedString(forLanguageCode: language) ?? language.uppercased()
            return "切到\(name)时"
        }
    }

    var schema = 1
    var id: String
    var name: String
    var version: String
    var summary: String? = nil
    var bundleID: String? = nil
    var rules: [Rule]

    var source: String { "插件 · " + name }
    var external: [Rule] { rules.filter { $0.trigger == nil } }
    var usesInputSource: Bool { rules.contains { $0.trigger == .inputSource } }
    var isCodex: Bool { id == Self.codexID }
    func automatic(_ trigger: Trigger) -> Action? { rules.first { $0.trigger == trigger }?.action }

    // Codex events come from the host's task adapter. Only this reviewed
    // release can bind them, whether delivered in the app or by the market.
    static let codexID = "studio.codex"
    static let codexName = "Codex"
    // Exact wire name in the immutable 1.0.0 manifest, index and old profiles.
    static let codexReleaseName = "Codex 搭子"
    static let codexLegacyOrigin = PawPluginOrigin(
        source: "codephage2020/pawside/plugin", author: "Pawside Lab", version: "1.0.0",
        sha256: "21430032ead3d821283f9363af3d24f94443c92cbf097c82b31a72277ed2e903")
    static let codexOrigin = PawPluginOrigin(
        source: "codephage2020/pawside/plugin", author: "Pawside Lab", version: "1.1.0",
        sha256: "edcc899fd3a204e7097d610a5f3c22643cc6076747c6df24fc246496d5cca556")
    static func isApprovedCodexOrigin(_ origin: PawPluginOrigin?) -> Bool {
        guard let origin else { return false }
        return origin == codexOrigin || origin == codexLegacyOrigin
    }
    static let codexRestricted = Invalid("「\(codexName)」插件由爪爪提供。请从官方插件市场或随附插件中安装。")

    static func isReservedCodexName(_ name: String) -> Bool {
        let folded = name.lowercased()
        return folded == codexName.lowercased() || folded == codexReleaseName.lowercased()
    }

    static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func bundledCodex(at url: URL? = nil) throws -> Self {
        guard let url = url ?? Bundle.main.url(forResource: codexID, withExtension: "pawplugin") else {
            throw Invalid("随附的「\(codexName)」插件缺失。请从官方插件市场安装，或重新安装爪爪。")
        }
        return try decode(readData(url), origin: codexOrigin)
    }

    // A small default vocabulary also lets apps try the protocol before they
    // ship a custom .pawplugin file. It follows the same dispatcher and limits.
    static let companion = PawPlugin(
        id: "paw.companion", name: "应用搭档", version: "1.0",
        summary: "让接入的应用发来动作、进度和选择题。",
        rules: [
            Rule(event: "typing", label: "应用敲击", action: .type),
            Rule(event: "hello", label: "打招呼", action: .greet),
            Rule(event: "break", label: "小憩片刻", action: .stretch),
            Rule(event: "message", label: "应用消息", action: .say, text: "休息一下吧"),
            Rule(event: "start", label: "任务开始", action: .thinking, text: "正在准备"),
            Rule(event: "progress", label: "任务进度", action: .working, text: "正在处理"),
            Rule(event: "done", label: "任务完成", action: .success, text: "完成啦"),
            Rule(event: "failed", label: "任务出错", action: .error, text: "请回应用查看"),
            Rule(event: "clear", label: "结束任务", action: .clear),
            Rule(event: "choose", label: "用户选择", action: .ask, text: "接下来想做什么？", choices: ["继续", "稍后再说"])
        ])

    static func personal(id: String = "local." + UUID().uuidString.lowercased(), name: String,
                         bundleID: String, activate: Action?, typing: Action?) -> Self {
        var rules = [Rule]()
        if let activate { rules.append(Rule(event: "activate", trigger: .activate, action: activate)) }
        if let typing { rules.append(Rule(event: "typing", trigger: .typing, action: typing)) }
        return Self(id: id, name: name, version: "1.0", bundleID: bundleID, rules: rules)
    }

    struct Invalid: LocalizedError {
        let message: String
        init(_ message: String) { self.message = message }
        var errorDescription: String? { message }
    }

    static let maxBytes = 32768
    static func read(_ url: URL) throws -> Self {
        try decode(readData(url))
    }

    private static func readData(_ url: URL) throws -> Data {
        guard url.isFileURL, ["pawplugin", "json"].contains(url.pathExtension.lowercased()) else {
            throw Invalid("请选择 .pawplugin 或 .json 插件文件。")
        }
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .isSymbolicLinkKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true,
              let size = values.fileSize, (1...maxBytes).contains(size) else {
            throw Invalid("请选择 32 KB 以内的普通插件文件。")
        }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        return try handle.read(upToCount: maxBytes + 1) ?? Data()
    }

    func exportData() throws -> Data {
        guard !isCodex else { throw Self.codexRestricted }
        var manifest = self
        guard !rules.isEmpty else { throw Invalid("请先打开至少一条规则再导出。") }
        if rules.allSatisfy({ $0.trigger == nil }) { manifest.bundleID = nil }
        try manifest.validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        let data = try encoder.encode(manifest)
        return data.count <= Self.maxBytes ? data : try JSONEncoder().encode(manifest)
    }

    static func decode(_ data: Data, origin: PawPluginOrigin? = nil) throws -> Self {
        guard data.count <= maxBytes,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = json["rules"] as? [[String: Any]],
              var manifest = try? JSONDecoder().decode(Self.self, from: data) else {
            throw Invalid("插件格式有误。请对照示例检查事件与动作。")
        }
        guard let format = json["schema"] as? NSNumber, !CFNumberIsFloatType(format),
              CFGetTypeID(format) == CFNumberGetTypeID(), format.intValue == manifest.schema,
              !json.values.contains(where: { $0 is NSNull }),
              Set(json.keys).isSubset(of: ["schema", "id", "name", "version", "summary", "bundleID", "rules"]),
              rows.allSatisfy({ row in
                  !row.values.contains(where: { $0 is NSNull }) &&
                  Set(row.keys).isSubset(of: ["event", "trigger", "label", "action", "text", "choices", "language"])
              }) else {
            throw Invalid("插件包含未支持的字段。请对照示例检查。")
        }
        if manifest.isCodex || isApprovedCodexOrigin(origin) {
            guard manifest.isCodex, let origin, isApprovedCodexOrigin(origin), digest(data) == origin.sha256 else {
                throw codexRestricted
            }
        }
        try manifest.validate()
        if manifest.isCodex { manifest.name = codexName }
        return manifest
    }

    static func line(_ s: String, _ max: Int) -> Bool {
        !s.isEmpty && s.count <= max && s.utf8.count <= 8 * max &&
        s == s.trimmingCharacters(in: .whitespacesAndNewlines) &&
        !s.unicodeScalars.contains { $0.properties.isBidiControl || CharacterSet.controlCharacters.contains($0)
            || CharacterSet.newlines.contains($0) }
    }

    static func key(_ s: String, _ max: Int) -> Bool {
        func alphanumeric(_ byte: UInt8) -> Bool { (97...122).contains(byte) || (48...57).contains(byte) }
        guard let first = s.utf8.first, alphanumeric(first), s.utf8.count <= max, !s.contains("..") else { return false }
        return s.utf8.allSatisfy { alphanumeric($0) || $0 == 95 || $0 == 46 || $0 == 45 }
    }

    func validate() throws {
        if schema == 3 || isCodex || Self.isReservedCodexName(name) ||
            rules.contains(where: { $0.trigger == .codex }) {
            // Preferences store a Codable value, which discards the release's
            // whitespace and key order. Pin that representation too, covering
            // every event, action, label and absence of external parameters.
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            guard schema == 3, isCodex, name == Self.codexName || name == Self.codexReleaseName,
                  (version == Self.codexOrigin.version || version == Self.codexLegacyOrigin.version),
                  bundleID == nil, rules.count == 14,
                  rules.allSatisfy({ $0.trigger == .codex }) else { throw Self.codexRestricted }
            var release = self
            if version == Self.codexLegacyOrigin.version {
                release.name = Self.codexReleaseName
                guard try Self.digest(encoder.encode(release)) == "ed4374edaae71455b34af87e1155e71b43786ab4eba22ea3c1f2f4741102beae"
                else { throw Self.codexRestricted }
            } else {
                release.name = Self.codexName
                guard try Self.digest(encoder.encode(release)) == "7c9ab79ce280756b9d5d7c9845e962270d570e287f835b325d868aa4008fae27"
                else { throw Self.codexRestricted }
            }
            return
        }
        guard schema == 1 || schema == 2 else { throw Invalid("请使用版本 1 或 2 的插件格式。") }
        guard Self.key(id, 64), id.contains("."), !id.hasSuffix("."), !id.hasPrefix("paw."),
              Self.line(name, 28), Self.line(version, 24), summary.map({ Self.line($0, 96) }) ?? true else {
            throw Invalid("请检查插件标识、名称和版本。paw. 开头的标识由爪爪保留。")
        }
        guard (1...16).contains(rules.count), Set(rules.map(\.event)).count == rules.count else {
            throw Invalid("请提供 1 到 16 条规则，每个事件名只用一次。")
        }
        let triggers = rules.compactMap(\.trigger)
        if usesInputSource {
            guard schema == 2, bundleID == nil, triggers.allSatisfy({ $0 == .inputSource }) else {
                throw Invalid("输入法插件请使用版本 2，移除应用标识和应用专属动作。")
            }
        } else if let bundleID {
            guard bundleID.utf8.allSatisfy({ $0 < 128 }), Self.key(bundleID.lowercased(), 180), !triggers.isEmpty,
                  Set(triggers).count == triggers.count else {
                throw Invalid("请检查应用标识，每种自动动作只能设置一次。")
            }
        } else if !triggers.isEmpty { throw Invalid("自动动作需要指定一个 Mac 应用。") }
        var languages = Set<String>()
        for rule in rules {
            guard Self.key(rule.event, 48), rule.text.map({ Self.line($0, 100) }) ?? true else {
                throw Invalid("事件名请用小写英文、数字、点、下划线或短横线。提示最多 100 个字。")
            }
            if let label = rule.label, rule.trigger != nil || !Self.line(label, 18) {
                throw Invalid("应用事件的显示名称最多 18 字。自动触发事件使用系统名称。")
            }
            if rule.trigger == .inputSource {
                guard let language = rule.language,
                      language == "*" || ((2...3).contains(language.utf8.count) &&
                          language.utf8.allSatisfy({ (97...122).contains($0) })),
                      languages.insert(language).inserted else {
                    throw Invalid("输入源语言请使用两到三个小写字母，其他语言用 *。每种语言只可设置一次。")
                }
            } else if rule.language != nil {
                throw Invalid("只有输入源事件可以指定语言。")
            }
            if rule.trigger != nil && !rule.action.isMotion {
                throw Invalid("自动触发事件只能使用宠物动作。")
            }
            let usesText = !rule.action.isMotion && rule.action != .clear
            guard (rule.text != nil) == usesText else {
                throw Invalid("消息、进度和选择题需要提示文字。动作和收起进度只需事件与动作名。")
            }
            if rule.action == .ask {
                guard let choices = rule.choices, (2...4).contains(choices.count),
                      Set(choices).count == choices.count, choices.allSatisfy({ Self.line($0, 32) }) else {
                    throw Invalid("选择题需要 2 到 4 个不同的选项，每个最多 32 字。")
                }
            } else if rule.choices != nil { throw Invalid("只有选择题可以附带选项。") }
        }
        guard (try JSONEncoder().encode(self)).count <= Self.maxBytes else {
            throw Invalid("插件内容须在 32 KB 以内。")
        }
    }
}

// A local preference of the bundled Codex integration. A missing value
// keeps the original pointer and also decodes existing plugin profiles.
enum PawCodexPointerStyle: String, Codable, Sendable {
    case pet, paw
}

// Local app bindings never go into the public catalog, event history or snapshots.
@MainActor
final class PawPlugins: ObservableObject {
    // Keep user overrides separate from the package and its future versions.
    struct Options: Codable, Equatable {
        var muted = Set<String>()
        var actions = [String: PawPlugin.Action]()
        var showInputBadge = true
        var showInputName = false
        var inputDuration = 1.8
        var codexPointer: PawCodexPointerStyle? = nil

        func applied(to plugin: PawPlugin) -> PawPlugin {
            var result = plugin
            result.rules = plugin.rules.compactMap { rule in
                if plugin.isCodex {
                    return rule.canMuteCodexProgress && muted.contains(rule.event) ? nil : rule
                }
                guard !muted.contains(rule.event) else { return nil }
                var effective = rule
                if let action = actions[rule.event], rule.action.isMotion && action.isMotion {
                    effective.action = action
                }
                return effective
            }
            return result
        }

        func compatible(with plugin: PawPlugin) -> Self {
            if plugin.isCodex {
                return Self(muted: muted.intersection(plugin.rules.filter(\.canMuteCodexProgress).map(\.event)),
                            codexPointer: codexPointer)
            }
            let names = Set(plugin.rules.map(\.event))
            let overrides = actions.filter { name, replacement in
                replacement.isMotion && plugin.rules.contains { $0.event == name && $0.action.isMotion && $0.action != replacement }
            }
            var result = Self(muted: muted.intersection(names), actions: overrides)
            if plugin.usesInputSource {
                result.showInputBadge = showInputBadge
                result.showInputName = showInputName
                result.inputDuration = inputDuration.isFinite ? min(5, max(0.5, inputDuration)) : 1.8
            }
            return result
        }
    }

    struct Entry: Codable, Identifiable, Equatable {
        var plugin: PawPlugin
        var enabled: Bool
        var personal: Bool
        var options = Options()
        // Provenance belongs to the installed entry, never to a portable file.
        var origin: PawPluginOrigin? = nil
        var effective: PawPlugin { options.applied(to: plugin) }
        var id: String { plugin.id }
        var bundled: Bool { id == PawPlugin.companion.id }
    }

    private struct Saved: Codable {
        var companionEnabled = true
        var companionOptions = Options()
        var linkedTypingOnly = false
        var installed = [Entry]()
        // Missing in profiles from the pre-plugin Codex integration.
        var codexMigrationDone: Bool?
    }

    private static let key = "PawPluginSettingsV1"
    private var defaults: UserDefaults?
    @Published private var saved = Saved()
    @Published private(set) var loadWarning: String?
    private var unreadableSettings: Data?
    private weak var hub: PawBridgeHub?
    private var observer: NSObjectProtocol?
    private var testing = false
    private var running = false
    private var lastMotion: [String: [String: TimeInterval]] = [:]
    private var budget: [String: (start: TimeInterval, count: Int)] = [:]
    private var asks: [String: (owner: String, event: String, createdAt: Date)] = [:]
    private var bubbles: [String: (id: String, event: String, updatedAt: Date)] = [:]
    private var statuses: [String: (owner: String, event: String, updatedAt: Date)] = [:]
    var onMotion: ((String, PawPlugin.Action) -> Bool)?
    var onInputSourceMotion: ((String, String, PawPlugin.Action, Bool) -> Void)?
    var onStopMotion: ((String) -> Void)?
    var onBindingsChanged: (() -> Void)?
    var onCodexPointerChanged: ((PawCodexPointerStyle?) -> Void)?

    var codexPointer: PawCodexPointerStyle? {
        guard codexEnabled, let item = entry(PawPlugin.codexID), PawPlugin.isApprovedCodexOrigin(item.origin) else { return nil }
        return item.options.codexPointer
    }

    var installed: [Entry] { saved.installed }
    var companion: Entry {
        Entry(plugin: .companion, enabled: saved.companionEnabled, personal: false, options: saved.companionOptions)
    }
    var linkedTypingOnly: Bool { saved.linkedTypingOnly }
    private(set) var hasTypingBindings = false
    private var byTrigger = [PawPlugin.Trigger: [String: (String, PawPlugin.Rule)]]()

    static func availableName(_ name: String, among entries: [Entry], personal: Bool) -> String {
        let taken = Set(entries.map { $0.plugin.name.lowercased() })
        guard PawPlugin.isReservedCodexName(name) || taken.contains(name.lowercased()) else { return name }
        var number = 1
        while true {
            let suffix = (personal ? " · 自定义" : " · 第三方") + (number == 1 ? "" : " \(number)")
            let candidate = String(name.prefix(28 - suffix.count)) + suffix
            if !taken.contains(candidate.lowercased()) { return candidate }
            number += 1
        }
    }

    func start(hub: PawBridgeHub, defaults: UserDefaults?, testing: Bool) {
        stop()
        self.hub = hub
        self.testing = testing
        self.defaults = defaults
        running = true
        loadWarning = nil
        if let data = defaults?.data(forKey: Self.key) {
            do {
                guard data.count <= 600_000 else { throw PawPlugin.Invalid("插件过多。") }
                var restored = try JSONDecoder().decode(Saved.self, from: data)
                for i in restored.installed.indices {
                    let item = restored.installed[i]
                    restored.installed[i].origin = item.origin?.currentPublisher(for: item.id)
                }
                // A local binding to Codex.app could already use the newly reserved name.
                if let i = restored.installed.firstIndex(where: {
                    !$0.plugin.isCodex && $0.plugin.name.lowercased() == PawPlugin.codexName.lowercased()
                }) {
                    let item = restored.installed[i]
                    restored.installed[i].plugin.name = Self.availableName(item.plugin.name, among: restored.installed,
                                                                          personal: item.personal)
                }
                saved = try validated(restored)
            } catch {
                saved = Saved()
                saved.companionEnabled = false
                saved.linkedTypingOnly = true
                unreadableSettings = data
                loadWarning = "插件设置无法读取，已暂停插件。原始数据仍保留在这台 Mac 上。"
            }
        } else { saved = Saved() }
        updateObserver()
        if let codexPointer { onCodexPointerChanged?(codexPointer) }
    }

    func stop() {
        if codexPointer != nil { onCodexPointerChanged?(nil) }
        running = false
        removeObserver()
        resetRemote()
        hub = nil
        defaults = nil
        unreadableSettings = nil
    }

    func resetRemote() {
        for id in Set(lastMotion.keys) { onStopMotion?(id) }
        asks.removeAll()
        statuses.removeAll()
        bubbles.removeAll()
        budget.removeAll()
        lastMotion.removeAll()
    }

    func entry(_ id: String) -> Entry? {
        id == companion.id ? companion : installed.first { $0.id == id }
    }

    var codexEnabled: Bool { running && entry(PawPlugin.codexID)?.enabled == true }

    func codexRule(_ event: String) -> PawPlugin.Rule? {
        guard running, let item = entry(PawPlugin.codexID), item.enabled else { return nil }
        return item.effective.rules.first { $0.trigger == .codex && $0.event == event }
    }

    func migrateCodexIfNeeded(wasEnabled: Bool, bundledURL: URL? = nil) throws {
        guard running, saved.codexMigrationDone != true else { return }
        if let loadWarning { throw PawPlugin.Invalid(loadWarning) }
        if wasEnabled, entry(PawPlugin.codexID) == nil {
            // The install and marker are one write. A missing or damaged
            // bundled resource leaves the old user's migration retryable.
            try install(PawPlugin.bundledCodex(at: bundledURL), origin: PawPlugin.codexOrigin)
        } else if defaults != nil {
            var next = saved
            next.codexMigrationDone = true
            try commit(next)
        }
    }

    private func validated(_ candidate: Saved) throws -> Saved {
        var next = candidate
        guard next.installed.count <= 32 else { throw PawPlugin.Invalid("最多可添加 32 个插件。请先移除一个。") }
        var names = Set([PawPlugin.companion.name]), ids = Set<String>(), bindings = Set<String>()
        guard next.companionOptions == next.companionOptions.compatible(with: .companion) else {
            throw PawPlugin.Invalid("请检查应用搭档的动作。")
        }
        for index in next.installed.indices {
            let entry = next.installed[index]
            try entry.plugin.validate()
            guard entry.plugin.isCodex == PawPlugin.isApprovedCodexOrigin(entry.origin) else {
                throw PawPlugin.codexRestricted
            }
            if let origin = entry.origin {
                guard !entry.personal, origin.valid, entry.plugin.version == origin.version else {
                    throw PawPlugin.Invalid("插件来源信息不完整。")
                }
            }
            guard entry.options == entry.options.compatible(with: entry.plugin) else {
                throw PawPlugin.Invalid("请检查用户设置的动作。")
            }
            if entry.plugin.isCodex { next.installed[index].plugin.name = PawPlugin.codexName }
            let plugin = next.installed[index].effective
            guard ids.insert(plugin.id).inserted, names.insert(plugin.name.lowercased()).inserted else {
                throw PawPlugin.Invalid("已有同名插件或相同标识。请检查名称和标识。")
            }
            guard entry.enabled else { continue }
            for rule in plugin.rules where rule.trigger == .inputSource {
                guard let language = rule.language, bindings.insert("input/" + language).inserted else {
                    throw PawPlugin.Invalid("「\(rule.triggerDisplayName ?? "输入法")」已有动作。请先编辑或停用原来的插件。")
                }
            }
            guard let bundle = plugin.bundleID?.lowercased() else { continue }
            for trigger in plugin.rules.compactMap(\.trigger) {
                guard bindings.insert(bundle + "/" + trigger.rawValue).inserted else {
                    throw PawPlugin.Invalid("这个应用的「\(trigger.title)」已有动作。请先编辑或停用原来的插件。")
                }
            }
        }
        return next
    }

    // Preserve the exact bytes, including settings from a newer version.
    // Only release the write lock after the user has saved a local copy.
    func backUpAndReset(to url: URL) throws {
        guard running, let defaults, let unreadableSettings, loadWarning != nil,
              defaults.data(forKey: Self.key) == unreadableSettings else {
            throw PawPlugin.Invalid("设置已更新，请重新打开爪爪。")
        }
        let paused = try JSONEncoder().encode(saved)
        try unreadableSettings.write(to: url, options: .atomic)
        defaults.set(paused, forKey: Self.key)
        self.unreadableSettings = nil
        loadWarning = nil
    }

    private func commit(_ candidate: Saved) throws {
        if let loadWarning { throw PawPlugin.Invalid(loadWarning) }
        let next = try validated(candidate)
        let data = try JSONEncoder().encode(next)
        guard data.count <= 600_000 else { throw PawPlugin.Invalid("插件内容过多，请先移除一个。") }
        let old = [companion] + installed
        let bindingsChanged = next.linkedTypingOnly != saved.linkedTypingOnly ||
            next.installed.filter { $0.plugin.bundleID != nil } != saved.installed.filter { $0.plugin.bundleID != nil }
        let inputChanged = next.installed.filter { $0.plugin.usesInputSource } !=
            saved.installed.filter { $0.plugin.usesInputSource }
        let previousCodex = entry(PawPlugin.codexID)?.enabled
        let previousPointer = codexPointer
        defaults?.set(data, forKey: Self.key)
        saved = next
        for previous in old where previous.enabled {
            let current = entry(previous.id)
            if current?.enabled != true || previous.plugin != current?.plugin {
                suspend(previous.id)
            } else if let current, current.options != previous.options {
                let removed = previous.effective.rules.filter { !current.effective.rules.contains($0) }
                if !removed.isEmpty { suspend(previous.id, events: Set(removed.map(\.event))) }
            }
        }
        if bindingsChanged {
            updateObserver()
            onBindingsChanged?()
        }
        if inputChanged { hub?.inputSourcePluginsChanged() }
        if previousPointer != codexPointer { onCodexPointerChanged?(codexPointer) }
        if previousCodex != entry(PawPlugin.codexID)?.enabled {
            hub?.codexPluginChanged(enabled: codexEnabled)
        }
    }

    func install(_ plugin: PawPlugin, personal: Bool = false, replacing: Bool = false,
                 linkedTypingOnly: Bool? = nil, options: Options? = nil,
                 origin: PawPluginOrigin? = nil) throws {
        var next = saved
        if plugin.isCodex {
            guard PawPlugin.isApprovedCodexOrigin(origin), !personal, linkedTypingOnly == nil else {
                throw PawPlugin.codexRestricted
            }
            next.codexMigrationDone = true
        }
        let previous = entry(plugin.id)?.options
        let preferences = personal ? Options() : (options ?? previous ?? Options()).compatible(with: plugin)
        var item = Entry(plugin: plugin, enabled: true, personal: personal, options: preferences, origin: origin)
        if let i = installed.firstIndex(where: { $0.id == plugin.id }) {
            guard replacing, installed[i].personal == personal else {
                throw PawPlugin.Invalid("已安装同一标识的插件，请先核对并确认替换。")
            }
            let previous = installed[i]
            if previous.origin != nil || origin != nil {
                guard let installedOrigin = previous.origin, let origin,
                      origin.source == installedOrigin.source, origin.author == installedOrigin.author else {
                    throw PawPlugin.Invalid("来源或作者与已安装版本不同。请先核对来源，移除旧插件后再安装。")
                }
                guard origin.isNewer(than: installedOrigin) else {
                    throw PawPlugin.Invalid("已安装相同或更高版本，请刷新插件市场。")
                }
                // An update cannot re-enable a plugin the user turned off.
                item.enabled = previous.enabled
            }
            next.installed[i] = item
        } else {
            guard !replacing else { throw PawPlugin.Invalid("原插件已移除，请重新添加。") }
            next.installed.insert(item, at: 0)
        }
        if let linkedTypingOnly { next.linkedTypingOnly = linkedTypingOnly }
        try commit(next)
    }

    func setEnabled(_ enabled: Bool, id: String) throws {
        var next = saved
        if id == companion.id { next.companionEnabled = enabled }
        else if let i = installed.firstIndex(where: { $0.id == id }) { next.installed[i].enabled = enabled }
        else { throw PawPlugin.Invalid("插件已移除。") }
        try commit(next)
    }

    func configure(_ options: Options, id: String) throws {
        var next = saved
        if id == companion.id { next.companionOptions = options.compatible(with: .companion) }
        else if let index = installed.firstIndex(where: { $0.id == id }) {
            next.installed[index].options = options.compatible(with: installed[index].plugin)
        } else { throw PawPlugin.Invalid("插件已移除。") }
        try commit(next)
    }

    func setLinkedTypingOnly(_ enabled: Bool) throws {
        var next = saved
        next.linkedTypingOnly = enabled
        try commit(next)
    }

    func remove(_ id: String) throws {
        var next = saved
        guard let i = installed.firstIndex(where: { $0.id == id }) else { throw PawPlugin.Invalid("请选择已添加的插件。") }
        next.installed.remove(at: i)
        if id == PawPlugin.codexID { next.codexMigrationDone = true }
        try commit(next)
    }

    private func removeObserver() {
        if let observer { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        observer = nil
    }

    private func updateObserver() {
        removeObserver()
        byTrigger.removeAll()
        for item in installed where item.enabled {
            guard let bundle = item.plugin.bundleID?.lowercased() else { continue }
            for rule in item.effective.rules {
                guard let trigger = rule.trigger else { continue }
                byTrigger[trigger, default: [:]][bundle] = (item.id, rule)
            }
        }
        hasTypingBindings = byTrigger[.typing]?.isEmpty == false
        guard running, !testing, linkedTypingOnly || !byTrigger.isEmpty else { return }
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let bundle = app?.processIdentifier == getpid() ? nil : app?.bundleIdentifier
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.linkedTypingOnly || self.hasTypingBindings { self.onBindingsChanged?() }
                guard let bundle, self.binding(for: bundle, trigger: .activate) != nil else { return }
                // Let the first desktop frame after leaving the house restore the pet.
                // Recheck the foreground app to skip transient Command-Tab selections.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
                    guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundle else { return }
                    self?.activated(bundle)
                }
            }
        }
    }

    private func binding(for bundle: String?, trigger: PawPlugin.Trigger) -> (String, PawPlugin.Rule)? {
        guard let bundle else { return nil }
        return byTrigger[trigger]?[bundle.lowercased()]
    }

    func owner(of trigger: PawPlugin.Trigger, for bundle: String?) -> Entry? {
        guard let (id, _) = binding(for: bundle, trigger: trigger) else { return nil }
        return entry(id)
    }

    func owner(of rule: PawPlugin.Rule, for bundle: String?) -> Entry? {
        guard let trigger = rule.trigger else { return nil }
        guard trigger == .inputSource else { return owner(of: trigger, for: bundle) }
        guard let language = rule.language else { return nil }
        return inputBinding(for: language)?.0
    }

    var hasInputSourceBindings: Bool {
        running && installed.contains { $0.enabled && $0.effective.usesInputSource }
    }

    private func inputBinding(for language: String) -> (Entry, PawPlugin.Rule)? {
        guard running else { return nil }
        for item in installed where item.enabled && item.plugin.usesInputSource {
            if let rule = item.effective.rules.first(where: { $0.language == language }) {
                return (item, rule)
            }
        }
        return nil
    }

    // Only the host sees the selected source. Explicit language mappings take
    // priority across plugins. Muting one must not redirect it to its own '*'.
    func inputSourceChanged(language: String, variant: String?) -> Options? {
        let exact = variant.flatMap { inputBinding(for: $0) }
        guard let (item, rule) = exact ?? inputBinding(for: language) ?? inputBinding(for: "*") else { return nil }
        if let variant, rule.language != variant, item.plugin.rules.contains(where: { $0.language == variant }) { return nil }
        if rule.language == "*", item.plugin.rules.contains(where: { $0.language == language }) { return nil }
        let played = motion(item.id, rule)
        onInputSourceMotion?(item.id, rule.event, rule.action, played)
        return item.options
    }

    func activated(_ bundle: String) {
        guard running, let (id, rule) = binding(for: bundle, trigger: .activate) else { return }
        _ = motion(id, rule)
    }

    func readsTyping(in bundle: String?) -> Bool {
        !linkedTypingOnly || binding(for: bundle, trigger: .typing) != nil
    }

    // Invoked only after the normal keyboard opt-in and local editor checks.
    // No key, count, application name or cadence is forwarded to another process.
    func shouldMirrorTyping(in bundle: String?) -> Bool {
        guard running else { return false }
        guard let (id, rule) = binding(for: bundle, trigger: .typing) else { return !linkedTypingOnly }
        guard rule.action != .type else { return true }
        _ = motion(id, rule)
        return false
    }

    private func motion(_ id: String, _ rule: PawPlugin.Rule) -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        // TIS already reports a deduplicated transition. A quick return to
        // the preceding keyboard must take effect even within a motion cycle.
        let gap = rule.trigger == .inputSource ? 0 : (rule.action == .type ? 0.065 : 2.5)
        guard now - (lastMotion[id]?[rule.event] ?? -.infinity) >= gap, hub?.quiet == false,
              onMotion?(id, rule.action) == true else { return false }
        lastMotion[id, default: [:]][rule.event] = now
        return true
    }

    private func prune() {
        guard let hub else { return }
        asks = asks.filter { hub.requestForAsk(id: $0.key)?.createdAt == $0.value.createdAt }
        statuses = statuses.filter { id, owned in
            hub.activeStatuses.contains { $0.id == id && $0.updatedAt == owned.updatedAt }
        }
        bubbles = bubbles.filter { $0.value.id == hub.activeBubble?.id && $0.value.updatedAt == hub.activeBubble?.updatedAt }
    }

    func hasQuestion(_ id: String) -> Bool {
        prune()
        return asks.values.contains { $0.owner == id }
    }

    // Receipts and status revisions, never display names, identify owned work.
    private func suspend(_ id: String, events: Set<String>? = nil) {
        prune()
        func matches(_ event: String) -> Bool { events?.contains(event) ?? true }
        for (key, item) in asks where item.owner == id && matches(item.event) {
            _ = hub?.resolveAsk(id: key, status: "cancelled")
        }
        for (key, item) in statuses where item.owner == id && matches(item.event) {
            hub?.clearStatus(id: key)
        }
        if let bubble = bubbles[id], matches(bubble.event) {
            hub?.dismissBubble(id: bubble.id)
            bubbles[id] = nil
        }
        if let last = lastMotion[id], let recent = last.max(by: { $0.value < $1.value }), matches(recent.key) {
            onStopMotion?(id)
        }
        if let events {
            for event in events { lastMotion[id]?[event] = nil }
        } else {
            budget[id] = nil
            lastMotion[id] = nil
        }
        prune()
    }
}

// Versions before input-source support persisted only muted rules and overrides.
extension PawPlugins.Options {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        muted = try values.decode(Set<String>.self, forKey: .muted)
        actions = try values.decode([String: PawPlugin.Action].self, forKey: .actions)
        showInputBadge = try values.decodeIfPresent(Bool.self, forKey: .showInputBadge) ?? showInputBadge
        showInputName = try values.decodeIfPresent(Bool.self, forKey: .showInputName) ?? showInputName
        inputDuration = try values.decodeIfPresent(Double.self, forKey: .inputDuration) ?? inputDuration
        codexPointer = try values.decodeIfPresent(PawCodexPointerStyle.self, forKey: .codexPointer)
    }
}

struct PawPluginEvent: Codable, Sendable {
    var plugin: String
    var event: String
    var text: String? = nil
    var progress: Double? = nil
    var session: String? = nil

    func valid(for rule: PawPlugin.Rule) -> Bool {
        let isStatus = rule.action.status != nil
        if let text {
            guard rule.text != nil, PawPlugin.line(text, 100) else { return false }
        }
        if let progress {
            guard [.working, .thinking, .waiting, .success, .error].contains(rule.action),
                  progress.isFinite, (0...1).contains(progress) else { return false }
        }
        return session.map { isStatus && PawPlugin.key($0, 48) } ?? true
    }
}

struct PawPluginReply: Encodable, Sendable {
    let action: PawPlugin.Action
    var status = "accepted"
    var id: String? = nil
    var ticket: String? = nil
}

struct PawPluginFailure: Error {
    let status: Int
    let code: String
    init(_ status: Int, _ code: String) { self.status = status; self.code = code }
}

extension PawPlugins {
    struct PublicPlugin: Encodable {
        struct Event: Encodable {
            let event: String
            let action: PawPlugin.Action
        }
        let id: String
        let name: String
        let events: [Event]
    }

    var catalog: [PublicPlugin] {
        guard running, hub?.settings.enabled == true else { return [] }
        return ([companion] + installed).compactMap { item in
            guard item.enabled, !item.effective.external.isEmpty else { return nil }
            return PublicPlugin(id: item.id, name: item.plugin.name,
                                events: item.effective.external.map { .init(event: $0.event, action: $0.action) })
        }
    }

    func emit(_ event: PawPluginEvent) throws -> PawPluginReply {
        guard running, let hub, hub.settings.enabled else { throw PawPluginFailure(403, "bridge_disabled") }
        guard event.plugin != PawPlugin.codexID, let item = entry(event.plugin),
              item.plugin.external.contains(where: { $0.event == event.event })
        else { throw PawPluginFailure(404, "unknown_plugin_event") }
        guard item.enabled, let rule = item.effective.external.first(where: { $0.event == event.event }) else {
            throw PawPluginFailure(403, "plugin_disabled")
        }
        guard event.valid(for: rule) else { throw PawPluginFailure(400, "invalid_plugin_event") }
        let plugin = item.plugin
        let now = ProcessInfo.processInfo.systemUptime
        var window = budget[item.id] ?? (start: now, count: 0)
        if now - window.start >= 1 { window = (now, 0) }
        guard window.count < 24 else { throw PawPluginFailure(429, "plugin_rate_limit") }
        budget[item.id] = (window.start, window.count + 1)
        let action = rule.action
        var reply = PawPluginReply(action: action)
        if action.isMotion {
            reply.status = motion(item.id, rule) ? "played" : "skipped"
            return reply
        }

        prune()
        let label = event.text ?? rule.text ?? ""
        if let state = action.status {
            let slot = plugin.id + "/" + (event.session ?? "main")
            let current = hub.activeStatuses.first { $0.source == plugin.source && $0.sessionId == slot }
            if let current, statuses[current.id]?.owner != item.id { throw PawPluginFailure(409, "status_in_use") }
            if state == .idle {
                if let current {
                    hub.clearStatus(id: current.id)
                    statuses[current.id] = nil
                }
                reply.status = "cleared"
                return reply
            }
            guard current != nil || (statuses.count < 4 && hub.activeStatuses.count < PawBridgeHub.maxActiveStatuses)
            else { throw PawPluginFailure(409, "status_queue_full") }
            let status = hub.setStatus(source: plugin.source, sessionId: slot, state: state,
                                       label: label, progress: event.progress, pluginID: plugin.id)
            statuses[status.id] = (plugin.id, event.event, status.updatedAt)
            reply.id = status.id
        } else if action == .say {
            let bubble = hub.say(id: bubbles[item.id]?.id, source: plugin.source, title: plugin.source, text: label)
            bubbles[item.id] = (bubble.id, event.event, bubble.updatedAt)
            reply.id = bubble.id
        } else if action == .ask {
            guard hub.settings.allowInteractiveAsk else { throw PawPluginFailure(403, "interactive_ask_disabled") }
            guard !hasQuestion(item.id), asks.count < 4 else { throw PawPluginFailure(409, "plugin_question_pending") }
            let options = (rule.choices ?? []).enumerated().map {
                PawAskAction(id: "choice-\($0.offset + 1)", label: $0.element)
            }
            guard let ask = hub.openAsk(source: plugin.source, prompt: label, actions: options, sound: false),
                  let ticket = hub.askTicket(id: ask.id) else { throw PawPluginFailure(409, "question_queue_full") }
            asks[ask.id] = (item.id, event.event, ask.createdAt)
            reply.id = ask.id
            reply.ticket = ticket
            reply.status = ask.id == hub.pendingAsk?.id ? "pending" : "queued"
        }
        return reply
    }
}

/// A verified market install keeps its publisher and its immutable release digest.
/// Re-importing a file cannot take over the update channel for that identifier.
struct PawPluginOrigin: Codable, Equatable, Sendable {
    let source: String
    let author: String
    let version: String
    let sha256: String

    // Only the two original official releases changed publisher spelling.
    func currentPublisher(for id: String) -> Self {
        guard author == "PawTrio Lab", source == PawPlugin.codexLegacyOrigin.source, version == "1.0.0",
              (id == PawPlugin.codexID && sha256 == PawPlugin.codexLegacyOrigin.sha256) ||
              (id == "studio.input" && sha256 == "be458a59c07a464842f9a07118321cefaa264d71079078a265e889244f7e5684")
        else { return self }
        return Self(source: source, author: PawPlugin.codexOrigin.author, version: version, sha256: sha256)
    }

    static func components(_ version: String) -> [Int]? {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        var result = [Int]()
        for part in parts {
            guard (1...6).contains(part.utf8.count), part.utf8.allSatisfy({ (48...57).contains($0) }),
                  let number = Int(part), String(number) == part else { return nil }
            result.append(number)
        }
        return result
    }

    var valid: Bool {
        PawPlugin.line(source, 180) && PawPlugin.line(author, 40) && Self.components(version) != nil &&
        sha256.utf8.count == 64 && sha256.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    func isNewer(than other: Self) -> Bool {
        guard let wanted = Self.components(version), let current = Self.components(other.version) else { return false }
        return current.lexicographicallyPrecedes(wanted)
    }
}
