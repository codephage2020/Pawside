import Foundation
import CryptoKit

/// Only these four files cross the project / hosting boundary. The private record stays on this Mac.
struct PawLinkPackage: Sendable {
    static let paths = ["paw.js", "pet.html", "index.html", "version.json"]
    let id: String
    let revision: String
    let files: [String: Data]

    static func make(id: String, artwork: String,
                     templates: URL? = Bundle.main.resourceURL?.appendingPathComponent("Integrations/portable")) throws -> Self {
        guard PawLinkRecord.validID(id), let templates,
              let player = try? String(contentsOf: templates.appendingPathComponent("paw.js"), encoding: .utf8),
              let end = player.range(of: "(/*PAW_ASSET*/);", options: .backwards),
              let wrapper = try? String(contentsOf: templates.appendingPathComponent("live.js"), encoding: .utf8),
              wrapper.contains("null/*PAW_PLAYER*/"), wrapper.contains("null/*PAW_DATA*/"),
              let page = try? Data(contentsOf: templates.appendingPathComponent("pet.html")), !page.isEmpty
        else { throw PawPortablePet.Failure.resources }
        let runtime = wrapper.replacingOccurrences(of: "null/*PAW_PLAYER*/", with: player[..<end.lowerBound])
        var hasher = SHA256()
        for value in [Data(runtime.utf8), page, Data(artwork.utf8)] { hasher.update(data: value) }
        let rev = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        let header = #""version":1,"link":"\#(id)","revision":"\#(rev)""#
        let payload = "{\(header),\"pet\":\(artwork)}"
        let js = runtime.replacingOccurrences(of: "null/*PAW_DATA*/", with: payload)
        return Self(id: id, revision: rev, files: [
            "paw.js": Data(js.utf8), "index.html": page, "pet.html": page,
            "version.json": Data("{\(header)}\n".utf8)
        ])
    }

    static func withdrawn(id: String) -> Self {
        let empty = Data("<!doctype html><meta charset=\"utf-8\"><title>Pawside</title>\n".utf8)
        let marker = #"{"version":1,"link":"\#(id)","revoked":true}"#
        return Self(id: id, revision: "", files: [
            "paw.js": Data("// Pawside link closed.\n".utf8), "index.html": empty, "pet.html": empty,
            "version.json": Data(marker.utf8)
        ])
    }
}

struct PawLinkRecord: Codable, Identifiable, Equatable, Sendable {
    static func validID(_ value: String) -> Bool {
        value.utf8.count == 36 && value.hasPrefix("paw-") && value.utf8.dropFirst(4).allSatisfy {
            (48...57).contains($0) || (97...102).contains($0)
        }
    }
    enum Destination: Codable, Equatable, Sendable {
        case project(String)
        case pages(String)
    }
    let id: String
    let memberID: String
    let destination: Destination
    var paused = false
    var revision: String?
    var updated: Date?
    var repositoryID: Int64?
    var pagesURL: String?
    var pagesCommit: String?
    var deployedCommit: String?
    // Optional for links saved before names and pending withdrawals were recorded.
    var lastName: String?
    enum Withdrawal: String, Codable, Sendable { case requested, submitted }
    var withdrawal: Withdrawal?

    init(memberID: String, destination: Destination) {
        id = "paw-" + UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "")
        self.memberID = memberID
        self.destination = destination
    }

    var folder: URL? {
        guard case .project(let parent) = destination else { return nil }
        return URL(fileURLWithPath: parent, isDirectory: true).appendingPathComponent(id, isDirectory: true)
    }
    var isPublic: Bool { if case .pages = destination { return true }; return false }
    var base: String? { isPublic ? pagesURL : "/\(id)/" }
    var script: String? { base.map { #"<script src="\#($0)paw.js" defer></script>"# } }
    var webView: String? { base.map { $0 + "pet.html" } }
    var destinationLabel: String {
        if let folder { return folder.path }
        if let pagesURL { return pagesURL }
        if case .pages(let owner) = destination { return "github.com/\(owner)/\(id)" }
        return id
    }
    var deploymentURL: URL? {
        guard case .pages(let owner) = destination, Self.validID(id),
              owner.range(of: "^[a-zA-Z0-9-]+$", options: .regularExpression) != nil else { return nil }
        return URL(string: "https://github.com/\(owner)/\(id)/deployments")
    }

    struct PageEdit: Sendable {
        let url: URL
        let original: Data
        let result: Data

        func apply() throws {
            guard url.resolvingSymlinksInPath().path == url.path, try Data(contentsOf: url) == original
            else { throw PawLinkError.html }
            if result != original { try result.write(to: url, options: .atomic) }
        }
    }

    /// Only the HTML file selected directly in NSOpenPanel. Verify it before creating any assets,
    /// then compare again after rendering so edits in the user's editor always win.
    func prepareEmbed(in page: URL) throws -> PageEdit {
        let fm = FileManager.default
        guard case .project(let parent) = destination, Self.validID(id),
              page.deletingLastPathComponent().path == parent,
              page.resolvingSymlinksInPath().path == page.path, ["html", "htm"].contains(page.pathExtension.lowercased()),
              fm.isWritableFile(atPath: page.path), let properties = try? fm.attributesOfItem(atPath: page.path),
              properties[.type] as? FileAttributeType == .typeRegular,
              let size = properties[.size] as? Int, size <= 8_000_000,
              let original = try? Data(contentsOf: page), var html = String(data: original, encoding: .utf8),
              html.range(of: #"<base[\s>]"#, options: [.regularExpression, .caseInsensitive]) == nil,
              let end = html.range(of: "</body>", options: [.caseInsensitive, .backwards])
        else { throw PawLinkError.html }
        let tag = #"<script src="./\#(id)/paw.js" defer></script>"#
        if html.contains(tag) { return PageEdit(url: page, original: original, result: original) }
        if let old = html.range(of: #"<script src="\./paw-[0-9a-f]{32}/paw\.js" defer></script>"#, options: .regularExpression) {
            let previous = String(html[old].split(separator: "/")[1])
            let marker = page.deletingLastPathComponent().appendingPathComponent(previous).appendingPathComponent("version.json")
            guard marker.resolvingSymlinksInPath().path == marker.path,
                  let data = try? Data(contentsOf: marker), data == PawLinkPackage.withdrawn(id: previous).files["version.json"]
            else { throw PawLinkError.html }
            html.replaceSubrange(old, with: tag)
        } else {
            guard !html.contains("/paw.js") else { throw PawLinkError.html }
            html.insert(contentsOf: tag + (html.contains("\r\n") ? "\r\n" : "\n"), at: end.lowerBound)
        }
        return PageEdit(url: page, original: original, result: Data(html.utf8))
    }

    static func project(_ input: String) throws -> Destination {
        guard input.hasPrefix("/"), input.utf8.count < 4096,
              input.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) else {
            throw PawLinkError.directory
        }
        let root = URL(fileURLWithPath: input, isDirectory: true).resolvingSymlinksInPath().standardizedFileURL
        let fm = FileManager.default
        var directory: ObjCBool = false
        guard root.path != "/", fm.fileExists(atPath: root.path, isDirectory: &directory), directory.boolValue,
              fm.isWritableFile(atPath: root.path) else { throw PawLinkError.directory }
        return .project(root.path)
    }

    /// A new folder appears as a unit. For later updates replace only owned files,
    /// with version.json last so a reader always knows which artwork to expect.
    func install(_ package: PawLinkPackage) throws {
        guard case .project(let parent) = destination, let folder,
              Self.validID(id), package.id == id, try Self.project(parent) == destination
        else { throw PawLinkError.directory }
        let fm = FileManager.default
        let stage = folder.deletingLastPathComponent().appendingPathComponent(".paw-stage-\(UUID().uuidString)")
        try fm.createDirectory(at: stage, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o755])
        defer { try? fm.removeItem(at: stage) }
        for file in PawLinkPackage.paths {
            guard let data = package.files[file] else { throw PawPortablePet.Failure.resources }
            try data.write(to: stage.appendingPathComponent(file), options: .withoutOverwriting)
        }
        if renamex_np(stage.path, folder.path, UInt32(RENAME_EXCL)) == 0 { return }
        guard errno == EEXIST, folder.resolvingSymlinksInPath().path == folder.path,
              (try? fm.attributesOfItem(atPath: folder.path)[.type] as? FileAttributeType) == .typeDirectory
        else { throw PawLinkError.changed }
        for file in PawLinkPackage.paths {
            let path = folder.appendingPathComponent(file).path
            if let properties = try? fm.attributesOfItem(atPath: path),
               properties[.type] as? FileAttributeType != .typeRegular { throw PawLinkError.changed }
        }
        let marker = folder.appendingPathComponent("version.json")
        guard let data = try? Data(contentsOf: marker), data.count < 1024,
              let metadata = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              metadata["link"] as? String == id, metadata["version"] as? Int == 1
        else { throw PawLinkError.changed }
        for file in PawLinkPackage.paths {
            let path = folder.appendingPathComponent(file)
            if let old = try? Data(contentsOf: path), old == package.files[file] { continue }
            guard rename(stage.appendingPathComponent(file).path, path.path) == 0 else {
                throw PawPortablePet.Failure.destination
            }
        }
    }
}

enum PawLinkError: LocalizedError {
    case directory, html, changed, login, remote, account, unavailable, inProgress, unknownPet, busy
    var errorDescription: String? {
        switch self {
        case .directory: return PawL10n.tr("请选择一个可写的项目静态资源目录。", "Choose a writable static assets directory in your project.")
        case .html: return PawL10n.tr("网页保持原样。请选择含 </body> 的 UTF-8 网页，或请助手在项目中接入。", "Page unchanged. Choose a UTF-8 HTML page with a closing </body> tag, or ask your agent to integrate the link.")
        case .changed: return PawL10n.tr("连接目录或仓库已变化。请检查原位置，或新建连接。", "The linked folder or repository has changed. Check its location or create a new link.")
        case .login: return PawL10n.tr("请安装 GitHub CLI，运行 gh auth login 登录 GitHub.com 后重试。", "Install GitHub CLI and run gh auth login for GitHub.com, then try again.")
        case .remote: return PawL10n.tr("GitHub 未完成部署。请检查网络、账号权限和 Pages 设置后重试。", "Deployment is incomplete. Check connectivity, account permissions and Pages settings, then retry.")
        case .account: return PawL10n.tr("GitHub 账号有变化。请切回创建连接时的账号。", "Switch back to the GitHub account used to create this link.")
        case .unavailable: return PawL10n.tr("宠物档案暂时无法读取。请重新打开档案。", "Reopen this pet’s profile to reload the artwork.")
        case .inProgress: return PawL10n.tr("正在同步，请稍后重试。", "Sync in progress. Try again shortly.")
        case .unknownPet: return PawL10n.tr("请提供唯一的宠物名字或 ID。", "Specify a unique pet name or ID.")
        case .busy: return PawL10n.tr("还有一条连接请求等待确认。", "Another link request is awaiting review.")
        }
    }
}
