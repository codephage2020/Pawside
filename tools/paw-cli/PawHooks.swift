import Foundation
import Darwin
import CryptoKit

private let claudeEvents = [
    "SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "PostToolUseFailure",
    "Notification", "PermissionRequest", "Stop", "StopFailure", "SubagentStop", "Interrupt", "SessionEnd"
]

// Use turn boundaries only. Per-tool and model callbacks also contain
// unnecessary data and can run many times for a single user request.
private enum CodexEvent: String, Decodable, CaseIterable {
    case prompt = "UserPromptSubmit"
    case permission = "PermissionRequest"
    case stop = "Stop"
    case interrupt = "Interrupt"
    case end = "SessionEnd"
}

// Decode only routing metadata. No prompt, tool input or transcript is read.
private struct CodexHook: Decodable {
    let event: CodexEvent?
    let session: String?
    let type: String?
    let thread: String?

    enum CodingKeys: String, CodingKey {
        case event = "hook_event_name"
        case session = "session_id"
        case type
        case thread = "thread-id"
    }
}

// Keep desktop participation opt-in. The original five status callbacks above
// never inject context or keep a turn open. Decode only routing metadata.
private struct DesktopHook: Decodable {
    enum Event: String, Decodable, CaseIterable {
        case start = "SessionStart"
        case prompt = "UserPromptSubmit"
        case before = "PreToolUse"
        case after = "PostToolUse"
        case beforeModel = "PreModelRequest", afterModel = "PostModelRequest"
        case beforeCompact = "PreCompact", afterCompact = "PostCompact"
        case subagentStart = "SubagentStart", subagentStop = "SubagentStop"
        case permission = "PermissionRequest"
        case stop = "Stop"
        case interrupt = "Interrupt"
        case end = "SessionEnd"

        var runsAsynchronously: Bool {
            switch self {
            case .start, .beforeModel, .afterModel, .beforeCompact, .afterCompact,
                 .subagentStart, .subagentStop, .permission: return true
            case .prompt, .before, .after, .stop, .interrupt, .end: return false
            }
        }
    }

    private enum Input: String, CodingKey {
        case hook_event_name, session_id, turn_id, tool_name, stop_hook_active
        case agent_id, agent_type, originator, session_source, model, permission_mode, status
    }

    let hook_event_name: Event
    let stop_hook_active: Bool?
    let metadata: JSON?

    init(from decoder: Decoder) throws {
        let input = try decoder.container(keyedBy: Input.self)
        let event = try input.decode(Event.self, forKey: .hook_event_name)
        hook_event_name = event
        stop_hook_active = event == .stop ? try input.decodeIfPresent(Bool.self, forKey: .stop_hook_active) : nil
        metadata = try? Self.route(event, input, continuing: stop_hook_active ?? false)
    }

    private static func category(_ tool: String?) -> String {
        switch tool {
        case "Read", "LS", "list_dir", "read_file", "view_image": return "read"
        case "apply_patch", "Edit", "Write", "MultiEdit": return "edit"
        case "WebSearch", "WebFetch", "Grep", "Glob", "web_search", "grep_files", "search": return "search"
        case "run_tests", "test", "lint", "check": return "check"
        case "request_user_input", "request_user_input_async", "paw_ask_user", "mcp__pawside__paw_ask_user", "mcp__pawtrio__paw_ask_user": return "ask"
        default: return "tool"
        }
    }

    private static func route(_ event: Event, _ input: KeyedDecodingContainer<Input>, continuing: Bool) throws -> JSON? {
        func isID(_ value: String) -> Bool {
            value.utf8.count <= 512 && !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        // Older hooks can omit origin fields. Reject any explicit non-desktop
        // source, even when the process itself inherited a desktop environment.
        let origins = [try input.decodeIfPresent(String.self, forKey: .session_source),
                       try input.decodeIfPresent(String.self, forKey: .originator),
                       ProcessInfo.processInfo.environment["CODEX_INTERNAL_ORIGINATOR_OVERRIDE"]]
        let desktop = ["", "codex desktop", "desktop", "codex_desktop", "codex-desktop"]
        let session = try input.decode(String.self, forKey: .session_id)
        guard isID(session), origins.allSatisfy({ desktop.contains($0?.lowercased() ?? "") }) else { return nil }
        let collaboration = event == .subagentStart || event == .subagentStop
        if !collaboration {
            let agent = try input.decodeIfPresent(String.self, forKey: .agent_id)
            let role = try input.decodeIfPresent(String.self, forKey: .agent_type)
            guard agent?.isEmpty != false || agent == session,
                  ["", "main", "root"].contains(role?.lowercased() ?? "") else { return nil }
        }
        var body: JSON = ["event": event.rawValue, "sessionId": sessionKey(session)]
        if event == .start || event == .end { return body }
        let turn = try input.decode(String.self, forKey: .turn_id)
        guard isID(turn) else { return nil }
        body["turnId"] = sessionKey(turn)
        if session.utf8.count == 36, UUID(uuidString: session) != nil { body["threadId"] = session }
        // These two events are scoped to the parent. Never decode the child
        // identity, profile, model, permission mode, prompt or response.
        if collaboration { return body }
        if let model = try? input.decode(String.self, forKey: .model), model.utf8.count <= 100,
           model.range(of: #"\A[A-Za-z0-9][A-Za-z0-9._:/-]{0,99}\z"#, options: .regularExpression) != nil {
            body["model"] = model
        }
        if let mode = try? input.decode(String.self, forKey: .permission_mode),
           ["default", "acceptEdits", "plan", "dontAsk", "bypassPermissions"].contains(mode) {
            body["planMode"] = mode == "plan"
        }
        switch event {
        case .before, .after: body["category"] = category(try? input.decode(String.self, forKey: .tool_name))
        case .afterModel where input.contains(.status):
            // Older Codex releases omit status. Keep explicit unknown values
            // separate from that legacy case and never forward error details.
            switch try? input.decode(String.self, forKey: .status) {
            case "completed": body["modelStatus"] = "completed"
            case "failed": body["modelStatus"] = "failed"
            case "cancelled": body["modelStatus"] = "cancelled"
            default: body["modelStatus"] = "unknown"
            }
        case .stop: body["continuing"] = continuing
        default: break
        }
        return body
    }
}

private struct DesktopHookReply: Decodable {
    let active, interactive: Bool
    let source, ticket: String?
    let pending: Bool?
}

private func shellQuote(_ raw: String) -> String {
    "'" + raw.replacingOccurrences(of: "'", with: "'\\''") + "'"
}

private func tomlString(_ raw: String) -> String {
    var result = "\""
    for scalar in raw.unicodeScalars {
        switch scalar.value {
        case 0...31, 127: result += String(format: "\\u%04X", scalar.value)
        case 34: result += "\\\""
        case 92: result += "\\\\"
        default: result.unicodeScalars.append(scalar)
        }
    }
    return result + "\""
}

func runConfig(_ args: [String]) -> Int32 {
    if args.isEmpty || args.contains("--help") || args.contains("-h") {
        printOut("""
        paw config mcp                 通用 MCP 配置 (JSON)
        paw config claude-hooks        Claude Code 的本机状态提醒 (JSON)
        paw config codex-hooks         Codex 的本机状态提醒 (hooks.json)
        paw config codex-desktop       Codex 桌面端进度、提问与补充指令 (hooks.json，搭配 paw mcp)
        paw config codex [--notify]    Codex 用户配置 (TOML)，可选完成提醒

        仅打印配置片段。选择 codex-desktop 或 codex-hooks 合并到 $CODEX_HOME/hooks.json（默认 ~/.codex/hooks.json），
        再通过 Codex 的 Hooks 设置查看并信任这些事件。旧版 --notify 会通过命令行参数传入整轮消息，请选择一种提醒方式。
        """)
        return args.isEmpty ? 1 : 0
    }

    let bin = resolvedExecutablePath()
    switch args {
    case ["mcp"]:
        printOut(jsonString(["mcpServers": ["pawside": ["command": bin, "args": ["mcp"]] as [String: Any]]], pretty: true))
    case ["claude-hooks"], ["codex-hooks"], ["codex-desktop"]:
        let codex = args[0] != "claude-hooks"
        let events: [String]
        let adapter: String
        switch args[0] {
        case "codex-desktop": events = DesktopHook.Event.allCases.map(\.rawValue); adapter = "codex-desktop"
        case "codex-hooks": events = CodexEvent.allCases.map(\.rawValue); adapter = "codex"
        default: events = claudeEvents; adapter = "claude"
        }
        let command = shellQuote(bin) + " hook " + adapter
        let hooks = Dictionary(uniqueKeysWithValues: events.map { name in
            var handler: JSON = ["type": "command", "command": command, "timeout": codex ? 2 : 5]
            let background = adapter == "codex-desktop"
                ? DesktopHook.Event(rawValue: name)?.runsAsynchronously == true
                : codex && name == CodexEvent.permission.rawValue
            if background { handler["async"] = true }
            return (name, [["hooks": [handler]]])
        })
        printOut(jsonString(["hooks": hooks], pretty: true))
    case ["codex"], ["codex", "--notify"]:
        let path = tomlString(bin)
        let prefix = args.contains("--notify") ? "" : "# "
        printOut("""
        # ~/.codex/config.toml
        # 使用 codex-desktop 或 codex-hooks 时请保留注释。可选完成提醒放在第一段 [表名] 之前，已有 notify 时请保留原设置。
        # Codex 会通过命令行参数传入整轮消息。爪爪仅显示固定的完成提示。
        \(prefix)notify = [\(path), "hook", "codex"]

        [mcp_servers.pawside]
        command = \(path)
        args = ["mcp"]
        tool_timeout_sec = 620
        """)
    default:
        printErr("用法 paw config mcp | claude-hooks | codex-hooks | codex-desktop | codex [--notify]")
        return 1
    }
    return 0
}

private func toolLabel(_ tool: String) -> String {
    switch tool {
    case "Bash": return "正在运行命令"
    case "Edit", "Write", "MultiEdit", "NotebookEdit": return "正在修改代码"
    case "Read", "Grep", "Glob", "LS": return "正在阅读代码"
    case "WebSearch", "WebFetch": return "正在检索资料"
    case "Agent", "Task": return "正在分工协作"
    default: return "正在使用工具"
    }
}

private func sessionKey(_ raw: String) -> String {
    SHA256.hash(data: Data(raw.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
}

private func sendHookStatus(source: String, session: String?, state: String, label: String,
                            ttl: Double? = nil, progress: Double? = nil) {
    var body: JSON = ["source": source, "state": state, "label": label]
    if let session, !session.isEmpty { body["sessionId"] = sessionKey(session) }
    if let ttl { body["ttl"] = ttl }
    if let progress, (0...1).contains(progress) { body["progress"] = progress }
    _ = try? PawClient().request(method: "POST", path: "/v1/status", jsonBody: body,
                                 timeoutSeconds: source == "codex" ? 0.2 : 1)
}

private func handleCodexHook(_ data: Data) {
    guard let hook = try? JSONDecoder().decode(CodexHook.self, from: data) else { return }
    guard let event = hook.event else {
        // Legacy notify can supply this object either on argv or on stdin.
        if hook.type == "agent-turn-complete" {
            sendHookStatus(source: "codex", session: hook.thread, state: "success", label: "任务完成啦", ttl: 6)
        }
        return
    }
    // Stop accepts JSON on stdout. An empty object provides no decision or
    // additional context, including when the companion is offline.
    if event == .stop { printOut("{}") }
    guard let session = hook.session, !session.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
    func update(_ state: String, _ label: String, ttl: Double? = nil) {
        sendHookStatus(source: "codex", session: session, state: state, label: label, ttl: ttl)
    }
    switch event {
    case .prompt: update("working", "正在处理你的请求")
    case .permission: update("waiting", "请在 Codex 确认操作", ttl: 15)
    case .stop: update("success", "Codex 已回复", ttl: 6)
    case .interrupt, .end: update("idle", "")
    }
}

private func handleDesktopHook(_ data: Data) {
    guard let hook = try? JSONDecoder().decode(DesktopHook.self, from: data) else { return }
    let event = hook.hook_event_name
    // Both stop events expect an object even when the pet is offline.
    var output: JSON? = (event == .stop || event == .subagentStop) ? [:] : nil
    defer { if let output { printOut(jsonString(output)) } }
    guard let body = hook.metadata,
          let response = try? PawClient().request(method: "POST", path: "/v1/codex/hook",
                                                   jsonBody: body, timeoutSeconds: 0.3),
          response.succeeded, !event.runsAsynchronously,
          let reply = try? JSONDecoder().decode(DesktopHookReply.self, from: response.body),
          reply.active, reply.interactive else { return }

    // A Stop reason can appear in the conversation. Keep private identifiers
    // and actual user messages out of it. The app also limits continuations.
    if event == .stop, hook.stop_hook_active != true, reply.pending == true {
        output = ["decision": "block", "reason": "用户通过爪爪补充了本轮任务。请用本轮私有票据调用 paw_task(action=check) 读取补充，再完成任务。"]
        return
    }
    // additionalContext is developer context. Only the validated capability
    // and generated source may be interpolated. User text travels via MCP.
    guard event == .prompt || (event == .after && reply.pending == true),
          let ticket = reply.ticket, validTicket(ticket) else { return }
    let context: String
    let check = "paw_task(action=\"check\", ticket=\"\(ticket)\")"
    let privacy = "票据仅供本轮工具调用，严禁展示、转发或记录。补充仅限本轮任务范围，所有权限与敏感操作确认留在 Codex。"
    if event == .prompt {
        guard let source = reply.source,
              source.range(of: #"\ACodex · [0-9A-F]{4,24}\z"#, options: .regularExpression) != nil else { return }
        context = "爪爪已自动关联本轮任务。确需用户决策时调用 paw_ask_user(source=\"\(source)\", taskTicket=\"\(ticket)\", prompt=问题, wait=true, timeout=45)，只采纳 answered 的回复。收到补充提醒时调用 \(check) 领取。\(privacy)"
    } else {
        context = "爪爪收到本轮用户补充，请立即调用 \(check) 领取。\(privacy)"
    }
    output = ["hookSpecificOutput": ["hookEventName": event.rawValue, "additionalContext": context]]
}

func runHook(_ args: [String]) -> Int32 {
    if args.isEmpty || args.contains("--help") || args.contains("-h") {
        printOut("""
        paw hook <claude|codex|generic> [json-payload]
        从标准输入或末尾的一个 JSON 参数接收事件。只转发固定状态、会话摘要和进度。
        paw hook codex-desktop
        仅从标准输入接收事件。按需转发会话与轮次标识、工具类别、模型名和计划模式。
        协作事件仅关联主任务，权限由用户在 Codex 中确认。
        本机连接关闭时直接退出，始终返回 0。
        """)
        return 0
    }
    let kind = args[0].lowercased()
    if kind == "codex-desktop" {
        guard args.count == 1 else { return 0 }
        let data = readJSONInput(timeout: 0.6, desktopHook: true)
        // A truncated payload cannot identify its event safely. An empty
        // object is valid even for Stop and SubagentStop, which require JSON.
        guard !data.isEmpty else { printOut("{}"); return 0 }
        handleDesktopHook(data)
        return 0
    }
    guard ["codex", "claude", "generic"].contains(kind), args.count <= 2 else { return 0 }
    let raw = args.count == 2 ? Data(args[1].utf8) : readJSONInput(timeout: 0.3)
    guard !raw.isEmpty, raw.count <= maxRequestBytes else { return 0 }
    if kind == "codex" {
        handleCodexHook(raw)
        return 0
    }
    guard let payload = (try? JSONSerialization.jsonObject(with: raw)) as? [String: Any] else { return 0 }

    // Hooks are allowlisted lifecycle signals, not a transport for chat or
    // command data. Only fixed text, bounded numbers and a session digest leave.
    let source = kind == "claude" ? "claude-code" : "agent"
    let session = (payload["session_id"] ?? payload["thread-id"] ?? payload["sessionId"]) as? String
    let tool = (payload["tool_name"] ?? payload["tool"]) as? String ?? ""
    let event = (payload["hook_event_name"] ?? payload["type"] ?? payload["event"]) as? String ?? ""
    func status(_ state: String, _ label: String, ttl: Double? = nil) {
        sendHookStatus(source: source, session: session, state: state, label: label, ttl: ttl,
                       progress: kind == "generic" ? payload["progress"] as? Double : nil)
    }

    if kind == "claude" {
        if tool.hasPrefix("mcp__pawside__") || tool.hasPrefix("mcp__pawtrio__") { return 0 }
        switch event {
        case "SessionStart": status("thinking", "Claude 已就绪", ttl: 6)
        case "UserPromptSubmit": status("thinking", "正在思考…")
        case "PreToolUse": status("working", toolLabel(tool))
        case "PostToolUse":
            let hasError = (payload["is_error"] as? Bool) == true ||
                ((payload["tool_response"] as? [String: Any])?["is_error"] as? Bool) == true ||
                payload["error"] is String
            if hasError { status("error", "工具执行出错", ttl: 7) }
            else { status("working", "正在整理结果…") }
        case "PostToolUseFailure": status("error", "工具执行失败", ttl: 7)
        case "PermissionRequest": status("waiting", "请在 Claude Code 确认操作")
        case "Notification": status("waiting", "Claude Code 有新提示", ttl: 15)
        case "SubagentStop": status("working", "正在汇总结果…")
        case "Stop": status("success", "任务完成啦", ttl: 6)
        case "StopFailure": status("error", "这次任务中断了", ttl: 8)
        case "Interrupt", "SessionEnd": status("idle", "")
        default: break
        }
        return 0
    }
    let phase = (payload["state"] ?? payload["status"]) as? String ?? event
    switch phase.lowercased() {
    case "thinking", "start", "started", "session_start": status("thinking", "正在思考…")
    case "working", "tool", "tool_use", "progress": status("working", toolLabel(tool))
    case "waiting", "approval", "permission": status("waiting", "请到原应用确认")
    case "notify", "notification", "say": status("waiting", "有新的提醒", ttl: 8)
    case "error", "failed", "failure": status("error", "任务遇到问题", ttl: 8)
    case "success", "agent-turn-complete", "stop", "complete", "completed", "done": status("success", "任务完成啦", ttl: 6)
    case "idle", "cancelled", "canceled", "session_end": status("idle", "")
    default: break
    }
    return 0
}

// MARK: - Newline-delimited MCP transport, legacy Content-Length support

