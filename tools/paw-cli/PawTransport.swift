import Foundation
import Darwin
import CryptoKit

// MARK: - Constants & Metadata

let kPawVersion = "0.1.0"
let kPawProtocolVersion = 1
let modernMCPVersion = "2026-07-28"
let legacyMCPVersions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]
let maxRequestBytes = 256 * 1024
// Codex includes entire tool results and assistant replies on stdin. The
// bridge still receives only the small allowlisted routing envelope.
private let maxDesktopHookBytes = 4 * 1024 * 1024
let maxHeaderBytes = 16 * 1024
let maxResponseBytes = 1024 * 1024

let kValidMoods = ["neutral", "happy", "thinking", "working", "alert", "success", "error", "sleepy", "curious", "ime"]
let kValidRunStates = ["idle", "thinking", "working", "waiting", "success", "error"]
let kValidAnchors = ["pet", "caret", "cursor", "corner"]
let kValidActions = [
    "lick", "stretch", "jump", "belly", "snack", "petting", "greet", "nap",
    "chase", "custom", "bubbles", "feather", "fetch", "stop_play",
    "show", "hide", "focus_start", "focus_stop", "corner", "select_pet"
]

// MARK: - Local transport discovery

struct RuntimeInfo: Decodable {
    let pid: Int32
    let socketPath: String?
    let httpUrl: String?
    let token: String?

    static func read(from directory: URL) -> RuntimeInfo? {
        let path = directory.appendingPathComponent("runtime.json").path
        let fd = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == geteuid(),
              (info.st_mode & S_IFMT) == S_IFREG, info.st_mode & 0o077 == 0,
              (1...65_536).contains(info.st_size) else { return nil }
        var bytes = [UInt8](repeating: 0, count: Int(info.st_size))
        guard Darwin.read(fd, &bytes, bytes.count) == bytes.count else { return nil }
        // A crashed app can leave a stale port behind. Never send a token or
        // user content to the next service listening there.
        guard let manifest = try? JSONDecoder().decode(RuntimeInfo.self, from: Data(bytes)),
              manifest.pid > 0, kill(manifest.pid, 0) == 0 || errno == EPERM else { return nil }
        return manifest
    }

    static var directory: URL {
        if let path = ProcessInfo.processInfo.environment["PAW_BRIDGE_DIR"], !path.isEmpty {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Pawside", isDirectory: true)
    }
}

enum Transport {
    case unix(String)
    case loopback(UInt16, String?)

    private static func loopback(_ endpoint: String, token: String?) -> Transport? {
        guard let url = URLComponents(string: endpoint), url.scheme == "http",
              ["127.0.0.1", "localhost"].contains(url.host?.lowercased()),
              url.user == nil, url.password == nil, ["", "/"].contains(url.path),
              url.query == nil, url.fragment == nil,
              let port = url.port.flatMap(UInt16.init(exactly:)), port != 0 else { return nil }
        if let token {
            guard token.utf8.count <= 512, token.utf8.allSatisfy({ (33...126).contains($0) }) else { return nil }
        }
        return .loopback(port, token)
    }

    static func discover() throws -> [Transport] {
        let env = ProcessInfo.processInfo.environment
        func override(_ key: String) -> String? {
            env[key].flatMap { $0.isEmpty ? nil : $0 }
        }
        let root = RuntimeInfo.directory
        let runtime = RuntimeInfo.read(from: root)
        let envSocket = override("PAW_SOCKET_PATH")
        let envHTTP = override("PAW_HTTP_URL")
        let envToken = override("PAW_TOKEN")
        var result: [Transport] = []
        // Explicit overrides must never fall back to an unrelated running app.
        if let socket = envSocket {
            result.append(.unix(socket))
        } else if envHTTP == nil {
            result.append(.unix(runtime?.socketPath ?? root.appendingPathComponent("bridge.sock").path))
        }
        if let url = envHTTP {
            let sameEndpoint = url == runtime?.httpUrl
            guard let target = loopback(url, token: envToken ?? (sameEndpoint ? runtime?.token : nil)) else {
                throw BridgeError("PAW_HTTP_URL 只接受 http://127.0.0.1:端口")
            }
            result.append(target)
        } else if envSocket == nil, let url = runtime?.httpUrl,
                  let target = loopback(url, token: envToken ?? runtime?.token) {
            result.append(target)
        }
        return result
    }
}

struct BridgeError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

struct HTTPResponse {
    let statusCode: Int
    let body: Data
    var bodyString: String { String(data: body, encoding: .utf8) ?? "" }
    var object: [String: Any]? { (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] }
    var succeeded: Bool { (200..<300).contains(statusCode) }

    /// Distinguish a user decision from a transient conflict or a full queue.
    var interactionError: String? {
        guard let code = object?["error"] as? String else { return nil }
        switch (statusCode, code) {
        case (400, "invalid_link"):
            return "请指定宠物，并选择项目静态目录的绝对路径或 GitHub Pages。"
        case (403, "links_disabled"):
            return "请在新版爪爪的「AI 互联」里开启本机连接。"
        case (403, "drawing_disabled"):
            return "请在新版爪爪「AI 互联 → 互动与隐私」开启「允许助手画新动作」。"
        case (400, "invalid_drawing"):
            return "请使用出场宠物的 ID、1–400 字的动作描述和可选的短名称。查询时使用本次创作的专用凭据。"
        case (403, "plugin_disabled"):
            return "插件已停用。请在「设置 → 插件」核对开关。"
        case (404, "unknown_plugin_event"):
            return "找不到插件或事件。请用 paw plugin list 查看已启用的事件。"
        case (404, "task_ended"):
            return "这项任务已结束或连接已过期。请在 Codex 继续。"
        case (400, "invalid_plugin_event"):
            return "请核对事件参数。动作只接收事件名，进度范围为 0 到 1。"
        case (409, "plugin_question_pending"):
            return "仍有选择题等待回答，请先查看上次的回执。"
        case (409, "status_in_use"):
            return "这个进度标识已占用。请用 --session 指定另一个任务。"
        case (429, "plugin_rate_limit"):
            return "这个插件的事件发送过快。请稍等一秒，合并连续的更新后再试。"
        case (409, "status_queue_full"):
            return "同时显示的进度已满，请先收起已结束的任务。"
        case (403, "interactive_ask_disabled"):
            return "爪爪的「提问和传话」已关闭。请在原应用继续。"
        case (409, "receiver_unavailable"):
            return "已有同名助手在等待，或接收人数已满。请等待现有传话结束。"
        case (409, "duplicate_ask"):
            return "这个问题编号已使用。请核对现有问题，新问题可省略 id。"
        case (429, "queue_full"), (409, "question_queue_full"):
            return "待回复的问题已满，请等用户处理后再提问。"
        default: return nil
        }
    }
}

// A cancellation interrupts the in-flight socket. The worker owns close(); the
// lock prevents a late notification from shutting down a reused descriptor.
final class PendingCall: @unchecked Sendable {
    private let lock = NSLock()
    private var stopped = false
    private var socketFD: Int32?
    var cancelled: Bool { lock.withLock { stopped } }

    func attach(_ fd: Int32) throws {
        try lock.withLock {
            guard !stopped else { throw BridgeError("请求已取消") }
            socketFD = fd
        }
    }
    func detach() { lock.withLock { socketFD = nil } }
    func cancel() {
        lock.withLock {
            stopped = true
            if let socketFD { _ = Darwin.shutdown(socketFD, SHUT_RDWR) }
        }
    }
}

// MARK: - HTTP/1.1 over local sockets

final class PawClient {
    private let call: PendingCall
    private let transports: [Transport]?
    private let maxWait = 615.0

    init(call: PendingCall = PendingCall()) {
        self.call = call
        self.transports = try? Transport.discover()
    }

    func request(
        method: String,
        path: String,
        jsonBody: [String: Any]? = nil,
        timeoutSeconds: Double = 5
    ) throws -> HTTPResponse {
        let data = try jsonBody.map { try JSONSerialization.data(withJSONObject: $0, options: [.withoutEscapingSlashes]) }
        guard (data?.count ?? 0) <= maxRequestBytes else { throw BridgeError("请求超过 256 KB") }
        let deadline = uptime + min(maxWait, max(0.1, timeoutSeconds))
        let (fd, transport) = try connect(before: min(deadline, uptime + 2))
        defer { call.detach(); close(fd) }
        try write(fd, transport: transport, method: method, path: path, body: data, before: min(deadline, uptime + 5))
        let (code, headers, prefix) = try readHeaders(fd, before: deadline)
        // The bundled bridge sends a single length-delimited JSON object.
        guard headers["transfer-encoding"] == nil, let raw = headers["content-length"],
              let length = Int(raw), (0...maxResponseBytes).contains(length), prefix.count <= length else {
            throw BridgeError("本地服务返回了无效的响应长度")
        }
        var body = prefix
        while body.count < length {
            guard let bytes = try read(fd, before: deadline, count: min(8192, length - body.count)) else {
                throw BridgeError("本地服务提前断开，结果尚未确认")
            }
            body.append(bytes)
        }
        let response = HTTPResponse(statusCode: code, body: body)
        guard response.object != nil else { throw BridgeError("本地服务返回了无效的 JSON") }
        return response
    }

    func streamSSE(path: String, onEvent: (_ id: String?, _ event: String?, _ data: String) -> Void) throws {
        let deadline = uptime + 5
        let (fd, transport) = try connect(before: uptime + 2)
        defer { call.detach(); close(fd) }
        try write(fd, transport: transport, method: "GET", path: path, body: nil, sse: true, before: deadline)
        let (code, headers, prefix) = try readHeaders(fd, before: deadline)
        guard code == 200, headers["content-type"]?.hasPrefix("text/event-stream") == true else {
            throw BridgeError("本地服务未能打开事件流 (HTTP \(code))")
        }
        var buffer = prefix
        var eventID: String?
        var eventName: String?
        var lines: [String] = []
        var frameSize = 0
        while true {
            while let end = buffer.firstIndex(of: 10) {
                let lineBytes = buffer[..<end]
                frameSize += lineBytes.count + 1
                guard frameSize <= maxResponseBytes, let raw = String(data: lineBytes, encoding: .utf8) else {
                    throw BridgeError("本地事件超长或编码错误")
                }
                buffer.removeSubrange(buffer.startIndex...end)
                let line = raw.hasSuffix("\r") ? String(raw.dropLast()) : raw
                if line.isEmpty {
                    if !lines.isEmpty { onEvent(eventID, eventName, lines.joined(separator: "\n")) }
                    eventID = nil
                    eventName = nil
                    lines.removeAll(keepingCapacity: true)
                    frameSize = 0
                } else if let colon = line.firstIndex(of: ":") {
                    let key = line[..<colon]
                    var value = String(line[line.index(after: colon)...])
                    if value.hasPrefix(" ") { value.removeFirst() }
                    switch key {
                    case "id": eventID = value
                    case "event": eventName = value
                    case "data": lines.append(value)
                    default: break
                    }
                }
            }
            guard buffer.count <= maxResponseBytes else { throw BridgeError("本地事件超长") }
            guard let next = try read(fd, before: uptime + 50) else { return }
            buffer.append(next)
        }
    }

    private var uptime: TimeInterval { ProcessInfo.processInfo.systemUptime }

    private func poll(_ fd: Int32, events: Int32, before deadline: TimeInterval) throws {
        var item = pollfd(fd: fd, events: Int16(events), revents: 0)
        while !call.cancelled {
            let left = deadline - uptime
            guard left > 0 else { throw BridgeError("等待本地服务超时") }
            let result = Darwin.poll(&item, 1, Int32(ceil(left * 1000)))
            if result > 0 { return }
            if result == 0 { throw BridgeError("等待本地服务超时") }
            if errno != EINTR { throw BridgeError("本地连接已断开") }
        }
        throw BridgeError("请求已取消")
    }

    // Try an alternate endpoint only during connection setup. Once bytes
    // have been sent, a retry could duplicate a question or pet action.
    private func connect(before deadline: TimeInterval) throws -> (Int32, Transport) {
        guard let transports else { throw BridgeError("请检查 PAW_HTTP_URL 和 PAW_TOKEN，仅支持本机 HTTP 端口") }
        for transport in transports {
            guard !call.cancelled, uptime < deadline else { break }
            let family: Int32
            switch transport {
            case .unix: family = AF_UNIX
            case .loopback: family = AF_INET
            }
            let fd = socket(family, SOCK_STREAM, 0)
            guard fd >= 0 else { continue }
            do {
                try call.attach(fd)
                var one: Int32 = 1
                guard fcntl(fd, F_SETFL, O_NONBLOCK) == 0,
                      setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout.size(ofValue: one))) == 0
                else { throw BridgeError("无法配置本地连接") }
                switch transport {
                case .unix(let path):
                    var address = sockaddr_un()
                    address.sun_family = sa_family_t(AF_UNIX)
                    address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
                    let bytes = Array(path.utf8)
                    guard !bytes.isEmpty, !bytes.contains(0), bytes.count < MemoryLayout.size(ofValue: address.sun_path)
                    else { throw BridgeError("本地套接字路径无效") }
                    withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
                    try dial(fd, address: &address, before: deadline)
                    var uid: uid_t = 0
                    var gid: gid_t = 0
                    guard getpeereid(fd, &uid, &gid) == 0, uid == geteuid() else { throw BridgeError("用户不匹配") }
                case .loopback(let port, _):
                    var address = sockaddr_in()
                    address.sin_family = sa_family_t(AF_INET)
                    address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
                    address.sin_port = port.bigEndian
                    address.sin_addr.s_addr = INADDR_LOOPBACK.bigEndian
                    try dial(fd, address: &address, before: deadline)
                }
                return (fd, transport)
            } catch {
                call.detach()
                close(fd)
            }
        }
        throw BridgeError("请打开「爪爪 → 设置 → AI 互联」，开启本机连接。")
    }

    private func dial<Address>(_ fd: Int32, address: inout Address, before deadline: TimeInterval) throws {
        let status = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<Address>.size))
            }
        }
        guard status != 0 else { return }
        guard errno == EINPROGRESS || errno == EWOULDBLOCK else { throw BridgeError("本地连接失败") }
        try poll(fd, events: POLLOUT, before: deadline)
        var error: Int32 = 0
        var length = socklen_t(MemoryLayout.size(ofValue: error))
        guard getsockopt(fd, SOL_SOCKET, SO_ERROR, &error, &length) == 0, error == 0 else {
            throw BridgeError("无法打开本地连接")
        }
    }

    private static func instanceHeaders() -> (id: String, token: String)? {
        let env = ProcessInfo.processInfo.environment
        func clean(_ v: String?) -> String? {
            guard let v, !v.isEmpty, v.utf8.count <= 256,
                  v.utf8.allSatisfy({ (33...126).contains($0) }) else { return nil }
            return v
        }
        if let id = clean(env["PAW_INSTANCE_ID"]), let token = clean(env["PAW_INSTANCE_TOKEN"]) {
            return (id, token)
        }
        if let credPath = env["PAW_INSTANCE_CREDENTIAL_FILE"], !credPath.isEmpty {
            let fd = open(credPath, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
            guard fd >= 0 else { return nil }
            defer { close(fd) }
            var st = stat()
            guard fstat(fd, &st) == 0, st.st_uid == geteuid(),
                  (st.st_mode & S_IFMT) == S_IFREG, (st.st_mode & 0o077) == 0,
                  (1...65_536).contains(st.st_size) else { return nil }
            var bytes = [UInt8](repeating: 0, count: Int(st.st_size))
            guard Darwin.read(fd, &bytes, bytes.count) == bytes.count,
                  let obj = try? JSONSerialization.jsonObject(with: Data(bytes)) as? [String: Any],
                  let id = clean(obj["instanceId"] as? String),
                  let token = clean(obj["token"] as? String) else { return nil }
            return (id, token)
        }
        return nil
    }

    private func write(_ fd: Int32, transport: Transport, method: String, path: String,
                       body: Data?, sse: Bool = false, before deadline: TimeInterval) throws {
        var host = "localhost"
        var auth = ""
        if case .loopback(let port, let token) = transport {
            host = "127.0.0.1:\(port)"
            if let token, path != "/v1/health" { auth = "Authorization: Bearer \(token)\r\n" }
        }
        let accept = sse ? "text/event-stream" : "application/json"
        let connection = sse ? "keep-alive" : "close"
        var head = "\(method) \(path) HTTP/1.1\r\nHost: \(host)\r\n\(auth)User-Agent: paw-cli/\(kPawVersion)\r\n"
        if let inst = Self.instanceHeaders() {
            head += "X-Paw-Instance: \(inst.id)\r\nX-Paw-Instance-Token: \(inst.token)\r\n"
        }
        head += "Accept: \(accept)\r\nConnection: \(connection)\r\n"
        if let body { head += "Content-Type: application/json; charset=utf-8\r\nContent-Length: \(body.count)\r\n" }
        head += "\r\n"
        guard head.utf8.count <= maxHeaderBytes else { throw BridgeError("请求头过长") }
        var data = Data(head.utf8)
        if let body { data.append(body) }
        try data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var offset = 0
            while offset < raw.count {
                try poll(fd, events: POLLOUT, before: deadline)
                let n = Darwin.send(fd, base.advanced(by: offset), raw.count - offset, 0)
                if n > 0 { offset += n }
                else if n < 0 && (errno == EINTR || errno == EAGAIN) { continue }
                else { throw BridgeError("本地服务已断开，结果尚未确认") }
            }
        }
    }

    private func read(_ fd: Int32, before deadline: TimeInterval, count: Int = 8192) throws -> Data? {
        var bytes = [UInt8](repeating: 0, count: count)
        while true {
            try poll(fd, events: POLLIN, before: deadline)
            let n = Darwin.read(fd, &bytes, count)
            if n > 0 { return Data(bytes.prefix(n)) }
            if n == 0 { return nil }
            if errno != EINTR && errno != EAGAIN { throw BridgeError("本地服务已断开，结果尚未确认") }
        }
    }

    private func readHeaders(_ fd: Int32, before deadline: TimeInterval) throws -> (Int, [String: String], Data) {
        let separator = Data([13, 10, 13, 10])
        var buffer = Data()
        while buffer.count <= maxHeaderBytes, let packet = try read(fd, before: deadline) {
            buffer.append(packet)
            guard let end = buffer.range(of: separator) else { continue }
            guard end.upperBound <= maxHeaderBytes,
                  let head = String(data: buffer[..<end.lowerBound], encoding: .utf8) else { break }
            let lines = head.components(separatedBy: "\r\n")
            guard let first = lines.first?.split(separator: " ", maxSplits: 2), first.count >= 2,
                  first[0] == "HTTP/1.1", let code = Int(first[1]), (100...599).contains(code) else { break }
            var headers: [String: String] = [:]
            for line in lines.dropFirst() {
                guard let colon = line.firstIndex(of: ":") else { throw BridgeError("本地响应头格式无效") }
                let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                guard key != "content-length" || headers[key] == nil else { throw BridgeError("响应长度重复") }
                headers[key] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            }
            return (code, headers, Data(buffer[end.upperBound...]))
        }
        throw BridgeError("本地服务响应不完整，结果尚未确认")
    }
}

// MARK: - Helpers

// FileHandle.write(_:) raises an Objective-C exception on a closed pipe.
// A reader such as "paw watch | head" may finish before this process.
func writeOutput(_ data: Data, to fd: Int32) {
    data.withUnsafeBytes { raw in
        guard let base = raw.baseAddress else { return }
        var offset = 0
        while offset < raw.count {
            let n = Darwin.write(fd, base.advanced(by: offset), raw.count - offset)
            if n > 0 { offset += n }
            else if n < 0 && errno == EINTR { continue }
            else if fd == STDOUT_FILENO {
                // Losing the MCP output pipe also ends all waiting sockets.
                Darwin._exit(n < 0 && errno == EPIPE ? 0 : 1)
            } else { return }
        }
    }
}

func printErr(_ message: String) {
    writeOutput(Data((message + "\n").utf8), to: STDERR_FILENO)
}

func printOut(_ message: String) {
    writeOutput(Data((message + "\n").utf8), to: STDOUT_FILENO)
}

func jsonString(_ obj: Any, pretty: Bool = false) -> String {
    var options: JSONSerialization.WritingOptions = [.withoutEscapingSlashes]
    if pretty {
        options.insert(.prettyPrinted)
        options.insert(.sortedKeys)
    }
    guard let data = try? JSONSerialization.data(withJSONObject: obj, options: options),
          let str = String(data: data, encoding: .utf8) else {
        return "{}"
    }
    return str
}

func urlEncode(_ value: String) -> String {
    var allowed = CharacterSet.urlQueryAllowed
    allowed.remove(charactersIn: "&=?+#")
    return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
}

func resolvedExecutablePath() -> String {
    var size: UInt32 = 0
    _NSGetExecutablePath(nil, &size)
    if size > 0 {
        var buf = [CChar](repeating: 0, count: Int(size))
        if _NSGetExecutablePath(&buf, &size) == 0 {
            let rawPath = String(decoding: buf.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            if let resolved = realpath(rawPath, nil) {
                defer { free(resolved) }
                return String(cString: resolved)
            }
            return rawPath
        }
    }
    let arg0 = CommandLine.arguments.first ?? "paw"
    if let resolved = realpath(arg0, nil) {
        defer { free(resolved) }
        return String(cString: resolved)
    }
    return arg0
}

func parseActionSpec(_ spec: String, defaultStyle: String = "secondary", shortcut: String? = nil) -> [String: Any] {
    let trimmed = spec.trimmingCharacters(in: .whitespacesAndNewlines)
    let parts = trimmed.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
    var dict: [String: Any] = [:]
    if parts.count == 1 {
        dict["id"] = parts[0]
        dict["label"] = parts[0]
        dict["style"] = defaultStyle
    } else if parts.count == 2 {
        dict["id"] = parts[0].isEmpty ? parts[1] : parts[0]
        dict["label"] = parts[1].isEmpty ? parts[0] : parts[1]
        dict["style"] = defaultStyle
    } else {
        dict["id"] = parts[0].isEmpty ? parts[1] : parts[0]
        dict["label"] = parts[1].isEmpty ? parts[0] : parts[1]
        let style = parts[2].trimmingCharacters(in: .whitespaces)
        dict["style"] = ["primary", "secondary", "destructive"].contains(style) ? style : defaultStyle
        if parts.count >= 4, !parts[3].isEmpty {
            dict["shortcut"] = parts[3]
        }
    }
    if dict["shortcut"] == nil, let shortcut {
        dict["shortcut"] = shortcut
    }
    return dict
}

func parseActionsList(_ csv: String, primaryFirst: Bool) -> [[String: Any]] {
    let items = csv.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    return items.enumerated().map { idx, item in
        let style = (primaryFirst && idx == 0) ? "primary" : "secondary"
        let shortcut = idx < 9 ? "\(idx + 1)" : nil
        return parseActionSpec(item, defaultStyle: style, shortcut: shortcut)
    }
}

func parseFlagValue(_ args: [String], index: inout Int, flag: String) -> String {
    guard index + 1 < args.count else {
        printErr("Missing value for \(flag)")
        exit(1)
    }
    index += 1
    return args[index]
}

func parseNumber(_ args: [String], index: inout Int, flag: String, range: ClosedRange<Double>) -> Double {
    let raw = parseFlagValue(args, index: &index, flag: flag)
    guard let value = Double(raw), value.isFinite, range.contains(value) else {
        printErr("\(flag) 取值应在 \(range.lowerBound) 到 \(range.upperBound) 之间。")
        exit(1)
    }
    return value
}

func validTicket(_ ticket: String) -> Bool {
    ticket.utf8.count == 64 && ticket.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
}

enum Interaction {
    case ask, start, result, cancel, listen

    func status(of response: HTTPResponse) throws -> String {
        if let object = response.object, let status = object["status"] as? String {
            if self == .listen, response.statusCode == 200 {
                if status == "received", let text = object["text"] as? String, !text.isEmpty { return status }
                if ["timeout", "cancelled"].contains(status) { return status }
            } else if self != .listen, let id = object["id"] as? String, !id.isEmpty {
                if self != .start, response.statusCode == 200,
                   ["answered", "dismissed", "timeout", "cancelled"].contains(status) { return status }
                if (self == .result || self == .start), response.statusCode == 202,
                   ["pending", "queued"].contains(status),
                   self == .result || validTicket(object["ticket"] as? String ?? "") { return status }
            }
        }
        throw BridgeError("本机响应与请求不匹配，请检查爪爪中的互动状态。")
    }
}

func readJSONInput(timeout: TimeInterval, desktopHook: Bool = false) -> Data {
    guard isatty(STDIN_FILENO) == 0 else { return Data() }
    let deadline = ProcessInfo.processInfo.systemUptime + timeout
    let limit = desktopHook ? maxDesktopHookBytes : maxRequestBytes
    var discarding = false
    var bytes = Data()
    var buffer = [UInt8](repeating: 0, count: 8192)
    var fd = pollfd(fd: STDIN_FILENO, events: Int16(POLLIN), revents: 0)
    while true {
        let left = deadline - ProcessInfo.processInfo.systemUptime
        guard left > 0 else { return desktopHook ? Data() : bytes }
        let ready = Darwin.poll(&fd, 1, Int32(ceil(left * 1000)))
        if ready < 0 && errno == EINTR { continue }
        guard ready > 0 else { return desktopHook ? Data() : bytes }
        let n = Darwin.read(STDIN_FILENO, &buffer, buffer.count)
        if n < 0 && errno == EINTR { continue }
        guard n > 0 else { return n == 0 ? bytes : Data() }
        if discarding { continue }
        if n > limit - bytes.count {
            guard desktopHook else { return Data() }
            // Let the Codex writer finish without a broken pipe. Discard
            // both the buffered prefix and the tail within the same deadline.
            bytes = Data()
            discarding = true
            continue
        }
        bytes.append(buffer, count: n)
    }
}

// MARK: - CLI Subcommands

