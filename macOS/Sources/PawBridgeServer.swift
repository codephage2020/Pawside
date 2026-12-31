import Darwin
import Foundation
import Security

// One bridge session owns both transports. Never reuse a previous session's
// credentials, callbacks or descriptors after toggling the integration.
@MainActor
final class PawBridgeServer {
    fileprivate weak var hub: PawBridgeHub?
    fileprivate var transport: PawBridgeTransport?
    private let preferredPort: UInt16

    init(hub: PawBridgeHub, preferredPort: UInt16) {
        self.hub = hub
        self.preferredPort = preferredPort
    }

    func start() -> PawRuntimeInfo? {
        if let current = transport { return current.info }
        guard let io = PawBridgeTransport(owner: self, preferredPort: preferredPort) else { return nil }
        transport = io
        return io.info
    }

    func stop() {
        let old = transport
        transport = nil
        old?.shutdown()
    }

    deinit { transport?.shutdown() }

    func broadcast(event: PawBridgeEvent) { transport?.broadcast(event) }
}

// The directory lock is held across publication and cleanup, including on TCP-
// only systems where the home path is too long for a Unix-domain socket.
private final class PawBridgeDirectory {
    private let directory: Int32
    private var owned: [String: ino_t] = [:]

    init?() {
        let url = PawBridgePaths.supportDir
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
        } catch { return nil }
        let fd = open(url.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
        guard fd >= 0 else { return nil }
        var attributes = stat()
        guard fstat(fd, &attributes) == 0, attributes.st_uid == geteuid(),
              attributes.st_mode & 0o022 == 0, flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            close(fd)
            return nil
        }
        // Older builds created a 0755 folder. Only tighten the app's own
        // support folder or a dedicated, otherwise empty override directory.
        if attributes.st_mode & 0o077 != 0 {
            let dedicated = ProcessInfo.processInfo.environment["PAW_BRIDGE_DIR"]?.isEmpty != false
            let entries = try? FileManager.default.contentsOfDirectory(atPath: url.path)
            guard dedicated || entries?.allSatisfy({ ["bridge.sock", "runtime.json"].contains($0) }) == true,
                  fchmod(fd, 0o700) == 0 else {
                close(fd)
                return nil
            }
        }
        directory = fd
    }

    func prepare() -> Bool {
        // Refuse to replace a symlink, an unrelated file, or a live socket
        // from an older process that predates the exclusive directory lock.
        var attrs = stat()
        if fstatat(directory, "runtime.json", &attrs, AT_SYMLINK_NOFOLLOW) == 0 {
            guard attrs.st_mode & S_IFMT == S_IFREG, attrs.st_uid == geteuid(),
                  attrs.st_nlink == 1, attrs.st_size <= 64 * 1024,
                  let data = try? Data(contentsOf: PawBridgePaths.runtimeURL),
                  let previous = try? PawBridgeJSON.decoder().decode(PawRuntimeInfo.self, from: data),
                  previous.protocolVersion == 1 else { return false }
        } else if errno != ENOENT { return false }
        if fstatat(directory, "bridge.sock", &attrs, AT_SYMLINK_NOFOLLOW) == 0 {
            guard attrs.st_mode & S_IFMT == S_IFSOCK, attrs.st_uid == geteuid(),
                  PawBridgeTransport.staleSocket(at: PawBridgePaths.socketURL.path),
                  unlinkat(directory, "bridge.sock", 0) == 0 else { return false }
        } else if errno != ENOENT { return false }
        return true
    }

    func protectSocket() -> Bool {
        var attrs = stat()
        guard fstatat(directory, "bridge.sock", &attrs, AT_SYMLINK_NOFOLLOW) == 0,
              attrs.st_mode & S_IFMT == S_IFSOCK, attrs.st_uid == geteuid() else { return false }
        owned["bridge.sock"] = attrs.st_ino
        return fchmodat(directory, "bridge.sock", 0o600, AT_SYMLINK_NOFOLLOW) == 0
    }

    func publish(_ info: PawRuntimeInfo) -> Bool {
        guard let data = try? PawBridgeJSON.prettyEncoder().encode(info) else { return false }
        let tmp = ".runtime." + UUID().uuidString
        let fd = openat(directory, tmp, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var attrs = stat()
        let stored = data.withUnsafeBytes { bytes -> Bool in
            guard let base = bytes.baseAddress else { return false }
            var offset = 0
            while offset < bytes.count {
                let n = write(fd, base.advanced(by: offset), bytes.count - offset)
                if n < 0 && errno == EINTR { continue }
                guard n > 0 else { return false }
                offset += n
            }
            return true
        }
        guard stored, fchmod(fd, 0o600) == 0, fstat(fd, &attrs) == 0,
              renameat(directory, tmp, directory, "runtime.json") == 0 else {
            unlinkat(directory, tmp, 0)
            return false
        }
        owned["runtime.json"] = attrs.st_ino
        return true
    }

    deinit {
        for (name, inode) in owned {
            var attrs = stat()
            if fstatat(directory, name, &attrs, AT_SYMLINK_NOFOLLOW) == 0, attrs.st_ino == inode {
                unlinkat(directory, name, 0)
            }
        }
        close(directory)
    }
}

// All socket state lives on one serial IO queue. Reads and writes are
// nonblocking, so a slow watch client or a long answer never parks a thread.
fileprivate final class PawBridgeTransport: @unchecked Sendable {
    private static let maxHeaderBytes = 16 * 1024
    private static let maxBodyBytes = 256 * 1024
    private static let maxBufferedOutput = 1024 * 1024
    private static let maxClients = 40
    private static let maxStreams = 8
    private static let delimiter = Data("\r\n\r\n".utf8)

    private weak var owner: PawBridgeServer?
    let info: PawRuntimeInfo
    private let instanceStore = PawInstanceCredentialStore(supportDir: PawBridgePaths.supportDir)
    private let queue = DispatchQueue(label: "local.pawside.bridge.io", qos: .userInitiated)
    private var directory: PawBridgeDirectory?
    private var listeners: [DispatchSourceRead] = []
    private var clients: [Int32: Client] = [:]
    private var watchdog: DispatchSourceTimer?
    private var nextKeepalive = 0.0
    private var clock: TimeInterval { ProcessInfo.processInfo.systemUptime }

    // The last cancelled dispatch source releases its descriptor. A delayed
    // write/cancel handler can never operate on a recycled fd.
    private final class Descriptor {
        let fd: Int32
        init(_ fd: Int32) { self.fd = fd }
        deinit { close(fd) }
    }

    private enum Wait {
        case ask(ticket: String, taskTicket: String?)
        case command(String)
        case codex(ticket: String, id: UUID)
    }

    private final class Client: @unchecked Sendable {
        enum Phase { case reading, processing, parked, writing, stream }
        let descriptor: Descriptor
        let isUnix: Bool
        var fd: Int32 { descriptor.fd }
        let reader: DispatchSourceRead
        var writer: DispatchSourceWrite?
        var phase: Phase = .reading
        var deadline: TimeInterval
        var wait: Wait?
        var header: Header?
        var input = Data()
        var output = Data()
        var offset = 0

        init(fd: Int32, isUnix: Bool, deadline: TimeInterval, queue: DispatchQueue) {
            self.descriptor = Descriptor(fd)
            self.isUnix = isUnix
            self.deadline = deadline
            reader = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
            reader.setCancelHandler { [descriptor] in withExtendedLifetime(descriptor) {} }
        }
    }

    @MainActor
    init?(owner: PawBridgeServer, preferredPort: UInt16) {
        guard let directory = PawBridgeDirectory(), directory.prepare(),
              let token = Self.generateToken() else { return nil }
        self.owner = owner
        self.directory = directory
        let socketPath = PawBridgePaths.socketURL.path
        let unix = Self.openUnixSocket(at: socketPath, directory: directory)
        let tcp = Self.openTCPSocket(preferredPort: preferredPort)
        guard unix != nil || tcp != nil else { return nil }
        let runtime = PawRuntimeInfo(
            pid: getpid(), version: PawBridgeHub.appVersion, protocolVersion: PawBridgeHub.protocolVersion,
            socketPath: unix != nil ? socketPath : "",
            httpUrl: tcp.map { "http://127.0.0.1:\($0.1)" } ?? "",
            token: token, cliPath: PawBridgePaths.bundledCLIPath, startedAt: Date(),
            capabilities: ["say", "status", "ask", "ask-ticket", "listen", "act", "create-action", "connect-pet", "ime",
                           "events", "mcp", "url", "distributed-notification", "plugins"]
                + PawBridgeCapabilities.supported
        )
        self.info = runtime
        guard directory.publish(runtime) else {
            if let unix { close(unix) }
            if let tcp { close(tcp.0) }
            return nil
        }
        _ = try? PawBridgeThinClient.ensureInstalled(cliPath: PawBridgePaths.bundledCLIPath,
                                                     supportDir: PawBridgePaths.supportDir)
        queue.sync {
            if let unix { self.listen(fd: unix, isUnix: true) }
            if let tcp { self.listen(fd: tcp.0, isUnix: false) }
        }
    }

    func shutdown() {
        queue.sync {
            listeners.forEach { $0.cancel() }
            listeners.removeAll()
            for client in Array(clients.values) { disconnect(client) }
            directory = nil
        }
    }

    private func listen(fd: Int32, isUnix: Bool) {
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in self?.acceptClients(from: fd, isUnix: isUnix) }
        source.setCancelHandler { close(fd) }
        listeners.append(source)
        source.resume()
    }

    private func acceptClients(from fd: Int32, isUnix: Bool) {
        guard directory != nil else { return }
        for _ in 0..<16 {
            let accepted = accept(fd, nil, nil)
            guard accepted >= 0 else {
                if errno == EINTR { continue }
                break
            }
            guard Self.configureSocket(accepted), !isUnix || Self.peerIsOwner(accepted) else {
                close(accepted)
                continue
            }
            guard clients.count < Self.maxClients else {
                _ = "HTTP/1.1 503 Service Unavailable\r\nConnection: close\r\nContent-Length: 0\r\n\r\n".withCString {
                    send(accepted, $0, strlen($0), 0)
                }
                close(accepted)
                continue
            }
            let client = Client(fd: accepted, isUnix: isUnix, deadline: clock + 5, queue: queue)
            clients[accepted] = client
            client.reader.setEventHandler { [weak self, weak client] in
                if let client { self?.readClient(client) }
            }
            client.reader.resume()
            startWatchdogIfNeeded()
        }
    }

    private func disconnect(_ client: Client) {
        guard clients[client.fd] === client else { return }
        clients.removeValue(forKey: client.fd)
        client.reader.cancel()
        client.writer?.cancel()
        if let wait = client.wait { cancel(wait) }
        if clients.isEmpty {
            watchdog?.cancel()
            watchdog = nil
        }
    }

    private func startWatchdogIfNeeded() {
        guard watchdog == nil else { return }
        nextKeepalive = clock + 15
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 1, repeating: 1, leeway: .milliseconds(100))
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            let now = self.clock
            for client in Array(self.clients.values) {
                if client.deadline <= now {
                    self.disconnect(client)
                } else if client.phase == .stream, self.nextKeepalive <= now {
                    self.enqueue(Data(": keepalive\n\n".utf8), to: client)
                }
            }
            if self.nextKeepalive <= now { self.nextKeepalive = now + 15 }
        }
        watchdog = timer
        timer.resume()
    }

    // Waits retain no UI callback on the IO queue. EOF while parking (including
    // cancellation from a harness) is reconciled even if it raced registration.
    private func park(_ client: Client, for wait: Wait, timeout: TimeInterval) {
        queue.async { [weak self] in
            guard let self else { return }
            guard self.clients[client.fd] === client else { self.cancel(wait); return }
            guard client.phase == .processing else { return }
            client.phase = .parked
            client.wait = wait
            client.deadline = self.clock + timeout + 5
        }
    }

    private func cancel(_ wait: Wait) {
        onMain { hub in
            switch wait {
            case .ask(let ticket, let taskTicket):
                // A public correlation ID can be reused after its answer expires or is evicted.
                // Cancel only the question that originally held this connection.
                if let id = hub.idForTicket(ticket),
                   hub.resolveAsk(id: id, status: "cancelled")?.status == "cancelled", let taskTicket {
                    hub.codex.lostQuestionConnection(ticket: taskTicket)
                }
            case .command(let id): hub.cancelListener(id: id)
            case .codex(let ticket, let id): hub.codex.stopWatching(ticket: ticket, id: id)
            }
        }
    }

    private func onMain(_ client: Client? = nil, _ action: @escaping @MainActor @Sendable (PawBridgeHub) -> Void) {
        DispatchQueue.main.async { [weak self] in
            guard let self, let owner = self.owner, owner.transport === self,
                  client?.reader.isCancelled != true, let hub = owner.hub else { return }
            action(hub)
        }
    }

    // MARK: Responses and streaming events

    private func enqueue(_ data: Data, to client: Client) {
        guard clients[client.fd] === client else { return }
        guard client.output.count - client.offset + data.count <= Self.maxBufferedOutput else {
            disconnect(client)
            return
        }
        if client.output.isEmpty { client.deadline = clock + 5 }
        if client.offset > 0 {
            client.output = Data(client.output.dropFirst(client.offset))
            client.offset = 0
        }
        client.output.append(data)
        if client.writer == nil { flush(client) }
    }

    private func flush(_ client: Client) {
        guard clients[client.fd] === client else { return }
        while client.offset < client.output.count {
            let count = client.output.withUnsafeBytes { bytes -> Int in
                guard let base = bytes.baseAddress else { return -1 }
                return send(client.fd, base.advanced(by: client.offset), bytes.count - client.offset, 0)
            }
            if count > 0 {
                client.offset += count
                continue
            }
            if count < 0 && errno == EINTR { continue }
            guard count < 0 && (errno == EAGAIN || errno == EWOULDBLOCK) else {
                disconnect(client)
                return
            }
            if client.writer == nil {
                let writer = DispatchSource.makeWriteSource(fileDescriptor: client.fd, queue: queue)
                writer.setEventHandler { [weak self, weak client] in
                    if let client { self?.flush(client) }
                }
                writer.setCancelHandler { [descriptor = client.descriptor] in withExtendedLifetime(descriptor) {} }
                client.writer = writer
                writer.resume()
            }
            return
        }
        client.writer?.cancel()
        client.writer = nil
        client.output = Data()
        client.offset = 0
        if client.phase == .stream {
            client.deadline = .infinity
        } else {
            disconnect(client)
        }
    }

    func broadcast(_ event: PawBridgeEvent) {
        queue.async { [weak self] in
            guard let self, let frame = Self.frame(event) else { return }
            for client in Array(self.clients.values) where client.phase == .stream {
                self.enqueue(frame, to: client)
            }
        }
    }

    private static func frame(_ event: PawBridgeEvent) -> Data? {
        guard let encoded = try? PawBridgeJSON.encoder().encode(event) else { return nil }
        var frame = Data("id: \(event.seq)\nevent: \(event.type)\ndata: ".utf8)
        frame.append(encoded)
        frame.append(contentsOf: "\n\n".utf8)
        return frame
    }

    private func subscribe(_ client: Client, replay: [PawBridgeEvent]) {
        queue.async { [weak self] in
            guard let self, self.clients[client.fd] === client else { return }
            guard self.clients.values.filter({ $0.phase == .stream }).count < Self.maxStreams else {
                self.error(client, 429, "too_many_watchers")
                return
            }
            client.phase = .stream
            var data = Data("HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nCache-Control: no-store\r\nConnection: keep-alive\r\nX-Accel-Buffering: no\r\n\r\n".utf8)
            for event in replay {
                if let frame = Self.frame(event) { data.append(frame) }
            }
            self.enqueue(data, to: client)
        }
    }

    private func reply<T: Encodable & Sendable>(_ client: Client, _ value: T, status: Int = 200) {
        queue.async { [weak self, weak client] in
            guard let self, let client, self.clients[client.fd] === client else { return }
            guard let body = try? PawBridgeJSON.encoder().encode(value) else {
                self.error(client, 500, "encode_failed")
                return
            }
            self.writeResponse(client, status: status, body: body)
        }
    }

    private func error(_ client: Client, _ status: Int, _ code: String) {
        struct Failure: Encodable {
            let ok = false
            let error: String
        }
        reply(client, Failure(error: code), status: status)
    }

    private func writeResponse(_ client: Client, status: Int, body: Data) {
        let reason: String
        switch status {
        case 200: reason = "OK"
        case 202: reason = "Accepted"
        case 204: reason = "No Content"
        case 400: reason = "Bad Request"
        case 401: reason = "Unauthorized"
        case 403: reason = "Forbidden"
        case 404: reason = "Not Found"
        case 409: reason = "Conflict"
        case 413: reason = "Payload Too Large"
        case 429: reason = "Too Many Requests"
        default: reason = "Internal Server Error"
        }
        let header = "HTTP/1.1 \(status) \(reason)\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: \(body.count)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
        var packet = Data(header.utf8)
        packet.append(body)
        client.wait = nil
        client.phase = .writing
        enqueue(packet, to: client)
    }

    // MARK: HTTP/1.1, one JSON request per connection

    private struct Header {
        let method: String
        let path: String
        let query: [String: String]
        let contentLength: Int
        let since: String?
        let instanceId: String?
        let instanceToken: String?
    }

    private func readClient(_ client: Client) {
        guard clients[client.fd] === client else { return }
        var chunk = [UInt8](repeating: 0, count: 8192)
        // A bounded batch lets watch clients and shutdown progress under load.
        for _ in 0..<8 {
            let count = recv(client.fd, &chunk, chunk.count, 0)
            if count < 0 && errno == EINTR { continue }
            if count < 0 && (errno == EWOULDBLOCK || errno == EAGAIN) { return }
            guard count > 0, client.phase == .reading else {
                disconnect(client)
                return
            }
            let previousCount = client.input.count
            client.input.append(chunk, count: count)
            if client.header == nil {
                let start = max(0, previousCount - Self.delimiter.count + 1)
                guard let range = client.input.range(of: Self.delimiter, in: start..<client.input.count) else {
                    if client.input.count > Self.maxHeaderBytes {
                        error(client, 400, "headers_too_large")
                        return
                    }
                    continue
                }
                guard range.upperBound <= Self.maxHeaderBytes,
                      let string = String(data: client.input[..<range.lowerBound], encoding: .utf8) else {
                    error(client, 400, "invalid_headers")
                    return
                }
                guard let header = readHeader(client, string) else { return }
                client.header = header
                client.input = Data(client.input[range.upperBound...])
            }
            guard let header = client.header, client.input.count >= header.contentLength else { continue }
            guard client.input.count == header.contentLength else {
                error(client, 400, "unexpected_data")
                return
            }
            client.phase = .processing
            let body = client.input
            client.input = Data()
            route(client, header, body)
            return
        }
    }

    private func readHeader(_ client: Client, _ string: String) -> Header? {
        func reject(_ code: String, _ status: Int = 400) -> Header? {
            error(client, status, code)
            return nil
        }
        let lines = string.components(separatedBy: "\r\n")
        guard let parts = lines.first?.split(separator: " "), parts.count == 3,
              parts[2] == "HTTP/1.1" || parts[2] == "HTTP/1.0",
              parts[1].hasPrefix("/") || (parts[0] == "OPTIONS" && parts[1] == "*") else {
            return reject("malformed_request_line")
        }
        let method = parts[0].uppercased()
        let route = parts[1].split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        let path = String(route[0])
        var query = [String: String]()
        if route.count == 2 {
            for pair in route[1].split(separator: "&") {
                let kv = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                guard let key = kv.first?.removingPercentEncoding, !key.isEmpty, query[key] == nil,
                      let value = (kv.count == 2 ? String(kv[1]) : "")
                          .replacingOccurrences(of: "+", with: " ").removingPercentEncoding else {
                    return reject("invalid_query")
                }
                query[key] = value
            }
        }
        var headers = [String: String]()
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { return reject("invalid_header") }
            let key = line[..<colon].lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty, key.utf8.allSatisfy({ $0 > 32 && $0 < 127 }),
                  !value.utf8.contains(where: { $0 < 32 || $0 == 127 }),
                  headers[key] == nil else { return reject("invalid_header") }
            headers[key] = value
        }
        guard headers["transfer-encoding"] == nil else { return reject("unsupported_transfer_encoding") }
        if !client.isUnix {
            // Do not allow a site, including one with a rebound hostname, to
            // use a browser to reach a service intended for native clients.
            let host = headers["host"]?.lowercased() ?? ""
            let port = info.httpUrl.split(separator: ":").last ?? ""
            guard ["127.0.0.1", "localhost", "127.0.0.1:\(port)", "localhost:\(port)"].contains(host),
                  headers["origin"] == nil, headers["sec-fetch-site"] == nil else {
                return reject("local_clients_only", 403)
            }
            let isPublic = (method == "GET" && (path == "/v1/health" || path == "/v1/bridge/capabilities"))
                || method == "OPTIONS"
            guard isPublic || isAuthorized(headers) else { return reject("unauthorized", 401) }
        }
        let text = headers["content-length"] ?? "0"
        guard text.utf8.allSatisfy({ (48...57).contains($0) }), let length = Int(text) else {
            return reject("invalid_content_length")
        }
        guard length <= Self.maxBodyBytes else { return reject("payload_too_large", 413) }
        return Header(method: method, path: path, query: query, contentLength: length,
                      since: query["since"] ?? headers["last-event-id"],
                      instanceId: headers["x-paw-instance"],
                      instanceToken: headers["x-paw-instance-token"])
    }

    private func authorizeInstanceIfPresent(_ req: Header, requiredCapability: String, event: String? = nil) throws -> PawInstanceCredential? {
        guard let instanceId = req.instanceId else { return nil }
        guard let token = req.instanceToken, !token.isEmpty else {
            throw PawInstanceAuthError.invalidToken
        }
        return try instanceStore.authorize(instanceId: instanceId, token: token,
                                           requiredCapability: requiredCapability, event: event)
    }

    private func isAuthorized(_ headers: [String: String]) -> Bool {
        let candidate: String
        if let auth = headers["authorization"], auth.prefix(7).lowercased() == "bearer " {
            candidate = String(auth.dropFirst(7)).trimmingCharacters(in: .whitespaces)
        } else if let header = headers["x-paw-token"] {
            candidate = header
        } else { return false }
        guard !info.token.isEmpty, candidate.utf8.count == info.token.utf8.count else { return false }
        var difference: UInt8 = 0
        for (a, b) in zip(candidate.utf8, info.token.utf8) { difference |= a ^ b }
        return difference == 0
    }

    private func route(_ client: Client, _ req: Header, _ body: Data) {
        let decoder = PawBridgeJSON.decoder()
        do {
            switch (req.method, req.path) {
            case ("OPTIONS", _):
                writeResponse(client, status: 204, body: Data())
            case ("GET", "/v1/health"):
                struct Health: Encodable {
                    let ok = true
                    let app = "Pawside"
                    let version: String
                    let protocolVersion: Int
                    let pid: Int32
                    let uptimeSec: Double
                    let bridgeCapabilities: [String]
                    let thinClientPath: String
                }
                let elapsed = max(0, Date().timeIntervalSince(info.startedAt))
                reply(client, Health(version: info.version, protocolVersion: info.protocolVersion,
                                     pid: info.pid, uptimeSec: (elapsed * 100).rounded() / 100,
                                     bridgeCapabilities: PawBridgeCapabilities.supported,
                                     thinClientPath: PawBridgePaths.thinClientURL.path))
            case ("GET", "/v1/bridge/capabilities"):
                struct CapabilitiesResponse: Encodable {
                    let protocolVersion: Int
                    let capabilities: [String]
                    let thinClientPath: String
                }
                reply(client, CapabilitiesResponse(protocolVersion: info.protocolVersion,
                                                   capabilities: PawBridgeCapabilities.supported,
                                                   thinClientPath: PawBridgePaths.thinClientURL.path))
            case ("POST", "/v1/bridge/event"):
                guard let instanceId = req.instanceId, let token = req.instanceToken else {
                    return error(client, 401, "missing_instance_credential")
                }
                struct BridgeEventPayload: Decodable {
                    let event: String
                    let text: String?
                    let progress: Double?
                    let session: String?
                    let state: String?
                }
                let payload = try decoder.decode(BridgeEventPayload.self, from: body)
                let cred: PawInstanceCredential
                do {
                    cred = try instanceStore.authorize(instanceId: instanceId, token: token,
                                                       requiredCapability: PawBridgeCapabilities.eventsV1,
                                                       event: payload.event)
                } catch let authErr as PawInstanceAuthError {
                    return error(client, authErr.httpStatus, authErr.code)
                }
                let runState = payload.state.flatMap(PawAgentRunState.init(rawValue:)) ?? .working
                let label = payload.text ?? payload.event
                guard PawBridgeJSON.validContent(label, limit: 120) else {
                    return error(client, 400, "invalid_event_text")
                }
                struct BridgeEventReply: Encodable {
                    let ok = true
                    let instanceId: String
                    let event: String
                }
                onMain(client) { hub in
                    if runState == .idle {
                        hub.clearStatus(id: payload.session ?? cred.instanceId, source: cred.pluginId)
                    } else {
                        hub.setStatus(source: cred.pluginId,
                                      sessionId: payload.session ?? cred.instanceId,
                                      state: runState,
                                      label: label,
                                      detail: nil,
                                      progress: payload.progress,
                                      pet: nil,
                                      ttl: nil,
                                      pluginID: cred.pluginId)
                    }
                    self.reply(client, BridgeEventReply(instanceId: cred.instanceId, event: payload.event))
                }
            case ("GET", "/v1/state"):
                onMain(client) { hub in self.reply(client, hub.snapshot()) }
            case ("GET", "/v1/events"):
                let since = req.since.flatMap(Int.init)
                guard req.since == nil || since != nil else { return error(client, 400, "invalid_since") }
                onMain(client) { hub in self.subscribe(client, replay: since.map { hub.events(since: $0) } ?? []) }
            case ("GET", "/v1/plugins"):
                onMain(client) { hub in self.reply(client, ["plugins": hub.plugins.catalog]) }
            case ("POST", "/v1/plugins/emit"):
                guard let fields = try JSONSerialization.jsonObject(with: body) as? [String: Any],
                      Set(fields.keys).isSubset(of: ["plugin", "event", "text", "progress", "session"]) else {
                    return error(client, 400, "invalid_plugin_event")
                }
                let event = try decoder.decode(PawPluginEvent.self, from: body)
                do {
                    _ = try authorizeInstanceIfPresent(req, requiredCapability: PawBridgeCapabilities.eventsV1,
                                                       event: event.event)
                } catch let authErr as PawInstanceAuthError {
                    return error(client, authErr.httpStatus, authErr.code)
                }
                onMain(client) { hub in
                    do {
                        let result = try hub.plugins.emit(event)
                        self.reply(client, result, status: result.ticket == nil ? 200 : 202)
                    } catch let failure as PawPluginFailure {
                        self.error(client, failure.status, failure.code)
                    } catch { self.error(client, 400, "invalid_plugin_event") }
                }
            case ("POST", "/v1/say"):
                say(client, try decoder.decode(SayPayload.self, from: body))
            case ("DELETE", "/v1/say"):
                let id = req.query["id"]
                guard valid(id, 96) else { return error(client, 400, "invalid_id") }
                onMain(client) { hub in
                    hub.dismissBubble(id: id)
                    self.reply(client, ["ok": true])
                }
            case ("POST", "/v1/dismiss"):
                onMain(client) { hub in
                    hub.dismissBubble()
                    hub.dismissIMEHint()
                    self.reply(client, ["ok": true])
                }
            case ("POST", "/v1/status"):
                do {
                    _ = try authorizeInstanceIfPresent(req, requiredCapability: PawBridgeCapabilities.sessionV1)
                } catch let authErr as PawInstanceAuthError {
                    return error(client, authErr.httpStatus, authErr.code)
                }
                status(client, try decoder.decode(StatusPayload.self, from: body))
            case ("DELETE", "/v1/status"):
                let id = req.query["id"], source = req.query["source"]
                guard valid(id, 241), valid(source, 48) else { return error(client, 400, "invalid_status") }
                onMain(client) { hub in
                    hub.clearStatus(id: id, source: source)
                    self.reply(client, ["ok": true])
                }
            case ("POST", "/v1/ask"):
                do {
                    _ = try authorizeInstanceIfPresent(req, requiredCapability: PawBridgeCapabilities.askV1)
                } catch let authErr as PawInstanceAuthError {
                    return error(client, authErr.httpStatus, authErr.code)
                }
                ask(client, try decoder.decode(AskPayload.self, from: body))
            case ("POST", "/v1/listen"):
                listenForCommand(client, try decoder.decode(ListenPayload.self, from: body))
            case ("POST", "/v1/codex/hook"):
                let hook = try decoder.decode(PawCodexHook.self, from: body)
                guard hook.valid else { return error(client, 400, "invalid_hook") }
                onMain(client) { hub in self.reply(client, hub.codex.handle(hook)) }
            case ("POST", "/v1/codex/task"):
                let command = try decoder.decode(PawCodexCommand.self, from: body)
                guard command.valid else { return error(client, 400, "invalid_task") }
                onMain(client) { hub in self.reply(client, hub.codex.handle(command)) }
            case ("POST", "/v1/codex/watch"):
                let request = try decoder.decode([String: String].self, from: body)
                guard request.count == 1, let ticket = request["ticket"], Self.validTicket(ticket) else {
                    return error(client, 400, "invalid_ticket")
                }
                onMain(client) { [self, client] hub in
                    // A queued update or a closed task can reply synchronously.
                    // Only a registered wait has a cancellation id.
                    let id = hub.codex.watch(ticket: ticket) { [weak self, weak client] reply in
                        if let client { self?.reply(client, reply) }
                    }
                    if let id { self.park(client, for: .codex(ticket: ticket, id: id), timeout: 23) }
                }
            case ("POST", "/v1/codex/ack"):
                let receipt = try decoder.decode(PawCodexAcknowledgement.self, from: body)
                guard receipt.valid else { return error(client, 400, "invalid_receipt") }
                onMain(client) { hub in self.reply(client, ["ok": hub.codex.acknowledge(receipt)]) }
            case ("POST", "/v1/links/connect"), ("POST", "/v1/links/result"):
                let request = try decoder.decode(PawLinkRequest.self, from: body)
                let connect = req.path.hasSuffix("/connect")
                let keys: Set<String> = connect ? ["pet", "target", "project", "github"] : ["ticket", "cancel"]
                guard let raw = try JSONSerialization.jsonObject(with: body) as? [String: Any],
                      Set(raw.keys).isSubset(of: keys) else { return error(client, 400, "invalid_link") }
                if connect {
                    guard request.pet != nil, valid(request.pet, 96), valid(request.target, 96),
                          valid(request.project, 4095),
                          request.github == true ? request.project == nil : request.project?.hasPrefix("/") == true
                    else { return error(client, 400, "invalid_link") }
                } else if !Self.validTicket(request.ticket ?? "") {
                    return error(client, 400, "invalid_link")
                }
                onMain(client) { hub in
                    guard hub.settings.enabled, let handle = hub.onPetLink else {
                        return self.error(client, 403, "links_disabled")
                    }
                    self.reply(client, handle(request))
                }
            case ("POST", "/v1/actions/create"), ("POST", "/v1/actions/result"):
                let request = try decoder.decode(PawDrawingRequest.self, from: body)
                let create = req.path.hasSuffix("/create")
                let keys: Set<String> = create ? ["pet", "name", "prompt", "provider"] : ["ticket", "cancel"]
                guard let raw = try JSONSerialization.jsonObject(with: body) as? [String: Any],
                      Set(raw.keys).isSubset(of: keys) else { return error(client, 400, "invalid_drawing") }
                if create {
                    guard request.pet != nil, request.prompt != nil,
                          valid(request.pet, 96), valid(request.name, 16), valid(request.prompt, 400, multiline: true),
                          ["agent", "api"].contains(request.provider ?? "agent")
                    else { return error(client, 400, "invalid_drawing") }
                } else if !Self.validTicket(request.ticket ?? "") {
                    return error(client, 400, "invalid_drawing")
                }
                onMain(client) { hub in
                    guard hub.settings.enabled, hub.settings.allowActionCreation, let create = hub.onDrawing else {
                        return self.error(client, 403, "drawing_disabled")
                    }
                    self.reply(client, create(request))
                }
            case ("POST", "/v1/act"):
                act(client, try decoder.decode(PawActRequest.self, from: body))
            case ("POST", "/v1/ime"):
                ime(client, try decoder.decode(IMEPayload.self, from: body))
            default:
                guard req.path.hasPrefix("/v1/ask/") else { return error(client, 404, "not_found") }
                if req.method == "POST", req.path.hasSuffix("/respond") {
                    return error(client, 403, "local_answer_only")
                }
                guard req.method == "GET" || req.method == "DELETE" else { return error(client, 404, "not_found") }
                let ticket = String(req.path.dropFirst("/v1/ask/".count))
                readAsk(client, ticket: ticket, cancel: req.method == "DELETE")
            }
        } catch {
            self.error(client, 400, "invalid_json")
        }
    }

    // MARK: Endpoint payloads

    private func valid(_ text: String?, _ limit: Int, multiline: Bool = false, allowBlank: Bool = false) -> Bool {
        guard let text else { return true }
        return PawBridgeJSON.validContent(text, limit: limit)
            && (multiline || text.rangeOfCharacter(from: .newlines) == nil)
            && (allowBlank || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    private func validProgress(_ progress: Double?, ttl: Double?) -> Bool {
        (0...1).contains(progress ?? 0) && (0...86_400).contains(ttl ?? 0)
    }

    private struct SayPayload: Decodable {
        let id: String?
        let pet: String?
        let source: String?
        let title: String?
        let text: String
        let subtitle: String?
        let mood: PawMood?
        let progress: Double?
        let ttl: Double?
        let sound: Bool?
        let anchor: PawAnchorMode?
    }

    private func say(_ client: Client, _ p: SayPayload) {
        guard valid(p.id, 96), valid(p.source, 48), valid(p.pet, 96),
              valid(p.text, 400, multiline: true), valid(p.title, 80), valid(p.subtitle, 160, multiline: true),
              validProgress(p.progress, ttl: p.ttl) else { return error(client, 400, "invalid_say") }
        onMain(client) { hub in
            let item = hub.say(id: p.id, pet: p.pet, source: p.source ?? "agent", title: p.title, text: p.text,
                               subtitle: p.subtitle, mood: p.mood ?? .neutral, progress: p.progress,
                               ttl: p.ttl ?? 5.5, sound: p.sound ?? false, anchor: p.anchor ?? .pet)
            self.reply(client, item)
        }
    }

    private struct StatusPayload: Decodable {
        let source: String?
        let sessionId: String?
        let session: String?
        let state: PawAgentRunState?
        let label: String?
        let text: String?
        let detail: String?
        let progress: Double?
        let pet: String?
        let ttl: Double?
        let clear: Bool?
    }

    private func status(_ client: Client, _ p: StatusPayload) {
        let session = p.sessionId ?? p.session
        let state = p.state ?? .working
        let label = p.label ?? p.text ?? ""
        guard valid(p.source, 48), valid(session, 96), valid(p.pet, 96),
              valid(label, 100, allowBlank: p.clear == true || state == .idle),
              valid(p.detail, 300, multiline: true), validProgress(p.progress, ttl: p.ttl),
              !(p.clear == true && p.source == nil && session != nil) else {
            return error(client, 400, "invalid_status")
        }
        onMain(client) { hub in
            if p.clear == true {
                if let source = p.source, let session {
                    // Let the runtime use the same escaped key as an upsert.
                    hub.setStatus(source: source, sessionId: session, state: .idle, label: "")
                } else {
                    hub.clearStatus(source: p.source)
                }
                self.reply(client, ["ok": true])
            } else {
                let item = hub.setStatus(source: p.source ?? "agent", sessionId: session,
                                         state: state, label: label, detail: p.detail,
                                         progress: p.progress, pet: p.pet, ttl: p.ttl)
                self.reply(client, item)
            }
        }
    }

    private enum FlexibleActionItem: Decodable {
        case object(PawAskAction)
        case string(String)

        init(from decoder: Decoder) throws {
            let single = try decoder.singleValueContainer()
            if let str = try? single.decode(String.self) {
                self = .string(str)
            } else {
                self = .object(try single.decode(PawAskAction.self))
            }
        }
    }

    private static func normalizeActions(_ items: [FlexibleActionItem]?) -> [PawAskAction] {
        guard let items else { return [] }
        return items.enumerated().map { idx, item in
            switch item {
            case .object(let action):
                return action
            case .string(let raw):
                return PawAskAction(
                    id: raw,
                    label: raw,
                    style: idx == 0 ? .primary : .secondary,
                    shortcut: "\(idx + 1)"
                )
            }
        }
    }

    private struct AskPayload: Decodable {
        let taskTicket: String?
        let id: String?
        let source: String?
        let pet: String?
        let title: String?
        let prompt: String
        let detail: String?
        let mood: PawMood?
        let actions: [FlexibleActionItem]?
        let allowInput: Bool?
        let inputPlaceholder: String?
        let timeout: Double?
        let sound: Bool?
        let wait: Bool?
    }

    private struct AskReceipt: Encodable {
        let id: String
        let status: String
        // Created once. Polls do not echo the private capability.
        let ticket: String?
        let request: PawAskRequest
    }

    private func ask(_ client: Client, _ p: AskPayload) {
        guard valid(p.id, 96), valid(p.source, 48), valid(p.pet, 96),
              valid(p.title, 60), valid(p.detail, 400, multiline: true), (p.actions?.count ?? 0) <= 4 else {
            return error(client, 400, "invalid_ask")
        }
        let actions = Self.normalizeActions(p.actions)
        onMain(client) { [self, client] hub in
            guard let ask = hub.openAsk(
                id: p.id, source: p.source ?? "agent", pet: p.pet, title: p.title, prompt: p.prompt,
                detail: p.detail, mood: p.mood ?? .alert, actions: actions, allowInput: p.allowInput ?? false,
                inputPlaceholder: p.inputPlaceholder, timeout: p.timeout ?? 60, sound: p.sound ?? true,
                taskTicket: p.taskTicket
            ) else {
                let code = hub.askError
                let status = ["interactive_ask_disabled": 403, "task_ended": 404, "duplicate_ask": 409, "queue_full": 429]
                return self.error(client, status[code] ?? 400, code)
            }
            guard let ticket = hub.askTicket(id: ask.id) else {
                _ = hub.resolveAsk(id: ask.id, status: "cancelled")
                return self.error(client, 500, "ticket_unavailable")
            }
            if p.wait == false {
                let status = hub.pendingAsk?.id == ask.id ? "pending" : "queued"
                self.reply(client, AskReceipt(id: ask.id, status: status, ticket: ticket, request: ask), status: 202)
            } else {
                self.park(client, for: .ask(ticket: ticket, taskTicket: p.taskTicket), timeout: ask.timeout)
                hub.waitForAsk(id: ask.id) { [weak self, weak client] response in
                    if let client { self?.reply(client, response) }
                }
            }
        }
    }

    private static func validTicket(_ ticket: String) -> Bool {
        ticket.utf8.count == 64 && ticket.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    private func readAsk(_ client: Client, ticket: String, cancel: Bool) {
        guard Self.validTicket(ticket) else { return error(client, 404, "ask_not_found") }
        onMain(client) { hub in
            guard let id = hub.idForTicket(ticket) else { return self.error(client, 404, "ask_not_found") }
            if let result = hub.askResult(id: id) {
                self.reply(client, result)
            } else if cancel, let result = hub.resolveAsk(id: id, status: "cancelled") {
                self.reply(client, result)
            } else if !cancel, let ask = hub.requestForAsk(id: id) {
                let status = hub.pendingAsk?.id == ask.id ? "pending" : "queued"
                self.reply(client, AskReceipt(id: id, status: status, ticket: nil, request: ask), status: 202)
            } else {
                self.error(client, 404, "ask_not_found")
            }
        }
    }

    private struct ListenPayload: Decodable {
        let source: String
        let timeout: TimeInterval?
    }

    private func listenForCommand(_ client: Client, _ p: ListenPayload) {
        let timeout = p.timeout ?? 120
        guard valid(p.source, 48), (1...600).contains(timeout) else {
            return error(client, 400, "invalid_listener")
        }
        onMain(client) { [self, client] hub in
            // The user's permission and receiver availability have different
            // recovery paths. A disabled interaction must not trigger a retry.
            guard hub.settings.enabled, hub.settings.allowInteractiveAsk else {
                return self.error(client, 403, "interactive_ask_disabled")
            }
            let id = hub.listen(source: p.source, timeout: timeout) { [weak self, weak client] response in
                if let client { self?.reply(client, response) }
            }
            guard let id else { return self.error(client, 409, "receiver_unavailable") }
            self.park(client, for: .command(id), timeout: timeout)
        }
    }

    private func act(_ client: Client, _ p: PawActRequest) {
        struct ActResponse: Encodable {
            let ok: Bool
            let action: String
        }
        guard valid(p.action, 48), valid(p.source, 48), valid(p.pet, 96), valid(p.value, 96) else {
            return error(client, 400, "invalid_action")
        }
        onMain(client) { hub in
            guard hub.permitsAction(p) else { return self.error(client, 403, "control_disabled") }
            self.reply(client, ActResponse(ok: hub.performAct(p), action: p.action))
        }
    }

    private struct IMEPayload: Decodable {
        let id: String?
        let source: String?
        let language: String?
        let lang: String?
        let badge: String?
        let text: String?
        let suggestions: [FlexibleActionItem]?
        let copyOnPick: Bool?
        let ttl: Double?
    }

    private func ime(_ client: Client, _ p: IMEPayload) {
        guard (p.suggestions?.count ?? 0) <= 4 else { return error(client, 400, "invalid_ime") }
        // Action IDs are visible in ime.picked events. Shorthand arguments
        // must never implicitly use the writing suggestion itself as an ID.
        let suggestions = Self.normalizeActions(p.suggestions).enumerated().map { index, action in
            guard action.id == action.label else { return action }
            return PawAskAction(id: "item-\(index + 1)", label: action.label,
                                style: action.style, shortcut: action.shortcut)
        }
        let language = p.language ?? p.lang
        guard valid(p.id, 96), valid(p.source, 48), valid(language, 96),
              valid(p.text, 140, multiline: true), valid(p.badge, 8),
              Set(suggestions.map(\.id)).count == suggestions.count,
              Set(suggestions.map(\.label)).count == suggestions.count,
              suggestions.allSatisfy({
                  valid($0.id, 80) && valid($0.label, 80) && valid($0.shortcut, 8) &&
                  $0.id.trimmingCharacters(in: .whitespaces) == $0.id &&
                  $0.label.trimmingCharacters(in: .whitespaces) == $0.label
              }),
              language != nil || p.text != nil || p.badge != nil || !suggestions.isEmpty,
              validProgress(nil, ttl: p.ttl) else { return error(client, 400, "invalid_ime") }
        onMain(client) { hub in
            let hint = hub.showIMEHint(id: p.id, source: p.source ?? "ime", language: language, badge: p.badge,
                                      text: p.text, suggestions: suggestions, copyOnPick: p.copyOnPick ?? true,
                                      ttl: p.ttl ?? 4.5)
            self.reply(client, hint)
        }
    }

    // MARK: Local sockets

    private static func configureSocket(_ fd: Int32) -> Bool {
        let flags = fcntl(fd, F_GETFL, 0)
        var one: Int32 = 1
        return flags >= 0 && fcntl(fd, F_SETFD, FD_CLOEXEC) == 0 &&
            fcntl(fd, F_SETFL, flags | O_NONBLOCK) == 0 &&
            setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout.size(ofValue: one))) == 0
    }

    private static func peerIsOwner(_ fd: Int32) -> Bool {
        var user = uid_t(), group = gid_t()
        return getpeereid(fd, &user, &group) == 0 && user == geteuid()
    }

    private static func unixAddress(_ path: String) -> sockaddr_un? {
        var addr = sockaddr_un()
        let bytes = Array(path.utf8)
        let capacity = MemoryLayout.size(ofValue: addr.sun_path)
        guard bytes.count < capacity else { return nil }
        addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        addr.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &addr.sun_path) { buffer in
            buffer.copyBytes(from: bytes)
            buffer[bytes.count] = 0
        }
        return addr
    }

    static func staleSocket(at path: String) -> Bool {
        guard var address = unixAddress(path) else { return false }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        guard configureSocket(fd) else { return false }
        return withUnsafePointer(to: &address) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { addr in
                connect(fd, addr, socklen_t(MemoryLayout<sockaddr_un>.size)) < 0 && errno == ECONNREFUSED
            }
        }
    }

    private static func openUnixSocket(at path: String, directory: PawBridgeDirectory) -> Int32? {
        guard var address = unixAddress(path) else { return nil }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        let bound = withUnsafePointer(to: &address) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { addr in
                bind(fd, addr, socklen_t(MemoryLayout<sockaddr_un>.size)) == 0
            }
        }
        guard bound, directory.protectSocket(), configureSocket(fd), Darwin.listen(fd, 64) == 0 else {
            close(fd)
            return nil
        }
        return fd
    }

    private static func openTCPSocket(preferredPort: UInt16) -> (Int32, UInt16)? {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }

        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        guard configureSocket(fd) else { close(fd); return nil }

        func bindPort(_ port: UInt16) -> Bool {
            var addr = sockaddr_in()
            addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            addr.sin_family = sa_family_t(AF_INET)
            addr.sin_port = port.bigEndian
            addr.sin_addr = in_addr(s_addr: INADDR_LOOPBACK.bigEndian)
            return withUnsafePointer(to: &addr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                    bind(fd, sa, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0
                }
            }
        }

        if !bindPort(preferredPort) {
            if preferredPort == 0 || !bindPort(0) {
                close(fd)
                return nil
            }
        }

        var boundAddr = sockaddr_in()
        var boundLen = socklen_t(MemoryLayout<sockaddr_in>.size)
        let nameResult = withUnsafeMutablePointer(to: &boundAddr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                getsockname(fd, sa, &boundLen)
            }
        }
        guard nameResult == 0 else {
            close(fd)
            return nil
        }

        let actualPort = UInt16(bigEndian: boundAddr.sin_port)

        guard Darwin.listen(fd, 64) == 0 else {
            close(fd)
            return nil
        }

        return (fd, actualPort)
    }

    private static func generateToken() -> String? {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { return nil }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }
}
