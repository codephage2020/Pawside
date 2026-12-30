import Foundation

/// Deploy a dedicated project site through the signed-in GitHub CLI. No credentials are
/// read by Pawside, put in generated files, or returned to a connected assistant.
struct PawPages {
    typealias Object = [String: Any]
    typealias Request = (_ method: String, _ path: String, _ body: Object?) throws -> Object
    let request: Request
    var readMarker: (URL) async throws -> Data = Self.fetchMarker

    init(request: @escaping Request = Self.github) { self.request = request }

    func account() throws -> String {
        guard let login = try? request("GET", "user", nil)["login"] as? String,
              login.range(of: "^[A-Za-z0-9][A-Za-z0-9-]{0,38}$", options: .regularExpression) != nil
        else { throw PawLinkError.login }
        return login
    }

    func provision(_ record: PawLinkRecord) throws -> Int64 {
        guard case .pages(let owner) = record.destination, try account() == owner,
              PawLinkRecord.validID(record.id) else { throw PawLinkError.account }
        let repo = try request("POST", "user/repos", [
            "name": record.id, "description": "Pawside pet", "private": false, "auto_init": true
        ])
        guard let id = (repo["id"] as? NSNumber)?.int64Value, id > 0,
              repo["full_name"] as? String == "\(owner)/\(record.id)" else { throw PawLinkError.changed }
        return id
    }

    struct Submission: Sendable {
        let url: String
        let commit: String
    }

    enum Build: Equatable { case pending, built, failed }

    func build(_ record: PawLinkRecord) throws -> Build {
        guard case .pages(let owner) = record.destination, let commit = record.pagesCommit,
              PawLinkRecord.validID(record.id), try account() == owner else { throw PawLinkError.account }
        let result = try request("GET", "repos/\(owner)/\(record.id)/pages/builds/latest", nil)
        guard result["commit"] as? String == commit else { return .pending }
        switch result["status"] as? String {
        case "built": return .built
        case "errored", "error": return .failed
        default: return .pending
        }
    }

    // A successful build may precede the public site. Only accept the blank
    // package's own marker, never an error page or a marker for another link.
    func withdrawalIsLive(_ record: PawLinkRecord) async throws -> Bool {
        guard record.withdrawal == .submitted, let address = record.pagesURL,
              let url = URL(string: address), let host = url.host, url.scheme == "https",
              address == "https://\(host)/\(record.id)/", PawLinkRecord.validID(record.id)
        else { throw PawLinkError.changed }
        let data = try await readMarker(url.appendingPathComponent("version.json"))
        return data == PawLinkPackage.withdrawn(id: record.id).files["version.json"]
    }

    private final class DirectRequest: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private static func fetchMarker(_ url: URL) async throws -> Data {
        let config = URLSessionConfiguration.ephemeral
        config.urlCredentialStorage = nil
        config.httpCookieStorage = nil
        let session = URLSession(configuration: config, delegate: DirectRequest(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 12)
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        let (bytes, response) = try await session.bytes(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200, response.url == url else { throw PawLinkError.remote }
        var data = Data()
        for try await byte in bytes {
            guard data.count < 1024 else { throw PawLinkError.remote }
            data.append(byte)
        }
        return data
    }

    func publish(_ package: PawLinkPackage, for record: PawLinkRecord) throws -> Submission {
        guard case .pages(let owner) = record.destination, try account() == owner,
              PawLinkRecord.validID(record.id), package.id == record.id,
              let repoID = record.repositoryID else { throw PawLinkError.account }
        let root = "repos/\(owner)/\(record.id)"
        let repo = try request("GET", root, nil)
        guard (repo["id"] as? NSNumber)?.int64Value == repoID, repo["private"] as? Bool == false,
              repo["full_name"] as? String == "\(owner)/\(record.id)",
              let branch = repo["default_branch"] as? String,
              branch.range(of: "^[a-zA-Z0-9_-][a-zA-Z0-9_.-]*$", options: .regularExpression) != nil
        else { throw PawLinkError.changed }

        let pages = root + "/pages"
        guard let enabled = repo["has_pages"] as? Bool else { throw PawLinkError.remote }
        let site = enabled ? try request("GET", pages, nil) : [:]
        if enabled {
            guard let source = site["source"] as? Object, source["branch"] as? String == branch,
                  source["path"] as? String == "/", site["build_type"] as? String != "workflow"
            else { throw PawLinkError.changed }
        }
        if package.revision.isEmpty {
            // A previously published address must still identify the site the user chose.
            if enabled {
                let current = try siteAddress(site, id: record.id)
                if let previous = record.pagesURL, current != previous { throw PawLinkError.changed }
            } else if record.pagesURL != nil || record.pagesCommit != nil {
                throw PawLinkError.changed
            }
        }
        // Use a fast-forward commit on the observed branch. GitHub rejects a concurrent write.
        let ref = try request("GET", root + "/git/ref/heads/" + branch, nil)
        guard let head = (ref["object"] as? Object)?["sha"] as? String,
              let commit = try request("GET", root + "/git/commits/" + head, nil)["tree"] as? Object,
              let base = commit["sha"] as? String else { throw PawLinkError.remote }
        let existing = try request("GET", root + "/git/trees/" + base, nil)
        let allowed = Set(PawLinkPackage.paths + ["README.md", ".nojekyll"])
        guard existing["truncated"] as? Bool == false, let items = existing["tree"] as? [Object],
              items.allSatisfy({ allowed.contains($0["path"] as? String ?? "") && $0["type"] as? String == "blob" })
        else { throw PawLinkError.changed }
        let tree = (PawLinkPackage.paths + [".nojekyll"]).map { file in
            ["path": file, "mode": "100644", "type": "blob",
             "content": String(decoding: package.files[file] ?? Data(), as: UTF8.self)]
        }
        guard let next = try request("POST", root + "/git/trees", [
            "base_tree": base, "tree": tree
        ])["sha"] as? String else { throw PawLinkError.remote }
        var published = head
        if next != base {
            guard let sha = try request("POST", root + "/git/commits", [
                "tree": next, "parents": [head], "message": package.revision.isEmpty ? "Close pet link" : "Sync pet"
            ])["sha"] as? String else { throw PawLinkError.remote }
            _ = try request("PATCH", root + "/git/refs/heads/" + branch, ["sha": sha, "force": false])
            published = sha
        } else if enabled && site["status"] as? String == "errored" {
            _ = try request("POST", pages + "/builds", nil)
        }
        // Never enable hosting when withdrawing a link.
        if package.revision.isEmpty && !enabled { return Submission(url: "", commit: published) }
        let result = enabled ? site : try request("POST", pages, [
            "source": ["branch": branch, "path": "/"], "build_type": "legacy"
        ])
        return Submission(url: try siteAddress(result, id: record.id), commit: published)
    }

    private func siteAddress(_ site: Object, id: String) throws -> String {
        guard let address = site["html_url"] as? String, let url = URL(string: address),
              url.scheme == "https", let host = url.host, address.hasPrefix("https://\(host)/"),
              url.query == nil, url.fragment == nil, url.port == nil, url.path == "/" + id,
              host.range(of: "^[A-Za-z0-9.-]+$", options: .regularExpression) != nil
        else { throw PawLinkError.remote }
        return "https://\(host)/\(id)/"
    }

    private static func github(_ method: String, _ path: String, _ body: Object?) throws -> Object {
        let fm = FileManager.default
        guard let gh = ["/opt/homebrew/bin/gh", "/usr/local/bin/gh"].first(where: fm.isExecutableFile)
        else { throw PawLinkError.login }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: gh)
        task.arguments = ["api", "--hostname", "github.com", "--method", method, path]
        task.environment = ProcessInfo.processInfo.environment.merging(["GH_PROMPT_DISABLED": "1", "GH_PAGER": "cat"]) { _, new in new }
        task.currentDirectoryURL = fm.homeDirectoryForCurrentUser
        task.standardError = FileHandle.nullDevice
        task.standardInput = FileHandle.nullDevice
        // Pass even large sprite sheets on stdin without blocking either end of a pipe.
        var input: FileHandle?
        defer { try? input?.close() }
        if let body {
            let url = fm.temporaryDirectory.appendingPathComponent("paw-\(UUID().uuidString).json")
            guard fm.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600])
            else { throw PawLinkError.remote }
            input = try FileHandle(forUpdating: url)
            try fm.removeItem(at: url)
            try input?.write(contentsOf: JSONSerialization.data(withJSONObject: body))
            try input?.seek(toOffset: 0)
            task.standardInput = input
            task.arguments?.append(contentsOf: ["--input", "-"])
        }
        let output = Pipe()
        task.standardOutput = output
        try task.run()
        let timeout = DispatchWorkItem { if task.isRunning { task.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 60, execute: timeout)
        defer { timeout.cancel() }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard task.terminationStatus == 0,
              let json = try? JSONSerialization.jsonObject(with: data) as? Object else { throw PawLinkError.remote }
        return json
    }
}
