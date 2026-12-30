import Foundation
import Darwin

/// Two independent user opt-ins. Call on a worker queue, never from a render pass.
/// Read-only inspections use a short-lived Codex client. They never resume a
/// conversation, create a turn, or request its messages.
struct PawCodexSetup: Sendable {
    enum Hook: String, CaseIterable, Sendable {
        case start = "SessionStart"
        case prompt = "UserPromptSubmit", beforeTool = "PreToolUse", afterTool = "PostToolUse"
        case beforeModel = "PreModelRequest", afterModel = "PostModelRequest"
        case beforeCompact = "PreCompact", afterCompact = "PostCompact"
        case subagentStart = "SubagentStart", subagentStop = "SubagentStop"
        case permission = "PermissionRequest", stop = "Stop", interrupt = "Interrupt", end = "SessionEnd"

        // Delivery policy is part of the command Codex reviews. Leave all
        // existing handlers byte-for-byte intact when filling missing events.
        var runsAsynchronously: Bool {
            switch self {
            case .start, .beforeModel, .afterModel, .beforeCompact, .afterCompact,
                 .subagentStart, .subagentStop, .permission: return true
            case .prompt, .beforeTool, .afterTool, .stop, .interrupt, .end: return false
            }
        }

        // hooks.json uses UpperCamelCase, hooks/list uses lowerCamelCase.
        var eventName: String { rawValue.prefix(1).lowercased() + rawValue.dropFirst() }
    }

    enum HookState: String, Sendable {
        case missing = "未添加", unchecked = "待检查"
        case trusted = "已信任", review = "待信任", modified = "待复核"
        case disabled = "已停用", unloaded = "未加载", unknown = "无法确认"
    }

    struct Result: Equatable, Sendable {
        enum Status: Sendable {
            case absent, partial, configured, trusted, review, disabled, unknown
            case conflict, invalid, unsafe, busy, failed, missingTool
        }
        let status: Status
        let canRemove: Bool
        var events: [Hook: HookState] = [:]
        var isInstalled: Bool { [.partial, .configured, .trusted, .review, .disabled, .unknown].contains(status) }
        var isTrusted: Bool { status == .trusted }
        var needsReview: Bool { status == .review || events.values.contains(.review) || events.values.contains(.modified) }
        var succeeded: Bool { status == .absent || isInstalled }

        var summary: String {
            guard !events.isEmpty else {
                return status == .configured ? "已添加 \(Hook.allCases.count) 项，信任状态待检查" : configurationMessage
            }
            let counts = Dictionary(grouping: events.values, by: { $0 }).mapValues(\.count)
            if let unchecked = counts[.unchecked] {
                return "已添加 \(unchecked)/\(Hook.allCases.count) 项，信任状态待检查"
            }
            if counts[.unknown] == Hook.allCases.count { return "\(Hook.allCases.count) 项信任状态无法确认" }
            let issues: [HookState] = [.missing, .review, .modified, .disabled, .unloaded, .unknown]
            let details = issues.compactMap { state in counts[state].map { "\($0) 项\(state.rawValue)" } }
            if counts[.unknown, default: 0] + counts[.missing, default: 0] == Hook.allCases.count {
                return details.joined(separator: " · ")
            }
            return (["\(counts[.trusted, default: 0])/\(Hook.allCases.count) 已信任并启用"] + details).joined(separator: " · ")
        }

        var message: String {
            events.isEmpty ? configurationMessage : "本机事件 \(summary)。"
        }

        private var configurationMessage: String {
            switch status {
            case .absent: return "尚未添加本机事件。"
            case .partial: return "仅添加了部分事件。请到「Codex」插件的连接设置补齐。"
            case .configured: return "已添加本机事件。请在 Codex 设置的 Hooks 中核对并信任爪爪，再新开会话。"
            case .trusted: return "Codex 已信任爪爪的本机事件。"
            case .review: return "本机事件待确认。请在 Codex 设置的 Hooks 中核对并信任爪爪，再新开会话。"
            case .disabled: return "Codex 已停用部分本机事件。请在设置的 Hooks 中检查。"
            case .unknown: return "已添加本机事件。暂时无法确认信任状态，请在 Codex 设置的 Hooks 中核对。"
            case .conflict: return "发现其他版本或改动过的爪爪规则。已保留原设置，请核对 hooks.json。"
            case .invalid: return "hooks.json 格式有误。已保留原文件，请先检查配置。"
            case .unsafe: return "请检查 Codex 配置目录、文件权限和符号链接。已保留原文件。"
            case .busy: return "Codex 配置正在变化，请稍后重试。"
            case .failed: return "处理 Codex 配置失败，请检查文件权限和可用空间。"
            case .missingTool: return "无法确认内置工具。请从完整的爪爪应用重试。"
            }
        }
    }

    private let cli: URL
    private let home: URL
    private let absolutePaths: Bool
    var hooksURL: URL { home.appendingPathComponent(Target.hooks.name) }
    var guidanceURL: URL { home.appendingPathComponent(Target.guidance.name) }

    init(cliPath: String) {
        let env = ProcessInfo.processInfo.environment
        let raw = env["CODEX_HOME"] ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex").path
        absolutePaths = raw.hasPrefix("/") && raw != "/" && cliPath.hasPrefix("/") &&
            !raw.split(separator: "/").contains("..")
        // System aliases on macOS. Preserve every other component for O_NOFOLLOW_ANY.
        let path = ["/tmp/", "/var/"].contains(where: { raw.hasPrefix($0) }) ? "/private" + raw : raw
        home = URL(fileURLWithPath: path, isDirectory: true)
        // The command emitted by paw uses realpath(3), including /private
        // prefixes that Foundation's resolvingSymlinksInPath() may shorten.
        if let resolved = realpath(cliPath, nil) {
            defer { free(resolved) }
            cli = URL(fileURLWithPath: String(cString: resolved))
        } else { cli = URL(fileURLWithPath: cliPath) }
    }

    func install() -> Result { perform(.install) }
    func remove() -> Result { perform(.remove) }
    func inspect(codex: URL? = nil) -> Result { perform(.read, codex: codex) }

    private enum Action { case read, install, upgrade, remove }
    private struct Failure: Error { let status: Result.Status; init(_ status: Result.Status) { self.status = status } }
    private static let limit = 4 * 1024 * 1024
    private typealias Map = [String: Any]

    private static func validTool(_ executable: URL, named name: String) -> Bool {
        var file = stat()
        return executable.isFileURL && executable.lastPathComponent == name &&
            executable.path.rangeOfCharacter(from: CharacterSet.controlCharacters.union(.newlines)) == nil &&
            stat(executable.path, &file) == 0 && file.st_mode & S_IFMT == S_IFREG &&
            (file.st_uid == 0 || file.st_uid == geteuid()) && file.st_mode & 0o022 == 0 &&
            FileManager.default.isExecutableFile(atPath: executable.path)
    }

    private func validatePaths() throws {
        guard absolutePaths, home.path != "/" else { throw Failure(.unsafe) }
        guard Self.validTool(cli, named: "paw") else { throw Failure(.missingTool) }
    }

    /// The receipt travels with the file, so an existing identical manual
    /// configuration, a replacement file, and a changed command stay user-owned.
    private struct Receipt: Codable {
        var groups: [String: Data] = [:]
        var addedLists: Set<String> = []
        var addedContainer = false
        var createdFile = false
    }

    private func perform(_ action: Action, codex: URL? = nil) -> Result {
        do {
            try validatePaths()
            let expected = try definitions()
            return try edit(.hooks, action) { original, metadata in
                var receipt = Receipt()
                if let metadata {
                    guard let saved = try? JSONDecoder().decode(Receipt.self, from: metadata) else { throw Failure(.unsafe) }
                    receipt = saved
                } else { receipt.createdFile = original == nil }
                let doc = try Document(original ?? Data("{}\n".utf8), expected: expected, receipt: receipt)
                let owned = !doc.owned.isEmpty
                if doc.conflict && action != .remove { return (Result(status: .conflict, canRemove: owned), nil) }
                if action == .read, doc.missing.count < expected.count {
                    if let codex { return (trust(codex, canRemove: owned, missing: doc.missing), nil) }
                    if !doc.missing.isEmpty {
                        let events = Hook.allCases.map { ($0, doc.missing.contains($0.rawValue) ? HookState.missing : .unchecked) }
                        return (Result(status: .partial, canRemove: owned, events: Dictionary(uniqueKeysWithValues: events)), nil)
                    }
                }
                if action == .read || (action == .install && doc.missing.isEmpty) || (action == .remove && !owned) {
                    let status: Result.Status = doc.conflict ? .conflict : (doc.missing.isEmpty ? .configured : .absent)
                    return (Result(status: status, canRemove: owned), nil)
                }
                let output: Data?
                if action == .install { output = try doc.install(expected, receipt: &receipt) }
                else {
                    output = doc.remove(receipt)
                    receipt = Receipt()
                }
                let final = try Document(output ?? Data("{}".utf8), expected: expected, receipt: receipt)
                let status: Result.Status = final.conflict ? .conflict : (final.missing.isEmpty ? .configured : .absent)
                if action == .install && status != .configured { throw Failure(.invalid) }
                let bytes = receipt.groups.isEmpty ? nil : try JSONEncoder().encode(receipt)
                return (Result(status: status, canRemove: !final.owned.isEmpty), Write(data: output, metadata: bytes))
            }
        } catch let error as Failure {
            return Result(status: error.status, canRemove: false)
        } catch { return Result(status: .failed, canRemove: false) }
    }

    struct Guidance: Equatable, Sendable {
        enum Status: Sendable { case absent, configured, legacy, override, conflict, invalid, unsafe, busy, failed, missingTool }
        let status: Status
        var canRemove = false
        var succeeded: Bool { status == .absent || isInstalled }
        var isInstalled: Bool { status == .configured || status == .legacy }
        var canUpgrade: Bool { status == .legacy && canRemove }
        var message: String {
            switch status {
            case .absent: return "桌面会话指引已关闭。"
            case .configured: return canRemove ? "已添加桌面会话指引。请在 Codex 新开会话使用。" : "已有相同的手动指引。请在 AGENTS.md 中管理。"
            case .legacy: return canUpgrade ? "可升级会话指引，让新会话能收到补充，并按你的要求绘制新动作。" : "旧版指引由你手动管理，请在 AGENTS.md 中核对。"
            case .override: return "Codex 会优先读取 AGENTS.override.md。已保留现有文件，请核对设置。"
            case .conflict: return "爪爪指引已有改动，已保留原文。请核对 AGENTS.md 中的爪爪桌面联动小节。"
            case .invalid: return "请确认 AGENTS.md 是 UTF-8 文本，加入指引后总计不超过 32 KiB。"
            case .unsafe: return Result(status: .unsafe, canRemove: false).message
            case .busy: return Result(status: .busy, canRemove: false).message
            case .failed: return Result(status: .failed, canRemove: false).message
            case .missingTool: return Result(status: .missingTool, canRemove: false).message
            }
        }
    }

    func inspectGuidance() -> Guidance { guidance(.read) }
    func installGuidance(upgradeOnly: Bool = false) -> Guidance { guidance(upgradeOnly ? .upgrade : .install) }
    func removeGuidance() -> Guidance { guidance(.remove) }

    private struct GuidanceReceipt: Codable {
        let createdFile: Bool
        let separator: String
        let section: Data
    }

    private func guidance(_ action: Action) -> Guidance {
        do {
            try validatePaths()
            let current = PawDesktopGuidance.instructions(cliPath: cli.path)
            let previous = PawDesktopGuidance.progressInstructions(cliPath: cli.path)
            let legacy = PawDesktopGuidance.legacyInstructions(cliPath: cli.path)
            return try edit(.guidance, action) { original, metadata in
                let data = original ?? Data()
                guard let text = String(data: data, encoding: .utf8), !data.contains(0) else { throw Failure(.invalid) }
                let start = "<!-- Pawside Codex Desktop: begin -->"
                let oldStart = "<!-- PawTrio Codex Desktop: begin -->"
                let end = "<!-- Pawside Codex Desktop: end -->"
                // The surrounding text may have acquired different line endings since installation.
                let eol = text.contains(start + "\n") || text.contains(oldStart + "\n") || !text.contains("\r\n") ? "\n" : "\r\n"
                func block(_ instructions: String, oldName: Bool = false) throws -> Data {
                    let body = instructions.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .newlines)
                    guard !body.isEmpty, !body.contains("<!-- Pawside Codex Desktop"), !body.contains("<!-- PawTrio Codex Desktop") else { throw Failure(.missingTool) }
                    let closing = oldName ? "<!-- PawTrio Codex Desktop: end -->" : end
                    return Data([oldName ? oldStart : start, body.replacingOccurrences(of: "\n", with: eol), closing, ""].joined(separator: eol).utf8)
                }
                let section = try block(current)
                let marker = try NSRegularExpression(pattern: #"<!--\s*(?:Pawside|PawTrio)\s+Codex\s+Desktop"#, options: .caseInsensitive)
                let count = marker.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text))
                if count != 0 || metadata != nil {
                    let supported = try [section, block(current, oldName: true), block(previous, oldName: true), block(legacy, oldName: true)]
                    guard let matched = supported.first(where: { data.range(of: $0) != nil }) else { throw Failure(.conflict) }
                    guard count == 2, let range = data.range(of: matched),
                          range.lowerBound == 0 || data[range.lowerBound - 1] == 10 else { throw Failure(.conflict) }
                    let status: Guidance.Status = matched == section ? .configured : .legacy
                    guard let metadata else {
                        guard action != .upgrade else { throw Failure(.conflict) }
                        return (Guidance(status: status), nil)
                    }
                    guard let saved = try? JSONDecoder().decode(GuidanceReceipt.self, from: metadata),
                          saved.section == matched, ["", eol, eol + eol].contains(saved.separator),
                          !saved.createdFile || saved.separator.isEmpty,
                          let inserted = data.range(of: Data(saved.separator.utf8) + matched)
                    else { throw Failure(.conflict) }
                    if status == .legacy && (action == .install || action == .upgrade) {
                        var upgraded = data
                        upgraded.replaceSubrange(range, with: section)
                        let receipt = GuidanceReceipt(createdFile: saved.createdFile, separator: saved.separator, section: section)
                        let write = Write(data: upgraded, metadata: try JSONEncoder().encode(receipt))
                        return (Guidance(status: .configured, canRemove: true), write)
                    }
                    guard action != .upgrade else { throw Failure(.conflict) }
                    guard action == .remove else { return (Guidance(status: status, canRemove: true), nil) }
                    var restored = data
                    // A user may have appended another instruction below our
                    // block. Keep its line separate even if the original file
                    // ended without a newline.
                    let needsBreak = inserted.lowerBound > 0 && inserted.upperBound < data.count &&
                        ![10, 13].contains(data[inserted.lowerBound - 1]) && ![10, 13].contains(data[inserted.upperBound])
                    restored.replaceSubrange(inserted, with: (needsBreak ? eol : "").utf8)
                    let output = restored.isEmpty && saved.createdFile ? nil : restored
                    return (Guidance(status: .absent), Write(data: output, metadata: nil))
                }
                guard action != .upgrade else { throw Failure(.conflict) }
                guard action == .install else { return (Guidance(status: .absent), nil) }
                let separator = text.isEmpty || text.hasSuffix(eol + eol) ? "" : (text.hasSuffix(eol) ? eol : eol + eol)
                let saved = GuidanceReceipt(createdFile: original == nil, separator: separator, section: section)
                let bytes = data + Data(separator.utf8) + section
                let write = Write(data: bytes, metadata: try JSONEncoder().encode(saved))
                return (Guidance(status: .configured, canRemove: true), write)
            }
        } catch is OverridePresent { return Guidance(status: .override) }
        catch let failure as Failure {
            switch failure.status {
            case .unsafe: return Guidance(status: .unsafe)
            case .busy: return Guidance(status: .busy)
            case .invalid: return Guidance(status: .invalid)
            case .conflict: return Guidance(status: .conflict)
            case .missingTool: return Guidance(status: .missingTool)
            default: return Guidance(status: .failed)
            }
        } catch { return Guidance(status: .failed) }
    }

    // Both opt-ins share the same atomic, file-descriptor-relative edit path.
    // An absent Write is read-only. A Write with nil data removes a file.
    private struct Write { let data: Data?; let metadata: Data? }
    private struct OverridePresent: Error {}
    private enum Target {
        case hooks, guidance
        var name: String { self == .hooks ? "hooks.json" : "AGENTS.md" }
        var attribute: String { "com.pawtrio.codex-installed-" + (self == .hooks ? "hooks" : "guidance") + ".v1" }
        var limit: Int { self == .hooks ? PawCodexSetup.limit : 32 * 1024 }
        func checkOverride(in directory: Int32) throws {
            guard self == .guidance else { return }
            var entry = stat()
            if fstatat(directory, "AGENTS.override.md", &entry, AT_SYMLINK_NOFOLLOW) == 0 { throw OverridePresent() }
            guard errno == ENOENT else { throw Failure(.unsafe) }
        }
    }

    private func edit<T>(_ target: Target, _ action: Action,
                         _ transform: (Data?, Data?) throws -> (T, Write?)) throws -> T {
        let flags = O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY | O_DIRECTORY
        var directory = open(home.path, flags)
        if directory == -1, errno == ENOENT {
            guard action == .install else { return try transform(nil, nil).0 }
            let parent = open(home.deletingLastPathComponent().path, flags)
            guard parent >= 0 else { throw Failure(.unsafe) }
            defer { close(parent) }
            guard mkdirat(parent, home.lastPathComponent, 0o700) == 0 else { throw Failure(.busy) }
            directory = open(home.path, flags)
        }
        guard directory >= 0 else { throw Failure(.unsafe) }
        defer { close(directory) }
        var folder = stat()
        guard fstat(directory, &folder) == 0, folder.st_uid == geteuid(), folder.st_mode & 0o022 == 0
        else { throw Failure(.unsafe) }
        let lock = (action == .read ? LOCK_SH : LOCK_EX) | LOCK_NB
        guard flock(directory, lock) == 0 else { throw Failure(.busy) }
        try target.checkOverride(in: directory)
        let file = openat(directory, target.name, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard file >= 0 || errno == ENOENT else { throw Failure(.unsafe) }
        defer { if file >= 0 { close(file) } }
        var info = stat()
        var original: Data?, metadata: Data?
        if file >= 0 {
            guard fstat(file, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_uid == geteuid(),
                  info.st_nlink == 1, info.st_mode & 0o022 == 0,
                  action == .read || info.st_mode & 0o200 != 0 else { throw Failure(.unsafe) }
            guard info.st_size <= target.limit else { throw Failure(.invalid) }
            guard flock(file, lock) == 0 else { throw Failure(.busy) }
            let input = FileHandle(fileDescriptor: file, closeOnDealloc: false)
            let bytes = try input.read(upToCount: target.limit + 1) ?? Data()
            guard bytes.count == info.st_size else { throw Failure(.busy) }
            original = bytes
            let size = fgetxattr(file, target.attribute, nil, 0, 0, 0)
            if size >= 0 {
                guard size <= 128 * 1024 else { throw Failure(.unsafe) }
                var data = Data(count: size)
                guard data.withUnsafeMutableBytes({ fgetxattr(file, target.attribute, $0.baseAddress, size, 0, 0) }) == size
                else { throw Failure(.unsafe) }
                metadata = data
            } else if errno != ENOATTR { throw Failure(.unsafe) }
        }
        let (result, write) = try transform(original, metadata)
        if let write {
            guard action != .read, write.data?.count ?? 0 <= target.limit else { throw Failure(.invalid) }
            try commit(write, target: target, directory: directory, folder: folder, file: file, info: info)
        } else { try fresh(target, directory, folder, file, info) }
        return result
    }

    private func fresh(_ target: Target, _ directory: Int32, _ folder: stat, _ file: Int32, _ info: stat) throws {
        try target.checkOverride(in: directory)
        var check = stat()
        guard lstat(home.path, &check) == 0, check.st_ino == folder.st_ino, check.st_dev == folder.st_dev,
              check.st_mode == folder.st_mode, check.st_uid == folder.st_uid else { throw Failure(.busy) }
        let rc = fstatat(directory, target.name, &check, AT_SYMLINK_NOFOLLOW)
        if file < 0, rc == -1, errno == ENOENT { return }
        guard rc == 0, Self.sameContents(check, info),
              check.st_ctimespec.tv_sec == info.st_ctimespec.tv_sec, check.st_ctimespec.tv_nsec == info.st_ctimespec.tv_nsec
        else { throw Failure(.busy) }
    }

    private static func sameContents(_ a: stat, _ b: stat) -> Bool {
        a.st_ino == b.st_ino && a.st_dev == b.st_dev && a.st_size == b.st_size && a.st_mode == b.st_mode &&
        a.st_nlink == b.st_nlink && a.st_uid == b.st_uid &&
        a.st_mtimespec.tv_sec == b.st_mtimespec.tv_sec && a.st_mtimespec.tv_nsec == b.st_mtimespec.tv_nsec
    }

    /// Exchange in the same directory. Keep the displaced inode until we
    /// verify it, so a racing save by an editor can be returned intact.
    private func commit(_ write: Write, target: Target, directory: Int32, folder: stat, file: Int32, info: stat) throws {
        let name = target.name, data = write.data
        let temp = ".paw-\(UUID().uuidString)"
        var removeTemp = false
        defer { if removeTemp { unlinkat(directory, temp, 0) } }
        var replacement = stat()
        if let data {
            let fd = openat(directory, temp, O_WRONLY | O_EXCL | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o600)
            guard fd >= 0 else { throw Failure(.failed) }
            removeTemp = true
            defer { close(fd) }
            try FileHandle(fileDescriptor: fd, closeOnDealloc: false).write(contentsOf: data)
            if file >= 0 {
                guard fcopyfile(file, fd, nil, copyfile_flags_t(COPYFILE_ACL | COPYFILE_XATTR)) == 0,
                      fchmod(fd, info.st_mode & 0o777) == 0 else { throw Failure(.failed) }
            }
            if let bytes = write.metadata {
                guard bytes.withUnsafeBytes({ fsetxattr(fd, target.attribute, $0.baseAddress, $0.count, 0, 0) }) == 0
                else { throw Failure(.failed) }
            } else if fremovexattr(fd, target.attribute, 0) != 0 && errno != ENOATTR { throw Failure(.failed) }
            guard fsync(fd) == 0, fstat(fd, &replacement) == 0 else { throw Failure(.failed) }
        }
        try fresh(target, directory, folder, file, info)
        if file < 0 {
            guard renameatx_np(directory, temp, directory, name, UInt32(RENAME_EXCL)) == 0 else { throw Failure(.busy) }
            removeTemp = false
            return
        }
        let how = UInt32(data == nil ? RENAME_EXCL : RENAME_SWAP)
        guard renameatx_np(directory, name, directory, temp, how) == 0 else { throw Failure(.busy) }
        removeTemp = false
        var displaced = stat(), current = stat()
        guard fstatat(directory, temp, &displaced, AT_SYMLINK_NOFOLLOW) == 0, Self.sameContents(displaced, info) else {
            if data == nil || (fstatat(directory, name, &current, AT_SYMLINK_NOFOLLOW) == 0 &&
                               Self.sameContents(current, replacement)) {
                if renameatx_np(directory, temp, directory, name, how) == 0 { removeTemp = data != nil }
            }
            throw Failure(.busy)
        }
        removeTemp = true
    }

    private var command: String {
        "'" + cli.path.replacingOccurrences(of: "'", with: "'\\''") + "' hook codex-desktop"
    }

    private static func encoded(_ object: Any) throws -> Data {
        try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
    }

    /// Treat the bundled CLI's configuration as data. Never evaluate a shell
    /// command here. Validate the shape and exact executable before writing.
    private func definitions() throws -> [String: Data] {
        let events = Set(Hook.allCases.map(\.rawValue))
        guard let bytes = try? run(cli, ["config", "codex-desktop"]),
              let json = try? JSONSerialization.jsonObject(with: bytes) as? Map,
              let hooks = json["hooks"] as? [String: [Map]], Set(hooks.keys) == events else { throw Failure(.missingTool) }
        var expected: [String: Data] = [:]
        for hook in Hook.allCases {
            let name = hook.rawValue
            var handler: Map = ["type": "command", "command": command, "timeout": 2]
            if hook.runsAsynchronously { handler["async"] = true }
            guard let groups = hooks[name], groups.count == 1, let group = groups.first,
                  try Self.encoded(group) == Self.encoded(["hooks": [handler]]) else { throw Failure(.missingTool) }
            expected[name] = try Self.encoded(group)
        }
        return expected
    }

    /// This checks Codex's effective policy, including manual trust and disabled
    /// rules. Never read or write trust records or rely on Codex's hash format.
    private func trust(_ codex: URL, canRemove: Bool, missing: Set<String>) -> Result {
        let fallback = Hook.allCases.map { ($0, missing.contains($0.rawValue) ? HookState.missing : .unknown) }
        let unknown = Result(status: missing.isEmpty ? .unknown : .partial, canRemove: canRemove,
                             events: Dictionary(uniqueKeysWithValues: fallback))
        guard Self.validTool(codex, named: "codex"),
              let bytes = try? run(codex, Self.inspectionArguments, rpc: true),
              let response = try? JSONSerialization.jsonObject(with: bytes) as? Map,
              let result = response["result"] as? Map, let items = result["data"] as? [Map], items.count == 1,
              let item = items.first, let rules = item["hooks"] as? [Map],
              let errors = item["errors"] as? [Any], errors.isEmpty else { return unknown }
        let matches = rules.filter { $0["command"] as? String == command }
        let grouped = Dictionary(grouping: matches) { $0["eventName"] as? String ?? "" }
        guard Set(grouped.keys).isSubset(of: Hook.allCases.map(\.eventName)) else { return unknown }

        // JSONSerialization bridges numeric 0/1 to Bool. Only accept actual policy booleans.
        func flag(_ value: Any?) -> Bool? {
            guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else { return nil }
            return number.boolValue
        }
        func check(_ hook: Hook) -> HookState {
            if missing.contains(hook.rawValue) { return .missing }
            guard let rows = grouped[hook.eventName] else { return .unloaded }
            guard rows.count == 1, let rule = rows.first,
                  rule["source"] as? String == "user", rule["sourcePath"] as? String == hooksURL.path,
                  rule["handlerType"] as? String == "command",
                  rule["matcher"] == nil || rule["matcher"] is NSNull,
                  rule["timeoutSec"] as? Int == 2, flag(rule["async"]) == hook.runsAsynchronously,
                  let enabled = flag(rule["enabled"]) else { return .unknown }
            guard enabled else { return .disabled }
            switch rule["trustStatus"] as? String {
            case "trusted", "managed": return .trusted
            case "untrusted": return .review
            case "modified": return .modified
            default: return .unknown
            }
        }
        let events = Dictionary(uniqueKeysWithValues: Hook.allCases.map { ($0, check($0)) })
        let states = Set(events.values)
        let status: Result.Status
        if states.contains(.missing) { status = .partial }
        else if states.contains(.unknown) || states.contains(.unloaded) { status = .unknown }
        else if states.contains(.disabled) { status = .disabled }
        else if states.contains(.review) || states.contains(.modified) { status = .review }
        else { status = .trusted }
        return Result(status: status, canRemove: canRemove, events: events)
    }

    private static let inspectionArguments = [
        "app-server", "--listen", "stdio://", "--disable", "apps", "--disable", "plugins",
        "--disable", "daemon_auto_start", "--disable", "api_key_model_discovery",
        "-c", "check_for_update_on_startup=false", "-c", "analytics.enabled=false", "-c", "feedback.enabled=false"
    ]

    struct ThreadInfo: Decodable, Sendable {
        let id: UUID
        let name: String?
        let model: String?
        let reasoningEffort: String?
    }

    /// Keep exactly the fields shown to the local user. In particular, never
    /// use a prompt preview, repository path or history to invent a title.
    func threadInfo(_ id: UUID, codex: URL) -> ThreadInfo? {
        struct Response: Decodable {
            struct Result: Decodable { let thread: ThreadInfo }
            let result: Result
        }
        guard (try? validatePaths()) != nil, Self.validTool(codex, named: "codex"),
              let data = try? run(codex, Self.inspectionArguments, rpc: true, thread: id),
              let info = try? JSONDecoder().decode(Response.self, from: data).result.thread,
              info.id == id else { return nil }
        return info
    }

    /// Discard stderr and notifications,
    /// bound both time and bytes, and close the isolated stdio server on exit.
    private func run(_ executable: URL, _ arguments: [String], rpc: Bool = false, thread: UUID? = nil) throws -> Data {
        let process = Process(), input = Pipe(), output = Pipe()
        let cwd = home.deletingLastPathComponent()
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = rpc ? cwd : URL(fileURLWithPath: "/")
        var path = "/usr/bin:/bin:/usr/sbin:/sbin"
        let bin = executable.deletingLastPathComponent().path
        var info = stat()
        if !bin.contains(":"), stat(bin, &info) == 0, info.st_mode & 0o022 == 0,
           info.st_uid == 0 || info.st_uid == geteuid() { path += ":" + bin }
        process.environment = ["PATH": path, "HOME": ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory(),
                               "CODEX_HOME": home.path, "DISABLE_TELEMETRY": "1"]
        process.standardInput = rpc ? input : FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        let fd = output.fileHandleForReading.fileDescriptor
        let writer = input.fileHandleForWriting
        guard fcntl(fd, F_SETFL, O_NONBLOCK) == 0, fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1) == 0
        else { throw Failure(.failed) }
        try process.run()
        defer {
            try? writer.close()
            for _ in 0..<20 where process.isRunning { Thread.sleep(forTimeInterval: 0.005) }
            if process.isRunning { process.terminate() }
        }
        func send(_ message: Map) throws {
            var line = try Self.encoded(message)
            line.append(10)
            try writer.write(contentsOf: line)
        }
        if rpc {
            let params: Map = ["clientInfo": ["name": thread == nil ? "PawHooksCheck" : "PawTaskInfo", "version": "1.0"],
                               "capabilities": ["experimentalApi": thread == nil]]
            try send(["method": "initialize", "id": 1, "params": params])
        }
        var bytes = Data(), chunk = [UInt8](repeating: 0, count: 16384), received = 0, next = 1
        let deadline = ProcessInfo.processInfo.systemUptime + (thread == nil ? (rpc ? 5 : 3) : 2)
        while ProcessInfo.processInfo.systemUptime < deadline {
            let n = Darwin.read(fd, &chunk, chunk.count)
            if n < 0, errno != EINTR && errno != EAGAIN { break }
            if n == 0, !process.isRunning {
                if !rpc && process.terminationStatus == 0 { return bytes }
                break
            }
            if n <= 0 { Thread.sleep(forTimeInterval: 0.01); continue }
            received += n
            guard received <= (thread == nil ? Self.limit : 128 * 1024) else { break }
            bytes.append(contentsOf: chunk.prefix(n))
            if !rpc { continue }
            while let end = bytes.firstIndex(of: 10) {
                let line = Data(bytes[..<end])
                bytes.removeSubrange(...end)
                guard let reply = try? JSONSerialization.jsonObject(with: line) as? Map,
                      reply["id"] as? Int == next, reply["method"] == nil else { continue }
                guard reply["result"] != nil else { throw Failure(.failed) }
                if next == 2 { return line }
                try send(["method": "initialized"])
                if let thread {
                    let params: Map = ["threadId": thread.uuidString.lowercased(), "includeTurns": false]
                    try send(["method": "thread/read", "id": 2, "params": params])
                } else {
                    try send(["method": "hooks/list", "id": 2, "params": ["cwds": [cwd.path]]])
                }
                next = 2
            }
        }
        throw Failure(.failed)
    }

    // Keep byte ranges for the existing JSON. Re-serializing the entire file
    // would change unrelated whitespace, escaping, and even large integers.
    private struct Node {
        var key: String?
        var entry: Int
        var comma: Int?
        let value: Range<Int>
        let children: [Node]
        func child(_ key: String) -> Node? { children.first { $0.key == key } }
    }

    /// JSONSerialization has already checked the grammar. Index the containers
    /// and reject duplicate keys that different JSON readers could resolve differently.
    private struct Index {
        let data: Data
        var i = 0
        var budget = 65_536
        mutating func spaces() {
            while i < data.count && [9, 10, 13, 32].contains(data[i]) { i += 1 }
        }
        mutating func string() throws {
            guard i < data.count, data[i] == 34 else { throw Failure(.invalid) }
            i += 1
            while i < data.count {
                let b = data[i]
                i += 1
                if b == 34 { return }
                if b == 92 { i += 1 }
            }
            throw Failure(.invalid)
        }
        mutating func node(_ depth: Int = 0) throws -> Node {
            spaces()
            guard i < data.count, depth < 80, budget > 0 else { throw Failure(.invalid) }
            budget -= 1
            let start = i, token = data[i]
            var children: [Node] = []
            if token == 123 || token == 91 {
                let end: UInt8 = token == 123 ? 125 : 93
                var keys = Set<String>()
                i += 1
                spaces()
                while i < data.count && data[i] != end {
                    var comma: Int?
                    if !children.isEmpty {
                        guard data[i] == 44 else { throw Failure(.invalid) }
                        comma = i
                        i += 1
                        spaces()
                    }
                    let entry = i
                    var key: String?
                    if token == 123 {
                        try string()
                        guard let name = try? JSONDecoder().decode(String.self, from: data.subdata(in: entry..<i)),
                              keys.insert(name).inserted else { throw Failure(.invalid) }
                        key = name
                        spaces()
                        guard i < data.count, data[i] == 58 else { throw Failure(.invalid) }
                        i += 1
                    }
                    var child = try node(depth + 1)
                    child.entry = entry
                    child.key = key
                    child.comma = comma
                    children.append(child)
                    spaces()
                }
                guard i < data.count, data[i] == end else { throw Failure(.invalid) }
                i += 1
            } else if token == 34 { try string() }
            else {
                while i < data.count && ![9, 10, 13, 32, 44, 93, 125].contains(data[i]) { i += 1 }
                guard i > start else { throw Failure(.invalid) }
            }
            return Node(entry: start, value: start..<i, children: children)
        }
    }

    private struct Document {
        let data: Data
        let root: Node
        let container: Node?
        var owned: [String: Int] = [:]
        var missing: Set<String>
        var conflict = false

        init(_ data: Data, expected: [String: Data], receipt: Receipt) throws {
            guard String(data: data, encoding: .utf8) != nil,
                  let json = try? JSONSerialization.jsonObject(with: data) as? Map else { throw Failure(.invalid) }
            var index = Index(data: data)
            let node = try index.node()
            index.spaces()
            guard index.i == data.count, data[node.value.lowerBound] == 123 else { throw Failure(.invalid) }
            self.data = data
            root = node
            container = root.child("hooks")
            missing = Set(expected.keys)
            guard let container else { return }
            guard let lists = json["hooks"] as? [String: [Map]], lists.count == container.children.count
            else { throw Failure(.invalid) }
            for (event, groups) in lists {
                var matches: [Int] = []
                for (i, group) in groups.enumerated() {
                    guard let commands = group["hooks"] as? [Map] else { throw Failure(.invalid) }
                    let paw = commands.contains {
                        guard let text = $0["command"] as? String else { return false }
                        return text.range(of: #"(?:^|[/\s'"])paw['"]?\s+hook\s+codex(?:-desktop)?(?:$|\s)"#,
                                          options: .regularExpression) != nil
                    }
                    guard paw else { continue }
                    if try PawCodexSetup.encoded(group) == expected[event] { matches.append(i) }
                    else { conflict = true }
                }
                if matches.count > 1 { conflict = true }
                if matches.count == 1, let i = matches.first {
                    missing.remove(event)
                    if receipt.groups[event] == expected[event] { owned[event] = i }
                }
            }
        }

        private typealias Edit = (Range<Int>, Data)
        private func apply(_ edits: [Edit]) -> Data {
            var output = data
            for (range, bytes) in edits.sorted(by: { $0.0.lowerBound > $1.0.lowerBound }) {
                output.replaceSubrange(range, with: bytes)
            }
            return output
        }
        private func append(_ value: String, to node: Node) -> Edit {
            let pos = node.children.last?.value.upperBound ?? node.value.lowerBound + 1
            return (pos..<pos, Data(((node.children.isEmpty ? "" : ",") + value).utf8))
        }
        func install(_ expected: [String: Data], receipt: inout Receipt) throws -> Data {
            var edits: [Edit] = [], members: [String] = []
            receipt.groups = receipt.groups.filter { owned[$0.key] != nil }
            for event in missing.sorted() {
                guard let bytes = expected[event], let group = String(data: bytes, encoding: .utf8)
                else { throw Failure(.missingTool) }
                if let list = container?.child(event) { edits.append(append(group, to: list)) }
                else {
                    members.append("\"\(event)\":[\(group)]")
                    receipt.addedLists.insert(event)
                }
                receipt.groups[event] = bytes
            }
            if !members.isEmpty {
                let value = members.joined(separator: ",")
                if let container { edits.append(append(value, to: container)) }
                else {
                    edits.append(append("\"hooks\":{\(value)}", to: root))
                    receipt.addedContainer = true
                }
            }
            return apply(edits)
        }
        private func erase(_ indices: Set<Int>, from node: Node) -> [Edit] {
            let items = node.children
            var edits: [Edit] = []
            for i in indices.sorted() where !indices.contains(i - 1) {
                var j = i
                while indices.contains(j + 1) { j += 1 }
                let start = items[i].comma ?? items[i].entry
                let end = i == 0 && j + 1 < items.count ? (items[j + 1].comma ?? items[j].value.upperBound) + 1
                                                       : items[j].value.upperBound
                edits.append((start..<end, Data()))
            }
            return edits
        }
        func remove(_ receipt: Receipt) -> Data? {
            guard let container, let key = root.children.firstIndex(where: { $0.key == "hooks" }) else { return data }
            var edits: [Edit] = [], emptyLists = Set<Int>()
            for (i, list) in container.children.enumerated() {
                guard let name = list.key, let group = owned[name] else { continue }
                if list.children.count == 1 && receipt.addedLists.contains(name) { emptyLists.insert(i) }
                else { edits += erase([group], from: list) }
            }
            if receipt.addedContainer && emptyLists.count == container.children.count {
                if receipt.createdFile && root.children.count == 1 { return nil }
                return apply(erase([key], from: root))
            }
            return apply(edits + erase(emptyLists, from: container))
        }
    }
}
