import Foundation

// MARK: - Host Adapter Contract

enum PawHostProfileMode: String, Codable, Equatable, Sendable {
    /// Programmable profile: adapter can install, update, repair, switch versions, rollback and remove.
    case managed
    /// Externally managed profile (e.g. DSH Desktop): adapter reads real status and provides immutable directory handoff.
    case handoff
}

struct PawHostInstalledPlugin: Identifiable, Codable, Equatable, Sendable {
    var id: String { "\(host):\(profile):\(hostPackageName)" }
    let host: String
    let profile: String
    let pluginId: String?
    let hostPackageName: String
    let version: String?
    let versionDir: String?
    let enabled: Bool
    let pendingRestart: Bool
    let externallyManaged: Bool
    let issue: String?
}

struct PawHostProfile: Identifiable, Codable, Equatable, Sendable {
    var id: String { "\(host):\(name)" }
    let host: String
    let name: String
    let mode: PawHostProfileMode
    let plugins: [PawHostInstalledPlugin]
}

struct PawHostInstallPlan: Equatable, Sendable {
    let pluginId: String
    let host: String
    let hostPackageName: String
    let profile: String
    let profileMode: PawHostProfileMode
    let fromVersion: String?
    let fromVersionDir: URL?
    let toVersion: String
    let stage1Compat: PawHostCompatResult
    let stage2NativeValid: Bool
    let stage2Reason: String?
    let permissionDiff: PawHostPermissionDiff?
    let requiresUserApproval: Bool
    let autoUpdateEligible: Bool
    let requiresRestart: Bool
    let revocationReason: String?

    var canProceed: Bool {
        revocationReason == nil && stage1Compat.compatible && stage2NativeValid && profileMode == .managed
    }
}

struct PawHostApplyResult: Equatable, Sendable {
    let applied: Bool
    let verified: Bool
    let rolledBack: Bool
    let pendingRestart: Bool
    let installedVersionDir: URL?
    let instanceCredential: PawInstanceCredential?
    let message: String
}

protocol PawHostAdapter: Sendable {
    var hostId: String { get }
    var adapterVersion: Int { get }
    var displayName: String { get }

    func inspectProfiles() -> [PawHostProfile]
    func validateNativeCompatibility(for verified: PawVerifiedHostPackage, profile: String) -> (ok: Bool, reason: String?)
    func applyVersionDirectory(_ payloadDir: URL, manifest: PawHostManifest, profile: String) throws
    func verifyInstalled(manifest: PawHostManifest, profile: String, expectedPayloadDir: URL) -> Bool
    func setEnabled(_ enabled: Bool, hostPackageName: String, profile: String) throws
    func removePlugin(hostPackageName: String, profile: String,
                      cleanPersistentData: Bool, persistentPaths: [String]) throws
}

// MARK: - Unified Host Plugin Center Orchestrator

struct PawHostPluginCenter: Sendable {
    let store: PawHostPackageStore
    let credentials: PawInstanceCredentialStore
    let adapters: [String: any PawHostAdapter]
    let environment: PawHostCompatEnvironment

    init(supportDir: URL, adapters: [any PawHostAdapter],
         platform: String = PawHostPluginCenter.currentPlatform,
         hostNodeVersion: String? = nil) {
        self.store = PawHostPackageStore(supportDir: supportDir)
        self.credentials = PawInstanceCredentialStore(supportDir: supportDir)
        var map: [String: any PawHostAdapter] = [:]
        var versions: [String: Int] = [:]
        for adapter in adapters {
            map[adapter.hostId] = adapter
            versions[adapter.hostId] = adapter.adapterVersion
        }
        self.adapters = map
        self.environment = PawHostCompatEnvironment(
            platform: platform,
            adapterVersions: versions,
            supportedBridgeCapabilities: PawBridgeCapabilities.supported,
            hostNodeVersion: hostNodeVersion
        )
    }

    static var currentPlatform: String {
        #if arch(arm64)
        return "macos-arm64"
        #else
        return "macos-x64"
        #endif
    }

    func adapter(for host: String) -> (any PawHostAdapter)? {
        adapters[host]
    }

    /// Stage 1: pre-download compatibility check using catalog entry & local environment.
    func preflight(entry: PawHostCatalogEntry, catalog: PawHostCatalog) -> (compat: PawHostCompatResult, revokedReason: String?) {
        let rev = PawHostValidator.revocationReason(
            in: catalog, pluginId: entry.id, host: entry.host,
            version: entry.version, publisherKeyId: entry.publisherKeyId
        )
        let compat = PawHostValidator.evaluateStage1Compat(entry: entry, env: environment)
        return (compat, rev)
    }

    /// Stage 2: build a side-effect-free install/update plan from a verified `.pawpkg`.
    func buildPlan(verified: PawVerifiedHostPackage, profile: String,
                   revocationReason: String? = nil) throws -> PawHostInstallPlan {
        let m = verified.manifest
        guard let adapter = adapters[m.host] else {
            throw PawHostPluginError.incompatible(.installer, "未安装 \(m.host) 宿主适配器")
        }
        let profiles = adapter.inspectProfiles()
        let profileInfo = profiles.first(where: { $0.name == profile })
        let mode = profileInfo?.mode ?? .managed
        let existing = profileInfo?.plugins.first(where: {
            $0.hostPackageName == m.hostEntry.packageName || $0.pluginId == m.id
        })
        let existingDir = existing?.versionDir.map { URL(fileURLWithPath: $0, isDirectory: true) }
        let existingManifest: PawHostManifest? = existingDir.flatMap { payloadDir in
            let manifestURL = payloadDir.deletingLastPathComponent().appendingPathComponent("manifest.json")
            guard let data = try? Data(contentsOf: manifestURL) else { return nil }
            return try? JSONDecoder().decode(PawHostManifest.self, from: data)
        }

        let stage1 = PawHostValidator.evaluateStage1Compat(
            platforms: m.platforms,
            host: m.host,
            minAdapterVersion: m.minAdapterVersion ?? 1,
            bridgeCapabilities: m.bridgeCapabilities,
            hostConstraints: verified.hostConstraints,
            env: environment
        )
        let native = adapter.validateNativeCompatibility(for: verified, profile: profile)
        let diff = existingManifest.map { PawHostValidator.diffPermissions(old: $0, new: m) }
        let requiresApproval = (existing == nil) || (diff?.requiresReapproval ?? true)
        let autoUpdate = (existing != nil) && (diff?.autoUpdateAllowed ?? false) && stage1.compatible && native.ok && revocationReason == nil

        return PawHostInstallPlan(
            pluginId: m.id,
            host: m.host,
            hostPackageName: m.hostEntry.packageName,
            profile: profile,
            profileMode: mode,
            fromVersion: existing?.version,
            fromVersionDir: existingDir,
            toVersion: m.version,
            stage1Compat: stage1,
            stage2NativeValid: native.ok,
            stage2Reason: native.reason,
            permissionDiff: diff,
            requiresUserApproval: requiresApproval,
            autoUpdateEligible: autoUpdate,
            requiresRestart: !(m.hostEntry.supportsRestartless ?? false),
            revocationReason: revocationReason
        )
    }

    /// Executes an approved plan under a per-profile flock with atomic recovery journal & auto-rollback.
    func execute(plan: PawHostInstallPlan, verified: PawVerifiedHostPackage,
                 userApproved: Bool) throws -> PawHostApplyResult {
        if let reason = plan.revocationReason {
            throw PawHostPluginError.revoked(reason)
        }
        if !plan.stage1Compat.compatible {
            throw PawHostPluginError.incompatible(
                plan.stage1Compat.missingProvider ?? .installer,
                plan.stage1Compat.reasons.joined(separator: "；")
            )
        }
        if !plan.stage2NativeValid {
            throw PawHostPluginError.incompatible(.host, plan.stage2Reason ?? "宿主原生兼容性校验失败")
        }
        if plan.profileMode == .handoff {
            // Still materialize the immutable cache so the user can hand off the directory to GUI host.
            let cached = try store.cacheVerifiedPackage(verified)
            return PawHostApplyResult(
                applied: false, verified: false, rolledBack: false, pendingRestart: false,
                installedVersionDir: cached.payloadDirectory, instanceCredential: nil,
                message: "已准备不可变插件目录，请在外部宿主桌面端选择该目录完成加载。"
            )
        }
        if plan.requiresUserApproval && !userApproved {
            throw PawHostPluginError.approvalRequired
        }
        guard let adapter = adapters[plan.host] else {
            throw PawHostPluginError.incompatible(.installer, "未找到宿主适配器 \(plan.host)")
        }

        let lock = try PawHostFileLock.acquire(lockFile: store.lockURL(host: plan.host, profile: plan.profile))
        defer { lock.release() }

        let cached = try store.cacheVerifiedPackage(verified)
        let now = Date()
        var record = PawHostRecoveryRecord(
            id: UUID().uuidString,
            host: plan.host,
            profile: plan.profile,
            pluginId: plan.pluginId,
            hostPackageName: plan.hostPackageName,
            operation: plan.fromVersion == nil ? .install : .update,
            fromVersion: plan.fromVersion,
            fromVersionDir: plan.fromVersionDir?.path,
            toVersion: plan.toVersion,
            toVersionDir: cached.payloadDirectory.path,
            phase: .staged,
            startedAt: now,
            updatedAt: now,
            note: nil
        )
        try store.journal.write(record)

        do {
            try adapter.applyVersionDirectory(cached.payloadDirectory, manifest: verified.manifest, profile: plan.profile)
            record.phase = .applied
            record.updatedAt = Date()
            try store.journal.write(record)

            let verifiedOK = adapter.verifyInstalled(manifest: verified.manifest, profile: plan.profile,
                                                     expectedPayloadDir: cached.payloadDirectory)
            guard verifiedOK else {
                throw PawHostPluginError.applyFailed("宿主安装后核验未通过")
            }

            let cred = try credentials.issue(
                pluginId: verified.manifest.id,
                host: verified.manifest.host,
                profile: plan.profile,
                capabilities: verified.manifest.bridgeCapabilities,
                allowedEvents: verified.manifest.bridgePermissions.events,
                allowAsk: verified.manifest.bridgePermissions.ask,
                allowSession: verified.manifest.bridgePermissions.session,
                allowMcp: verified.manifest.bridgePermissions.mcp,
                rateLimitPerMinute: verified.manifest.bridgePermissions.rateLimitPerMinute ?? 60
            )
            record.phase = .verified
            record.updatedAt = Date()
            try store.journal.write(record)
            store.journal.clear(host: plan.host, profile: plan.profile, pluginId: plan.pluginId)

            return PawHostApplyResult(
                applied: true,
                verified: true,
                rolledBack: false,
                pendingRestart: plan.requiresRestart,
                installedVersionDir: cached.payloadDirectory,
                instanceCredential: cred,
                message: plan.requiresRestart
                    ? "已安装 \(plan.pluginId) v\(plan.toVersion)，新开宿主会话或重启后生效。"
                    : "已安装并启用 \(plan.pluginId) v\(plan.toVersion)。"
            )
        } catch {
            // Automatic rollback to previous verified immutable version directory (works offline!).
            let rolledBack = attemptRollback(adapter: adapter, record: &record)
            return PawHostApplyResult(
                applied: false,
                verified: false,
                rolledBack: rolledBack,
                pendingRestart: false,
                installedVersionDir: rolledBack ? record.fromVersionDir.map { URL(fileURLWithPath: $0, isDirectory: true) } : nil,
                instanceCredential: nil,
                message: rolledBack
                    ? "安装或核验失败，已自动回滚至上一版本 v\(record.fromVersion ?? "?")。"
                    : "安装失败：\(error)"
            )
        }
    }

    /// Offline rollback to a previously cached immutable version directory.
    func rollbackOffline(host: String, pluginId: String, profile: String,
                         targetVersion: String? = nil) throws -> PawHostApplyResult {
        guard let adapter = adapters[host] else {
            throw PawHostPluginError.incompatible(.installer, "未找到宿主适配器 \(host)")
        }
        let lock = try PawHostFileLock.acquire(lockFile: store.lockURL(host: host, profile: profile))
        defer { lock.release() }

        let profiles = adapter.inspectProfiles()
        let current = profiles.first(where: { $0.name == profile })?
            .plugins.first(where: { $0.pluginId == pluginId })
        let cachedList = store.cachedVersions(host: host, pluginId: pluginId)
        let target: PawCachedHostVersion?
        if let targetVersion {
            target = cachedList.first(where: { $0.version == targetVersion })
        } else if let currentVer = current?.version {
            target = cachedList.first(where: { $0.version != currentVer })
        } else {
            target = cachedList.first
        }
        guard let target else {
            throw PawHostPluginError.applyFailed("本地不可变缓存中没有可回滚的历史版本")
        }

        try adapter.applyVersionDirectory(target.payloadDirectory, manifest: target.manifest, profile: profile)
        let ok = adapter.verifyInstalled(manifest: target.manifest, profile: profile,
                                         expectedPayloadDir: target.payloadDirectory)
        guard ok else {
            throw PawHostPluginError.applyFailed("回滚至 v\(target.version) 后核验失败")
        }
        let cred = try credentials.issue(
            pluginId: target.manifest.id,
            host: host,
            profile: profile,
            capabilities: target.manifest.bridgeCapabilities,
            allowedEvents: target.manifest.bridgePermissions.events,
            allowAsk: target.manifest.bridgePermissions.ask,
            allowSession: target.manifest.bridgePermissions.session,
            allowMcp: target.manifest.bridgePermissions.mcp,
            rateLimitPerMinute: target.manifest.bridgePermissions.rateLimitPerMinute ?? 60
        )
        return PawHostApplyResult(
            applied: true, verified: true, rolledBack: true,
            pendingRestart: !(target.manifest.hostEntry.supportsRestartless ?? false),
            installedVersionDir: target.payloadDirectory,
            instanceCredential: cred,
            message: "已从本地缓存回滚至 v\(target.version)。"
        )
    }

    /// Reconciles interrupted operations recorded in recovery journals on startup / refresh.
    @discardableResult
    func recoverPendingJournals(host: String? = nil) -> Int {
        var recovered = 0
        for var rec in store.journal.pendingRecords(host: host) {
            guard let adapter = adapters[rec.host] else { continue }
            guard let lock = try? PawHostFileLock.acquire(lockFile: store.lockURL(host: rec.host, profile: rec.profile),
                                                          nonBlocking: true) else { continue }
            defer { lock.release() }
            if let toDirStr = rec.toVersionDir,
               let manifestData = try? Data(contentsOf: URL(fileURLWithPath: toDirStr).deletingLastPathComponent().appendingPathComponent("manifest.json")),
               let manifest = try? JSONDecoder().decode(PawHostManifest.self, from: manifestData),
               adapter.verifyInstalled(manifest: manifest, profile: rec.profile,
                                       expectedPayloadDir: URL(fileURLWithPath: toDirStr, isDirectory: true)) {
                rec.phase = .verified
                rec.updatedAt = Date()
                try? store.journal.write(rec)
                store.journal.clear(host: rec.host, profile: rec.profile, pluginId: rec.pluginId)
                recovered += 1
            } else {
                _ = attemptRollback(adapter: adapter, record: &rec)
                recovered += 1
            }
        }
        return recovered
    }

    func remove(host: String, pluginId: String, hostPackageName: String, profile: String,
                cleanPersistentData: Bool = false, persistentPaths: [String] = []) throws {
        guard let adapter = adapters[host] else {
            throw PawHostPluginError.incompatible(.installer, "未找到宿主适配器 \(host)")
        }
        let lock = try PawHostFileLock.acquire(lockFile: store.lockURL(host: host, profile: profile))
        defer { lock.release() }
        try adapter.removePlugin(hostPackageName: hostPackageName, profile: profile,
                                 cleanPersistentData: cleanPersistentData,
                                 persistentPaths: persistentPaths)
        credentials.revokeAll(host: host, pluginId: pluginId, profile: profile)
    }

    private func attemptRollback(adapter: any PawHostAdapter, record: inout PawHostRecoveryRecord) -> Bool {
        if let prevPath = record.fromVersionDir {
            let prevPayload = URL(fileURLWithPath: prevPath, isDirectory: true)
            let manifestURL = prevPayload.deletingLastPathComponent().appendingPathComponent("manifest.json")
            if FileManager.default.fileExists(atPath: prevPayload.path),
               let data = try? Data(contentsOf: manifestURL),
               let prevManifest = try? JSONDecoder().decode(PawHostManifest.self, from: data) {
                do {
                    try adapter.applyVersionDirectory(prevPayload, manifest: prevManifest, profile: record.profile)
                    if adapter.verifyInstalled(manifest: prevManifest, profile: record.profile,
                                               expectedPayloadDir: prevPayload) {
                        record.phase = .rolledBack
                        record.updatedAt = Date()
                        record.note = "rolled back to \(prevManifest.version)"
                        try? store.journal.write(record)
                        store.journal.clear(host: record.host, profile: record.profile, pluginId: record.pluginId)
                        return true
                    }
                } catch {}
            }
        } else {
            // Fresh install failed: clean up partial binding cleanly.
            try? adapter.removePlugin(hostPackageName: record.hostPackageName, profile: record.profile,
                                      cleanPersistentData: false, persistentPaths: [])
            record.phase = .rolledBack
            record.updatedAt = Date()
            try? store.journal.write(record)
            store.journal.clear(host: record.host, profile: record.profile, pluginId: record.pluginId)
            return true
        }
        return false
    }
}
