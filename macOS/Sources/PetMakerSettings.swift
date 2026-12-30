import Foundation
import CryptoKit
import Darwin

typealias PetMakerConfiguration = PetImageEndpoint

extension PetImageEndpoint {
    static func load() -> Self {
        guard let address = prefs.string(forKey: "paw.maker.endpoint"), !address.isEmpty else { return .apiMart }
        let preset = address == apiMart.endpoint ? apiMart : openAI
        return Self(endpoint: address, model: prefs.string(forKey: "paw.maker.model") ?? preset.model,
                    size: prefs.string(forKey: "paw.maker.size") ?? preset.size)
    }

    func client(newKey: String) throws -> PetMakerAPI {
        let settings = try validated()
        let key = newKey.trimmingCharacters(in: .whitespacesAndNewlines)
        return try PetMakerAPI(settings: settings, key: key.isEmpty ? PetMakerSecret.read(settings) : key)
    }

    func save(newKey: String) throws -> PetMakerAPI {
        let api = try client(newKey: newKey)
        let settings = api.settings
        let key = newKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !key.isEmpty { try PetMakerSecret.save(key, for: settings) }
        prefs.set(settings.endpoint, forKey: "paw.maker.endpoint")
        prefs.set(settings.model, forKey: "paw.maker.model")
        prefs.set(settings.size, forKey: "paw.maker.size")
        return api
    }
}

enum PetMakerSecret {
    static var directory: URL { PetRecord.library.appendingPathComponent("Maker", isDirectory: true) }

    private static func file(_ settings: PetMakerConfiguration) throws -> URL {
        let address = try settings.validated().endpoint
        let suffix = address == PetMakerConfiguration.apiMart.endpoint ? "" :
            "-" + SHA256.hash(data: Data(address.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent("image-api-key" + suffix)
    }

    static func read(_ settings: PetMakerConfiguration) -> String {
        guard let path = try? file(settings),
              (try? directory.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false else { return "" }
        let fd = open(path.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { return "" }
        defer { close(fd) }
        var st = stat()
        guard fstat(fd, &st) == 0,
              (st.st_mode & S_IFMT) == S_IFREG,
              st.st_uid == getuid(),
              (st.st_mode & 0o077) == 0,
              st.st_size >= 0, st.st_size <= 4096 else { return "" }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 1024)
        while true {
            let n = Darwin.read(fd, &buffer, buffer.count)
            if n < 0 && errno == EINTR { continue }
            guard n >= 0 else { return "" }
            if n == 0 { break }
            data.append(buffer, count: n)
            if data.count > 4096 { return "" }
        }
        return String(data: data, encoding: .utf8) ?? ""
    }

    static func save(_ value: String, for settings: PetMakerConfiguration) throws {
        let path = try file(settings)
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard try directory.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false else {
            throw PetFailure(PawL10n.tr("请检查本机密钥目录。", "Check the local API key folder."))
        }
        try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        if value.isEmpty {
            if manager.fileExists(atPath: path.path) { try manager.removeItem(at: path) }
            return
        }
        // Write atomically with 0600 permissions from creation to avoid any
        // umask exposure window before rename.
        let temp = directory.appendingPathComponent(".key." + UUID().uuidString)
        let fd = open(temp.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw PetFailure(PawL10n.tr("无法安全写入本机密钥。", "Could not write the API key securely.")) }
        let payload = Data(value.utf8)
        let written = payload.withUnsafeBytes { bytes -> Bool in
            guard let base = bytes.baseAddress else { return payload.isEmpty }
            var offset = 0
            while offset < payload.count {
                let n = Darwin.write(fd, base.advanced(by: offset), payload.count - offset)
                if n < 0 && errno == EINTR { continue }
                guard n > 0 else { return false }
                offset += n
            }
            return true
        }
        let hardened = written && fchmod(fd, 0o600) == 0 && fsync(fd) == 0
        close(fd)
        guard hardened, Darwin.rename(temp.path, path.path) == 0 else {
            unlink(temp.path)
            throw PetFailure(PawL10n.tr("无法保存本机密钥。", "Could not save the API key on this Mac."))
        }
    }
}

extension PetMakerAPI {
    static var prefersActionAPI: Bool { !PetMakerSecret.read(actionEndpoint).isEmpty }
    static var actionEndpoint: PetImageEndpoint { .load() }
    static func forActions(_ endpoint: PetImageEndpoint) throws -> Self {
        try Self(settings: endpoint, key: PetMakerSecret.read(endpoint))
    }
}
