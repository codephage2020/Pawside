import CryptoKit
import Darwin
import Foundation

// MARK: - Versioned Bridge Capabilities

enum PawBridgeCapabilities {
    static let eventsV1 = "paw.bridge.events.v1"
    static let askV1 = "paw.bridge.ask.v1"
    static let sessionV1 = "paw.bridge.session.v1"
    static let mcpV1 = "paw.bridge.mcp.v1"

    static let supported: [String] = [
        eventsV1,
        askV1,
        sessionV1,
        mcpV1,
    ]
}

// MARK: - Stable Thin Client Bridge Entry

enum PawBridgeThinClient {
    static func binDirectory(in supportDir: URL) -> URL {
        supportDir.appendingPathComponent("bin", isDirectory: true)
    }

    static func entryURL(in supportDir: URL) -> URL {
        binDirectory(in: supportDir).appendingPathComponent("paw")
    }

    /// Atomically installs or updates the stable user-owned `paw` thin client launcher.
    /// Host plugins reference this path so `.pawpkg` payloads remain 100% immutable across app upgrades.
    @discardableResult
    static func ensureInstalled(cliPath: String, supportDir: URL) throws -> URL {
        let fm = FileManager.default
        let binDir = binDirectory(in: supportDir)
        try fm.createDirectory(at: binDir, withIntermediateDirectories: true)
        _ = chmod(binDir.path, 0o700)

        let target = entryURL(in: supportDir)
        if let attrs = try? fm.attributesOfItem(atPath: target.path),
           attrs[.type] as? FileAttributeType == .typeSymbolicLink {
            try fm.removeItem(at: target)
        }

        let script = renderShim(fallbackCLIPath: cliPath, defaultSupportDir: supportDir.path)
        let stage = binDir.appendingPathComponent(".paw.tmp.\(UUID().uuidString)")
        try Data(script.utf8).write(to: stage, options: .atomic)
        guard chmod(stage.path, 0o755) == 0 else {
            try? fm.removeItem(at: stage)
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        guard rename(stage.path, target.path) == 0 else {
            try? fm.removeItem(at: stage)
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        return target
    }

    private static func shellQuote(_ raw: String) -> String {
        "'" + raw.replacingOccurrences(of: "'", with: "'\"'\"'") + "'"
    }

    static func renderShim(fallbackCLIPath: String, defaultSupportDir: String) -> String {
        let quotedFallback = shellQuote(fallbackCLIPath)
        let quotedSupport = shellQuote(defaultSupportDir)
        return """
        #!/bin/sh
        # Pawside stable thin-client bridge launcher (managed by Pawside).
        set -eu
        BRIDGE_DIR="${PAW_BRIDGE_DIR:-\(quotedSupport)}"
        RUNTIME_JSON="$BRIDGE_DIR/runtime.json"
        TARGET=""
        if [ -f "$RUNTIME_JSON" ] && [ ! -L "$RUNTIME_JSON" ] && [ -x /usr/bin/plutil ]; then
            CANDIDATE="$(/usr/bin/plutil -extract cliPath raw -o - "$RUNTIME_JSON" 2>/dev/null || true)"
            if [ -n "$CANDIDATE" ] && [ -x "$CANDIDATE" ] && [ ! -d "$CANDIDATE" ]; then
                TARGET="$CANDIDATE"
            fi
        fi
        if [ -z "$TARGET" ]; then
            FALLBACK=\(quotedFallback)
            if [ -x "$FALLBACK" ] && [ ! -d "$FALLBACK" ]; then
                TARGET="$FALLBACK"
            elif [ -x "/Applications/爪爪.app/Contents/MacOS/paw" ]; then
                TARGET="/Applications/爪爪.app/Contents/MacOS/paw"
            else
                echo "paw thin client: Pawside CLI not found" >&2
                exit 127
            fi
        fi
        exec "$TARGET" "$@"
        """
    }
}

// MARK: - Per-Instance Host Plugin Bridge Credentials

struct PawInstanceCredential: Codable, Equatable, Sendable {
    let instanceId: String
    let pluginId: String
    let host: String
    let profile: String
    let token: String
    let grantedCapabilities: [String]
    let allowedEvents: [String]
    let allowAsk: Bool
    let allowSession: Bool
    let allowMcp: Bool
    let rateLimitPerMinute: Int
    let issuedAt: Date
}

enum PawInstanceAuthError: Error, Equatable, Sendable {
    case unknownInstance
    case invalidToken
    case capabilityDenied(String)
    case eventDenied(String)
    case rateLimited
    case invalidCredentialFormat

    var httpStatus: Int {
        switch self {
        case .unknownInstance, .invalidToken: return 401
        case .capabilityDenied, .eventDenied: return 403
        case .rateLimited: return 429
        case .invalidCredentialFormat: return 400
        }
    }

    var code: String {
        switch self {
        case .unknownInstance: return "unknown_instance"
        case .invalidToken: return "invalid_instance_token"
        case .capabilityDenied: return "capability_denied"
        case .eventDenied: return "event_denied"
        case .rateLimited: return "instance_rate_limited"
        case .invalidCredentialFormat: return "invalid_instance_credential"
        }
    }
}

final class PawInstanceCredentialStore: @unchecked Sendable {
    let directory: URL
    private let lock = NSLock()
    private var rateWindow: [String: [TimeInterval]] = [:]

    init(supportDir: URL) {
        self.directory = supportDir.appendingPathComponent("credentials", isDirectory: true)
    }

    static func instanceID(host: String, pluginId: String, profile: String) -> String {
        let raw = "\(host)::\(pluginId)::\(profile)"
        let digest = SHA256.hash(data: Data(raw.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
        let safeHost = host.filter { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }
        return "\(safeHost)-\(digest)"
    }

    static func isValidInstanceID(_ id: String) -> Bool {
        !id.isEmpty && id.count <= 80
            && id.unicodeScalars.allSatisfy {
                (48...57).contains($0.value) || (97...122).contains($0.value)
                    || $0.value == 45 || $0.value == 95
            }
    }

    func credentialURL(for instanceId: String) -> URL {
        directory.appendingPathComponent("\(instanceId).json")
    }

    @discardableResult
    func issue(pluginId: String, host: String, profile: String,
               capabilities: [String], allowedEvents: [String],
               allowAsk: Bool, allowSession: Bool, allowMcp: Bool,
               rateLimitPerMinute: Int = 60) throws -> PawInstanceCredential {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        _ = chmod(directory.path, 0o700)

        var random = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, random.count, &random) == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: -1)
        }
        let token = random.map { String(format: "%02x", $0) }.joined()
        let id = Self.instanceID(host: host, pluginId: pluginId, profile: profile)
        let cred = PawInstanceCredential(
            instanceId: id,
            pluginId: pluginId,
            host: host,
            profile: profile,
            token: token,
            grantedCapabilities: Array(Set(capabilities)).sorted(),
            allowedEvents: Array(Set(allowedEvents)).sorted(),
            allowAsk: allowAsk,
            allowSession: allowSession,
            allowMcp: allowMcp,
            rateLimitPerMinute: max(1, min(600, rateLimitPerMinute)),
            issuedAt: Date()
        )
        let data = try Self.encoder().encode(cred)
        let target = credentialURL(for: id)
        let stage = directory.appendingPathComponent(".\(id).tmp.\(UUID().uuidString)")
        try data.write(to: stage, options: .atomic)
        guard chmod(stage.path, 0o600) == 0, rename(stage.path, target.path) == 0 else {
            try? fm.removeItem(at: stage)
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        return cred
    }

    func load(instanceId: String) -> PawInstanceCredential? {
        guard Self.isValidInstanceID(instanceId) else { return nil }
        let path = credentialURL(for: instanceId).path
        let fd = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var st = stat()
        guard fstat(fd, &st) == 0,
              st.st_uid == geteuid(),
              (st.st_mode & S_IFMT) == S_IFREG,
              (st.st_mode & 0o077) == 0,
              (1...65_536).contains(st.st_size) else { return nil }
        var bytes = [UInt8](repeating: 0, count: Int(st.st_size))
        guard Darwin.read(fd, &bytes, bytes.count) == bytes.count else { return nil }
        return try? Self.decoder().decode(PawInstanceCredential.self, from: Data(bytes))
    }

    func list(host: String? = nil, pluginId: String? = nil) -> [PawInstanceCredential] {
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
        ) else { return [] }
        return entries.compactMap { url -> PawInstanceCredential? in
            guard url.pathExtension == "json" else { return nil }
            let id = url.deletingPathExtension().lastPathComponent
            guard let cred = load(instanceId: id) else { return nil }
            if let host, cred.host != host { return nil }
            if let pluginId, cred.pluginId != pluginId { return nil }
            return cred
        }.sorted { $0.instanceId < $1.instanceId }
    }

    func revoke(instanceId: String) {
        guard Self.isValidInstanceID(instanceId) else { return }
        try? FileManager.default.removeItem(at: credentialURL(for: instanceId))
        lock.lock()
        rateWindow.removeValue(forKey: instanceId)
        lock.unlock()
    }

    func revokeAll(host: String, pluginId: String, profile: String? = nil) {
        for cred in list(host: host, pluginId: pluginId) {
            if let profile, cred.profile != profile { continue }
            revoke(instanceId: cred.instanceId)
        }
    }

    func authorize(instanceId: String, token: String,
                   requiredCapability: String, event: String? = nil,
                   now: TimeInterval = Date().timeIntervalSinceReferenceDate) throws -> PawInstanceCredential {
        guard let cred = load(instanceId: instanceId) else {
            throw PawInstanceAuthError.unknownInstance
        }
        guard Self.constantTimeEqual(cred.token, token) else {
            throw PawInstanceAuthError.invalidToken
        }
        guard cred.grantedCapabilities.contains(requiredCapability) else {
            throw PawInstanceAuthError.capabilityDenied(requiredCapability)
        }
        switch requiredCapability {
        case PawBridgeCapabilities.askV1:
            guard cred.allowAsk else { throw PawInstanceAuthError.capabilityDenied(requiredCapability) }
        case PawBridgeCapabilities.sessionV1:
            guard cred.allowSession else { throw PawInstanceAuthError.capabilityDenied(requiredCapability) }
        case PawBridgeCapabilities.mcpV1:
            guard cred.allowMcp else { throw PawInstanceAuthError.capabilityDenied(requiredCapability) }
        default:
            break
        }
        if let event {
            guard cred.allowedEvents.contains(event) else {
                throw PawInstanceAuthError.eventDenied(event)
            }
        }
        lock.lock()
        defer { lock.unlock() }
        let cutoff = now - 60.0
        var hits = (rateWindow[instanceId] ?? []).filter { $0 > cutoff }
        guard hits.count < cred.rateLimitPerMinute else {
            rateWindow[instanceId] = hits
            throw PawInstanceAuthError.rateLimited
        }
        hits.append(now)
        rateWindow[instanceId] = hits
        return cred
    }

    private static func constantTimeEqual(_ lhs: String, _ rhs: String) -> Bool {
        let a = Array(lhs.utf8), b = Array(rhs.utf8)
        guard !a.isEmpty, a.count == b.count else { return false }
        var diff: UInt8 = 0
        for i in 0..<a.count { diff |= a[i] ^ b[i] }
        return diff == 0
    }

    private static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return e
    }

    private static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}
