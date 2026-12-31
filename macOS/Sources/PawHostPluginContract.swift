import CryptoKit
import Foundation

// MARK: - Host Plugin Contract Models (v1)

struct PawHostPublisherInfo: Codable, Equatable, Sendable {
    let id: String
    let name: String
    let keyId: String
}

struct PawHostBridgePermissions: Codable, Equatable, Sendable {
    let events: [String]
    let ask: Bool
    let session: Bool
    let mcp: Bool
    let rateLimitPerMinute: Int?
}

struct PawHostEntry: Codable, Equatable, Sendable {
    let packageName: String
    let supportsRestartless: Bool?
    let persistentDataPaths: [String]?
}

struct PawHostEventRule: Codable, Equatable, Sendable {
    let event: String
    let label: String
    let defaultAction: String
    let mutable: Bool?
}

struct PawHostPayloadDigest: Codable, Equatable, Sendable {
    let algorithm: String
    let treeSha256: String
    let fileCount: Int
    let totalBytes: Int
    let files: [String: String]
}

struct PawHostManifest: Codable, Equatable, Sendable {
    let schema: Int
    let kind: String
    let id: String
    let version: String
    let host: String
    let publisher: PawHostPublisherInfo
    let name: String
    let summary: String
    let category: String?
    let homepage: String?
    let platforms: [String]
    let minAdapterVersion: Int?
    let bridgeCapabilities: [String]
    let bridgePermissions: PawHostBridgePermissions
    let hostEntry: PawHostEntry
    let events: [PawHostEventRule]?
    let payloadDigest: PawHostPayloadDigest
}

struct PawHostSignature: Codable, Equatable, Sendable {
    let algorithm: String
    let keyId: String
    let publicKey: String
    let manifestSha256: String
    let treeSha256: String
    let signature: String
}

struct PawHostCatalogPublisher: Codable, Equatable, Sendable {
    let id: String
    let name: String
    let keyId: String
    let publicKey: String
    let rotatedFromKeyId: String?
    let rotationProof: String?
}

struct PawHostCatalogConstraints: Codable, Equatable, Sendable {
    let engines: [String: String]?
    let peerDependencies: [String: String]?
}

struct PawHostCatalogEntry: Codable, Equatable, Sendable {
    let id: String
    let host: String
    let version: String
    let name: String
    let summary: String
    let category: String?
    let publisherId: String
    let publisherKeyId: String
    let platforms: [String]
    let minAdapterVersion: Int?
    let bridgeCapabilities: [String]
    let bridgePermissions: PawHostBridgePermissions
    let hostPackageName: String
    let hostConstraints: PawHostCatalogConstraints?
    let packagePath: String
    let downloadUrl: String?
    let sha256: String
    let size: Int
    let manifestSha256: String
    let trustLevel: String?
}

struct PawHostRevocation: Codable, Equatable, Sendable {
    let pluginId: String?
    let host: String?
    let version: String?
    let publisherKeyId: String?
    let reason: String
    let revokedAt: String
}

struct PawHostCatalogSignature: Codable, Equatable, Sendable {
    let algorithm: String
    let keyId: String
    let publicKey: String
    let signature: String
}

struct PawHostCatalog: Codable, Equatable, Sendable {
    let schema: Int
    let catalogId: String
    let revision: Int
    let publishedAt: String
    let expiresAt: String
    let trustLevel: String?
    let publishers: [PawHostCatalogPublisher]
    let plugins: [PawHostCatalogEntry]
    let revoked: [PawHostRevocation]
    let signature: PawHostCatalogSignature?
}

struct PawVerifiedHostPackage: Sendable {
    let manifest: PawHostManifest
    let manifestData: Data
    let manifestSha256: String
    let packageSha256: String
    let packageSize: Int
    let signature: PawHostSignature?
    let hostConstraints: PawHostCatalogConstraints?
    let payloadFiles: [String: Data]
}

// MARK: - Compatibility & Permission Diff Models

enum PawCompatProvider: String, Codable, Equatable, Sendable {
    case paw, host, installer
}

struct PawHostCompatEnvironment: Codable, Equatable, Sendable {
    let platform: String
    let adapterVersions: [String: Int]
    let supportedBridgeCapabilities: [String]
    let hostNodeVersion: String?
}

struct PawHostCompatResult: Codable, Equatable, Sendable {
    let compatible: Bool
    let missingProvider: PawCompatProvider?
    let reasons: [String]
}

struct PawHostPermissionDiff: Codable, Equatable, Sendable {
    let addedCapabilities: [String]
    let removedCapabilities: [String]
    let addedEvents: [String]
    let removedEvents: [String]
    let askExpanded: Bool
    let sessionExpanded: Bool
    let mcpExpanded: Bool
    let rateLimitExpanded: Bool
    let adapterVersionExpanded: Bool
    let requiresReapproval: Bool
    let autoUpdateAllowed: Bool
}

enum PawHostPluginError: Error, Equatable, Sendable, CustomStringConvertible {
    case invalidManifest(String)
    case invalidCatalog(String)
    case invalidArchive(String)
    case invalidSignature(String)
    case catalogDowngrade(expectedMin: Int, got: Int)
    case catalogExpired
    case revoked(String)
    case checksumMismatch
    case incompatible(PawCompatProvider, String)
    case handoffProfileRequired(String)
    case approvalRequired
    case lockBusy
    case ioFailed(String)
    case applyFailed(String)

    var description: String {
        switch self {
        case .invalidManifest(let m): return "无效的宿主插件清单：\(m)"
        case .invalidCatalog(let m): return "无效的宿主插件目录：\(m)"
        case .invalidArchive(let m): return "无效的宿主插件包：\(m)"
        case .invalidSignature(let m): return "签名校验失败：\(m)"
        case .catalogDowngrade(let expected, let got): return "目录版本倒退被拒绝（已固定 revision \(expected)，收到 \(got)）"
        case .catalogExpired: return "目录快照已过期（防冻结保护）"
        case .revoked(let reason): return "该插件版本已被紧急吊销：\(reason)"
        case .checksumMismatch: return "安装包摘要不匹配"
        case .incompatible(_, let reason): return reason
        case .handoffProfileRequired(let profile): return "profile \(profile) 由外部宿主托管，请使用移交目录安装"
        case .approvalRequired: return "权限或能力有扩张，需要用户重新确认"
        case .lockBusy: return "该宿主 profile 正在执行其他变更操作"
        case .ioFailed(let m): return "文件操作失败：\(m)"
        case .applyFailed(let m): return "宿主安装或核验失败：\(m)"
        }
    }
}

// MARK: - Deterministic Crypto & Canonical JSON

enum PawHostCrypto {
    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func keyID(forPublicKeyBase64 pubB64: String) -> String? {
        guard let raw = Data(base64Encoded: pubB64), raw.count == 32 else { return nil }
        return String(sha256Hex(raw).prefix(32))
    }

    static func verifyEd25519(publicKeyBase64: String, message: Data, signatureBase64: String) -> Bool {
        guard let rawPub = Data(base64Encoded: publicKeyBase64), rawPub.count == 32,
              let rawSig = Data(base64Encoded: signatureBase64), rawSig.count == 64,
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: rawPub) else {
            return false
        }
        return key.isValidSignature(rawSig, for: message)
    }

    static func payloadTreeSha256(_ files: [String: String]) -> String {
        var combined = Data()
        for rel in files.keys.sorted() {
            guard let digest = files[rel] else { continue }
            combined.append(Data(rel.utf8))
            combined.append(0)
            combined.append(Data(digest.utf8))
            combined.append(10) // \n
        }
        return sha256Hex(combined)
    }

    static func pkgSigningMessage(manifestSha256: String, treeSha256: String) -> Data {
        Data("pawside-host-pkg-v1\n\(manifestSha256)\n\(treeSha256)".utf8)
    }

    static func rotationSigningMessage(publisherId: String, oldKeyId: String,
                                       newKeyId: String, newPubB64: String) -> Data {
        Data("pawside-key-rotation-v1\n\(publisherId)\n\(oldKeyId)\n\(newKeyId)\n\(newPubB64)".utf8)
    }

    static func catalogSigningMessage(unsignedCatalogObject: [String: Any]) throws -> Data {
        let canonical = try canonicalJSON(unsignedCatalogObject)
        let digest = sha256Hex(canonical)
        return Data("pawside-host-catalog-v1\n\(digest)".utf8)
    }

    /// Deterministic compact sorted-key UTF-8 JSON matching Python's
    /// `json.dumps(obj, sort_keys=True, separators=(",", ":"), ensure_ascii=False)`.
    static func canonicalJSON(_ value: Any) throws -> Data {
        var out = String()
        try writeCanonical(value, into: &out)
        return Data(out.utf8)
    }

    private static func writeCanonical(_ value: Any, into out: inout String) throws {
        if value is NSNull {
            out.append("null")
        } else if let num = value as? NSNumber {
            if CFGetTypeID(num) == CFBooleanGetTypeID() {
                out.append(num.boolValue ? "true" : "false")
            } else {
                out.append(num.stringValue)
            }
        } else if let str = value as? String {
            writeJSONString(str, into: &out)
        } else if let arr = value as? [Any] {
            out.append("[")
            for (idx, elem) in arr.enumerated() {
                if idx > 0 { out.append(",") }
                try writeCanonical(elem, into: &out)
            }
            out.append("]")
        } else if let dict = value as? [String: Any] {
            out.append("{")
            let keys = dict.keys.sorted()
            for (idx, key) in keys.enumerated() {
                if idx > 0 { out.append(",") }
                writeJSONString(key, into: &out)
                out.append(":")
                try writeCanonical(dict[key]!, into: &out)
            }
            out.append("}")
        } else {
            throw PawHostPluginError.invalidCatalog("Unsupported JSON value type")
        }
    }

    private static func writeJSONString(_ s: String, into out: inout String) {
        out.append("\"")
        for scalar in s.unicodeScalars {
            switch scalar.value {
            case 0x22: out.append("\\\"")
            case 0x5C: out.append("\\\\")
            case 0x08: out.append("\\b")
            case 0x0C: out.append("\\f")
            case 0x0A: out.append("\\n")
            case 0x0D: out.append("\\r")
            case 0x09: out.append("\\t")
            case 0x00..<0x20:
                out.append(String(format: "\\u%04x", scalar.value))
            default:
                out.unicodeScalars.append(scalar)
            }
        }
        out.append("\"")
    }
}

// MARK: - Validation, Compatibility, Diff & Archive Inspection

enum PawHostValidator {
    static let maxPackageBytes = 16 * 1024 * 1024
    static let maxFileBytes = 8 * 1024 * 1024
    static let maxFiles = 256
    static let maxManifestBytes = 128 * 1024
    static let maxCatalogBytes = 1024 * 1024

    static let allowedPlatforms: Set<String> = ["macos-arm64", "macos-x64", "windows-x64", "linux-x64"]
    static let allowedCategories: Set<String> = ["输入法", "效率", "开发", "创作", "生活", "其他"]
    static let allowedTrustLevels: Set<String> = ["official", "verified", "community"]
    static let allowedActions: Set<String> = [
        "type", "greet", "jump", "stretch", "lick", "belly", "snack",
        "petting", "nap", "chase", "think",
        "say", "thinking", "working", "waiting", "success", "error", "clear", "ask",
    ]

    static func matches(_ value: String, pattern: String) -> Bool {
        value.range(of: "^\(pattern)$", options: .regularExpression) != nil
    }

    static func validLine(_ value: String, maxLength: Int) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value == trimmed, value.count <= maxLength else { return false }
        return !value.unicodeScalars.contains { scalar in
            switch scalar.value {
            case 0...31, 127...159, 0x061c, 0x200b...0x200f, 0x2028...0x202e, 0x2066...0x2069:
                return true
            default:
                return false
            }
        }
    }

    static func validSafeRelPath(_ path: String) -> Bool {
        guard !path.isEmpty, !path.hasPrefix("/"), !path.contains(".."),
              !path.contains("\\"), !path.contains("\0") else { return false }
        return matches(path, pattern: "[A-Za-z0-9._/-]+")
    }

    static func parseVersion(_ value: String) -> (Int, Int, Int)? {
        guard matches(value, pattern: "(?:0|[1-9][0-9]{0,5})\\.(?:0|[1-9][0-9]{0,5})\\.(?:0|[1-9][0-9]{0,5})") else {
            return nil
        }
        let parts = value.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return (parts[0], parts[1], parts[2])
    }

    static func isVersion(_ lhs: String, newerThan rhs: String) -> Bool {
        guard let a = parseVersion(lhs), let b = parseVersion(rhs) else { return false }
        return a > b
    }

    static func parseISO8601UTC(_ raw: String) -> Date? {
        guard raw.hasSuffix("Z") else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: raw)
    }

    static func validateManifest(_ m: PawHostManifest,
                                 expectedPayloadDigest: PawHostPayloadDigest? = nil) throws {
        guard m.schema == 1 else { throw PawHostPluginError.invalidManifest("schema 必须为 1") }
        guard m.kind == "host" else { throw PawHostPluginError.invalidManifest("kind 必须为 host") }
        guard m.id.count <= 64, !m.id.hasPrefix("paw."), !m.id.contains(".."), m.id.contains("."),
              !m.id.hasSuffix("."), m.id != "studio.codex",
              matches(m.id, pattern: "[a-z0-9][a-z0-9._-]*[a-z0-9_-]") else {
            throw PawHostPluginError.invalidManifest("id 无效")
        }
        guard parseVersion(m.version) != nil else { throw PawHostPluginError.invalidManifest("version 无效") }
        guard matches(m.host, pattern: "[a-z0-9][a-z0-9_-]{1,31}") else {
            throw PawHostPluginError.invalidManifest("host 无效")
        }
        guard matches(m.publisher.id, pattern: "[a-z0-9][a-z0-9._-]{0,62}[a-z0-9]"),
              validLine(m.publisher.name, maxLength: 40),
              matches(m.publisher.keyId, pattern: "[a-f0-9]{16,64}") else {
            throw PawHostPluginError.invalidManifest("publisher 字段无效")
        }
        guard validLine(m.name, maxLength: 36),
              !["codex", "codex 搭子"].contains(m.name.lowercased()),
              validLine(m.summary, maxLength: 140) else {
            throw PawHostPluginError.invalidManifest("name 或 summary 无效")
        }
        if let cat = m.category, !allowedCategories.contains(cat) {
            throw PawHostPluginError.invalidManifest("category 无效")
        }
        if let hp = m.homepage, (!hp.hasPrefix("https://") || hp.count > 240) {
            throw PawHostPluginError.invalidManifest("homepage 必须为 HTTPS URL")
        }
        guard !m.platforms.isEmpty, m.platforms.count <= 4,
              Set(m.platforms).count == m.platforms.count,
              m.platforms.allSatisfy({ allowedPlatforms.contains($0) }) else {
            throw PawHostPluginError.invalidManifest("platforms 无效")
        }
        if let mv = m.minAdapterVersion, !(1...999).contains(mv) {
            throw PawHostPluginError.invalidManifest("minAdapterVersion 无效")
        }
        guard m.bridgeCapabilities.count <= 16,
              Set(m.bridgeCapabilities).count == m.bridgeCapabilities.count,
              m.bridgeCapabilities.allSatisfy({
                  matches($0, pattern: "paw\\.bridge\\.[a-z0-9]+(?:\\.[a-z0-9]+)*\\.v[1-9][0-9]*")
              }) else {
            throw PawHostPluginError.invalidManifest("bridgeCapabilities 无效")
        }

        let perms = m.bridgePermissions
        guard perms.events.count <= 32, Set(perms.events).count == perms.events.count,
              perms.events.allSatisfy({ $0.count <= 48 && !$0.contains("..") && matches($0, pattern: "[a-z0-9][a-z0-9._-]*") }) else {
            throw PawHostPluginError.invalidManifest("bridgePermissions.events 无效")
        }
        if let rl = perms.rateLimitPerMinute, !(1...600).contains(rl) {
            throw PawHostPluginError.invalidManifest("rateLimitPerMinute 无效")
        }

        let caps = Set(m.bridgeCapabilities)
        if !perms.events.isEmpty && !caps.contains(where: { $0.hasPrefix("paw.bridge.events.v") }) {
            throw PawHostPluginError.invalidManifest("缺少 paw.bridge.events.v1 能力声明")
        }
        if perms.ask && !caps.contains(where: { $0.hasPrefix("paw.bridge.ask.v") }) {
            throw PawHostPluginError.invalidManifest("缺少 paw.bridge.ask.v1 能力声明")
        }
        if perms.session && !caps.contains(where: { $0.hasPrefix("paw.bridge.session.v") }) {
            throw PawHostPluginError.invalidManifest("缺少 paw.bridge.session.v1 能力声明")
        }
        if perms.mcp && !caps.contains(where: { $0.hasPrefix("paw.bridge.mcp.v") }) {
            throw PawHostPluginError.invalidManifest("缺少 paw.bridge.mcp.v1 能力声明")
        }

        guard m.hostEntry.packageName.count <= 120,
              matches(m.hostEntry.packageName, pattern: "(?:@[a-z0-9][a-z0-9._-]*/)?[a-z0-9][a-z0-9._-]*") else {
            throw PawHostPluginError.invalidManifest("hostEntry.packageName 无效")
        }
        if let paths = m.hostEntry.persistentDataPaths {
            guard paths.count <= 16, Set(paths).count == paths.count,
                  paths.allSatisfy({ $0.count <= 120 && validSafeRelPath($0) }) else {
                throw PawHostPluginError.invalidManifest("persistentDataPaths 含非法路径")
            }
        }

        if let eventRules = m.events {
            guard eventRules.count <= 32 else { throw PawHostPluginError.invalidManifest("events 超过 32 项") }
            var seen = Set<String>()
            let allowed = Set(perms.events)
            for rule in eventRules {
                guard !seen.contains(rule.event) else {
                    throw PawHostPluginError.invalidManifest("events 中存在重复事件 \(rule.event)")
                }
                guard allowed.contains(rule.event) else {
                    throw PawHostPluginError.invalidManifest("events.\(rule.event) 未列在 bridgePermissions.events 中")
                }
                guard validLine(rule.label, maxLength: 24), allowedActions.contains(rule.defaultAction) else {
                    throw PawHostPluginError.invalidManifest("events.\(rule.event) 字段无效")
                }
                seen.insert(rule.event)
            }
        }

        let pd = m.payloadDigest
        guard pd.algorithm == "sha256",
              matches(pd.treeSha256, pattern: "[0-9a-f]{64}"),
              (1...maxFiles).contains(pd.fileCount),
              (1...maxPackageBytes).contains(pd.totalBytes),
              pd.files.count == pd.fileCount else {
            throw PawHostPluginError.invalidManifest("payloadDigest 无效")
        }
        for (rel, digest) in pd.files {
            guard validSafeRelPath(rel), matches(digest, pattern: "[0-9a-f]{64}") else {
                throw PawHostPluginError.invalidManifest("payloadDigest 条目无效：\(rel)")
            }
        }
        guard PawHostCrypto.payloadTreeSha256(pd.files) == pd.treeSha256 else {
            throw PawHostPluginError.invalidManifest("payloadDigest.treeSha256 校验失败")
        }
        if let expected = expectedPayloadDigest, pd != expected {
            throw PawHostPluginError.invalidManifest("manifest.payloadDigest 与实际 payload 不一致")
        }
    }

    static func diffPermissions(old: (minAdapterVersion: Int, capabilities: [String], permissions: PawHostBridgePermissions),
                                new: (minAdapterVersion: Int, capabilities: [String], permissions: PawHostBridgePermissions)) -> PawHostPermissionDiff {
        let oldCaps = Set(old.capabilities), newCaps = Set(new.capabilities)
        let oldEvents = Set(old.permissions.events), newEvents = Set(new.permissions.events)
        let addedCaps = newCaps.subtracting(oldCaps).sorted()
        let removedCaps = oldCaps.subtracting(newCaps).sorted()
        let addedEvents = newEvents.subtracting(oldEvents).sorted()
        let removedEvents = oldEvents.subtracting(newEvents).sorted()
        let askExp = new.permissions.ask && !old.permissions.ask
        let sessionExp = new.permissions.session && !old.permissions.session
        let mcpExp = new.permissions.mcp && !old.permissions.mcp
        let rlExp = (new.permissions.rateLimitPerMinute ?? 60) > (old.permissions.rateLimitPerMinute ?? 60)
        let adapterExp = new.minAdapterVersion > old.minAdapterVersion
        let reapprove = !addedCaps.isEmpty || !addedEvents.isEmpty || askExp || sessionExp || mcpExp || rlExp || adapterExp
        return PawHostPermissionDiff(
            addedCapabilities: addedCaps,
            removedCapabilities: removedCaps,
            addedEvents: addedEvents,
            removedEvents: removedEvents,
            askExpanded: askExp,
            sessionExpanded: sessionExp,
            mcpExpanded: mcpExp,
            rateLimitExpanded: rlExp,
            adapterVersionExpanded: adapterExp,
            requiresReapproval: reapprove,
            autoUpdateAllowed: !reapprove
        )
    }

    static func diffPermissions(old: PawHostManifest, new: PawHostManifest) -> PawHostPermissionDiff {
        diffPermissions(
            old: (old.minAdapterVersion ?? 1, old.bridgeCapabilities, old.bridgePermissions),
            new: (new.minAdapterVersion ?? 1, new.bridgeCapabilities, new.bridgePermissions)
        )
    }

    static func evaluateStage1Compat(platforms: [String], host: String, minAdapterVersion: Int,
                                     bridgeCapabilities: [String],
                                     hostConstraints: PawHostCatalogConstraints?,
                                     env: PawHostCompatEnvironment) -> PawHostCompatResult {
        var provider: PawCompatProvider?
        var reasons: [String] = []
        func fail(_ p: PawCompatProvider, _ msg: String) {
            if provider == nil { provider = p }
            reasons.append(msg)
        }

        if !platforms.contains(env.platform) {
            fail(.installer, "不支持当前平台 \(env.platform)")
        }
        let avail = env.adapterVersions[host]
        if avail == nil || avail! < minAdapterVersion {
            fail(.installer, "缺少或需要更新 \(host) 适配器（需要 v\(minAdapterVersion)）")
        }
        let supported = Set(env.supportedBridgeCapabilities)
        let missing = bridgeCapabilities.filter { !supported.contains($0) }
        if !missing.isEmpty {
            fail(.paw, "缺少爪爪桥能力：\(missing.joined(separator: ", "))")
        }
        if let nodeReq = hostConstraints?.engines?["node"], let hostNode = env.hostNodeVersion,
           let reqTuple = parseSimpleMinVersion(nodeReq),
           let curTuple = parseVersion(hostNode.hasPrefix("v") ? String(hostNode.dropFirst()) : hostNode),
           curTuple < reqTuple {
            fail(.host, "宿主 Node 版本过低（当前 \(hostNode)，需要 \(nodeReq)）")
        }
        return PawHostCompatResult(compatible: reasons.isEmpty, missingProvider: provider, reasons: reasons)
    }

    static func evaluateStage1Compat(entry: PawHostCatalogEntry, env: PawHostCompatEnvironment) -> PawHostCompatResult {
        evaluateStage1Compat(
            platforms: entry.platforms,
            host: entry.host,
            minAdapterVersion: entry.minAdapterVersion ?? 1,
            bridgeCapabilities: entry.bridgeCapabilities,
            hostConstraints: entry.hostConstraints,
            env: env
        )
    }

    private static func parseSimpleMinVersion(_ raw: String) -> (Int, Int, Int)? {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix(">=") else { return nil }
        let rest = trimmed.dropFirst(2).trimmingCharacters(in: .whitespaces)
        let parts = rest.split(separator: ".").compactMap { Int($0) }
        guard !parts.isEmpty, parts.count <= 3 else { return nil }
        return (parts[0], parts.count > 1 ? parts[1] : 0, parts.count > 2 ? parts[2] : 0)
    }

    static func validateCatalog(_ data: Data, pinnedPublicKey: String? = nil,
                                minRevision: Int = 0, now: Date? = nil) throws -> PawHostCatalog {
        guard data.count <= maxCatalogBytes else {
            throw PawHostPluginError.invalidCatalog("目录超过 1 MiB 上限")
        }
        guard let rawObj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw PawHostPluginError.invalidCatalog("目录不是有效 JSON 对象")
        }
        let catalog: PawHostCatalog
        do {
            catalog = try JSONDecoder().decode(PawHostCatalog.self, from: data)
        } catch {
            throw PawHostPluginError.invalidCatalog("目录字段解码失败：\(error.localizedDescription)")
        }
        guard catalog.schema == 1 else {
            throw PawHostPluginError.invalidCatalog("目录 schema 必须为 1")
        }
        guard matches(catalog.catalogId, pattern: "[a-z0-9][a-z0-9._-]{0,62}[a-z0-9]") else {
            throw PawHostPluginError.invalidCatalog("catalogId 无效")
        }
        guard catalog.revision >= 1 else {
            throw PawHostPluginError.invalidCatalog("revision 必须 >= 1")
        }
        if catalog.revision < minRevision {
            throw PawHostPluginError.catalogDowngrade(expectedMin: minRevision, got: catalog.revision)
        }
        guard let pubDate = parseISO8601UTC(catalog.publishedAt),
              let expDate = parseISO8601UTC(catalog.expiresAt),
              expDate > pubDate else {
            throw PawHostPluginError.invalidCatalog("目录时间窗口无效")
        }
        if let now, expDate <= now {
            throw PawHostPluginError.catalogExpired
        }
        if let trust = catalog.trustLevel, !allowedTrustLevels.contains(trust) {
            throw PawHostPluginError.invalidCatalog("trustLevel 无效")
        }

        if let sig = catalog.signature {
            guard sig.algorithm == "ed25519",
                  PawHostCrypto.keyID(forPublicKeyBase64: sig.publicKey) == sig.keyId else {
                throw PawHostPluginError.invalidSignature("目录签名 keyId 或算法无效")
            }
            if let pinnedPublicKey, sig.publicKey != pinnedPublicKey {
                throw PawHostPluginError.invalidSignature("目录公钥与已固定信任根不符")
            }
            var unsigned = rawObj
            unsigned.removeValue(forKey: "signature")
            let msg = try PawHostCrypto.catalogSigningMessage(unsignedCatalogObject: unsigned)
            guard PawHostCrypto.verifyEd25519(publicKeyBase64: sig.publicKey, message: msg, signatureBase64: sig.signature) else {
                throw PawHostPluginError.invalidSignature("目录 Ed25519 签名验证失败")
            }
        } else if pinnedPublicKey != nil {
            throw PawHostPluginError.invalidSignature("已固定信任根的目录必须携带 Ed25519 签名")
        }

        var pubByKey: [String: PawHostCatalogPublisher] = [:]
        for pub in catalog.publishers {
            guard matches(pub.id, pattern: "[a-z0-9][a-z0-9._-]{0,62}[a-z0-9]"),
                  validLine(pub.name, maxLength: 40),
                  PawHostCrypto.keyID(forPublicKeyBase64: pub.publicKey) == pub.keyId,
                  pubByKey[pub.keyId] == nil else {
                throw PawHostPluginError.invalidCatalog("发布者条目无效或 keyId 重复")
            }
            pubByKey[pub.keyId] = pub
        }
        for pub in catalog.publishers {
            if pub.rotatedFromKeyId != nil || pub.rotationProof != nil {
                guard let oldKeyId = pub.rotatedFromKeyId, let proof = pub.rotationProof,
                      let oldPub = pubByKey[oldKeyId], oldPub.id == pub.id else {
                    throw PawHostPluginError.invalidSignature("密钥轮换引用的旧公钥无效")
                }
                let msg = PawHostCrypto.rotationSigningMessage(publisherId: pub.id, oldKeyId: oldKeyId,
                                                               newKeyId: pub.keyId, newPubB64: pub.publicKey)
                guard PawHostCrypto.verifyEd25519(publicKeyBase64: oldPub.publicKey, message: msg, signatureBase64: proof) else {
                    throw PawHostPluginError.invalidSignature("密钥轮换证明签名无效")
                }
            }
        }

        var seen = Set<String>()
        for entry in catalog.plugins {
            let key = "\(entry.host)/\(entry.id)"
            guard !seen.contains(key) else {
                throw PawHostPluginError.invalidCatalog("宿主目录含重复插件 \(key)")
            }
            seen.insert(key)
            guard let pub = pubByKey[entry.publisherKeyId], pub.id == entry.publisherId else {
                throw PawHostPluginError.invalidCatalog("插件 \(entry.id) 引用了未登记的 publisherKeyId")
            }
            let expectedPath = "host-packages/\(entry.host)/\(entry.id)/\(entry.version).pawpkg"
            guard entry.packagePath == expectedPath,
                  parseVersion(entry.version) != nil,
                  matches(entry.sha256, pattern: "[0-9a-f]{64}"),
                  matches(entry.manifestSha256, pattern: "[0-9a-f]{64}"),
                  (1...maxPackageBytes).contains(entry.size) else {
                throw PawHostPluginError.invalidCatalog("插件条目 \(entry.id) 字段无效")
            }
        }

        for rev in catalog.revoked {
            guard validLine(rev.reason, maxLength: 160), parseISO8601UTC(rev.revokedAt) != nil,
                  rev.publisherKeyId != nil || (rev.pluginId != nil && rev.host != nil) else {
                throw PawHostPluginError.invalidCatalog("吊销条目无效")
            }
        }

        return catalog
    }

    static func revocationReason(in catalog: PawHostCatalog, pluginId: String, host: String,
                                 version: String, publisherKeyId: String) -> String? {
        for rev in catalog.revoked {
            if let keyId = rev.publisherKeyId, keyId == publisherKeyId {
                return rev.reason
            }
            if rev.pluginId == pluginId && rev.host == host {
                if rev.version == nil || rev.version == version {
                    return rev.reason
                }
            }
        }
        return nil
    }

    /// Safely inspects and verifies a `.pawpkg` archive before any host state is touched.
    static func verifyArchive(at packageURL: URL, trustedPublicKey: String? = nil,
                              requireSignature: Bool = true) throws -> PawVerifiedHostPackage {
        let pkgData: Data
        do {
            pkgData = try Data(contentsOf: packageURL)
        } catch {
            throw PawHostPluginError.ioFailed("无法读取安装包 \(packageURL.lastPathComponent)")
        }
        guard (1...maxPackageBytes).contains(pkgData.count) else {
            throw PawHostPluginError.invalidArchive("安装包大小超限")
        }
        let pkgSha = PawHostCrypto.sha256Hex(pkgData)

        let names = try tar(["-tzf", packageURL.path]).split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        let verbose = try tar(["-tvzf", packageURL.path]).split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        guard !names.isEmpty, names.count == verbose.count, names.count <= maxFiles + 2 else {
            throw PawHostPluginError.invalidArchive("归档条目数异常")
        }

        var seen = Set<String>()
        for (name, line) in zip(names, verbose) {
            guard !seen.contains(name) else {
                throw PawHostPluginError.invalidArchive("归档含重复路径 \(name)")
            }
            seen.insert(name)
            guard line.hasPrefix("-") else {
                throw PawHostPluginError.invalidArchive("拒绝非普通文件条目（含符号链接/硬链接/目录）：\(name)")
            }
            guard !name.hasPrefix("/"), !name.split(separator: "/").contains("..") else {
                throw PawHostPluginError.invalidArchive("拒绝越界路径 \(name)")
            }
            if name == "manifest.json" || name == "signature.json" { continue }
            if name.hasPrefix("payload/") {
                let rel = String(name.dropFirst("payload/".count))
                guard validSafeRelPath(rel) else {
                    throw PawHostPluginError.invalidArchive("payload 路径非法：\(rel)")
                }
            } else {
                throw PawHostPluginError.invalidArchive("未允许的顶层条目：\(name)")
            }
        }

        let fm = FileManager.default
        let stage = fm.temporaryDirectory.appendingPathComponent("pawpkg-verify-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stage, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stage) }

        _ = try tar(["-xzf", packageURL.path, "-C", stage.path])

        let manifestURL = stage.appendingPathComponent("manifest.json")
        guard fm.fileExists(atPath: manifestURL.path),
              let manifestData = try? Data(contentsOf: manifestURL),
              manifestData.count <= maxManifestBytes else {
            throw PawHostPluginError.invalidArchive("缺少 manifest.json 或体积过大")
        }
        let manifest: PawHostManifest
        do {
            manifest = try JSONDecoder().decode(PawHostManifest.self, from: manifestData)
        } catch {
            throw PawHostPluginError.invalidManifest("manifest.json 解码失败")
        }
        let manifestSha = PawHostCrypto.sha256Hex(manifestData)

        var payloadFiles: [String: Data] = [:]
        var fileHashes: [String: String] = [:]
        var totalPayloadBytes = 0
        for name in names where name.hasPrefix("payload/") {
            let rel = String(name.dropFirst("payload/".count))
            let fileURL = stage.appendingPathComponent(name)
            guard let attrs = try? fm.attributesOfItem(atPath: fileURL.path),
                  attrs[.type] as? FileAttributeType == .typeRegular,
                  let data = try? Data(contentsOf: fileURL),
                  data.count <= maxFileBytes else {
                throw PawHostPluginError.invalidArchive("payload 文件校验失败：\(rel)")
            }
            totalPayloadBytes += data.count
            guard totalPayloadBytes <= maxPackageBytes else {
                throw PawHostPluginError.invalidArchive("payload 总大小超过 16 MiB")
            }
            payloadFiles[rel] = data
            fileHashes[rel] = PawHostCrypto.sha256Hex(data)
        }
        guard !payloadFiles.isEmpty else {
            throw PawHostPluginError.invalidArchive("payload 不能为空")
        }

        let actualDigest = PawHostPayloadDigest(
            algorithm: "sha256",
            treeSha256: PawHostCrypto.payloadTreeSha256(fileHashes),
            fileCount: fileHashes.count,
            totalBytes: totalPayloadBytes,
            files: fileHashes
        )
        try validateManifest(manifest, expectedPayloadDigest: actualDigest)

        let constraints = try validateNativePayload(host: manifest.host,
                                                    payloadFiles: payloadFiles,
                                                    expectedPackageName: manifest.hostEntry.packageName,
                                                    expectedVersion: manifest.version)

        let sigURL = stage.appendingPathComponent("signature.json")
        var verifiedSig: PawHostSignature?
        if fm.fileExists(atPath: sigURL.path) {
            guard let sigData = try? Data(contentsOf: sigURL), sigData.count <= 8192,
                  let sig = try? JSONDecoder().decode(PawHostSignature.self, from: sigData) else {
                throw PawHostPluginError.invalidSignature("signature.json 格式无效")
            }
            guard sig.algorithm == "ed25519",
                  PawHostCrypto.keyID(forPublicKeyBase64: sig.publicKey) == sig.keyId,
                  sig.keyId == manifest.publisher.keyId,
                  sig.manifestSha256 == manifestSha,
                  sig.treeSha256 == actualDigest.treeSha256 else {
                throw PawHostPluginError.invalidSignature("signature.json 摘要或密钥标识不匹配")
            }
            if let trustedPublicKey, sig.publicKey != trustedPublicKey {
                throw PawHostPluginError.invalidSignature("发布者公钥与已信任身份不符")
            }
            let msg = PawHostCrypto.pkgSigningMessage(manifestSha256: manifestSha, treeSha256: actualDigest.treeSha256)
            guard PawHostCrypto.verifyEd25519(publicKeyBase64: sig.publicKey, message: msg, signatureBase64: sig.signature) else {
                throw PawHostPluginError.invalidSignature("包 Ed25519 签名验证失败")
            }
            verifiedSig = sig
        } else if requireSignature {
            throw PawHostPluginError.invalidSignature("安装包缺少 signature.json")
        }

        return PawVerifiedHostPackage(
            manifest: manifest,
            manifestData: manifestData,
            manifestSha256: manifestSha,
            packageSha256: pkgSha,
            packageSize: pkgData.count,
            signature: verifiedSig,
            hostConstraints: constraints,
            payloadFiles: payloadFiles
        )
    }

    static func validateNativePayload(host: String, payloadFiles: [String: Data],
                                      expectedPackageName: String,
                                      expectedVersion: String) throws -> PawHostCatalogConstraints? {
        guard host == "dsh" else { return nil }
        guard let pkgData = payloadFiles["package.json"],
              let root = try? JSONSerialization.jsonObject(with: pkgData) as? [String: Any] else {
            throw PawHostPluginError.invalidArchive("dsh 插件缺少有效的 payload/package.json")
        }
        guard root["name"] as? String == expectedPackageName else {
            throw PawHostPluginError.invalidArchive("payload/package.json name 与清单不符")
        }
        guard root["version"] as? String == expectedVersion else {
            throw PawHostPluginError.invalidArchive("payload/package.json version 与清单不符")
        }
        if let deps = root["dependencies"] as? [String: Any], !deps.isEmpty {
            throw PawHostPluginError.invalidArchive("宿主插件必须自包含（禁止第三方运行时 dependencies）")
        }
        if let optDeps = root["optionalDependencies"] as? [String: Any], !optDeps.isEmpty {
            throw PawHostPluginError.invalidArchive("宿主插件禁止声明 optionalDependencies")
        }
        if let scripts = root["scripts"] as? [String: Any] {
            let forbidden: Set<String> = ["preinstall", "install", "postinstall", "prepare"]
            if !forbidden.isDisjoint(with: scripts.keys) {
                throw PawHostPluginError.invalidArchive("安全限制：禁止声明 npm 安装钩子脚本")
            }
        }
        if let dsh = root["dsh"] as? [String: Any],
           let bundle = dsh["bundle"] as? [String: Any],
           let patch = bundle["patch"] as? String {
            let norm = patch.hasPrefix("./") ? String(patch.dropFirst(2)) : patch
            guard validSafeRelPath(norm), payloadFiles[norm] != nil else {
                throw PawHostPluginError.invalidArchive("dsh.bundle.patch 指向的文件不存在")
            }
        }
        let engines = root["engines"] as? [String: String]
        let peers = root["peerDependencies"] as? [String: String]
        if engines != nil || peers != nil {
            return PawHostCatalogConstraints(engines: engines, peerDependencies: peers)
        }
        return nil
    }

    private static func tar(_ arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        process.arguments = arguments
        var env = ProcessInfo.processInfo.environment
        env["LC_ALL"] = "C"
        process.environment = env
        let out = Pipe()
        let err = Pipe()
        process.standardOutput = out
        process.standardError = err
        do {
            try process.run()
        } catch {
            throw PawHostPluginError.invalidArchive("无法调用系统 tar")
        }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        _ = err.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0, let text = String(data: data, encoding: .utf8) else {
            throw PawHostPluginError.invalidArchive("tar 校验或解包失败")
        }
        return text
    }
}
