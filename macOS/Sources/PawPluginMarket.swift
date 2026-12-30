import Combine
import Foundation

enum PawMarketState: Equatable, Sendable {
    case available, installed, update, conflict, newer
}

struct PawMarketListing: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let version: String
    let summary: String
    let author: String
    let category: String
    let sha256: String
    let source: String

    var origin: PawPluginOrigin {
        PawPluginOrigin(source: source, author: author, version: version, sha256: sha256)
    }
    var relativePath: String { "packages/\(id)/\(version).pawplugin" }

    // Mirrors may carry a copy of the whole official index. Keep ordinary
    // plugins usable there, but never grant them the host's Codex hooks.
    var allowed: Bool {
        if id == PawPlugin.codexID {
            return origin == PawPlugin.codexOrigin && name == PawPlugin.codexName && category == "开发"
        }
        return !PawPlugin.isReservedCodexName(name) && origin != PawPlugin.codexOrigin
    }

    @MainActor
    func state(for entry: PawPlugins.Entry?) -> PawMarketState {
        guard allowed else { return .conflict }
        guard let entry else { return .available }
        guard entry.id == id, let prior = entry.origin, prior.source == source, prior.author == author else { return .conflict }
        if prior == origin { return .installed }
        if origin.isNewer(than: prior) { return .update }
        return prior.isNewer(than: origin) ? .newer : .conflict
    }

    func verify(_ data: Data) throws -> PawPlugin {
        guard allowed else { throw PawPlugin.codexRestricted }
        guard data.count <= PawPlugin.maxBytes, PawMarketSource.digest(data) == sha256 else {
            throw PawPlugin.Invalid("下载内容与发布摘要不符。已停止安装，请刷新市场后重新核对。")
        }
        let plugin = try PawPlugin.decode(data, origin: origin)
        guard plugin.id == id, plugin.version == version, plugin.name == name, plugin.summary == summary else {
            throw PawPlugin.Invalid("插件标识、版本或说明与市场记录不同。请联系发布者。")
        }
        return plugin
    }
}

/// Directories are chosen in Settings. Neither a catalog nor an incoming
/// pawside:// link can supply a host, a command or a download URL.
struct PawMarketSource: Equatable, Sendable {
    static let standard = PawPlugin.codexOrigin.source
    static let maximumIndexSize = 256 * 1024
    static let categories: Set<String> = ["输入法", "效率", "开发", "创作", "生活", "其他"]
    let label: String
    let base: URL
    let github: String?
    private let folder: String

    func contentsURL(for relativePath: String) -> URL? {
        guard let github else { return nil }
        return URL(string: "https://api.github.com/repos/\(github)/contents/\(folder)\(relativePath)?ref=main")
    }

    var documentation: URL? {
        guard let github else { return nil }
        let suffix = folder.isEmpty ? "" : "/tree/main/" + folder.dropLast()
        return URL(string: "https://github.com/\(github)\(suffix)")
    }

    init(_ address: String) throws {
        let bad = PawPlugin.Invalid("请输入 GitHub 的 作者/仓库、静态 HTTPS 目录，或本机 http://127.0.0.1:端口。地址中请勿放入密钥。")
        var raw = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard PawPlugin.line(raw, 180), !raw.contains("%"), !raw.contains("\\") else { throw bad }
        if raw.hasSuffix("/") { raw.removeLast() }
        if raw.hasSuffix("/index.json"), raw.contains("://") { raw.removeLast("/index.json".count) }
        let site = "https://github.com/"
        let isWeb = raw.hasPrefix(site)
        if isWeb { raw.removeFirst(site.count) }
        if !raw.contains("://") {
            var parts = raw.split(separator: "/", omittingEmptySubsequences: false)
            guard parts.count >= 2, !raw.contains("..") else { throw bad }
            let repo = parts.prefix(2).joined(separator: "/").lowercased()
            guard repo.range(of: #"^[a-z0-9][a-z0-9-]{0,38}/[a-z0-9_][a-z0-9_.-]{0,99}$"#, options: .regularExpression) != nil
            else { throw bad }
            parts.removeFirst(2)
            if isWeb && !parts.isEmpty {
                guard parts.starts(with: ["tree", "main"]) else { throw bad }
                parts.removeFirst(2)
            }
            guard parts.allSatisfy({ $0.range(of: #"^[A-Za-z0-9_][A-Za-z0-9_.-]*$"#, options: .regularExpression) != nil })
            else { throw bad }
            let path = parts.joined(separator: "/")
            let prefix = path.isEmpty ? "" : path + "/"
            guard let remote = URL(string: "https://raw.githubusercontent.com/\(repo)/main/\(prefix)") else { throw bad }
            github = repo
            folder = prefix
            base = remote
            label = path.isEmpty ? repo : repo + "/" + path
            return
        }
        guard !isWeb else { throw bad }

        guard let parts = URLComponents(string: raw), let host = parts.host?.lowercased(),
              !host.isEmpty, host != "github.com", parts.user == nil, parts.password == nil,
              parts.query == nil, parts.fragment == nil, parts.percentEncodedPath == parts.path,
              !parts.path.contains("//"), !parts.path.split(separator: "/").contains(where: { $0 == "." || $0 == ".." }),
              parts.path.range(of: #"^[A-Za-z0-9._~/-]*$"#, options: .regularExpression) != nil,
              host.range(of: #"^[a-z0-9.-]+$"#, options: .regularExpression) != nil,
              !host.contains(".."), !host.hasPrefix("."), !host.hasSuffix("."),
              parts.port.map({ (1...65535).contains($0) }) ?? true else { throw bad }
        let port = parts.port.map { ":\($0)" } ?? ""
        let https = parts.scheme == "https"
        let loopback = parts.scheme == "http" && host == "127.0.0.1" && parts.port != nil
        let canonical = "\(https ? "https" : "http")://\(host)\(port)\(parts.path)"
        guard (https || loopback), raw.lowercased() == canonical.lowercased(),
              let url = URL(string: canonical + "/") else { throw bad }
        github = nil
        folder = ""
        base = url
        label = canonical
    }

    static func digest(_ data: Data) -> String {
        PawPlugin.digest(data)
    }

    static func search(from url: URL) -> String? {
        guard url.absoluteString.utf8.count <= 128, let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              PawBridgePaths.acceptsScheme(parts.scheme), parts.host?.lowercased() == "plugins",
              parts.user == nil, parts.password == nil, parts.port == nil, parts.fragment == nil,
              parts.path.isEmpty || parts.path == "/" else { return nil }
        if parts.query == nil { return "" }
        guard let items = parts.queryItems, items.count == 1, items[0].name == "find",
              let id = items[0].value, PawPlugin.key(id, 64) else { return nil }
        return id
    }

    func decode(_ data: Data) throws -> [PawMarketListing] {
        let bad = PawPlugin.Invalid("市场目录格式有误。请核对来源或稍后刷新。")
        guard data.count <= Self.maximumIndexSize,
              let index = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              Set(index.keys) == ["schema", "plugins"], let version = index["schema"] as? NSNumber,
              CFGetTypeID(version) == CFNumberGetTypeID(), !CFNumberIsFloatType(version), version == 1,
              let rows = index["plugins"] as? [[String: String]], rows.count <= 200 else { throw bad }
        var ids = Set<String>()
        var names = Set<String>()
        return try rows.compactMap { row -> PawMarketListing? in
            guard row.count == 7, let id = row["id"], PawPlugin.key(id, 64), id.contains("."),
                  !id.hasPrefix("paw."), !id.hasSuffix("."), ids.insert(id).inserted,
                  let name = row["name"], PawPlugin.line(name, 28), name != PawPlugin.companion.name,
                  names.insert(name.lowercased()).inserted,
                  let summary = row["summary"], PawPlugin.line(summary, 96),
                  let author = row["author"], let version = row["version"], let sha256 = row["sha256"],
                  let category = row["category"], Self.categories.contains(category) else { throw bad }
            let displayName = id == PawPlugin.codexID ? PawPlugin.codexName : name
            let origin = PawPluginOrigin(source: label, author: author, version: version, sha256: sha256)
                .currentPublisher(for: id)
            let result = PawMarketListing(id: id, name: displayName, version: version, summary: summary,
                                          author: origin.author, category: category, sha256: sha256, source: label)
            guard result.origin.valid else { throw bad }
            // Check the release's original name as well as the current display name.
            guard id != PawPlugin.codexID || name == PawPlugin.codexReleaseName else { return nil }
            return result.allowed ? result : nil
        }
    }
}

private final class PawMarketNoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

/// A small static market also works on a CDN or a development machine.
/// The owner of an HTTPS directory is the trust boundary. The digest binds
/// the exact reviewed bytes to a row in that directory, not to a Git identity.
private struct PawMarketHTTP: Sendable {
    let source: PawMarketSource

    func read(_ relative: String, limit: Int) async throws -> Data {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.urlCache = nil
        cfg.httpShouldSetCookies = false
        cfg.httpCookieStorage = nil
        cfg.urlCredentialStorage = nil
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.timeoutIntervalForRequest = 9
        cfg.timeoutIntervalForResource = 14
        let session = URLSession(configuration: cfg, delegate: PawMarketNoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }

        // Raw content and the GitHub contents API use the same repository.
        // Static mirrors never fall back to another publisher.
        var urls = [source.base.appendingPathComponent(relative)]
        if let fallback = source.contentsURL(for: relative) {
            urls.append(fallback)
        }
        var failure = PawPlugin.Invalid("暂时连不上这个市场。请检查网络或更换来源。")
        for url in urls {
            try Task.checkCancellation()
            var request = URLRequest(url: url)
            request.setValue("Pawside-Market/1", forHTTPHeaderField: "User-Agent")
            request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
            request.setValue(url.host == "api.github.com" ? "application/vnd.github.raw+json" : "*/*",
                             forHTTPHeaderField: "Accept")
            do {
                let (bytes, response) = try await session.bytes(for: request)
                guard let http = response as? HTTPURLResponse, http.url == url else {
                    throw PawPlugin.Invalid("市场返回了未知地址，已停止下载。")
                }
                guard http.statusCode == 200 else {
                    bytes.task.cancel()
                    if (300..<400).contains(http.statusCode) {
                        throw PawPlugin.Invalid("市场地址已跳转，请直接填写最终目录地址。")
                    }
                    if http.statusCode == 404 {
                        failure = PawPlugin.Invalid("市场或这个版本尚未发布。请核对来源并刷新。")
                    } else if http.statusCode == 429 || http.statusCode == 403 {
                        failure = PawPlugin.Invalid("市场暂时限制了请求，请稍后刷新。")
                    }
                    continue
                }
                let tooLarge = PawPlugin.Invalid("市场返回的文件过大，已停止下载。")
                guard response.expectedContentLength <= Int64(limit) else { bytes.task.cancel(); throw tooLarge }
                var data = Data()
                for try await byte in bytes {
                    guard data.count < limit else { bytes.task.cancel(); throw tooLarge }
                    data.append(byte)
                }
                try Task.checkCancellation()
                return data
            } catch let invalid as PawPlugin.Invalid { throw invalid }
            catch {
                try Task.checkCancellation()
                if (error as? URLError)?.code == .timedOut {
                    failure = PawPlugin.Invalid("连接市场超时。请检查网络或使用更近的镜像。")
                }
            }
        }
        throw failure
    }
}


@MainActor
final class PawPluginMarket: ObservableObject {
    private static let sourceKey = "PawPluginMarketDirectoryV1"
    static let shared: PawPluginMarket = {
        let testing = CommandLine.arguments.contains("--check")
        #if PAW_DEVELOPMENT
        if testing {
            // An ordinary --check must be hermetic. The UI suite supplies a
            // disposable registry explicitly, without reading user preferences.
            let fixture = ProcessInfo.processInfo.environment["PAW_TEST_MARKET_URL"] ?? ""
            return PawPluginMarket(defaultAddress: fixture, defaults: nil, cache: nil)
        }
        #endif
        let directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Pawside/PluginMarket", isDirectory: true)
        return PawPluginMarket(defaultAddress: testing ? "" : PawMarketSource.standard,
                               defaults: testing ? nil : .standard, cache: testing ? nil : directory)
    }()

    @Published private(set) var listings = [PawMarketListing]()
    @Published private(set) var isLoading = false
    @Published private(set) var loadingID: String?
    @Published private(set) var notice: String?
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var sourceLabel: String = ""
    private(set) var customSource = ""
    var documentationURL: URL? { source?.documentation ?? standard?.documentation }
    private let defaults: UserDefaults?
    private let cache: URL?
    private let standard: PawMarketSource?
    private var source: PawMarketSource?
    private var generation = UUID()
    private var refreshed: Date?

    init(defaultAddress: String, defaults: UserDefaults?, cache: URL?) {
        self.defaults = defaults
        self.cache = cache
        self.standard = try? PawMarketSource(defaultAddress)
        let override = defaults?.string(forKey: Self.sourceKey) ?? ""
        let chosen = try? PawMarketSource(override)
        customSource = chosen?.label ?? ""
        source = chosen ?? standard
        reset()
    }

    func setSource(_ value: String) throws {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let custom = trimmed.isEmpty ? nil : try PawMarketSource(trimmed)
        if let custom { defaults?.set(custom.label, forKey: Self.sourceKey) }
        else { defaults?.removeObject(forKey: Self.sourceKey) }
        customSource = custom?.label ?? ""
        source = custom ?? standard
        reset()
    }

    private func reset() {
        generation = UUID()
        isLoading = false
        loadingID = nil
        notice = nil
        refreshed = nil
        listings = []
        lastUpdated = nil
        sourceLabel = source?.label ?? "尚未设置"
        guard let source, let url = location("index.json"),
              let bytes = readFile(url, limit: PawMarketSource.maximumIndexSize),
              let value = try? source.decode(bytes) else { return }
        listings = value
        lastUpdated = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }

    private func location(_ file: String) -> URL? {
        guard let cache, let source else { return nil }
        return cache.appendingPathComponent(PawMarketSource.digest(Data(source.label.utf8)), isDirectory: true)
            .appendingPathComponent(file)
    }

    private func readFile(_ url: URL, limit: Int) -> Data? {
        guard let attributes = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
              attributes.isRegularFile == true, attributes.isSymbolicLink != true,
              let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let bytes = try? handle.read(upToCount: limit + 1), bytes.count <= limit else { return nil }
        return bytes
    }

    private func save(_ data: Data, as file: String) {
        guard let url = location(file) else { return }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            try data.write(to: url, options: .atomic)
        } catch {
            notice = "本次结果可用，未能保存在本机。"
        }
    }

    func refresh(force: Bool = false) async {
        guard let source else {
            notice = "选择市场来源，或先试试随附的插件。"
            return
        }
        guard !isLoading else { return }
        if !force, let refreshed, (0..<300).contains(Date().timeIntervalSince(refreshed)) { return }
        let request = generation
        isLoading = true
        notice = nil
        defer { if request == generation { isLoading = false } }
        do {
            let data = try await PawMarketHTTP(source: source).read("index.json", limit: PawMarketSource.maximumIndexSize)
            try Task.checkCancellation()
            guard request == generation else { return }
            let next = try source.decode(data)
            listings = next
            lastUpdated = Date()
            refreshed = lastUpdated
            save(data, as: "index.json")
        } catch {
            guard request == generation, !Task.isCancelled else { return }
            notice = error.localizedDescription + (lastUpdated == nil ? "" : " 仍可查看上次保存的目录。")
        }
    }

    func fetch(_ item: PawMarketListing) async throws -> PawPlugin {
        let changed = PawPlugin.Invalid("市场或版本已变化，请重新选择插件。")
        guard let source, source.label == item.source, listings.contains(item) else { throw changed }
        guard loadingID == nil else { throw PawPlugin.Invalid("正在下载插件，请稍候。") }
        let request = generation
        loadingID = item.id
        defer { if request == generation { loadingID = nil } }
        try Task.checkCancellation()
        // Immutable packages can be previewed again offline. Hash every read.
        let file = item.sha256 + ".pawplugin"
        if let url = location(file), let bytes = readFile(url, limit: PawPlugin.maxBytes),
           let plugin = try? item.verify(bytes) { return plugin }
        let data = try await PawMarketHTTP(source: source).read(item.relativePath, limit: PawPlugin.maxBytes)
        try Task.checkCancellation()
        guard request == generation, listings.contains(item) else { throw changed }
        let plugin = try item.verify(data)
        save(data, as: file)
        return plugin
    }
}
