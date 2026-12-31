import Foundation
import Darwin

/// Inspects DeepSeek Harness profiles and installs the bundled pawside-dsh
/// plugin only after an explicit user action. Commands run without a shell.
struct PawDshSetup: Sendable {
    enum ProfileIssue: Equatable, Sendable {
        case missingDependency
        case brokenLink
    }

    enum ProfileState: Equatable, Sendable {
        case absent
        case enabled(String?)
        case disabled
        case broken(ProfileIssue)
        case invalid
    }

    struct Profile: Identifiable, Equatable, Sendable {
        let name: String
        let state: ProfileState

        var id: String { name }
        var isDesktop: Bool { name == "desktop" }
        var isEnabled: Bool {
            if case .enabled = state { return true }
            return false
        }
    }

    enum Failure: Equatable, Sendable {
        case missingPlugin
        case missingTool
        case invalidProfile
        case desktopManaged
        case timedOut
        case verificationFailed
        case command(String)
    }

    enum Outcome: Equatable, Sendable {
        case success
        case failure(Failure)

        var ok: Bool { self == .success }
    }

    let pluginDir: URL?
    let dshHome: URL
    let commandTimeout: TimeInterval

    init(pluginDir: URL?, dshHome: URL? = nil, commandTimeout: TimeInterval = 120) {
        self.pluginDir = pluginDir
        self.dshHome = dshHome ?? Self.defaultHome()
        self.commandTimeout = commandTimeout
    }

    static func defaultHome(environment: [String: String] = ProcessInfo.processInfo.environment,
                            home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        if let custom = environment["DSH_HOME"], custom.hasPrefix("/") {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        return home.appendingPathComponent(".dsh", isDirectory: true)
    }

    static func bundledPlugin(resourceURL: URL? = Bundle.main.resourceURL) -> URL? {
        guard let root = resourceURL else { return nil }
        let dir = root.appendingPathComponent("Integrations/dsh/pawside-dsh", isDirectory: true)
        return validPlugin(dir) ? dir : nil
    }

    static func validPlugin(_ directory: URL) -> Bool {
        ["package.json", "cordis.patch.yml", "index.js"].allSatisfy {
            FileManager.default.fileExists(atPath: directory.appendingPathComponent($0).path)
        }
    }

    static func isValidProfileName(_ name: String) -> Bool {
        guard !name.isEmpty, name.utf8.count <= 128,
              name == name.trimmingCharacters(in: .whitespacesAndNewlines),
              name != ".", name != "..", !name.hasPrefix("-"),
              name != "node_modules",
              !name.contains("/"), !name.contains("\\"), !name.contains("\0") else { return false }
        return !name.unicodeScalars.contains {
            CharacterSet.controlCharacters.contains($0)
        }
    }

    var profilesDirectory: URL {
        dshHome.appendingPathComponent("profiles", isDirectory: true)
    }

    func profiles() -> [Profile] {
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: profilesDirectory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }
        return entries.compactMap { entry -> Profile? in
            guard (try? entry.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else { return nil }
            let name = entry.lastPathComponent
            guard Self.isValidProfileName(name) else { return nil }
            return inspect(directory: entry, name: name)
        }.sorted { lhs, rhs in
            if lhs.isDesktop != rhs.isDesktop { return !lhs.isDesktop }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    func install(profile: String, using dsh: URL) -> Outcome {
        guard Self.isValidProfileName(profile) else { return .failure(.invalidProfile) }
        guard profile != "desktop" else { return .failure(.desktopManaged) }
        guard let pluginDir, Self.validPlugin(pluginDir) else { return .failure(.missingPlugin) }
        let outcome = run(dsh, ["plugin", "--profile", profile, "add", "link:\(pluginDir.path)"])
        guard outcome.ok else { return outcome }
        return verify(profile: profile, uses: pluginDir, enabled: true)
    }

    func remove(profile: String, using dsh: URL) -> Outcome {
        guard Self.isValidProfileName(profile) else { return .failure(.invalidProfile) }
        guard profile != "desktop" else { return .failure(.desktopManaged) }
        let outcome = run(dsh, ["plugin", "--profile", profile, "remove", "pawside-dsh"])
        guard outcome.ok else { return outcome }
        return verify(profile: profile, uses: nil, enabled: false)
    }

    // dsh reports "Already up to date" when an existing dependency is added
    // again without restoring a missing bundle entry, so repair removes first.
    func repair(profile: String, using dsh: URL) -> Outcome {
        guard Self.isValidProfileName(profile) else { return .failure(.invalidProfile) }
        guard profile != "desktop" else { return .failure(.desktopManaged) }
        guard let pluginDir, Self.validPlugin(pluginDir) else { return .failure(.missingPlugin) }
        let current = inspect(directory: profileDirectory(profile), name: profile)
        switch current.state {
        case .absent, .broken(.missingDependency):
            return install(profile: profile, using: dsh)
        default:
            break
        }
        let removed = remove(profile: profile, using: dsh)
        guard removed.ok else { return removed }
        return install(profile: profile, using: dsh)
    }

    func linksToBundledPlugin(_ profile: Profile) -> Bool {
        guard let pluginDir,
              case .enabled(let spec?) = profile.state,
              let target = Self.linkTarget(spec, relativeTo: profileDirectory(profile.name)) else { return false }
        return Self.sameLocation(target, pluginDir)
    }

    private func inspect(directory: URL, name: String) -> Profile {
        let file = directory.appendingPathComponent("package.json")
        guard let data = try? Data(contentsOf: file) else {
            return Profile(name: name, state: .absent)
        }
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return Profile(name: name, state: .invalid)
        }
        let spec = (root["dependencies"] as? [String: Any])?["pawside-dsh"] as? String
        let bundles = ((root["dsh"] as? [String: Any])?["profile"] as? [String: Any])?["bundles"] as? [String] ?? []
        let listed = bundles.contains("pawside-dsh")
        guard let spec else {
            return Profile(name: name, state: listed ? .broken(.missingDependency) : .absent)
        }
        if let target = Self.dependencyTarget(spec, relativeTo: directory) {
            guard Self.validPlugin(target) else {
                return Profile(name: name, state: .broken(.brokenLink))
            }
        }
        return Profile(name: name, state: listed ? .enabled(spec) : .disabled)
    }

    private func profileDirectory(_ name: String) -> URL {
        profilesDirectory.appendingPathComponent(name, isDirectory: true)
    }

    private func verify(profile: String, uses pluginDir: URL?, enabled: Bool) -> Outcome {
        let current = inspect(directory: profileDirectory(profile), name: profile)
        if !enabled {
            if case .absent = current.state { return .success }
            return .failure(.verificationFailed)
        }
        guard let pluginDir,
              case .enabled(let spec?) = current.state,
              let target = Self.linkTarget(spec, relativeTo: profileDirectory(profile)),
              Self.sameLocation(target, pluginDir) else {
            return .failure(.verificationFailed)
        }
        return .success
    }

    private static func dependencyTarget(_ spec: String, relativeTo base: URL) -> URL? {
        guard spec.hasPrefix("link:") || spec.hasPrefix("file:") else { return nil }
        let path = String(spec.dropFirst(5))
        guard !path.isEmpty else { return nil }
        let expanded = (path as NSString).expandingTildeInPath
        return URL(fileURLWithPath: expanded, relativeTo: base).standardizedFileURL
    }

    private static func linkTarget(_ spec: String, relativeTo base: URL) -> URL? {
        guard spec.hasPrefix("link:") else { return nil }
        return dependencyTarget(spec, relativeTo: base)
    }

    private static func sameLocation(_ lhs: URL, _ rhs: URL) -> Bool {
        let left = lhs.standardizedFileURL.resolvingSymlinksInPath()
        let right = rhs.standardizedFileURL.resolvingSymlinksInPath()
        return left.path == right.path
    }

    private func run(_ dsh: URL, _ arguments: [String]) -> Outcome {
        let fileManager = FileManager.default
        guard dsh.lastPathComponent == "dsh",
              fileManager.isExecutableFile(atPath: dsh.path),
              (try? dsh.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory != true else {
            return .failure(.missingTool)
        }
        let process = Process()
        process.executableURL = dsh
        process.arguments = arguments

        var environment = ProcessInfo.processInfo.environment
        var paths: [String] = []
        if let bin = Self.launcherBin(dsh) { paths.append(bin) }
        paths += ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        if let home = environment["HOME"] { paths.append(home + "/.local/bin") }
        for entry in (environment["PATH"] ?? "").split(separator: ":").map(String.init)
        where !entry.isEmpty && !paths.contains(entry) {
            paths.append(entry)
        }
        environment["PATH"] = paths.joined(separator: ":")
        environment["DSH_HOME"] = dshHome.path
        process.environment = environment
        process.currentDirectoryURL = URL(fileURLWithPath: environment["HOME"] ?? NSHomeDirectory(), isDirectory: true)
        process.standardInput = FileHandle.nullDevice

        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        for pipe in [stdout, stderr] {
            let fd = pipe.fileHandleForReading.fileDescriptor
            guard fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else {
                return .failure(.command("Could not read dsh output"))
            }
        }

        var output = Data()
        var errors = Data()
        func drain(_ pipe: Pipe, _ data: inout Data) {
            var buffer = [UInt8](repeating: 0, count: 4096)
            for _ in 0..<16 {
                let count = Darwin.read(pipe.fileHandleForReading.fileDescriptor, &buffer, buffer.count)
                guard count > 0 else { return }
                if data.count < 131_072 { data.append(contentsOf: buffer.prefix(count)) }
            }
        }

        do {
            try process.run()
        } catch {
            return .failure(.command("Could not start dsh"))
        }
        let deadline = ProcessInfo.processInfo.systemUptime + max(0.05, commandTimeout)
        var timedOut = false
        while process.isRunning {
            drain(stdout, &output)
            drain(stderr, &errors)
            if ProcessInfo.processInfo.systemUptime >= deadline {
                timedOut = true
                process.terminate()
                break
            }
            Thread.sleep(forTimeInterval: 0.02)
        }
        if timedOut {
            let end = ProcessInfo.processInfo.systemUptime + 0.3
            while process.isRunning && ProcessInfo.processInfo.systemUptime < end {
                drain(stdout, &output)
                drain(stderr, &errors)
                Thread.sleep(forTimeInterval: 0.02)
            }
            if process.isRunning { _ = Darwin.kill(process.processIdentifier, SIGKILL) }
            process.waitUntilExit()
            drain(stdout, &output)
            drain(stderr, &errors)
            return .failure(.timedOut)
        }
        process.waitUntilExit()
        for _ in 0..<10 {
            drain(stdout, &output)
            drain(stderr, &errors)
            Thread.sleep(forTimeInterval: 0.01)
        }
        guard process.terminationStatus == 0 else {
            let detail = Self.lastLine(in: errors) ?? Self.lastLine(in: output) ?? "exit \(process.terminationStatus)"
            return .failure(.command(detail))
        }
        return .success
    }

    private static func lastLine(in data: Data) -> String? {
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        for line in text.components(separatedBy: .newlines).reversed() {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return String(trimmed.prefix(240)) }
        }
        return nil
    }

    // Keep the selected tool's own directory first so its matching interpreter
    // and package manager stay reachable when Pawside launches from Finder.
    private static func launcherBin(_ executable: URL) -> String? {
        let bin = executable.deletingLastPathComponent().path
        var info = stat()
        guard !bin.contains(":"), stat(bin, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
              info.st_uid == geteuid() || info.st_uid == 0, info.st_mode & 0o022 == 0 else { return nil }
        return bin
    }
}
