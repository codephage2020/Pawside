import CryptoKit
import Darwin
import Foundation
import os

/// A short-lived second client of an existing Codex app-server. There is no
/// daemon startup, session resume, transcript read, or turn creation here.
enum PawCodexSteering {
    struct Target: Equatable, Sendable {
        let threadID: UUID
        let turnID: UUID
        fileprivate let path: String
        fileprivate let peer: pid_t
        fileprivate let inode: ino_t

        /// Same opaque turn identifier as the Codex hook's sessionKey.
        var hookTurnKey: String {
            let bytes = Data(turnID.uuidString.lowercased().utf8)
            return SHA256.hash(data: bytes).prefix(12).map { String(format: "%02x", $0) }.joined()
        }
    }

    enum Binding: Equatable, Sendable {
        case bound(Target), ended, unavailable
    }

    enum Result: Equatable, Sendable {
        case confirmed, unconfirmed, ended
        /// No part of the steer request was sent. Only this outcome permits
        /// forwarding the message through the existing per-task inbox.
        case unavailable
    }

    /// Resolve once at task creation, never by looking up the latest turn
    /// when the user presses Send. Retain the resulting target for this task.
    static func bind(threadID: UUID, expectedTurnID: UUID? = nil, socketPath: String? = nil) async -> Binding {
        await background { cancelled in
            let path = socketPath ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent(".codex/app-server-control/app-server-control.sock").path
            do {
                let session = try Session(path: path, cancelled: cancelled)
                let turn = try session.activeTurn(in: threadID)
                guard expectedTurnID == nil || expectedTurnID == turn else { return .ended }
                return .bound(Target(threadID: threadID, turnID: turn, path: path,
                                     peer: session.peer, inode: session.inode))
            } catch Failure.ended { return .ended }
            catch { return .unavailable }
        }
    }

    static func send(_ text: String, to target: Target, messageID: UUID = UUID()) async -> Result {
        await background { cancelled in
            var session: Session?
            do {
                let client = try Session(path: target.path, cancelled: cancelled)
                session = client
                guard client.peer == target.peer, client.inode == target.inode,
                      try client.activeTurn(in: target.threadID, bound: true) == target.turnID else { return .ended }
                let response = try client.call("turn/steer", [
                    "threadId": target.threadID.uuidString.lowercased(),
                    "expectedTurnId": target.turnID.uuidString.lowercased(),
                    "clientUserMessageId": messageID.uuidString.lowercased(),
                    "input": [["type": "text", "text": text, "text_elements": []]]
                ])
                guard let raw = response["turnId"] as? String, UUID(uuidString: raw) == target.turnID
                else { return .unconfirmed }
                return .confirmed
            } catch Failure.ended { return .ended }
            catch { return session?.wroteSteer == true ? .unconfirmed : .unavailable }
        }
    }

    private enum Failure: Error { case unavailable, ended }
    private typealias Flag = OSAllocatedUnfairLock<Bool>

    // Keep synchronous local socket I/O off the main actor and the cooperative
    // Swift executor. Check cancellation again immediately before each write.
    private static func background<T: Sendable>(_ work: @escaping @Sendable (Flag) -> T) async -> T {
        let cancelled = Flag(initialState: false)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    continuation.resume(returning: work(cancelled))
                }
            }
        } onCancel: {
            cancelled.withLock { $0 = true }
        }
    }

    /// Codex's Unix transport speaks WebSocket over AF_UNIX. A single deadline
    /// bounds connect, handshake, RPCs and any unsolicited notifications.
    private final class Session {
        typealias Object = [String: Any]
        private let fd: Int32
        private let cancelled: Flag
        private let deadline = ProcessInfo.processInfo.systemUptime + 1.2
        private var pending = Data()
        private(set) var wroteSteer = false
        private(set) var peer = pid_t()
        let inode: ino_t

        init(path: String, cancelled: Flag) throws {
            var info = stat()
            var address = sockaddr_un()
            // Codex publishes a user-owned link to its shorter Unix socket.
            // Check both owners, then pin the socket inode and kernel peer.
            guard !cancelled.withLock({ $0 }), path.hasPrefix("/"), !path.utf8.contains(0),
                  path.utf8.count < MemoryLayout.size(ofValue: address.sun_path),
                  lstat(path, &info) == 0, info.st_uid == geteuid(),
                  stat(path, &info) == 0, info.st_uid == geteuid(),
                  info.st_mode & S_IFMT == S_IFSOCK else { throw Failure.unavailable }
            inode = info.st_ino
            self.cancelled = cancelled
            address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
            address.sun_family = sa_family_t(AF_UNIX)
            withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }

            fd = socket(AF_UNIX, SOCK_STREAM, 0)
            guard fd >= 0 else { throw Failure.unavailable }
            var one: Int32 = 1
            guard fcntl(fd, F_SETFD, FD_CLOEXEC) == 0, fcntl(fd, F_SETFL, O_NONBLOCK) == 0,
                  setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout.size(ofValue: one))) == 0
            else { throw Failure.unavailable }
            let status = withUnsafePointer(to: &address) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
                }
            }
            if status != 0 {
                guard errno == EINPROGRESS else { throw Failure.unavailable }
                try waitFor(Int16(POLLOUT))
                var error: Int32 = 0
                var length = socklen_t(MemoryLayout.size(ofValue: error))
                guard getsockopt(fd, SOL_SOCKET, SO_ERROR, &error, &length) == 0,
                      error == 0 else { throw Failure.unavailable }
            }
            var user = uid_t(), group = gid_t()
            var length = socklen_t(MemoryLayout<pid_t>.size)
            guard getpeereid(fd, &user, &group) == 0, user == geteuid(),
                  getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &peer, &length) == 0, peer > 0,
                  stat(path, &info) == 0, info.st_uid == user, info.st_ino == inode else { throw Failure.unavailable }
            try upgrade()
            _ = try call("initialize", ["clientInfo": ["name": "Pawside", "version": "1.0"],
                                        "capabilities": ["experimentalApi": false]])
            try frame(Data(#"{"method":"initialized"}"#.utf8))
        }

        deinit { if fd >= 0 { Darwin.close(fd) } }

        func activeTurn(in threadID: UUID, bound: Bool = false) throws -> UUID {
            let loaded = try call("thread/loaded/list", [:])
            guard let ids = loaded["data"] as? [String] else { throw Failure.unavailable }
            guard ids.contains(where: { UUID(uuidString: $0) == threadID })
            else { throw bound ? Failure.ended : Failure.unavailable }
            let result = try call("thread/turns/list", [
                "threadId": threadID.uuidString.lowercased(), "limit": 1,
                "sortDirection": "desc", "itemsView": "notLoaded"
            ])
            guard let turns = result["data"] as? [Object] else { throw Failure.unavailable }
            guard let turn = turns.first else { throw Failure.ended }
            guard turns.count == 1, turn["itemsView"] as? String == "notLoaded",
                  (turn["items"] as? [Any])?.isEmpty == true,
                  let raw = turn["id"] as? String, let id = UUID(uuidString: raw),
                  let state = turn["status"] as? String else { throw Failure.unavailable }
            guard state == "inProgress" else { throw Failure.ended }
            return id
        }

        func call(_ method: String, _ params: Object) throws -> Object {
            let id = UUID().uuidString
            let request: Object = ["id": id, "method": method, "params": params]
            let steer = method == "turn/steer"
            try frame(JSONSerialization.data(withJSONObject: request), steer: steer)
            while true {
                let object = try JSONSerialization.jsonObject(with: message())
                guard let reply = object as? Object else { throw Failure.unavailable }
                guard reply["id"] as? String == id, reply["method"] == nil else { continue }
                if let error = reply["error"] as? Object {
                    if steer, error["code"] as? Int == -32600, let reason = error["message"] as? String,
                       reason == "no active turn to steer" || reason.hasPrefix("expected active turn id ") {
                        throw Failure.ended
                    }
                    throw Failure.unavailable
                }
                guard let result = reply["result"] as? Object else { throw Failure.unavailable }
                return result
            }
        }

        private func waitFor(_ events: Int16) throws {
            var descriptor = pollfd(fd: fd, events: events, revents: 0)
            while true {
                let remaining = (deadline - ProcessInfo.processInfo.systemUptime) * 1000
                guard remaining > 0, !cancelled.withLock({ $0 }) else { throw Failure.unavailable }
                let n = poll(&descriptor, 1, Int32(remaining.rounded(.up)))
                if n < 0 && errno == EINTR { continue }
                guard n > 0, descriptor.revents & events != 0 else { throw Failure.unavailable }
                return
            }
        }

        private func write(_ bytes: Data, steer: Bool = false) throws {
            try bytes.withUnsafeBytes { buffer in
                guard let base = buffer.baseAddress else { throw Failure.unavailable }
                var offset = 0
                while offset < bytes.count {
                    try waitFor(Int16(POLLOUT))
                    guard !cancelled.withLock({ $0 }) else { throw Failure.unavailable }
                    let n = Darwin.send(fd, base.advanced(by: offset), bytes.count - offset, 0)
                    if n < 0 && (errno == EINTR || errno == EAGAIN) { continue }
                    guard n > 0 else { throw Failure.unavailable }
                    if steer { wroteSteer = true }
                    offset += n
                }
            }
        }

        private func receive() throws {
            var block = [UInt8](repeating: 0, count: 8192)
            while true {
                try waitFor(Int16(POLLIN))
                let n = Darwin.recv(fd, &block, block.count, 0)
                if n < 0 && (errno == EINTR || errno == EAGAIN) { continue }
                guard n > 0 else { throw Failure.unavailable }
                pending.append(contentsOf: block.prefix(n))
                return
            }
        }

        private func read(_ count: Int) throws -> Data {
            while pending.count < count { try receive() }
            defer { pending.removeFirst(count) }
            return pending.prefix(count)
        }

        private func upgrade() throws {
            let key = Self.randomBytes(16).base64EncodedString()
            let request = "GET / HTTP/1.1\r\nHost: localhost\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n" +
                "Sec-WebSocket-Key: \(key)\r\nSec-WebSocket-Version: 13\r\n\r\n"
            try write(Data(request.utf8))
            let end = Data("\r\n\r\n".utf8)
            while pending.range(of: end) == nil {
                guard pending.count < 8192 else { throw Failure.unavailable }
                try receive()
            }
            guard let range = pending.range(of: end),
                  let header = String(data: pending[..<range.lowerBound], encoding: .utf8) else {
                throw Failure.unavailable
            }
            pending.removeSubrange(..<range.upperBound)
            let lines = header.components(separatedBy: "\r\n")
            var fields = [String: String]()
            for line in lines.dropFirst() {
                guard let sep = line.firstIndex(of: ":") else { throw Failure.unavailable }
                fields[line[..<sep].lowercased()] = line[line.index(after: sep)...].trimmingCharacters(in: .whitespaces)
            }
            // RFC 6455 mandates this exact handshake digest.
            let challenge = Data((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").utf8)
            let accept = Data(Insecure.SHA1.hash(data: challenge)).base64EncodedString()
            guard lines.first?.hasPrefix("HTTP/1.1 101 ") == true,
                  fields["upgrade"]?.lowercased() == "websocket",
                  fields["connection"]?.lowercased() == "upgrade",
                  fields["sec-websocket-accept"] == accept else { throw Failure.unavailable }
        }

        private static func randomBytes(_ count: Int) -> Data {
            Data((0..<count).map { _ in UInt8.random(in: .min ... .max) })
        }

        private func frame(_ body: Data, opcode: UInt8 = 1, steer: Bool = false) throws {
            guard body.count <= 65535 else { throw Failure.unavailable }
            var bytes = Data([0x80 | opcode])
            if body.count < 126 { bytes.append(0x80 | UInt8(body.count)) }
            else { bytes.append(contentsOf: [0xfe, UInt8(body.count >> 8), UInt8(body.count & 255)]) }
            let mask = Self.randomBytes(4)
            bytes.append(mask)
            bytes.append(contentsOf: body.enumerated().map { $0.element ^ mask[$0.offset % 4] })
            try write(bytes, steer: steer)
        }

        private func message() throws -> Data {
            var result = Data()
            var started = false
            while true {
                let header = Array(try read(2))
                let opcode = header[0] & 15, final = header[0] & 0x80 != 0
                guard header[0] & 0x70 == 0, header[1] & 0x80 == 0 else { throw Failure.unavailable }
                var count = UInt64(header[1])
                if count >= 126 { count = try read(count == 126 ? 2 : 8).reduce(0) { $0 << 8 | UInt64($1) } }
                guard count <= 1_048_576 - UInt64(result.count),
                      opcode < 8 || (final && count < 126) else { throw Failure.unavailable }
                let payload = try read(Int(count))
                if opcode == 9 { try frame(payload, opcode: 10); continue }
                if opcode == 10 { continue }
                guard opcode == (started ? 0 : 1) else { throw Failure.unavailable }
                started = true
                result.append(payload)
                if final { return result }
            }
        }
    }
}
