import Foundation
import Darwin
import CryptoKit

func printMainHelp() {
    printOut("""
    paw \(kPawVersion) · 爪爪 · Mac 桌宠命令行与 MCP 服务

    在「爪爪 → 设置 → AI 互联」开启本机连接后运行
      paw say "修图完成了" --mood success
      paw ask "先看哪一张？" --actions "正面,侧面" --timeout 45
      paw listen --source "写作助手" --timeout 120

    COMMANDS:
      ping                  Check if 爪爪 local bridge is running (GET /v1/health)
      state                 Print live pet roster, agent statuses, and IME state
      say <text>            Show a speech bubble above the pet
      status set|clear      Set or clear a persistent ambient agent status pill
      ask <prompt>          Show an interactive prompt card and wait for user reply
      result <ticket>       Check a question from ask --no-wait or a plugin
      cancel <ticket>       Cancel that question
      listen --source <src> Wait for a single user-sent desktop message
      task <start|check|finish|cancel>
                            Run a manual task or collect this turn's updates via stdin
      desktop <start|check|watch|ask|finish|cancel>
                            Bind to the current Codex desktop thread, no prompt or ticket copying
      plugin market [id]    Open the Mac plugin market for review
      plugin dev <command>  Create, check, package, publish or serve a plugin locally
      plugin list|emit      Discover enabled external events or send an event to the pet
      act <action>          Trigger a pet animation or workspace control action
      draw create|result    Create a new pet animation or check it using JSON on stdin
      connect --pet <name>  Link to a --project folder or --github after approval in Pawside
      ime                   Show an IME language badge or writing suggestion chips
      dismiss               Dismiss the active speech bubble
      watch                 Stream live bridge events as NDJSON (SSE /v1/events)
      mcp [--source NAME]   Run the native stdio MCP server with an optional agent name
      hook <claude|codex|codex-desktop|generic>
                            Fail-safe agent harness hook adapter (reads stdin JSON)
      config <mcp|claude-hooks|codex|codex-hooks|codex-desktop>
                            Print ready-to-paste integration config snippets

    ENVIRONMENT:
      PAW_BRIDGE_DIR        Override runtime directory (default: ~/Library/Application Support/Pawside)
      PAW_SOCKET_PATH       Direct Unix domain socket path override
      PAW_HTTP_URL          Direct loopback HTTP URL override (e.g. http://127.0.0.1:47621)
      PAW_TOKEN             Bearer token override for HTTP loopback requests

    Run `paw <command> --help` for detailed options on any subcommand.
    """)
}

func runPing(_ args: [String]) -> Int32 {
    if args.contains("--help") || args.contains("-h") {
        printOut("Usage: paw ping\nChecks GET /v1/health. Exits 0 if running, 1 otherwise.")
        return 0
    }
    do {
        let resp = try PawClient().request(method: "GET", path: "/v1/health", timeoutSeconds: 2.0)
        if (200..<300).contains(resp.statusCode) {
            printOut(resp.bodyString.isEmpty ? "{\"ok\":true}" : resp.bodyString)
            return 0
        }
        printErr("爪爪 bridge returned HTTP \(resp.statusCode): \(resp.bodyString)")
        return 1
    } catch {
        printErr("\(error)")
        return 1
    }
}

func runState(_ args: [String]) -> Int32 {
    if args.contains("--help") || args.contains("-h") {
        printOut("Usage: paw state\nFetches live Pawside state snapshot (GET /v1/state).")
        return 0
    }
    do {
        let resp = try PawClient().request(method: "GET", path: "/v1/state")
        if (200..<300).contains(resp.statusCode) {
            printOut(resp.bodyString)
            return 0
        }
        printErr("HTTP \(resp.statusCode): \(resp.bodyString)")
        return 1
    } catch {
        printErr("\(error)")
        return 1
    }
}

func runSay(_ args: [String]) -> Int32 {
    if args.isEmpty || args.contains("--help") || args.contains("-h") {
        printOut("""
        Usage: paw say <text> [options]

        Options:
          --pet <name>        Target pet name or slot (see paw state)
          --mood <mood>       \(kValidMoods.joined(separator: "|"))
          --title <t>         Optional header title
          --subtitle <s>      Optional muted subtitle
          --source <src>      Sender label (default: cli)
          --id <id>           Stable bubble ID for in-place streaming updates
          --ttl <sec>         Auto-dismiss seconds (0 = sticky)
          --progress <0..1>   Optional progress bar value
          --sound             Play a subtle pet sound cue
          --anchor <mode>     \(kValidAnchors.joined(separator: "|"))
        """)
        return args.isEmpty ? 1 : 0
    }

    var textParts: [String] = []
    var payload: [String: Any] = ["source": "cli"]
    var i = 0
    while i < args.count {
        let arg = args[i]
        switch arg {
        case "--text":
            textParts.append(parseFlagValue(args, index: &i, flag: arg))
        case "--pet":
            payload["pet"] = parseFlagValue(args, index: &i, flag: arg)
        case "--mood":
            payload["mood"] = parseFlagValue(args, index: &i, flag: arg)
        case "--title":
            payload["title"] = parseFlagValue(args, index: &i, flag: arg)
        case "--subtitle":
            payload["subtitle"] = parseFlagValue(args, index: &i, flag: arg)
        case "--source":
            payload["source"] = parseFlagValue(args, index: &i, flag: arg)
        case "--id":
            payload["id"] = parseFlagValue(args, index: &i, flag: arg)
        case "--ttl":
            payload["ttl"] = parseNumber(args, index: &i, flag: arg, range: 0...86400)
        case "--progress":
            payload["progress"] = parseNumber(args, index: &i, flag: arg, range: 0...1)
        case "--sound":
            payload["sound"] = true
        case "--anchor":
            payload["anchor"] = parseFlagValue(args, index: &i, flag: arg)
        default:
            if arg.hasPrefix("--") {
                printErr("Unknown option for say: \(arg)")
                return 1
            }
            textParts.append(arg)
        }
        i += 1
    }

    let text = textParts.joined(separator: " ")
    guard !text.isEmpty else {
        printErr("Error: <text> is required for `paw say`.")
        return 1
    }
    payload["text"] = text

    do {
        let resp = try PawClient().request(method: "POST", path: "/v1/say", jsonBody: payload)
        if (200..<300).contains(resp.statusCode) {
            printOut(resp.bodyString)
            return 0
        }
        printErr("HTTP \(resp.statusCode): \(resp.bodyString)")
        return 1
    } catch {
        printErr("\(error)")
        return 1
    }
}

func runStatus(_ args: [String]) -> Int32 {
    if args.isEmpty || args.first == "--help" || args.first == "-h" {
        printOut("""
        Usage:
          paw status set --state <\(kValidRunStates.joined(separator: "|"))> --text <label> [options]
          paw status clear [--source <src>] [--id <id>]

        Set options:
          --state <state>     Agent run state
          --text, --label     Short status label shown on the pet
          --source <src>      Agent/source identifier (default: cli)
          --session <id>      Optional session ID (scopes status as source:session)
          --detail <d>        Optional secondary detail line
          --progress <0..1>   Optional progress bar value
          --pet <name>        Target pet name
          --ttl <sec>         Optional expiry seconds
        """)
        return args.isEmpty ? 1 : 0
    }

    let sub = args[0]
    let rest = Array(args.dropFirst())

    if sub == "clear" {
        if rest.contains("--help") || rest.contains("-h") {
            printOut("Usage: paw status clear [--source <src>] [--id <id>]")
            return 0
        }
        var source: String?
        var id: String?
        var i = 0
        while i < rest.count {
            let arg = rest[i]
            switch arg {
            case "--source": source = parseFlagValue(rest, index: &i, flag: arg)
            case "--id": id = parseFlagValue(rest, index: &i, flag: arg)
            default:
                printErr("Unknown option for status clear: \(arg)")
                return 1
            }
            i += 1
        }
        if [source, id].compactMap({ $0 }).contains(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            printErr("请提供有效的来源或状态 ID。")
            return 1
        }
        var query: [String] = []
        if let source { query.append("source=\(urlEncode(source))") }
        if let id { query.append("id=\(urlEncode(id))") }
        let path = query.isEmpty ? "/v1/status" : "/v1/status?\(query.joined(separator: "&"))"

        do {
            let resp = try PawClient().request(method: "DELETE", path: path)
            if (200..<300).contains(resp.statusCode) {
                printOut(resp.bodyString.isEmpty ? "{\"ok\":true}" : resp.bodyString)
                return 0
            }
            printErr("HTTP \(resp.statusCode): \(resp.bodyString)")
            return 1
        } catch {
            printErr("\(error)")
            return 1
        }
    }

    if sub == "set" {
        if rest.isEmpty || rest.contains("--help") || rest.contains("-h") {
            printOut("Usage: paw status set --state <thinking|working|waiting|success|error|idle> --text <label> [--source <src>] [--session <id>] [--detail <d>] [--progress <0..1>] [--pet <name>] [--ttl <sec>]")
            return rest.isEmpty ? 1 : 0
        }
        var payload: [String: Any] = ["source": "cli"]
        var stateVal: String?
        var labelVal: String?
        var i = 0
        while i < rest.count {
            let arg = rest[i]
            switch arg {
            case "--state": stateVal = parseFlagValue(rest, index: &i, flag: arg)
            case "--text", "--label": labelVal = parseFlagValue(rest, index: &i, flag: arg)
            case "--source": payload["source"] = parseFlagValue(rest, index: &i, flag: arg)
            case "--session", "--session-id": payload["sessionId"] = parseFlagValue(rest, index: &i, flag: arg)
            case "--detail": payload["detail"] = parseFlagValue(rest, index: &i, flag: arg)
            case "--progress":
                payload["progress"] = parseNumber(rest, index: &i, flag: arg, range: 0...1)
            case "--pet": payload["pet"] = parseFlagValue(rest, index: &i, flag: arg)
            case "--ttl":
                payload["ttl"] = parseNumber(rest, index: &i, flag: arg, range: 0...86400)
            default:
                printErr("Unknown option for status set: \(arg)")
                return 1
            }
            i += 1
        }
        guard let stateVal else {
            printErr("Error: --state is required for `paw status set`.")
            return 1
        }
        payload["state"] = stateVal
        let label = labelVal ?? (stateVal == "idle" ? "" : stateVal)
        payload["label"] = label
        payload["text"] = label

        do {
            let resp = try PawClient().request(method: "POST", path: "/v1/status", jsonBody: payload)
            if (200..<300).contains(resp.statusCode) {
                printOut(resp.bodyString)
                return 0
            }
            printErr("HTTP \(resp.statusCode): \(resp.bodyString)")
            return 1
        } catch {
            printErr("\(error)")
            return 1
        }
    }

    printErr("Unknown status subcommand: \(sub). Use `set` or `clear`.")
    return 1
}

// A task binds the card to one conversation. Its credential belongs only in
// the request. A separate question receipt can be returned for async polling.
func taskQuestionResult(status: String, response: HTTPResponse, taskTicket: String) throws -> JSON {
    var result: JSON = ["status": status]
    if status == "answered", let object = response.object {
        for key in ["actionId", "actionLabel", "text"] { result[key] = object[key] as? String }
    } else if status == "pending" || status == "queued" {
        result["ticket"] = response.object?["ticket"] as? String
    }
    guard !result.values.contains(where: { ($0 as? String)?.contains(taskTicket) == true }) else {
        throw BridgeError("提问回执无效，请在 Codex 继续。")
    }
    return result
}

func runAsk(_ args: [String], taskTicket: String? = nil) -> Int32 {
    if args.isEmpty || args.contains("--help") || args.contains("-h") {
        printOut("""
        Usage: paw ask <prompt> [options]

        Options:
          --title <t>             Card title
          --detail <d>            Additional muted detail text
          --actions "正面,侧面"    Comma-separated actions (first defaults to primary)
          --id <id>               Optional, unique question ID (up to 96 characters)
          --action "id:label:primary"
                                  Add a single action (repeatable; style: primary|secondary|destructive)
          --choice <label>        Literal choice, including commas or colons (repeatable)
          --input                 Show an inline text reply field
          --placeholder <p>       Placeholder for text input field
          --pet <name>            Target pet name
          --source <src>          Sender label (default: cli)
          --mood <mood>           Mood accent (default: alert)
          --timeout <sec>         Seconds before timeout (default: 60)
          --sound                 Play alert sound cue
          --no-sound              Mute sound cue
          --no-wait               Return a private ticket for paw result / paw cancel

        Exit codes:
          0  User answered (or --no-wait accepted)
          1  Transport or invocation error
          2  Dismissed, timed out, or cancelled
        """)
        return args.isEmpty ? 1 : 0
    }

    var promptParts: [String] = []
    var actions: [[String: Any]] = []
    var payload: [String: Any] = ["source": "cli", "sound": false]
    var timeout: Double = 60
    var wait = true

    var i = 0
    while i < args.count {
        let arg = args[i]
        switch arg {
        case "--title": payload["title"] = parseFlagValue(args, index: &i, flag: arg)
        case "--detail": payload["detail"] = parseFlagValue(args, index: &i, flag: arg)
        case "--id": payload["id"] = parseFlagValue(args, index: &i, flag: arg)
        case "--actions":
            let csv = parseFlagValue(args, index: &i, flag: arg)
            actions.append(contentsOf: parseActionsList(csv, primaryFirst: actions.isEmpty))
        case "--action":
            let spec = parseFlagValue(args, index: &i, flag: arg)
            let shortcut = actions.count < 9 ? "\(actions.count + 1)" : nil
            actions.append(parseActionSpec(spec, defaultStyle: "secondary", shortcut: shortcut))
        case "--choice":
            let label = parseFlagValue(args, index: &i, flag: arg)
            actions.append(["id": "choice-\(actions.count + 1)", "label": label])
        case "--input": payload["allowInput"] = true
        case "--placeholder": payload["inputPlaceholder"] = parseFlagValue(args, index: &i, flag: arg)
        case "--pet": payload["pet"] = parseFlagValue(args, index: &i, flag: arg)
        case "--source": payload["source"] = parseFlagValue(args, index: &i, flag: arg)
        case "--mood": payload["mood"] = parseFlagValue(args, index: &i, flag: arg)
        case "--timeout":
            timeout = parseNumber(args, index: &i, flag: arg, range: 1...600)
        case "--sound": payload["sound"] = true
        case "--no-sound": payload["sound"] = false
        case "--no-wait": wait = false
        default:
            if arg.hasPrefix("--") {
                printErr("Unknown option for ask: \(arg)")
                return 1
            }
            promptParts.append(arg)
        }
        i += 1
    }

    let prompt = promptParts.joined(separator: " ")
    guard !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        printErr("Error: <prompt> is required for `paw ask`.")
        return 1
    }
    payload["prompt"] = prompt
    payload["timeout"] = timeout
    payload["wait"] = wait
    if let taskTicket { payload["taskTicket"] = taskTicket }
    if !actions.isEmpty {
        payload["actions"] = actions
    }

    let readTimeout = wait ? max(timeout + 15.0, 30.0) : 10.0
    do {
        let resp = try PawClient().request(method: "POST", path: "/v1/ask", jsonBody: payload, timeoutSeconds: readTimeout)
        guard (200..<300).contains(resp.statusCode) else {
            if taskTicket != nil {
                printErr(resp.interactionError ?? "当前任务无法提问，请在原会话继续。")
                return 1
            }
            printErr("HTTP \(resp.statusCode): \(resp.bodyString)")
            if let message = resp.interactionError { printErr(message) }
            return 1
        }
        let status = try (wait ? Interaction.ask : .start).status(of: resp)
        if let taskTicket {
            printOut(jsonString(try taskQuestionResult(status: status, response: resp, taskTicket: taskTicket)))
        } else { printOut(resp.bodyString) }
        return !wait || status == "answered" ? 0 : 2
    } catch {
        printErr("\(error)")
        return 1
    }
}

// These commands are local developer and navigation conveniences. They
// deliberately have no HTTP, URL or MCP equivalent for installation.
private func pluginTools(_ args: [String]) throws -> Int32 {
    let base = URL(fileURLWithPath: resolvedExecutablePath()).deletingLastPathComponent().deletingLastPathComponent()
    let app = base.deletingLastPathComponent()
    let process = Process()
    if args.first == "market" {
        guard args.count == 1 || (args.count == 2 && args[1].utf8.count <= 64 && !args[1].contains("..") &&
            args[1].range(of: #"^[a-z0-9][a-z0-9._-]*\z"#, options: .regularExpression) != nil) else {
            printErr("用法 paw plugin market [插件标识]")
            return 1
        }
        guard app.pathExtension == "app", FileManager.default.fileExists(atPath: base.appendingPathComponent("MacOS/Pawside").path) else {
            printErr("请使用爪爪客户端自带的 paw 打开市场。")
            return 1
        }
        let destination = "pawside://plugins" + (args.count == 2 ? "?find=" + args[1] : "")
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-a", app.path, destination]
    } else {
        let kit = base.appendingPathComponent("Resources/Integrations/developer/pawkit.py")
        guard app.pathExtension == "app", FileManager.default.fileExists(atPath: kit.path) else {
            printErr("请使用客户端自带的 paw，或单独下载 pawkit.py。")
            return 1
        }
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["python3", "-I", "-B", kit.path] + (args.count == 1 ? ["--help"] : Array(args.dropFirst()))
        process.environment = ProcessInfo.processInfo.environment.filter {
            ["PATH", "HOME", "TMPDIR", "LANG", "LC_ALL", "LC_CTYPE"].contains($0.key)
        }
    }
    try process.run()
    process.waitUntilExit()
    return process.terminationStatus
}

private func runPlugin(_ args: [String]) -> Int32 {
    let usage = """
    paw plugin market [插件标识]    在客户端预览市场
    paw plugin dev --help           创建、校验、打包、发布到目录或在本机预览（Python 3.9+）
    paw plugin list
    paw plugin emit <plugin> <event> [--text "提示"] [--progress 0..1] [--session <任务>]

      paw plugin emit paw.companion typing
      paw plugin emit paw.companion progress --text "正在导出" --progress 0.5
      paw plugin emit paw.companion done

    请在「设置 → 插件」管理插件。选择题返回私有回执，将回执 JSON 从标准输入传给 paw result 查询，或传给 paw cancel 取消。
    """
    if args.first == "--help" || args.first == "-h" { printOut(usage); return 0 }
    do {
        if args.first == "market" || args.first == "dev" { return try pluginTools(args) }
        let response: HTTPResponse
        if args == ["list"] {
            response = try PawClient().request(method: "GET", path: "/v1/plugins")
        } else if args.first == "emit", args.count >= 3 {
            var body: [String: Any] = ["plugin": args[1], "event": args[2]]
            var i = 3
            while i < args.count {
                let flag = args[i]
                switch flag {
                case "--text", "--session":
                    body[String(flag.dropFirst(2))] = parseFlagValue(args, index: &i, flag: flag)
                case "--progress":
                    body["progress"] = parseNumber(args, index: &i, flag: flag, range: 0...1)
                default: printErr(usage); return 1
                }
                i += 1
            }
            response = try PawClient().request(method: "POST", path: "/v1/plugins/emit", jsonBody: body)
        } else { printErr(usage); return 1 }
        guard response.succeeded, response.object != nil else {
            printErr(response.interactionError ?? "HTTP \(response.statusCode): \(response.bodyString)")
            return 1
        }
        if response.statusCode == 202 { _ = try Interaction.start.status(of: response) }
        printOut(response.bodyString)
        return 0
    } catch {
        printErr("\(error)")
        return 1
    }
}

private func runConnect(_ args: [String]) -> Int32 {
    let help = """
    paw connect --pet 66 --project ./public [--target "My site"]
    paw connect --pet 66 --github [--target "My app"]
    Choose an existing static assets folder or explicitly request public GitHub Pages hosting.
    Review the destination and automatic sync in Pawside. The result contains url, script and webView.
    Install the script once or load the WebView URL in the authorized project. Adjust the public base path.
    """
    if args.contains("--help") || args.contains("-h") { printOut(help); return 0 }
    var payload = [String: Any]()
    var i = 0
    while i < args.count {
        let arg = args[i]
        switch arg {
        case "--pet", "--target":
            payload[String(arg.dropFirst(2))] = parseFlagValue(args, index: &i, flag: arg)
        case "--project":
            let path = parseFlagValue(args, index: &i, flag: arg)
            guard !path.isEmpty else { printErr(help); return 1 }
            payload["project"] = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL.path
        case "--github": payload["github"] = true
        default: printErr(help); return 1
        }
        i += 1
    }
    guard payload["pet"] != nil, (payload["project"] != nil) != (payload["github"] != nil)
    else { printErr(help); return 1 }
    do {
        let client = PawClient()
        var reply = try client.request(method: "POST", path: "/v1/links/connect", jsonBody: payload)
        let deadline = Date().addingTimeInterval(600)
        while reply.succeeded, let status = reply.object?["status"] as? String,
              ["awaitingApproval", "syncing"].contains(status), let ticket = reply.object?["ticket"] as? String {
            guard Date() < deadline else { printErr("连接等待超时，请查看爪爪中的同步状态。"); return 1 }
            Thread.sleep(forTimeInterval: 0.8)
            reply = try client.request(method: "POST", path: "/v1/links/result", jsonBody: ["ticket": ticket])
        }
        guard reply.succeeded else {
            printErr(reply.interactionError ?? "请启动支持宠物连接的新版爪爪。")
            return 1
        }
        printOut(reply.bodyString)
        return reply.object?["status"] as? String == "connected" ? 0 : 2
    } catch { printErr("\(error)"); return 1 }
}

private func runDraw(_ args: [String]) -> Int32 {
    let help = """
    paw draw create   Read {"pet":"bai","prompt":"接住蓝色飞盘","name":"飞盘高手","provider":"agent"} from stdin.
    paw draw result   Read {"ticket":"<private ticket>"} from stdin. Add "cancel":true to cancel.
    Use only for a user-requested new animation. Check paw state for actionCreation and an exact roster ID.
    With provider=agent (default), draw a new transparent 4x3 PNG using reference and imagePrompt as
    visual inputs. Write it to output. With provider=api the user approves the image service in the app.
    Check the result until saved, failed, cancelled or expired. Keep tickets and paths private.
    """
    if args.contains("--help") || args.contains("-h") { printOut(help); return 0 }
    guard args.count == 1, let route = args.first, ["create", "result"].contains(route),
          let payload = try? JSONSerialization.jsonObject(with: readJSONInput(timeout: 2)) as? [String: Any]
    else { printErr(help); return 1 }
    do {
        let reply = try PawClient().request(method: "POST", path: "/v1/actions/" + route, jsonBody: payload)
        guard reply.succeeded else {
            printErr(reply.statusCode == 403 ? "请先在爪爪「AI 互联 → 互动与隐私」开启「允许助手画新动作」。" :
                        "HTTP \(reply.statusCode): \(reply.bodyString)")
            return 1
        }
        printOut(reply.bodyString)
        return 0
    } catch {
        printErr("\(error)")
        return 1
    }
}

func runAct(_ args: [String]) -> Int32 {
    if args.isEmpty || args.contains("--help") || args.contains("-h") {
        printOut("""
        Usage: paw act <action> [--pet <name>] [--value <v>] [--source <src>]

        Actions:
          \(kValidActions.joined(separator: ", "))

        Saved animation: paw act custom --pet <roster-id> --value <name from customActions>
        """)
        return args.isEmpty ? 1 : 0
    }

    var action: String?
    var payload: [String: Any] = ["source": "cli"]
    var i = 0
    while i < args.count {
        let arg = args[i]
        switch arg {
        case "--pet": payload["pet"] = parseFlagValue(args, index: &i, flag: arg)
        case "--value": payload["value"] = parseFlagValue(args, index: &i, flag: arg)
        case "--source": payload["source"] = parseFlagValue(args, index: &i, flag: arg)
        default:
            if arg.hasPrefix("--") {
                printErr("Unknown option for act: \(arg)")
                return 1
            }
            guard action == nil else {
                printErr("每次只能指定一个动作。")
                return 1
            }
            action = arg
        }
        i += 1
    }

    guard let action, !action.isEmpty else {
        printErr("Error: <action> is required for `paw act`.")
        return 1
    }
    payload["action"] = action

    do {
        let resp = try PawClient().request(method: "POST", path: "/v1/act", jsonBody: payload)
        if resp.succeeded, resp.object?["ok"] as? Bool == true {
            printOut(resp.bodyString)
            return 0
        }
        if resp.succeeded {
            printErr("当前无法执行此动作，请检查宠物、专注状态和动效设置。")
            return 1
        }
        printErr("HTTP \(resp.statusCode): \(resp.bodyString)")
        return 1
    } catch {
        printErr("\(error)")
        return 1
    }
}

func runIME(_ args: [String]) -> Int32 {
    if args.contains("--help") || args.contains("-h") {
        printOut("""
        Usage: paw ime [options]

        Options:
          --lang <code>            Language/input source code (e.g. zh-Hans, en-US)
          --badge <b>              Short badge text (e.g. 中, En, あ, 译)
          --text <t>               Compact hint text
          --suggest "id:label,..." Comma-separated clickable suggestion chips
          --suggestion <text>      One literal suggestion, including commas or colons (repeatable)
          --copy                   Copy clicked suggestion label to clipboard
          --no-copy                Do not copy clicked suggestion to clipboard
          --ttl <sec>              Auto-dismiss seconds
          --source <src>           Source identifier (default: cli-ime)
        """)
        return 0
    }

    var payload: [String: Any] = ["source": "cli-ime"]
    var i = 0
    while i < args.count {
        let arg = args[i]
        switch arg {
        case "--lang": payload["language"] = parseFlagValue(args, index: &i, flag: arg)
        case "--badge": payload["badge"] = parseFlagValue(args, index: &i, flag: arg)
        case "--text": payload["text"] = parseFlagValue(args, index: &i, flag: arg)
        case "--suggest":
            let csv = parseFlagValue(args, index: &i, flag: arg)
            let existing = payload["suggestions"] as? [[String: Any]] ?? []
            payload["suggestions"] = existing + parseActionsList(csv, primaryFirst: false)
        case "--suggestion":
            let label = parseFlagValue(args, index: &i, flag: arg)
            var existing = payload["suggestions"] as? [[String: Any]] ?? []
            existing.append(["id": "item-\(existing.count + 1)", "label": label])
            payload["suggestions"] = existing
        case "--copy": payload["copyOnPick"] = true
        case "--no-copy": payload["copyOnPick"] = false
        case "--ttl":
            payload["ttl"] = parseNumber(args, index: &i, flag: arg, range: 0.5...60)
        case "--source": payload["source"] = parseFlagValue(args, index: &i, flag: arg)
        default:
            printErr("Unknown option for ime: \(arg)")
            return 1
        }
        i += 1
    }

    do {
        let resp = try PawClient().request(method: "POST", path: "/v1/ime", jsonBody: payload)
        if (200..<300).contains(resp.statusCode) {
            printOut(resp.bodyString)
            return 0
        }
        printErr("HTTP \(resp.statusCode): \(resp.bodyString)")
        return 1
    } catch {
        printErr("\(error)")
        return 1
    }
}

func runDismiss(_ args: [String]) -> Int32 {
    if args.contains("--help") || args.contains("-h") {
        printOut("Usage: paw dismiss\nDismisses the active speech bubble (POST /v1/dismiss).")
        return 0
    }
    do {
        let resp = try PawClient().request(method: "POST", path: "/v1/dismiss")
        if (200..<300).contains(resp.statusCode) {
            printOut(resp.bodyString.isEmpty ? "{\"ok\":true}" : resp.bodyString)
            return 0
        }
        printErr("HTTP \(resp.statusCode): \(resp.bodyString)")
        return 1
    } catch {
        printErr("\(error)")
        return 1
    }
}

func runWatch(_ args: [String]) -> Int32 {
    if args.contains("--help") || args.contains("-h") {
        printOut("Usage: paw watch [--since <seq>]\nStreams live bridge events from GET /v1/events as compact NDJSON.")
        return 0
    }
    var since: String?
    var i = 0
    while i < args.count {
        let arg = args[i]
        if arg == "--since" {
            since = parseFlagValue(args, index: &i, flag: arg)
        } else {
            printErr("Unknown option for watch: \(arg)")
            return 1
        }
        i += 1
    }
    let path = since.map { "/v1/events?since=\(urlEncode($0))" } ?? "/v1/events"

    do {
        try PawClient().streamSSE(path: path) { id, event, data in
            if let raw = data.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: raw) {
                printOut(jsonString(obj, pretty: false))
            } else {
                var wrapped: [String: Any] = ["data": data]
                if let id { wrapped["id"] = id }
                if let event { wrapped["event"] = event }
                printOut(jsonString(wrapped, pretty: false))
            }
        }
        return 0
    } catch {
        printErr("\(error)")
        return 1
    }
}

private func runTicket(_ args: [String], cancel: Bool) -> Int32 {
    let name = cancel ? "cancel" : "result"
    if args.contains("--help") || args.contains("-h") {
        printOut("""
        paw \(name) <ticket>
        使用 paw ask --no-wait 或插件选择题返回的私有 ticket。也可经标准输入传入 ticket，或直接管道传入提问时的 JSON。
        退出码 0 表示已收到结果或仍在等待，2 表示已关闭、超时或取消，1 表示请求失败。
        """)
        return 0
    }
    var ticket: String?
    if args.count == 1 {
        ticket = args[0]
    } else if args.isEmpty, isatty(STDIN_FILENO) == 0 {
        let data = readJSONInput(timeout: 10)
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            ticket = obj["ticket"] as? String
        } else {
            ticket = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
    guard let ticket, validTicket(ticket) else {
        printErr("需要 paw ask --no-wait 或插件选择题返回的私有 ticket。用法 paw \(name) <ticket>")
        return 1
    }
    do {
        let response = try PawClient().request(method: cancel ? "DELETE" : "GET", path: "/v1/ask/\(ticket)")
        guard response.succeeded else {
            printErr("问题查询失败 (HTTP \(response.statusCode))。请确认 ticket 仍有效。")
            return 1
        }
        let status = try (cancel ? Interaction.cancel : .result).status(of: response)
        printOut(response.bodyString)
        return ["pending", "queued", "answered"].contains(status) ? 0 : 2
    } catch {
        printErr("\(error)")
        return 1
    }
}

// The companion puts a fresh private token in its 0600 runtime file on each
// launch. Derive the turn credential locally so model-visible commands, logs
// and argv contain only a short reference, never the actual credential.
func runDesktop(_ args: [String]) -> Int32 {
    let usage = """
    paw desktop start [--label <公开阶段>] [--progress <0...1>]
    paw desktop check <run> [--label <公开阶段>] [--progress <0...1>]
    paw desktop watch <run>
    paw desktop ask <run> <问题> [--actions <选项一,选项二>] [--input] [--timeout 180]
    paw desktop finish|cancel <run>
    仅限当前 Codex 桌面会话。run 是 start 返回的本轮编号。finish 返回 active=true 时请处理 updates 再结束。
    watch 在收到补充时立即返回，空闲约 23 秒返回空 updates。每轮仅保留一个监听，active=false 时结束。
    """
    if args.contains("--help") || args.contains("-h") { printOut(usage); return 0 }
    guard let action = args.first, DesktopTask.actions.contains(action) || action == "ask" || action == "watch" else {
        printErr(usage); return 1
    }
    let env = ProcessInfo.processInfo.environment
    guard env["CODEX_INTERNAL_ORIGINATOR_OVERRIDE"] == "Codex Desktop",
          let raw = env["CODEX_THREAD_ID"], let uuid = UUID(uuidString: raw),
          ["PAW_HTTP_URL", "PAW_SOCKET_PATH", "PAW_TOKEN"].allSatisfy({ env[$0]?.isEmpty != false }),
          let token = RuntimeInfo.read(from: RuntimeInfo.directory)?.token, !token.isEmpty else {
        printOut(jsonString(["active": false, "reason": "desktop_unavailable"])); return 2
    }
    let thread = uuid.uuidString.lowercased()
    let run: String
    if action == "start" {
        run = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(16)).lowercased()
    } else {
        guard args.count >= 2, args[1].range(of: #"\A[0-9a-f]{16}\z"#, options: .regularExpression) != nil else {
            printErr(usage); return 1
        }
        run = args[1]
    }
    func binding(for scope: String) -> String {
        HMAC<SHA256>.authenticationCode(for: Data(scope.utf8), using: SymmetricKey(data: Data(token.utf8)))
            .map { String(format: "%02x", $0) }.joined()
    }
    let credential = binding(for: "pawtrio/desktop/v1/\(thread)/\(run)")
    if action == "ask" {
        let ask = Array(args.dropFirst(2))
        guard !ask.contains("--source"), !ask.contains("--no-wait") else { printErr(usage); return 1 }
        return runAsk(ask, taskTicket: credential)
    }
    if ["finish", "cancel", "watch"].contains(action) && args.count != 2 { printErr(usage); return 1 }
    var payload: JSON = ["action": action]
    var index = action == "start" ? 1 : 2
    while index < args.count {
        let flag = args[index]
        switch flag {
        case "--label": payload["label"] = parseFlagValue(args, index: &index, flag: flag)
        case "--progress": payload["progress"] = parseNumber(args, index: &index, flag: flag, range: 0...1)
        default: printErr(usage); return 1
        }
        index += 1
    }
    do {
        let response: HTTPResponse
        if action == "watch" {
            response = try DesktopTask.watch(ticket: credential, client: PawClient())
        } else {
            try Field.validate(payload, fields: DesktopTask.fields, required: ["action"])
            if action == "start" {
                payload["threadId"] = thread
                payload["binding"] = credential
                payload["ownerKey"] = binding(for: "pawtrio/desktop-owner/v1/\(thread)")
            } else {
                payload["ticket"] = credential
            }
            response = try DesktopTask.request(payload, client: PawClient())
        }
        guard response.succeeded, let reply = try? JSONDecoder().decode(DesktopTask.Receipt.self, from: response.body) else {
            throw BridgeError("请检查桌面联动状态和本机会话权限。")
        }
        var visible: JSON = ["active": reply.active, "updates": reply.updates]
        if reply.active { visible["run"] = run }
        if let reason = reply.reason { visible["reason"] = reason }
        if let source = reply.source { visible["source"] = source }
        printOut(jsonString(visible))
        // A parked reader closing alongside finish/cancel is a successful
        // background command. A stale run or a duplicate still has a reason.
        return !reply.active && (reply.reason != nil || ["start", "check"].contains(action)) ? 2 : 0
    } catch {
        printErr("爪爪连接暂不可用，请在原会话继续。"); return 1
    }
}

private func runTask(_ args: [String]) -> Int32 {
    let usage = "paw task start|check|finish|cancel [--label <公开阶段>] [--progress <0...1>]"
    if args.contains("--help") || args.contains("-h") {
        printOut("""
        \(usage)
        仅在没有自动关联时用 start 创建任务。调用方须私下保存 start 返回的 JSON。
        后续命令从标准输入接收该 JSON 或含 ticket 的 JSON 对象。票据只经私有管道传递。
        check 领取本轮补充，可同步更新阶段。finish 遇到未读补充会返回内容并保留任务。
        cancel 关闭对应任务。权限操作请在 Codex 中确认。
        退出码 0 表示请求完成，2 表示连接已关闭或任务已失效，1 表示请求失败。
        """)
        return 0
    }
    guard let action = args.first, DesktopTask.actions.contains(action) else {
        printErr(usage)
        return 1
    }
    var body: JSON = ["action": action]
    var index = 1
    while index < args.count {
        let flag = args[index]
        switch flag {
        case "--label": body["label"] = parseFlagValue(args, index: &index, flag: flag)
        case "--progress": body["progress"] = parseNumber(args, index: &index, flag: flag, range: 0...1)
        default:
            printErr(usage)
            return 1
        }
        index += 1
    }
    if action != "start" {
        let data = readJSONInput(timeout: 10)
        guard let object = try? JSONSerialization.jsonObject(with: data) as? JSON,
              let ticket = object["ticket"] as? String, validTicket(ticket) else {
            printErr("请从标准输入传入本轮任务的私有 JSON 票据。")
            return 1
        }
        // A receipt can contain user messages. Only the ticket may be reused.
        body["ticket"] = ticket
    }
    do {
        try Field.validate(body, fields: DesktopTask.fields, required: ["action"])
        if action == "start" {
            let environment = ProcessInfo.processInfo.environment
            if environment["CODEX_INTERNAL_ORIGINATOR_OVERRIDE"] == "Codex Desktop",
               let thread = environment["CODEX_THREAD_ID"], thread.utf8.count == 36, UUID(uuidString: thread) != nil {
                body["threadId"] = thread
            }
        }
        let response = try DesktopTask.request(body, client: PawClient())
        guard response.succeeded, let receipt = try? JSONDecoder().decode(DesktopTask.Receipt.self, from: response.body),
              action != "start" || !receipt.active || validTicket(receipt.ticket ?? "") else {
            printErr("本机任务请求失败 (HTTP \(response.statusCode))。请检查爪爪中的 Codex 连接。")
            return 1
        }
        printOut(response.bodyString)
        return !receipt.active && (receipt.reason != nil || action == "start" || action == "check") ? 2 : 0
    } catch {
        printErr("\(error)")
        return 1
    }
}

private func runListen(_ args: [String]) -> Int32 {
    if args.isEmpty || args.contains("--help") || args.contains("-h") {
        printOut("""
        paw listen --source <名称> [--timeout <1...600>]
        等待用户在桌宠面板主动发送给该来源的一条消息，默认等待 120 秒。
        返回 JSON。text 仅是文本，请逐条确认意图和权限。
        退出码 0 表示已收到消息，2 表示超时或取消，1 表示请求失败。
        """)
        return args.isEmpty ? 1 : 0
    }
    var source: String?
    var timeout = 120.0
    var i = 0
    while i < args.count {
        let flag = args[i]
        switch flag {
        case "--source":
            source = parseFlagValue(args, index: &i, flag: flag).trimmingCharacters(in: .whitespacesAndNewlines)
        case "--timeout": timeout = parseNumber(args, index: &i, flag: flag, range: 1...600)
        default:
            printErr("用法 paw listen --source <名称> [--timeout <1...600>]")
            return 1
        }
        i += 1
    }
    guard let source, (1...48).contains(source.count) else {
        printErr("请通过 --source 指定 1 到 48 个字符的接收方名称。")
        return 1
    }
    do {
        let response = try PawClient().request(method: "POST", path: "/v1/listen",
            jsonBody: ["source": source, "timeout": timeout], timeoutSeconds: timeout + 5)
        guard response.succeeded else {
            printErr("HTTP \(response.statusCode): \(response.interactionError ?? "接收失败。")")
            return 1
        }
        let status = try Interaction.listen.status(of: response)
        printOut(response.bodyString)
        return status == "received" ? 0 : 2
    } catch {
        printErr("\(error)")
        return 1
    }
}

// MARK: - Agent harness setup and private event adapter


// MARK: - Entry Point

signal(SIGPIPE, SIG_IGN)

let rawArgs = Array(CommandLine.arguments.dropFirst())

guard let command = rawArgs.first else {
    printMainHelp()
    exit(0)
}

let subArgs = Array(rawArgs.dropFirst())

let exitCode: Int32
switch command {
case "-h", "--help", "help":
    printMainHelp()
    exitCode = 0
case "-v", "--version", "version":
    printOut("paw \(kPawVersion)")
    exitCode = 0
case "ping":
    exitCode = runPing(subArgs)
case "state":
    exitCode = runState(subArgs)
case "say":
    exitCode = runSay(subArgs)
case "status":
    exitCode = runStatus(subArgs)
case "ask":
    exitCode = runAsk(subArgs)
case "result", "cancel":
    exitCode = runTicket(subArgs, cancel: command == "cancel")
case "listen":
    exitCode = runListen(subArgs)
case "task":
    exitCode = runTask(subArgs)
case "desktop":
    exitCode = runDesktop(subArgs)
case "plugin":
    exitCode = runPlugin(subArgs)
case "act":
    exitCode = runAct(subArgs)
case "connect":
    exitCode = runConnect(subArgs)
case "draw":
    exitCode = runDraw(subArgs)
case "ime":
    exitCode = runIME(subArgs)
case "dismiss":
    exitCode = runDismiss(subArgs)
case "watch":
    exitCode = runWatch(subArgs)
case "config":
    exitCode = runConfig(subArgs)
case "hook":
    exitCode = runHook(subArgs)
case "mcp":
    exitCode = runMCP(subArgs)
default:
    printErr("Unknown command: \(command)\nRun `paw --help` for usage.")
    exitCode = 1
}

exit(exitCode)
