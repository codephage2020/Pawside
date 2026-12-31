import CryptoKit
import Foundation

@main
enum PawDshPluginStoreCheck {
    static func main() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let rootPath = env["PAW_DSH_STORE_TEST_ROOT"], rootPath.hasSuffix("/isolated"),
              rootPath.contains("/.desktop-build/paw-dsh-store.") else {
            fatalError("Run through tests/paw-dsh-store.sh with an isolated test root")
        }
        let fm = FileManager.default
        let root = URL(fileURLWithPath: rootPath, isDirectory: true)
        let bundled = root.appendingPathComponent("bundled/pawside-dsh", isDirectory: true)
        try makePackage(bundled, version: "1.0.0", marker: "initial")
        let installDir = root.appendingPathComponent("support/dsh/pawside-dsh", isDirectory: true)
        let pawBin = "/tmp/爪爪 Test/paw"

        let baseline = store(root: root, installDir: installDir, bundled: bundled, pawBin: pawBin,
                             manifest: nil, archive: nil)
        let prepared = try baseline.prepare()
        precondition(prepared == installDir)
        precondition(baseline.installedVersion() == "1.0.0")
        precondition(PawDshPluginStore.validPlugin(installDir))
        let seededPatch = try patchText(installDir)
        precondition(seededPatch.contains("\"\(pawBin)\""))
        let profileLink = root.appendingPathComponent("profile-link")
        try fm.createSymbolicLink(at: profileLink, withDestinationURL: installDir)

        let package = root.appendingPathComponent("release/pawside-dsh", isDirectory: true)
        try makePackage(package, version: "1.1.0", marker: "updated")
        let goodArchive = try makeArchive(root: root, package: package, name: "good")
        let manifest110 = manifest(version: "1.1.0", archive: goodArchive)
        let updateStore = store(root: root, installDir: installDir, bundled: bundled, pawBin: pawBin,
                                manifest: data(manifest110), archive: goodArchive)
        let update = try await updateStore.checkForUpdate()
        precondition(update?.version == "1.1.0")
        try await updateStore.install(update!)
        precondition(updateStore.installedVersion() == "1.1.0")
        let linkedVersion = try packageVersion(profileLink)
        precondition(linkedVersion == "1.1.0")
        let updatedPatch = try patchText(installDir)
        precondition(updatedPatch.contains("\"\(pawBin)\""))
        precondition(updatedPatch.contains(pawBin))
        let afterInstall = try await updateStore.checkForUpdate()
        precondition(afterInstall == nil, "Installed version must not be offered again")

        var badManifest = manifest(version: "1.2.0", archive: goodArchive)
        badManifest["sha256"] = String(repeating: "0", count: 64)
        let badHash = store(root: root, installDir: installDir, bundled: bundled, pawBin: pawBin,
                            manifest: data(badManifest), archive: goodArchive)
        let badHashUpdate = try await badHash.checkForUpdate()
        await expect(.checksumMismatch) { try await badHash.install(badHashUpdate!) }
        precondition(badHash.installedVersion() == "1.1.0")

        let corrupt = Data(repeating: 7, count: goodArchive.count)
        var corruptManifest = manifest(version: "1.2.0", archive: corrupt)
        corruptManifest["sha256"] = sha256(corrupt)
        let corruptStore = store(root: root, installDir: installDir, bundled: bundled, pawBin: pawBin,
                                 manifest: data(corruptManifest), archive: corrupt)
        let corruptUpdate = try await corruptStore.checkForUpdate()
        await expect(.invalidArchive) { try await corruptStore.install(corruptUpdate!) }
        precondition(corruptStore.installedVersion() == "1.1.0")

        let extraStage = root.appendingPathComponent("extra-stage", isDirectory: true)
        try fm.createDirectory(at: extraStage, withIntermediateDirectories: true)
        try fm.copyItem(at: package, to: extraStage.appendingPathComponent("pawside-dsh"))
        try Data("extra".utf8).write(to: extraStage.appendingPathComponent("extra"))
        let extraArchive = try tarArchive(root: root, name: "extra",
                                          args: ["pawside-dsh", "extra"], directory: extraStage)
        let extraManifest = manifest(version: "1.2.0", archive: extraArchive)
        let extraStore = store(root: root, installDir: installDir, bundled: bundled, pawBin: pawBin,
                               manifest: data(extraManifest), archive: extraArchive)
        let extraUpdate = try await extraStore.checkForUpdate()
        await expect(.invalidArchive) { try await extraStore.install(extraUpdate!) }
        precondition(extraStore.installedVersion() == "1.1.0")

        let mismatchPackage = root.appendingPathComponent("mismatch/pawside-dsh", isDirectory: true)
        try makePackage(mismatchPackage, version: "1.0.9", marker: "wrong")
        let mismatchArchive = try makeArchive(root: root, package: mismatchPackage, name: "mismatch")
        let mismatchManifest = manifest(version: "1.2.0", archive: mismatchArchive)
        let mismatchStore = store(root: root, installDir: installDir, bundled: bundled, pawBin: pawBin,
                                  manifest: data(mismatchManifest), archive: mismatchArchive)
        let mismatchUpdate = try await mismatchStore.checkForUpdate()
        await expect(.invalidPackage) { try await mismatchStore.install(mismatchUpdate!) }
        precondition(mismatchStore.installedVersion() == "1.1.0")

        var incompatible = manifest(version: "1.2.0", archive: goodArchive)
        incompatible["compat"] = "2"
        let incompatibleStore = store(root: root, installDir: installDir, bundled: bundled, pawBin: pawBin,
                                      manifest: data(incompatible), archive: goodArchive)
        do {
            _ = try await incompatibleStore.checkForUpdate()
            preconditionFailure("Incompatible plugin release was accepted")
        } catch let failure as PawDshPluginStore.Failure {
            precondition(failure == .incompatible("2"))
        }

        var badURL = manifest(version: "1.2.0", archive: goodArchive)
        badURL["url"] = "http://example.com/pawside-dsh-1.2.0.tgz"
        let badURLStore = store(root: root, installDir: installDir, bundled: bundled, pawBin: pawBin,
                                manifest: data(badURL), archive: goodArchive)
        do {
            _ = try await badURLStore.checkForUpdate()
            preconditionFailure("Insecure plugin URL was accepted")
        } catch let failure as PawDshPluginStore.Failure {
            precondition(failure == .invalidDownloadURL)
        }

        print("PawDshPluginStore · seed, update, checksum, archive allowlist, package version, compatibility and rollback OK")
    }

    private static func store(root: URL, installDir: URL, bundled: URL, pawBin: String,
                              manifest: Data?, archive: Data?) -> PawDshPluginStore {
        let manifestURL = PawDshPluginStore.latestURL
        let download: PawDshPluginStore.Downloader = { url, limit in
            let value: Data?
            if url == manifestURL {
                value = manifest
            } else {
                value = archive
            }
            guard let value else { throw PawDshPluginStore.Failure.network }
            guard value.count <= limit else { throw PawDshPluginStore.Failure.responseTooLarge }
            return value
        }
        return PawDshPluginStore(installDir: installDir, bundledDir: bundled, pawBin: pawBin, download: download)
    }

    private static func manifest(version: String, archive: Data) -> [String: Any] {
        [
            "apiVersion": 1,
            "name": "pawside-dsh",
            "version": version,
            "compat": "1",
            "url": "https://github.com/codephage2020/Pawside/releases/download/pawside-dsh-v\(version)/pawside-dsh-\(version).tgz",
            "sha256": sha256(archive),
            "size": archive.count,
        ]
    }

    private static func data(_ object: [String: Any]) -> Data {
        try! JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    }

    private static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func makePackage(_ directory: URL, version: String, marker: String) throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: directory.path) { try fm.removeItem(at: directory) }
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("{\"name\":\"pawside-dsh\",\"version\":\"\(version)\",\"dsh\":{\"bundle\":{\"patch\":\"./cordis.patch.yml\"}}}\n".utf8)
            .write(to: directory.appendingPathComponent("package.json"))
        try Data("export const marker = '\(marker)'\n".utf8)
            .write(to: directory.appendingPathComponent("index.js"))
        try Data("""
        - insert:
            - id: pawside-dsh
              name: './index.js'
            - id: pawside-mcp
              name: '@deepseek-ai/dsh-mcp-client'
              config:
                serverName: pawside
                transport: stdio
                command: /Applications/爪爪.app/Contents/MacOS/paw
                args: [mcp, --source, dsh]
        """.utf8).write(to: directory.appendingPathComponent("cordis.patch.yml"))
        try Data("# pawside-dsh\n".utf8).write(to: directory.appendingPathComponent("README.md"))
    }

    private static func makeArchive(root: URL, package: URL, name: String) throws -> Data {
        try tarArchive(root: root, name: name, args: ["pawside-dsh"],
                       directory: package.deletingLastPathComponent())
    }

    private static func tarArchive(root: URL, name: String, args: [String], directory: URL) throws -> Data {
        let output = root.appendingPathComponent("\(name).tgz")
        guard !FileManager.default.fileExists(atPath: output.path) else { return try Data(contentsOf: output) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        process.arguments = ["-czf", output.path, "-C", directory.path] + args
        try process.run()
        process.waitUntilExit()
        precondition(process.terminationStatus == 0, "Could not build fixture archive")
        return try Data(contentsOf: output)
    }

    private static func packageVersion(_ directory: URL) throws -> String? {
        let value = try Data(contentsOf: directory.appendingPathComponent("package.json"))
        return (try JSONSerialization.jsonObject(with: value) as? [String: Any])?["version"] as? String
    }

    private static func patchText(_ directory: URL) throws -> String {
        try String(contentsOf: directory.appendingPathComponent("cordis.patch.yml"), encoding: .utf8)
    }

    private static func expect(_ failure: PawDshPluginStore.Failure,
                               _ work: () async throws -> Void) async {
        do {
            try await work()
            preconditionFailure("Expected \(failure)")
        } catch let error as PawDshPluginStore.Failure {
            precondition(error == failure, "Expected \(failure), got \(error)")
        } catch {
            preconditionFailure("Unexpected error: \(error)")
        }
    }
}
