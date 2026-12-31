import CryptoKit
import Foundation

/// Owns pawside-dsh outside the app bundle so plugin releases can update in
/// place without rebuilding Pawside. Every profile links to this directory.
struct PawDshPluginStore: Sendable {
    struct Update: Equatable, Sendable {
        let version: String
        let url: URL
        let sha256: String
        let size: Int
    }

    enum Failure: Error, Equatable, Sendable {
        case missingBundledPlugin
        case invalidManifest
        case incompatible(String)
        case invalidDownloadURL
        case network
        case responseTooLarge
        case checksumMismatch
        case invalidArchive
        case invalidPackage
        case installFailed
    }

    typealias Downloader = @Sendable (_ url: URL, _ limit: Int) async throws -> Data

    static let latestURL = URL(string:
        "https://github.com/codephage2020/Pawside/releases/download/pawside-dsh-latest/latest.json")!
    static let supportedAPIVersion = 1
    static let supportedCompat = "1"
    static let files = ["package.json", "cordis.patch.yml", "index.js", "README.md"]

    let installDir: URL
    let bundledDir: URL?
    let pawBin: String
    let download: Downloader

    init(installDir: URL, bundledDir: URL?, pawBin: String, download: @escaping Downloader = PawDshPluginStore.fetch) {
        self.installDir = installDir
        self.bundledDir = bundledDir
        self.pawBin = pawBin
        self.download = download
    }

    func installedVersion() -> String? {
        guard Self.validPlugin(installDir),
              let data = try? Data(contentsOf: installDir.appendingPathComponent("package.json")),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              root["name"] as? String == "pawside-dsh",
              let version = root["version"] as? String,
              Self.versionParts(version) != nil else { return nil }
        return version
    }

    func prepare() throws -> URL {
        if installedVersion() != nil { return installDir }
        guard let bundledDir, Self.validPlugin(bundledDir) else { throw Failure.missingBundledPlugin }
        do {
            try seed(from: bundledDir)
        } catch let failure as Failure {
            throw failure
        } catch {
            throw Failure.installFailed
        }
        return installDir
    }

    func checkForUpdate() async throws -> Update? {
        if installedVersion() == nil { _ = try prepare() }
        let data: Data
        do {
            data = try await download(Self.latestURL, 64 * 1024)
        } catch let failure as Failure {
            throw failure
        } catch {
            throw Failure.network
        }
        let manifest: Manifest
        do {
            manifest = try JSONDecoder().decode(Manifest.self, from: data)
        } catch {
            throw Failure.invalidManifest
        }
        guard manifest.apiVersion == Self.supportedAPIVersion, manifest.name == "pawside-dsh",
              Self.versionParts(manifest.version) != nil,
              manifest.sha256.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil,
              manifest.size > 0, manifest.size <= 8 * 1024 * 1024 else {
            throw Failure.invalidManifest
        }
        guard manifest.compat == Self.supportedCompat else { throw Failure.incompatible(manifest.compat) }
        guard Self.validPackageURL(manifest.url, version: manifest.version) else {
            throw Failure.invalidDownloadURL
        }
        guard let current = installedVersion(), Self.isVersion(manifest.version, newerThan: current) else {
            return nil
        }
        return Update(version: manifest.version, url: manifest.url, sha256: manifest.sha256, size: manifest.size)
    }

    func install(_ update: Update) async throws {
        guard Self.validPackageURL(update.url, version: update.version),
              update.sha256.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil,
              update.size > 0, update.size <= 8 * 1024 * 1024,
              let current = installedVersion(), Self.isVersion(update.version, newerThan: current) else {
            throw Failure.invalidManifest
        }
        let data: Data
        do {
            data = try await download(update.url, update.size)
        } catch let failure as Failure {
            throw failure
        } catch {
            throw Failure.network
        }
        guard data.count == update.size, Self.sha256(data) == update.sha256 else {
            throw Failure.checksumMismatch
        }

        let fileManager = FileManager.default
        let parent = installDir.deletingLastPathComponent()
        try? fileManager.createDirectory(at: parent, withIntermediateDirectories: true)
        let stage = parent.appendingPathComponent(".pawside-dsh-stage-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: stage, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: stage) }

        let archive = stage.appendingPathComponent("pawside-dsh.tgz")
        do {
            try data.write(to: archive, options: .atomic)
            try Self.extract(archive, to: stage)
        } catch {
            throw Failure.invalidArchive
        }
        let extracted = stage.appendingPathComponent("pawside-dsh", isDirectory: true)
        guard Self.validPlugin(extracted),
              let package = try? Data(contentsOf: extracted.appendingPathComponent("package.json")),
              let root = try? JSONSerialization.jsonObject(with: package) as? [String: Any],
              root["version"] as? String == update.version else {
            throw Failure.invalidPackage
        }
        do {
            try Self.rewritePatch(in: extracted, pawBin: pawBin)
            try atomicReplace(with: extracted)
        } catch let failure as Failure {
            throw failure
        } catch {
            throw Failure.installFailed
        }
        guard installedVersion() == update.version else { throw Failure.installFailed }
    }

    static func validPlugin(_ directory: URL) -> Bool {
        let fileManager = FileManager.default
        return files.allSatisfy { name in
            let path = directory.appendingPathComponent(name).path
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: path, isDirectory: &isDirectory), !isDirectory.boolValue,
                  let attributes = try? fileManager.attributesOfItem(atPath: path),
                  attributes[.type] as? FileAttributeType == .typeRegular else { return false }
            return true
        }
    }

    private struct Manifest: Decodable {
        let apiVersion: Int
        let name: String
        let version: String
        let compat: String
        let url: URL
        let sha256: String
        let size: Int
    }

    private func seed(from bundled: URL) throws {
        let fileManager = FileManager.default
        let parent = installDir.deletingLastPathComponent()
        try? fileManager.createDirectory(at: parent, withIntermediateDirectories: true)
        let stage = parent.appendingPathComponent(".pawside-dsh-seed-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: stage, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: stage) }
        let copy = stage.appendingPathComponent("pawside-dsh", isDirectory: true)
        try fileManager.createDirectory(at: copy, withIntermediateDirectories: true)
        for name in Self.files {
            try fileManager.copyItem(at: bundled.appendingPathComponent(name),
                                     to: copy.appendingPathComponent(name))
        }
        try Self.rewritePatch(in: copy, pawBin: pawBin)
        guard Self.validPlugin(copy) else { throw Failure.missingBundledPlugin }
        try atomicReplace(with: copy)
    }

    private func atomicReplace(with newDirectory: URL) throws {
        let fileManager = FileManager.default
        let parent = installDir.deletingLastPathComponent()
        let backup = parent.appendingPathComponent(".pawside-dsh-backup-\(UUID().uuidString)", isDirectory: true)
        let existed = fileManager.fileExists(atPath: installDir.path)
        do {
            if existed { try fileManager.moveItem(at: installDir, to: backup) }
            do {
                try fileManager.moveItem(at: newDirectory, to: installDir)
            } catch {
                if existed { try? fileManager.moveItem(at: backup, to: installDir) }
                throw error
            }
        } catch {
            throw Failure.installFailed
        }
        if existed { try? fileManager.removeItem(at: backup) }
    }

    private static func rewritePatch(in directory: URL, pawBin: String) throws {
        let patch = directory.appendingPathComponent("cordis.patch.yml")
        guard let text = try? String(contentsOf: patch, encoding: .utf8), text.contains("serverName: pawside") else {
            throw Failure.invalidPackage
        }
        let pattern = try NSRegularExpression(pattern: "(?m)^(\\s*command:\\s*).+$")
        let ns = text as NSString
        let matches = pattern.matches(in: text, range: NSRange(location: 0, length: ns.length))
        guard matches.count == 1 else { throw Failure.invalidPackage }
        let quotedData = try JSONSerialization.data(withJSONObject: [pawBin], options: [.withoutEscapingSlashes])
        guard let array = String(data: quotedData, encoding: .utf8), array.hasPrefix("[\""), array.hasSuffix("\"]") else {
            throw Failure.invalidPackage
        }
        let quoted = String(array.dropFirst().dropLast())
        let match = matches[0]
        let prefix = ns.substring(with: match.range(at: 1))
        let updated = NSMutableString(string: text)
        updated.replaceCharacters(in: match.range, with: prefix + quoted)
        guard validRewrittenPatch(updated as String, pawBin: pawBin) else { throw Failure.invalidPackage }
        do {
            try (updated as String).write(to: patch, atomically: true, encoding: .utf8)
        } catch {
            throw Failure.installFailed
        }
    }

    private static func validRewrittenPatch(_ text: String, pawBin: String) -> Bool {
        guard let pattern = try? NSRegularExpression(pattern: "(?m)^\\s*command:\\s*(.+?)\\s*$") else { return false }
        let ns = text as NSString
        let matches = pattern.matches(in: text, range: NSRange(location: 0, length: ns.length))
        guard matches.count == 1 else { return false }
        let raw = ns.substring(with: matches[0].range(at: 1))
        guard let data = ("[" + raw + "]").data(using: .utf8),
              let values = try? JSONSerialization.jsonObject(with: data) as? [String] else { return false }
        return values == [pawBin]
    }

    private static func extract(_ archive: URL, to destination: URL) throws {
        let expected = files.map { "pawside-dsh/\($0)" }
        let names = try tar(["-tzf", archive.path]).split(separator: "\n").map(String.init)
        let contents = names.filter { $0 != "pawside-dsh/" }
        guard contents.count == expected.count, Set(contents) == Set(expected) else { throw Failure.invalidArchive }
        let verbose = try tar(["-tvzf", archive.path]).split(separator: "\n").map(String.init)
        guard verbose.count == names.count, zip(names, verbose).allSatisfy({ name, line in
            name == "pawside-dsh/" ? line.hasPrefix("d") : line.hasPrefix("-")
        }) else {
            throw Failure.invalidArchive
        }
        _ = try tar(["-xzf", archive.path, "-C", destination.path])
        guard validPlugin(destination.appendingPathComponent("pawside-dsh", isDirectory: true)) else {
            throw Failure.invalidArchive
        }
    }

    private static func tar(_ arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        environment["LC_ALL"] = "C"
        process.environment = environment
        let output = Pipe()
        let errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        do {
            try process.run()
        } catch {
            throw Failure.invalidArchive
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        _ = errors.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0, let text = String(data: data, encoding: .utf8) else {
            throw Failure.invalidArchive
        }
        return text
    }

    private static func validPackageURL(_ url: URL, version: String) -> Bool {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme == "https", parts.host == "github.com", parts.user == nil, parts.password == nil,
              parts.port == nil, parts.query == nil, parts.fragment == nil else { return false }
        let expectedPath = "/codephage2020/Pawside/releases/download/pawside-dsh-v\(version)/pawside-dsh-\(version).tgz"
        return url.path == expectedPath
    }

    private static func versionParts(_ version: String) -> [Int]? {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) else { return nil }
        let numbers = parts.compactMap { Int($0) }
        return numbers.count == 3 ? numbers : nil
    }

    private static func isVersion(_ candidate: String, newerThan current: String) -> Bool {
        guard let left = versionParts(candidate), let right = versionParts(current) else { return false }
        for index in 0..<3 where left[index] != right[index] {
            return left[index] > right[index]
        }
        return false
    }

    private static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    @Sendable private static func fetch(_ url: URL, limit: Int) async throws -> Data {
        var current = url
        for _ in 0..<6 {
            guard allowedFetchURL(current) else { throw Failure.invalidDownloadURL }
            let config = URLSessionConfiguration.ephemeral
            config.urlCache = nil
            config.httpShouldSetCookies = false
            config.httpCookieStorage = nil
            config.urlCredentialStorage = nil
            config.requestCachePolicy = .reloadIgnoringLocalCacheData
            config.timeoutIntervalForRequest = 20
            config.timeoutIntervalForResource = 60
            let session = URLSession(configuration: config)
            defer { session.invalidateAndCancel() }
            var request = URLRequest(url: current)
            request.setValue("Pawside-Dsh-Plugin/1", forHTTPHeaderField: "User-Agent")
            request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
            let data: Data
            let response: URLResponse
            do {
                (data, response) = try await session.data(for: request, delegate: PawDshNoRedirect())
            } catch {
                throw Failure.network
            }
            guard let http = response as? HTTPURLResponse else { throw Failure.network }
            if (300...399).contains(http.statusCode) {
                guard let location = http.value(forHTTPHeaderField: "Location"),
                      let next = URL(string: location, relativeTo: current)?.absoluteURL,
                      allowedFetchURL(next) else { throw Failure.invalidDownloadURL }
                current = next
                continue
            }
            guard http.statusCode == 200 else { throw Failure.network }
            guard data.count <= limit else { throw Failure.responseTooLarge }
            return data
        }
        throw Failure.network
    }

    private static func allowedFetchURL(_ url: URL) -> Bool {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme == "https", parts.user == nil, parts.password == nil else { return false }
        if url.host == "github.com" {
            return url.path.hasPrefix("/codephage2020/Pawside/releases/download/")
        }
        return url.host?.hasSuffix(".githubusercontent.com") == true
    }
}

private final class PawDshNoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
