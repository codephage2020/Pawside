import Darwin
import Foundation

// MARK: - Per-Host/Profile Advisory Lock

final class PawHostFileLock {
    private let fd: Int32

    private init(fd: Int32) {
        self.fd = fd
    }

    static func acquire(lockFile: URL, nonBlocking: Bool = false) throws -> PawHostFileLock {
        let fm = FileManager.default
        try fm.createDirectory(at: lockFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        let fd = open(lockFile.path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard fd >= 0 else {
            throw PawHostPluginError.ioFailed("无法打开锁文件 \(lockFile.lastPathComponent)")
        }
        let flags = nonBlocking ? (LOCK_EX | LOCK_NB) : LOCK_EX
        guard flock(fd, flags) == 0 else {
            close(fd)
            throw errno == EWOULDBLOCK ? PawHostPluginError.lockBusy : PawHostPluginError.ioFailed("获取锁失败")
        }
        return PawHostFileLock(fd: fd)
    }

    func release() {
        flock(fd, LOCK_UN)
    }

    deinit {
        flock(fd, LOCK_UN)
        close(fd)
    }
}

// MARK: - Recovery Journal (Crash-Safe Apply & Rollback)

struct PawHostRecoveryRecord: Codable, Equatable, Sendable {
    enum Operation: String, Codable, Sendable {
        case install, update, repair, rollback, remove
    }

    enum Phase: String, Codable, Sendable {
        case planned, staged, applied, verified, rolledBack
    }

    let id: String
    let host: String
    let profile: String
    let pluginId: String
    let hostPackageName: String
    let operation: Operation
    let fromVersion: String?
    let fromVersionDir: String?
    let toVersion: String?
    let toVersionDir: String?
    var phase: Phase
    let startedAt: Date
    var updatedAt: Date
    var note: String?
}

struct PawHostRecoveryJournal: Sendable {
    let directory: URL

    init(supportDir: URL) {
        self.directory = supportDir.appendingPathComponent("plugins/journals", isDirectory: true)
    }

    func recordURL(host: String, profile: String, pluginId: String) -> URL {
        let safe = "\(host)--\(profile)--\(pluginId)".replacingOccurrences(of: "/", with: "_")
        return directory.appendingPathComponent("\(safe).journal.json")
    }

    func write(_ record: PawHostRecoveryRecord) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = recordURL(host: record.host, profile: record.profile, pluginId: record.pluginId)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(record)
        try data.write(to: url, options: .atomic)
    }

    func load(host: String, profile: String, pluginId: String) -> PawHostRecoveryRecord? {
        let url = recordURL(host: host, profile: profile, pluginId: pluginId)
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(PawHostRecoveryRecord.self, from: data)
    }

    func clear(host: String, profile: String, pluginId: String) {
        try? FileManager.default.removeItem(at: recordURL(host: host, profile: profile, pluginId: pluginId))
    }

    func pendingRecords(host: String? = nil) -> [PawHostRecoveryRecord] {
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
        ) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return entries.compactMap { url -> PawHostRecoveryRecord? in
            guard url.lastPathComponent.hasSuffix(".journal.json"),
                  let data = try? Data(contentsOf: url),
                  let rec = try? decoder.decode(PawHostRecoveryRecord.self, from: data),
                  rec.phase != .verified && rec.phase != .rolledBack else { return nil }
            if let host, rec.host != host { return nil }
            return rec
        }
    }
}

// MARK: - Trust Pin Store (TOFU + Anti-Downgrade Revision Tracking)

struct PawHostTrustPin: Codable, Equatable, Sendable {
    let catalogId: String
    let sourceURL: String
    let publicKey: String
    var maxSeenRevision: Int
    let pinnedAt: Date
}

struct PawHostLocalPublisherPin: Codable, Equatable, Sendable {
    let host: String
    let pluginId: String
    let publisherId: String
    let keyId: String
    let publicKey: String
    let pinnedAt: Date
}

struct PawHostTrustPinState: Codable, Equatable, Sendable {
    var catalogs: [String: PawHostTrustPin] = [:]
    var localPublishers: [String: PawHostLocalPublisherPin] = [:]
}

final class PawHostTrustPinStore: @unchecked Sendable {
    let fileURL: URL
    private let lock = NSLock()

    init(supportDir: URL) {
        self.fileURL = supportDir.appendingPathComponent("plugins/trust-pins.json")
    }

    func load() -> PawHostTrustPinState {
        lock.lock()
        defer { lock.unlock() }
        guard let data = try? Data(contentsOf: fileURL) else { return PawHostTrustPinState() }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode(PawHostTrustPinState.self, from: data)) ?? PawHostTrustPinState()
    }

    func save(_ state: PawHostTrustPinState) throws {
        lock.lock()
        defer { lock.unlock() }
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(state)
        try data.write(to: fileURL, options: .atomic)
    }

    func pinOrVerifyCatalog(_ catalog: PawHostCatalog, sourceURL: String) throws {
        var state = load()
        if let existing = state.catalogs[catalog.catalogId] {
            if let sig = catalog.signature, sig.publicKey != existing.publicKey {
                throw PawHostPluginError.invalidSignature("目录公钥与已固定信任根不一致")
            }
            if catalog.revision < existing.maxSeenRevision {
                throw PawHostPluginError.catalogDowngrade(expectedMin: existing.maxSeenRevision, got: catalog.revision)
            }
            var updated = existing
            updated.maxSeenRevision = max(existing.maxSeenRevision, catalog.revision)
            state.catalogs[catalog.catalogId] = updated
            try save(state)
        } else if let sig = catalog.signature {
            state.catalogs[catalog.catalogId] = PawHostTrustPin(
                catalogId: catalog.catalogId,
                sourceURL: sourceURL,
                publicKey: sig.publicKey,
                maxSeenRevision: catalog.revision,
                pinnedAt: Date()
            )
            try save(state)
        }
    }

    func pinLocalPublisher(host: String, pluginId: String, publisherId: String, keyId: String, publicKey: String) throws {
        var state = load()
        let key = "\(host)/\(pluginId)"
        state.localPublishers[key] = PawHostLocalPublisherPin(
            host: host, pluginId: pluginId, publisherId: publisherId,
            keyId: keyId, publicKey: publicKey, pinnedAt: Date()
        )
        try save(state)
    }

    func pinnedPublisherKey(host: String, pluginId: String) -> String? {
        load().localPublishers["\(host)/\(pluginId)"]?.publicKey
    }
}

// MARK: - Unified Host Plugin Event Preferences

struct PawHostEventPreference: Codable, Equatable, Sendable {
    var mutedEvents: [String] = []
    var actionOverrides: [String: String] = [:]
}

final class PawHostEventPreferencesStore: @unchecked Sendable {
    let fileURL: URL
    private let lock = NSLock()

    init(supportDir: URL) {
        self.fileURL = supportDir.appendingPathComponent("plugins/host-event-prefs.json")
    }

    func all() -> [String: PawHostEventPreference] {
        lock.lock()
        defer { lock.unlock() }
        guard let data = try? Data(contentsOf: fileURL),
              let map = try? JSONDecoder().decode([String: PawHostEventPreference].self, from: data) else {
            return [:]
        }
        return map
    }

    func preference(host: String, pluginId: String) -> PawHostEventPreference {
        all()["\(host)/\(pluginId)"] ?? PawHostEventPreference()
    }

    func update(host: String, pluginId: String, mutate: (inout PawHostEventPreference) -> Void) throws {
        lock.lock()
        defer { lock.unlock() }
        var map: [String: PawHostEventPreference] = [:]
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode([String: PawHostEventPreference].self, from: data) {
            map = decoded
        }
        let key = "\(host)/\(pluginId)"
        var pref = map[key] ?? PawHostEventPreference()
        mutate(&pref)
        pref.mutedEvents = Array(Set(pref.mutedEvents)).sorted()
        map[key] = pref
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(map).write(to: fileURL, options: .atomic)
    }
}

// MARK: - Content-Addressed Immutable Host Package Store

struct PawCachedHostVersion: Equatable, Sendable {
    let host: String
    let pluginId: String
    let version: String
    let sha12: String
    let directory: URL
    let payloadDirectory: URL
    let manifest: PawHostManifest
}

struct PawHostPackageStore: Sendable {
    typealias Downloader = @Sendable (_ url: URL, _ limit: Int) async throws -> Data

    let supportDir: URL
    let hostPluginsRoot: URL
    let locksDir: URL
    let journal: PawHostRecoveryJournal
    let trustPins: PawHostTrustPinStore
    let eventPrefs: PawHostEventPreferencesStore

    init(supportDir: URL) {
        self.supportDir = supportDir
        self.hostPluginsRoot = supportDir.appendingPathComponent("plugins/host", isDirectory: true)
        self.locksDir = supportDir.appendingPathComponent("plugins/locks", isDirectory: true)
        self.journal = PawHostRecoveryJournal(supportDir: supportDir)
        self.trustPins = PawHostTrustPinStore(supportDir: supportDir)
        self.eventPrefs = PawHostEventPreferencesStore(supportDir: supportDir)
    }

    func lockURL(host: String, profile: String) -> URL {
        let safe = "\(host)--\(profile)".replacingOccurrences(of: "/", with: "_")
        return locksDir.appendingPathComponent("\(safe).lock")
    }

    func versionDirectory(host: String, pluginId: String, version: String, packageSha256: String) -> URL {
        let short = String(packageSha256.prefix(12))
        return hostPluginsRoot
            .appendingPathComponent(host, isDirectory: true)
            .appendingPathComponent(pluginId, isDirectory: true)
            .appendingPathComponent("\(version)-\(short)", isDirectory: true)
    }

    /// Materializes a verified `.pawpkg` into an immutable content-addressed version directory.
    /// Returns the immutable `payload/` directory that host profiles bind to.
    @discardableResult
    func cacheVerifiedPackage(_ verified: PawVerifiedHostPackage) throws -> PawCachedHostVersion {
        let fm = FileManager.default
        let dest = versionDirectory(host: verified.manifest.host,
                                    pluginId: verified.manifest.id,
                                    version: verified.manifest.version,
                                    packageSha256: verified.packageSha256)
        let payloadDest = dest.appendingPathComponent("payload", isDirectory: true)
        let manifestFile = dest.appendingPathComponent("manifest.json")

        if fm.fileExists(atPath: manifestFile.path),
           let existingData = try? Data(contentsOf: manifestFile),
           PawHostCrypto.sha256Hex(existingData) == verified.manifestSha256 {
            return PawCachedHostVersion(
                host: verified.manifest.host,
                pluginId: verified.manifest.id,
                version: verified.manifest.version,
                sha12: String(verified.packageSha256.prefix(12)),
                directory: dest,
                payloadDirectory: payloadDest,
                manifest: verified.manifest
            )
        }

        let parent = dest.deletingLastPathComponent()
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        let stage = parent.appendingPathComponent(".stage-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stage, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stage) }

        try verified.manifestData.write(to: stage.appendingPathComponent("manifest.json"), options: .atomic)
        if let sig = verified.signature {
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            try enc.encode(sig).write(to: stage.appendingPathComponent("signature.json"), options: .atomic)
        }

        let stagePayload = stage.appendingPathComponent("payload", isDirectory: true)
        try fm.createDirectory(at: stagePayload, withIntermediateDirectories: true)
        for (rel, data) in verified.payloadFiles {
            let fileURL = stagePayload.appendingPathComponent(rel)
            try fm.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: fileURL, options: .atomic)
        }

        if fm.fileExists(atPath: dest.path) {
            try fm.removeItem(at: dest)
        }
        try fm.moveItem(at: stage, to: dest)
        return PawCachedHostVersion(
            host: verified.manifest.host,
            pluginId: verified.manifest.id,
            version: verified.manifest.version,
            sha12: String(verified.packageSha256.prefix(12)),
            directory: dest,
            payloadDirectory: payloadDest,
            manifest: verified.manifest
        )
    }

    func cachedVersions(host: String, pluginId: String) -> [PawCachedHostVersion] {
        let dir = hostPluginsRoot
            .appendingPathComponent(host, isDirectory: true)
            .appendingPathComponent(pluginId, isDirectory: true)
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]
        ) else { return [] }
        return entries.compactMap { entry -> PawCachedHostVersion? in
            let manifestURL = entry.appendingPathComponent("manifest.json")
            let payloadURL = entry.appendingPathComponent("payload", isDirectory: true)
            guard let data = try? Data(contentsOf: manifestURL),
                  let manifest = try? JSONDecoder().decode(PawHostManifest.self, from: data),
                  FileManager.default.fileExists(atPath: payloadURL.path) else { return nil }
            let parts = entry.lastPathComponent.split(separator: "-", maxSplits: 1)
            let sha12 = parts.count == 2 ? String(parts[1]) : ""
            return PawCachedHostVersion(
                host: host, pluginId: pluginId, version: manifest.version,
                sha12: sha12, directory: entry, payloadDirectory: payloadURL, manifest: manifest
            )
        }.sorted { lhs, rhs in
            if lhs.version != rhs.version {
                return PawHostValidator.isVersion(lhs.version, newerThan: rhs.version)
            }
            return lhs.sha12 > rhs.sha12
        }
    }

    func previousCachedVersion(host: String, pluginId: String, excludingVersion: String) -> PawCachedHostVersion? {
        cachedVersions(host: host, pluginId: pluginId).first { $0.version != excludingVersion }
    }

    func downloadAndVerify(entry: PawHostCatalogEntry, catalog: PawHostCatalog,
                           baseURL: URL, downloader: Downloader) async throws -> PawVerifiedHostPackage {
        if let reason = PawHostValidator.revocationReason(
            in: catalog, pluginId: entry.id, host: entry.host,
            version: entry.version, publisherKeyId: entry.publisherKeyId
        ) {
            throw PawHostPluginError.revoked(reason)
        }
        guard let pub = catalog.publishers.first(where: { $0.keyId == entry.publisherKeyId }) else {
            throw PawHostPluginError.invalidCatalog("缺少发布者公钥记录")
        }
        let pkgURL: URL
        if let dl = entry.downloadUrl, let parsed = URL(string: dl) {
            pkgURL = parsed
        } else {
            pkgURL = baseURL.appendingPathComponent(entry.packagePath)
        }
        let data = try await downloader(pkgURL, entry.size)
        guard data.count == entry.size, PawHostCrypto.sha256Hex(data) == entry.sha256 else {
            throw PawHostPluginError.checksumMismatch
        }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("pawpkg-dl-\(UUID().uuidString).pawpkg")
        defer { try? FileManager.default.removeItem(at: tmp) }
        try data.write(to: tmp, options: .atomic)
        let verified = try PawHostValidator.verifyArchive(at: tmp, trustedPublicKey: pub.publicKey, requireSignature: true)
        guard verified.manifestSha256 == entry.manifestSha256,
              verified.manifest.id == entry.id,
              verified.manifest.host == entry.host,
              verified.manifest.version == entry.version else {
            throw PawHostPluginError.checksumMismatch
        }
        return verified
    }
}
