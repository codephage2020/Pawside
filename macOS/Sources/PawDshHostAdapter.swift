import Darwin
import Foundation

/// Production host adapter for DeepSeek Harness (`dsh`).
/// Reads real profile state directly from `DSH_HOME/profiles/`, handles both
/// `managed` CLI profiles (`web`, `acp`, custom) and `handoff` profiles (`desktop`),
/// binds profiles to immutable version directories, and verifies installation state.
struct PawDshHostAdapter: PawHostAdapter {
    let hostId = "dsh"
    let adapterVersion = 1
    let displayName = "DeepSeek Harness (dsh)"

    let dshHome: URL
    let dshExecutable: URL?
    let commandTimeout: TimeInterval
    /// Optional dry-run verification flag (invokes `dsh --profile <p> --dump-config` when true).
    let runConfigDumpProbe: Bool

    init(dshHome: URL = PawDshSetup.defaultHome(),
         dshExecutable: URL? = nil,
         commandTimeout: TimeInterval = 120,
         runConfigDumpProbe: Bool = false) {
        self.dshHome = dshHome
        self.dshExecutable = dshExecutable
        self.commandTimeout = commandTimeout
        self.runConfigDumpProbe = runConfigDumpProbe
    }

    var profilesDirectory: URL {
        dshHome.appendingPathComponent("profiles", isDirectory: true)
    }

    func inspectProfiles() -> [PawHostProfile] {
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: profilesDirectory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        return entries.compactMap { entry -> PawHostProfile? in
            guard (try? entry.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else { return nil }
            let name = entry.lastPathComponent
            guard PawDshSetup.isValidProfileName(name) else { return nil }
            let mode: PawHostProfileMode = (name == "desktop") ? .handoff : .managed
            return PawHostProfile(host: hostId, name: name, mode: mode, plugins: inspectProfilePlugins(in: entry, profile: name))
        }.sorted { lhs, rhs in
            if lhs.mode != rhs.mode { return lhs.mode == .managed }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    func validateNativeCompatibility(for verified: PawVerifiedHostPackage, profile: String) -> (ok: Bool, reason: String?) {
        guard verified.manifest.host == hostId else {
            return (false, "插件宿主类型不是 dsh")
        }
        guard PawDshSetup.isValidProfileName(profile) else {
            return (false, "无效的 dsh profile 名称")
        }
        guard let pkgData = verified.payloadFiles["package.json"],
              let root = try? JSONSerialization.jsonObject(with: pkgData) as? [String: Any],
              root["name"] as? String == verified.manifest.hostEntry.packageName,
              root["version"] as? String == verified.manifest.version else {
            return (false, "dsh payload/package.json 身份或版本与清单不匹配")
        }
        return (true, nil)
    }

    func applyVersionDirectory(_ payloadDir: URL, manifest: PawHostManifest, profile: String) throws {
        guard PawDshSetup.isValidProfileName(profile) else {
            throw PawHostPluginError.applyFailed("无效的 profile 名称")
        }
        guard profile != "desktop" else {
            throw PawHostPluginError.handoffProfileRequired(profile)
        }
        guard let dsh = dshExecutable else {
            throw PawHostPluginError.incompatible(.host, "未配置或未找到 dsh 命令行工具")
        }
        let outcome = runDsh(dsh, ["plugin", "--profile", profile, "add", "link:\(payloadDir.path)"])
        if case .failure(let detail) = outcome {
            throw PawHostPluginError.applyFailed(detail)
        }
    }

    func verifyInstalled(manifest: PawHostManifest, profile: String, expectedPayloadDir: URL) -> Bool {
        let dir = profilesDirectory.appendingPathComponent(profile, isDirectory: true)
        let plugins = inspectProfilePlugins(in: dir, profile: profile)
        guard let match = plugins.first(where: { $0.hostPackageName == manifest.hostEntry.packageName }),
              match.enabled, match.issue == nil,
              let actualPath = match.versionDir else {
            return false
        }
        let lhs = URL(fileURLWithPath: actualPath).standardizedFileURL.resolvingSymlinksInPath().path
        let rhs = expectedPayloadDir.standardizedFileURL.resolvingSymlinksInPath().path
        guard lhs == rhs else { return false }

        if runConfigDumpProbe, let dsh = dshExecutable {
            if case .failure = runDsh(dsh, ["--profile", profile, "--dump-config"]) {
                return false
            }
        }
        return true
    }

    func setEnabled(_ enabled: Bool, hostPackageName: String, profile: String) throws {
        guard PawDshSetup.isValidProfileName(profile), profile != "desktop" else {
            throw PawHostPluginError.handoffProfileRequired(profile)
        }
        let file = profilesDirectory.appendingPathComponent(profile, isDirectory: true)
            .appendingPathComponent("package.json")
        guard let data = try? Data(contentsOf: file),
              var root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw PawHostPluginError.ioFailed("无法读取 profile \(profile) 的 package.json")
        }
        var dsh = root["dsh"] as? [String: Any] ?? [:]
        var prof = dsh["profile"] as? [String: Any] ?? [:]
        var bundles = prof["bundles"] as? [String] ?? []
        if enabled {
            if !bundles.contains(hostPackageName) { bundles.append(hostPackageName) }
        } else {
            bundles.removeAll { $0 == hostPackageName }
        }
        prof["bundles"] = bundles
        dsh["profile"] = prof
        root["dsh"] = dsh
        let encoded = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try encoded.write(to: file, options: .atomic)
    }

    func removePlugin(hostPackageName: String, profile: String,
                      cleanPersistentData: Bool, persistentPaths: [String]) throws {
        guard PawDshSetup.isValidProfileName(profile) else {
            throw PawHostPluginError.applyFailed("无效的 profile 名称")
        }
        guard profile != "desktop" else {
            throw PawHostPluginError.handoffProfileRequired(profile)
        }
        guard let dsh = dshExecutable else {
            throw PawHostPluginError.incompatible(.host, "未配置或未找到 dsh 命令行工具")
        }
        let outcome = runDsh(dsh, ["plugin", "--profile", profile, "remove", hostPackageName])
        if case .failure(let detail) = outcome {
            throw PawHostPluginError.applyFailed(detail)
        }
        if cleanPersistentData {
            let profileDir = profilesDirectory.appendingPathComponent(profile, isDirectory: true)
            let basePath = profileDir.standardizedFileURL.resolvingSymlinksInPath().path
            for rel in persistentPaths where PawHostValidator.validSafeRelPath(rel) {
                let candidate = profileDir.appendingPathComponent(rel).standardizedFileURL
                let resolved = candidate.resolvingSymlinksInPath().path
                guard resolved.hasPrefix(basePath + "/") else { continue }
                try? FileManager.default.removeItem(at: candidate)
            }
        }
    }

    // MARK: - Profile Inspection

    private func inspectProfilePlugins(in directory: URL, profile: String) -> [PawHostInstalledPlugin] {
        let pkgFile = directory.appendingPathComponent("package.json")
        guard let data = try? Data(contentsOf: pkgFile),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return []
        }
        let deps = root["dependencies"] as? [String: String] ?? [:]
        let bundles = ((root["dsh"] as? [String: Any])?["profile"] as? [String: Any])?["bundles"] as? [String] ?? []
        let allNames = Set(deps.keys).union(bundles)

        return allNames.sorted().map { pkgName -> PawHostInstalledPlugin in
            let spec = deps[pkgName]
            let listed = bundles.contains(pkgName)
            guard let spec else {
                return PawHostInstalledPlugin(
                    host: hostId, profile: profile, pluginId: nil, hostPackageName: pkgName,
                    version: nil, versionDir: nil, enabled: false, pendingRestart: false,
                    externallyManaged: true, issue: "missingDependency"
                )
            }
            if let target = resolveLocalTarget(spec, relativeTo: directory) {
                let exists = FileManager.default.fileExists(atPath: target.appendingPathComponent("package.json").path)
                let meta = readTargetMetadata(target)
                return PawHostInstalledPlugin(
                    host: hostId,
                    profile: profile,
                    pluginId: meta.pluginId,
                    hostPackageName: pkgName,
                    version: meta.version,
                    versionDir: target.path,
                    enabled: listed && exists,
                    pendingRestart: false,
                    externallyManaged: meta.pluginId == nil,
                    issue: exists ? nil : "brokenLink"
                )
            }
            return PawHostInstalledPlugin(
                host: hostId, profile: profile, pluginId: nil, hostPackageName: pkgName,
                version: spec, versionDir: nil, enabled: listed, pendingRestart: false,
                externallyManaged: true, issue: nil
            )
        }
    }

    private func resolveLocalTarget(_ spec: String, relativeTo base: URL) -> URL? {
        guard spec.hasPrefix("link:") || spec.hasPrefix("file:") else { return nil }
        let raw = String(spec.dropFirst(5))
        guard !raw.isEmpty else { return nil }
        let expanded = (raw as NSString).expandingTildeInPath
        return URL(fileURLWithPath: expanded, relativeTo: base).standardizedFileURL
    }

    private func readTargetMetadata(_ payloadDir: URL) -> (pluginId: String?, version: String?) {
        var ver: String?
        if let data = try? Data(contentsOf: payloadDir.appendingPathComponent("package.json")),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            ver = obj["version"] as? String
        }
        let manifestURL = payloadDir.deletingLastPathComponent().appendingPathComponent("manifest.json")
        if let mData = try? Data(contentsOf: manifestURL),
           let manifest = try? JSONDecoder().decode(PawHostManifest.self, from: mData) {
            return (manifest.id, manifest.version)
        }
        return (nil, ver)
    }

    // MARK: - Subprocess Execution (no shell)

    private enum RunResult {
        case ok
        case failure(String)
    }

    private func runDsh(_ executable: URL, _ arguments: [String]) -> RunResult {
        let fm = FileManager.default
        guard executable.lastPathComponent == "dsh",
              fm.isExecutableFile(atPath: executable.path),
              (try? executable.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory != true else {
            return .failure("找不到可执行的 dsh 工具")
        }
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        var env = ProcessInfo.processInfo.environment
        var paths = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"]
        let binDir = executable.deletingLastPathComponent().path
        if !binDir.contains(":") { paths.insert(binDir, at: 0) }
        if let existing = env["PATH"] {
            for p in existing.split(separator: ":").map(String.init) where !p.isEmpty && !paths.contains(p) {
                paths.append(p)
            }
        }
        env["PATH"] = paths.joined(separator: ":")
        env["DSH_HOME"] = dshHome.path
        process.environment = env
        process.standardInput = FileHandle.nullDevice

        let out = Pipe()
        let err = Pipe()
        process.standardOutput = out
        process.standardError = err
        do {
            try process.run()
        } catch {
            return .failure("无法启动 dsh：\(error.localizedDescription)")
        }
        let deadline = ProcessInfo.processInfo.systemUptime + max(0.5, commandTimeout)
        while process.isRunning {
            if ProcessInfo.processInfo.systemUptime >= deadline {
                process.terminate()
                process.waitUntilExit()
                return .failure("dsh 命令执行超时")
            }
            Thread.sleep(forTimeInterval: 0.02)
        }
        process.waitUntilExit()
        let errData = err.fileHandleForReading.readDataToEndOfFile()
        let outData = out.fileHandleForReading.readDataToEndOfFile()
        guard process.terminationStatus == 0 else {
            let text = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let fallback = String(data: outData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return .failure((text?.isEmpty == false ? text! : fallback) ?? "exit \(process.terminationStatus)")
        }
        return .ok
    }
}
