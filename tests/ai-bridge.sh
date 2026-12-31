#!/bin/bash
# End-to-end hermetic integration test suite for 爪爪 (Pawside) AI-Native Bridge,
# CLI (`paw`), native stdio MCP server (`paw mcp`), and agent harness hooks.
#
# Never touches a running 爪爪.app or ~/Library/Application Support/Pawside.
#
# Environment overrides:
#   PAW_TEST_APP=/path/to/爪爪.app   Reuse an existing built app bundle in Part A
#   PAW_SKIP_APP_BUILD=1             Skip Part A (app build/smoke); compile `paw` directly for Part B
set -euo pipefail
# Prevent shell overrides from directing test payloads to a real session.
unset PAW_BRIDGE_DIR PAW_SOCKET_PATH PAW_HTTP_URL PAW_TOKEN PAW_BRIDGE_TEST_SERVER

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
mkdir -p "$root/.desktop-build"
tmp=$(mktemp -d "$root/.desktop-build/ai-bridge-test.XXXXXXXX")

host_pid=""
bridge_dir="$tmp/b"
extra_bridge_tmp=""

cleanup() {
    local code=$?
    for pid in "$host_pid"; do
        if [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null; then
            kill -TERM "$pid" 2>/dev/null || true
            wait "$pid" 2>/dev/null || true
        fi
    done
    if [[ -n "$extra_bridge_tmp" && -d "$extra_bridge_tmp" ]]; then
        rm -rf "$extra_bridge_tmp"
    fi
    rm -rf "$tmp"
    exit "$code"
}
trap cleanup EXIT INT TERM HUP

# Unix domain socket sun_path is capped at 103 bytes on macOS.
# Prefer $tmp/b inside .desktop-build; fall back to /tmp only if repo path is too long.
sock_path_bytes=$(LC_ALL=C printf '%s' "$bridge_dir/bridge.sock" | wc -c | tr -d ' ')
if (( sock_path_bytes > 100 )); then
    extra_bridge_tmp=$(mktemp -d /tmp/pawbr.XXXXXXXX)
    bridge_dir="$extra_bridge_tmp"
else
    mkdir -p "$bridge_dir"
fi

pass() {
    printf '  [PASS] %s\n' "$1"
}

fail() {
    printf '  [FAIL] %s\n' "$1" >&2
    exit 1
}

arch=$(uname -m)
target="${arch}-apple-macosx${MACOSX_DEPLOYMENT_TARGET:-14.0}"

# ---------------------------------------------------------------------------
# Part A: App Bundle, Info.plist URL Scheme, Code Signature & --check Smoke
# ---------------------------------------------------------------------------

PAW_CLI=""

if [[ "${PAW_SKIP_APP_BUILD:-0}" == "1" ]]; then
    printf '==> Part A: Skipped (PAW_SKIP_APP_BUILD=1); compiling standalone paw CLI\n'
    swiftc -target "$target" -Onone "$root"/tools/paw-cli/*.swift -o "$tmp/paw"
    PAW_CLI="$tmp/paw"
    pass "Compiled tools/paw-cli"
else
    printf '==> Part A: App bundle, URL scheme, signature & --check smoke\n'
    if [[ -n "${PAW_TEST_APP:-}" ]]; then
        app="$PAW_TEST_APP"
        [[ -d "$app" ]] || fail "PAW_TEST_APP does not exist: $app"
        codesign --verify --deep --strict "$app"
        mkdir -p "$tmp/smoke" "$tmp/smoke-bridge"
        TMPDIR="$tmp/smoke/" PAW_BRIDGE_DIR="$tmp/smoke-bridge" "$app/Contents/MacOS/Pawside" --check
        pass "Verified existing app bundle signature and --check"
    else
        mkdir -p "$tmp/out" "$tmp/smoke-bridge"
        (
            source "$root/macOS/package.sh"
            paw_preview_prepare "$tmp/out"
            paw_preview_compile
            paw_preview_verify
            ditto "$app" "$tmp/out/爪爪.app"
        )
        app="$tmp/out/爪爪.app"
        pass "Built 爪爪.app cleanly into isolated temp dir (codesign + Pawside --check passed)"
    fi

    plist="$app/Contents/Info.plist"
    [[ -f "$plist" ]] || fail "Missing Info.plist in $app"
    plutil -convert json -o "$tmp/info.json" "$plist"
    python3 - "$tmp/info.json" <<'PY'
import json, sys
info = json.load(open(sys.argv[1], encoding="utf-8"))
url_types = info.get("CFBundleURLTypes") or []
schemes = []
for entry in url_types:
    schemes.extend(entry.get("CFBundleURLSchemes") or [])
assert info["CFBundleExecutable"] == info["CFBundleIconFile"] == "Pawside"
assert schemes[:2] == ["pawside", "pawtrio"], f"Expected pawside URL scheme in CFBundleURLTypes, got {schemes!r}"
PY
    pass "Info.plist registers pawside:// URL scheme"

    PAW_CLI="$app/Contents/MacOS/paw"
    [[ -x "$PAW_CLI" ]] || fail "Bundled paw CLI missing or not executable: $PAW_CLI"
    "$PAW_CLI" --version | grep -q '^paw ' || fail "Unexpected paw --version output"
    pass "Bundled 爪爪.app/Contents/MacOS/paw is present and executable"
fi

# ---------------------------------------------------------------------------
# Part B: Live Bridge + Real paw CLI + Auth + Ask + SSE + MCP + Hooks E2E
# ---------------------------------------------------------------------------

printf '==> Part B: Live Bridge + CLI + MCP + Hooks E2E\n'

act_log="$tmp/act.ndjson"
: > "$act_log"

cat > "$tmp/BridgeHost.swift" <<'SWIFT'
import Foundation
import Darwin

let prefs = UserDefaults(suiteName: "PawBridgeTest-" + UUID().uuidString)!

@main
struct BridgeHostMain {
    static var hub: PawBridgeHub?
    static var termSource: DispatchSourceSignal?
    static var intSource: DispatchSourceSignal?
    static var testSources: [DispatchSourceSignal] = []

    static func main() {
        let actLogPath = ProcessInfo.processInfo.environment["PAW_TEST_ACT_LOG"] ?? ""

        var settings = PawBridgeSettings()
        settings.enabled = true
        settings.allowInteractiveAsk = true
        settings.showIMESwitchBadge = true
        settings.shareFrontmostApp = false
        settings.enableSoundCues = false
        settings.preferredPort = 0 // Ephemeral loopback port; never collides with user's app

        let bridgeHub = PawBridgeHub(settings: settings)
        var drawing: String?
        bridgeHub.onDrawing = { request in
            if let ticket = request.ticket {
                guard ticket == drawing else { return PawDrawingReceipt(status: "expired") }
                if request.cancel == true { drawing = nil; return PawDrawingReceipt(status: "cancelled") }
                return PawDrawingReceipt(status: "saved", name: "接星星", played: true)
            }
            guard request.pet == "bai", request.prompt == "摘一颗星星" else { return PawDrawingReceipt(status: "failed") }
            drawing = String(repeating: "e", count: 64)
            return PawDrawingReceipt(status: "drawing", name: "接星星", ticket: drawing)
        }
        bridgeHub.onCancelDrawings = { drawing = nil }
        var pendingLink: String?
        bridgeHub.onPetLink = { request in
            if let ticket = request.ticket {
                guard ticket == pendingLink else { return PawLinkReceipt(status: "expired") }
                if request.cancel == true { pendingLink = nil; return PawLinkReceipt(status: "cancelled") }
                return PawLinkReceipt(status: "connected", url: "/test-link/",
                    script: #"<script src="/test-link/paw.js" defer></script>"#, webView: "/test-link/pet.html")
            }
            guard request.pet == "66", request.project?.hasPrefix("/") == true else {
                return PawLinkReceipt(status: "failed")
            }
            pendingLink = String(repeating: "b", count: 64)
            return PawLinkReceipt(status: "awaitingApproval", ticket: pendingLink)
        }
        bridgeHub.onCancelPetLinks = { pendingLink = nil }
        bridgeHub.onSnapshotBase = {
            PawBridgeHub.BaseState(
                hidden: false,
                corner: "right",
                size: "medium",
                focusing: false,
                focusRemaining: nil,
                roster: [
                    PawPetDescriptor(id: "bai", name: "小白", kind: "dog", slot: "bai", isCustom: false),
                    PawPetDescriptor(id: "B84860AE-82F7-44FE-8319-872178503FF4", name: "跳跳", kind: "cat", slot: "liu", isCustom: true,
                                     customActions: ["击掌", "High five"]),
                    PawPetDescriptor(id: "fan", name: "饭团", kind: "dog", slot: "fan", isCustom: false)
                ]
            )
        }
        bridgeHub.onAct = { req in
            if !actLogPath.isEmpty,
               let data = try? PawBridgeJSON.encoder().encode(req),
               var line = String(data: data, encoding: .utf8) {
                line.append("\n")
                if let handle = FileHandle(forWritingAtPath: actLogPath) {
                    handle.seekToEndOfFile()
                    handle.write(Data(line.utf8))
                    handle.closeFile()
                }
            }
            return true
        }

        self.hub = bridgeHub

        signal(SIGTERM, SIG_IGN)
        signal(SIGINT, SIG_IGN)

        let shutdown: () -> Void = {
            bridgeHub.stop()
            exit(0)
        }

        let term = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        term.setEventHandler(handler: shutdown)
        term.resume()
        self.termSource = term

        let intr = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
        intr.setEventHandler(handler: shutdown)
        intr.resume()
        self.intSource = intr

        // Exercise the same local callbacks as a click on the pet. A remote
        // client has no endpoint for fabricating an answer or user message.
        for sig in [SIGUSR1, SIGUSR2, SIGHUP, SIGINFO] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler {
                if sig == SIGINFO {
                    bridgeHub.updateSettings { $0.allowActionCreation.toggle() }
                }
                if sig == SIGHUP {
                    bridgeHub.updateSettings { $0.allowInteractiveAsk.toggle() }
                }
                if sig == SIGUSR1, let ask = bridgeHub.pendingAsk {
                    if ask.allowInput {
                        // A typed response may never select a button by implication.
                        precondition(bridgeHub.resolveAsk(id: ask.id, actionId: ask.actions.first?.id,
                                                         text: "私密回复") == nil)
                        precondition(bridgeHub.resolveAsk(id: ask.id, text: "私密回复") != nil)
                    } else if let action = ask.actions.first {
                        precondition(bridgeHub.resolveAsk(id: ask.id, actionId: action.id, actionLabel: action.label) != nil)
                    }
                }
                if sig == SIGUSR2, let target = bridgeHub.receivers.first(where: { $0.source == "editor" }) {
                    _ = bridgeHub.sendCommand("只发给编辑器", to: target.id)
                }
            }
            self.testSources.append(source)
            source.resume()
        }

        bridgeHub.start(testing: true)
        guard bridgeHub.isRunning else {
            fputs("BridgeHost failed to start PawBridgeServer\n", stderr)
            exit(1)
        }

        RunLoop.main.run()
    }
}
SWIFT

swiftc -target "$target" -parse-as-library -Onone \
    "$root/macOS/Sources/PawBridgeModels.swift" \
    "$root/macOS/Sources/PawBridgeThinClient.swift" \
    "$root/macOS/Sources/PawCodexTasks.swift" "$root/macOS/Sources/PawCodexSteering.swift" "$root/macOS/Sources/PawBridgeRuntime.swift" "$root/macOS/Sources/PawBridgePlugins.swift" \
    "$root/macOS/Sources/PawBridgeServer.swift" \
    "$tmp/BridgeHost.swift" \
    -o "$tmp/bridge-host"

PAW_BRIDGE_DIR="$bridge_dir" \
PAW_BRIDGE_TEST_SERVER=1 \
PAW_TEST_ACT_LOG="$act_log" \
    "$tmp/bridge-host" 2>"$tmp/bridge-host.log" &
host_pid=$!

# Wait for runtime.json and bridge.sock
deadline=$((SECONDS + 10))
while [[ ! -s "$bridge_dir/runtime.json" || ! -S "$bridge_dir/bridge.sock" ]]; do
    if ! kill -0 "$host_pid" 2>/dev/null; then
        cat "$tmp/bridge-host.log" >&2 || true
        fail "BridgeHost exited prematurely"
    fi
    if (( SECONDS >= deadline )); then
        cat "$tmp/bridge-host.log" >&2 || true
        fail "Timed out waiting for runtime.json and bridge.sock"
    fi
    sleep 0.05
done

sock_perm=$(stat -f '%Lp' "$bridge_dir/bridge.sock")
runtime_perm=$(stat -f '%Lp' "$bridge_dir/runtime.json")
[[ "$sock_perm" == "600" ]] || fail "Expected bridge.sock mode 600, got $sock_perm"
[[ "$runtime_perm" == "600" ]] || fail "Expected runtime.json mode 600, got $runtime_perm"

python3 - "$bridge_dir/runtime.json" "$bridge_dir/bridge.sock" <<'PY'
import json, sys
info = json.load(open(sys.argv[1], encoding="utf-8"))
assert info["protocolVersion"] == 1
assert info["socketPath"] == sys.argv[2]
assert info["httpUrl"].startswith("http://127.0.0.1:")
assert len(info["token"]) == 64
assert {"ask-ticket", "listen", "mcp", "events", "connect-pet"}.issubset(info["capabilities"])
PY
pass "BridgeHost started with 0600 bridge.sock & runtime.json"

paw_cli() {
    PAW_BRIDGE_DIR="$bridge_dir" "$PAW_CLI" "$@"
}

# 1. paw ping & paw state
ping_out=$(paw_cli ping)
state_out=$(paw_cli state)
python3 - "$ping_out" "$state_out" <<'PY'
import json, sys
ping = json.loads(sys.argv[1])
state = json.loads(sys.argv[2])
assert ping["ok"] is True and ping["protocolVersion"] == 1 and ping["app"] == "Pawside", ping
assert state["protocolVersion"] == 1, state
slots = [p["slot"] for p in state["roster"]]
assert slots == ["bai", "liu", "fan"], f"unexpected roster: {slots}"
PY
pass "1. paw ping & paw state (protocolVersion=1, roster verified)"

# 2. TCP loopback auth checks
python3 - "$bridge_dir/runtime.json" <<'PY'
import http.client, json, sys, urllib.parse
runtime = json.load(open(sys.argv[1], encoding="utf-8"))
server = urllib.parse.urlsplit(runtime["httpUrl"])
assert server.hostname == "127.0.0.1"
for path, headers, status in [
    ("state", {}, 401),
    ("state", {"Authorization": "Bearer test-invalid"}, 401),
    ("state", {"Authorization": "Bearer " + runtime["token"]}, 200),
    ("state", {"X-Paw-Token": runtime["token"]}, 200),
    ("health", {}, 200),
]:
    conn = http.client.HTTPConnection(server.hostname, server.port, timeout=3)
    try:
        conn.request("GET", "/v1/" + path, headers=headers)
        response = conn.getresponse()
        assert response.status == status, (path, response.status)
        response.read()
    finally:
        conn.close()
PY
pass "2. TCP loopback auth enforced (401 unauth/bad, 200 Bearer/X-Paw-Token, 200 public /v1/health)"

# 3. paw say + in-place streaming update
paw_cli say "构建通过啦" --id build-1 --mood working --progress 0.5 >/dev/null
state1=$(paw_cli state)
paw_cli say "全部完成" --id build-1 --mood success --progress 1.0 >/dev/null
state2=$(paw_cli state)
python3 - "$state1" "$state2" <<'PY'
import json, sys
b1 = json.loads(sys.argv[1])["activeBubble"]
b2 = json.loads(sys.argv[2])["activeBubble"]
assert b1["id"] == "build-1" and b1["text"] == "构建通过啦" and b1["mood"] == "working" and abs(b1["progress"] - 0.5) < 1e-6, b1
assert b2["id"] == "build-1" and b2["text"] == "全部完成" and b2["mood"] == "success" and abs(b2["progress"] - 1.0) < 1e-6, b2
assert b2["createdAt"] == b1["createdAt"], f"Expected in-place update keeping createdAt: {b1['createdAt']} vs {b2['createdAt']}"
PY
pass "3. paw say + in-place stream update by --id"

# 4. paw status set & clear
paw_cli status set --source claude --state working --text "正在跑测试" --progress 0.7 >/dev/null
state_set=$(paw_cli state)
paw_cli status clear --source claude >/dev/null
state_cleared=$(paw_cli state)
python3 - "$state_set" "$state_cleared" <<'PY'
import json, sys
s1 = json.loads(sys.argv[1])["activeStatuses"]
s2 = json.loads(sys.argv[2])["activeStatuses"]
matches = [s for s in s1 if s["source"] == "claude"]
assert len(matches) == 1, s1
m = matches[0]
assert m["state"] == "working" and m["label"] == "正在跑测试" and abs(m["progress"] - 0.7) < 1e-6, m
assert all(s["source"] != "claude" for s in s2), s2
PY
session_id=$(paw_cli status set --source "Claude:Swift%CLI" --session "build:1" --state working | python3 -c 'import json,sys; print(json.load(sys.stdin)["id"])')
paw_cli status set --source "Claude" --session "Swift%CLI:build:1" --state thinking >/dev/null
paw_cli status clear --id "$session_id" >/dev/null
paw_cli state | python3 -c 'import json,sys; rows = json.load(sys.stdin)["activeStatuses"]; assert len(rows) == 1 and rows[0]["source"] == "Claude"'
paw_cli status set --source "Claude" --session "Swift%CLI:build:1" --state idle >/dev/null
paw_cli state | python3 -c 'import json,sys; assert not json.load(sys.stdin)["activeStatuses"]'
pass "4. paw status set & clear (escaped sessions isolated)"

# 5. paw act jump --pet bai
act_resp=$(paw_cli act jump --pet bai)
python3 - "$act_resp" "$act_log" <<'PY'
import json, sys
resp = json.loads(sys.argv[1])
assert resp["ok"] is True and resp["action"] == "jump", resp
lines = [json.loads(line) for line in open(sys.argv[2], encoding="utf-8") if line.strip()]
assert any(item["action"] == "jump" and item.get("pet") == "bai" for item in lines), lines
PY
pass "5. paw act jump --pet bai (bridge onAct callback verified)"
custom_resp=$(paw_cli act custom --pet 跳跳 --value "High five")
python3 - "$custom_resp" "$act_log" <<'PY'
import json, sys
assert json.loads(sys.argv[1]) == {"ok":True, "action":"custom"}
with open(sys.argv[2], encoding="utf-8") as log:
    assert any(event.get("pet") == "B84860AE-82F7-44FE-8319-872178503FF4" and
               event.get("value") == "High five" for event in map(json.loads, log))
PY
if paw_cli act custom --pet bai --value 击掌 >/dev/null 2>&1 ||
   paw_cli act custom --value 击掌 >/dev/null 2>&1 ||
   paw_cli act custom --pet 跳跳 --value hide >/dev/null 2>&1; then
    fail "Unexpected custom action outside this companion's saved list"
fi
pass "5b. Saved gesture restricted to its owner and exact name"

# 6. paw ime + ime.hint event
ime_resp=$(paw_cli ime --lang zh-Hans --badge AI --text "润色建议" --suggest "a:优雅实现,b:清晰表达")
ime_state=$(paw_cli state)
python3 - "$ime_resp" "$ime_state" "$bridge_dir/bridge.sock" <<'PY'
import json, socket, sys

hint = json.loads(sys.argv[1])
state = json.loads(sys.argv[2])
sock_path = sys.argv[3]

assert hint["language"] == "zh-Hans" and hint["badge"] == "AI" and hint["text"] == "润色建议", hint
assert [(s["id"], s["label"]) for s in hint["suggestions"]] == [("a", "优雅实现"), ("b", "清晰表达")], hint
assert state.get("imeLanguage") is None and state.get("imeBadge") is None, state

# Verify ime.hint event via SSE replay (?since=0)
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.settimeout(2.0)
s.connect(sock_path)
s.sendall(b"GET /v1/events?since=0 HTTP/1.1\r\nHost: localhost\r\nAccept: text/event-stream\r\n\r\n")
buf = b""
found = False
while True:
    try:
        chunk = s.recv(4096)
    except socket.timeout:
        break
    if not chunk:
        break
    buf += chunk
    text = buf.decode("utf-8", errors="replace")
    if "event: ime.hint" in text and "润色建议" in text:
        found = True
        break
s.close()
assert found, f"Did not observe ime.hint event in SSE replay: {buf.decode('utf-8', errors='replace')[:500]}"
PY
pass "6. paw ime hint & ime.hint SSE event verified"

# 7–8. CLI conversations, scoped receipts, local-only user actions and SSE.
PAW_BRIDGE_DIR="$bridge_dir" python3 - "$PAW_CLI" "$host_pid" "$tmp" <<'PY'
import contextlib, http.client, json, os, pathlib, select, signal, subprocess, sys, time, urllib.parse

paw, host, tmp = sys.argv[1], int(sys.argv[2]), pathlib.Path(sys.argv[3])
info = json.loads((pathlib.Path(os.environ["PAW_BRIDGE_DIR"]) / "runtime.json").read_text(encoding="utf-8"))
assert info["pid"] == host
server = urllib.parse.urlsplit(info["httpUrl"])
assert server.hostname == "127.0.0.1"

def run(*args, data=None, code=0):
    proc = subprocess.run([paw, *args], input=data, text=True, capture_output=True, timeout=5)
    assert proc.returncode == code, (args[0], proc.returncode, proc.stderr)
    return json.loads(proc.stdout)

def eventually(condition):
    deadline = time.monotonic() + 5
    while not condition():
        assert time.monotonic() < deadline, "timed out waiting on bridge state"
        time.sleep(0.03)

@contextlib.contextmanager
def start(*args, output=subprocess.PIPE, stdin=None):
    process = subprocess.Popen([paw, *args], stdin=stdin, stdout=output, text=True)
    try:
        yield process
    finally:
        if process.poll() is None:
            process.terminate()
        process.wait(timeout=3)

def result(process):
    output = process.communicate(timeout=4)[0]
    assert process.returncode == 0
    return json.loads(output)

def denied(args, status, message):
    process = subprocess.run([paw, *args], capture_output=True, text=True, timeout=4)
    assert process.returncode == 1 and not process.stdout
    assert f"HTTP {status}" in process.stderr and message in process.stderr, process.stderr

events_path = tmp / "watch.ndjson"
with events_path.open("w") as stream, start("watch", "--since", "0", output=stream):
    eventually(lambda: "ime.hint" in events_path.read_text(encoding="utf-8"))
    with start("ask", "保密问题", "--actions", "私密选择,另一个选项", "--input",
               "--source", "cli-ask", "--timeout", "20") as asker:
        eventually(lambda: run("state")["pendingAskCount"] == 1)
        pending = run("state")["pendingAsk"]
        assert pending["source"] == "cli-ask" and set(pending) == {"id", "source", "expiresAt"}
        denied(["ask", "第二次提交", "--id", pending["id"], "--no-wait"], 409, "问题编号已使用")
        connection = http.client.HTTPConnection(server.hostname, server.port, timeout=3)
        try:
            connection.request("POST", "/v1/ask/" + pending["id"] + "/respond",
                               body=json.dumps({"status": "answered", "actionId": "fake"}),
                               headers={"Authorization": "Bearer " + info["token"], "Content-Type": "application/json"})
            response = connection.getresponse()
            assert response.status == 403 and json.loads(response.read())["error"] == "local_answer_only"
        finally:
            connection.close()
        assert run("dismiss")["ok"] and run("state")["pendingAsk"]["id"] == pending["id"]
        queued = run("ask", "第二个保密问题", "--no-wait", "--choice", "图一, 图二", "--choice", "图三")
        withdrawn = run("ask", "第三个保密问题", "--no-wait")
        assert queued["ticket"] != withdrawn["ticket"] and len(queued["ticket"]) == 64
        poll = run("result", data=json.dumps(queued))
        assert poll["status"] == "queued" and "ticket" not in poll
        assert run("cancel", data=withdrawn["ticket"], code=2)["status"] == "cancelled"
        assert run("state")["pendingAskCount"] == 2
        os.kill(host, signal.SIGUSR1)
        answered = result(asker)
        assert answered["id"] == pending["id"] and answered["status"] == "answered"
        assert answered.get("actionLabel") is None and answered.get("actionId") is None and answered["text"] == "私密回复"
        assert run("result", data=queued["ticket"])["status"] == "pending"
        os.kill(host, signal.SIGUSR1)
        eventually(lambda: run("state")["pendingAskCount"] == 0)
        second = run("result", data=queued["ticket"])
        assert second["status"] == "answered" and second["actionLabel"] == "图一, 图二"
        assert run("cancel", data=queued["ticket"]) == second
        assert run("result", data=withdrawn["ticket"], code=2)["status"] == "cancelled"
    assert run("ask", "无人回应", "--timeout", "1", code=2)["status"] == "timeout"

    with start("listen", "--source", "other", "--timeout", "10") as other, \
         start("listen", "--source", "editor", "--timeout", "10") as editor:
        eventually(lambda: set(run("state")["receivers"]) == {"editor", "other"})
        denied(["listen", "--source", "EDITOR"], 409, "同名助手")
        os.kill(host, signal.SIGUSR2)
        assert result(editor) == {"status": "received", "text": "只发给编辑器"}
        assert run("state")["receivers"] == ["other"] and other.poll() is None
    eventually(lambda: not run("state")["receivers"])

    # Simulate turning off only interactive cards in the UI. Both existing
    # waits must cancel, and agents must respect the decision on new requests.
    with start("listen", "--source", "editor") as editor, start("ask", "要继续吗？") as asker:
        eventually(lambda: run("state")["receivers"] == ["editor"] and run("state")["pendingAskCount"] == 1)
        waiting = [run("ask", "排队的问题", "--no-wait")["ticket"] for _ in range(7)]
        denied(["ask", "超过了上限", "--no-wait"], 429, "问题已满")
        os.kill(host, signal.SIGHUP)
        for proc in (editor, asker):
            output = proc.communicate(timeout=4)[0]
            assert proc.returncode == 2 and json.loads(output)["status"] == "cancelled"
        for ticket in waiting:
            assert run("result", data=ticket, code=2)["status"] == "cancelled"
    disabled = run("state")
    assert not disabled["interactive"] and not disabled["receivers"] and not disabled["pendingAskCount"]
    denied(["listen", "--source", "editor"], 403, "「提问和传话」已关闭")
    denied(["ask", "结束了吗？"], 403, "「提问和传话」已关闭")

    with start("mcp", stdin=subprocess.PIPE) as mcp:
        def call(i, method, params):
            mcp.stdin.write(json.dumps({"jsonrpc": "2.0", "id": i, "method": method, "params": params}) + "\n")
            mcp.stdin.flush()
            assert select.select([mcp.stdout], [], [], 4)[0]
            response = json.loads(mcp.stdout.readline())
            assert response["id"] == i
            return response["result"]

        call(1, "initialize", {"protocolVersion": "2025-11-25", "capabilities": {},
                               "clientInfo": {"name": "permissions", "version": "1"}})
        mcp.stdin.write('{"jsonrpc":"2.0","method":"notifications/initialized"}\n')
        for i, (name, fields) in enumerate([("paw_listen", {"source": "editor"}),
                                             ("paw_ask_user", {"prompt": "结束了吗？"})], 2):
            error = call(i, "tools/call", {"name": name, "arguments": fields})
            assert error["isError"] and "「提问和传话」已关闭" in error["content"][0]["text"]
        def invoke(i, name, **args):
            return call(i, "tools/call", {"name": name, "arguments": args})
        linked = run("connect", "--pet", "66", "--project", ".", "--target", "演示网站")
        assert linked["status"] == "connected" and "ticket" not in linked
        assert linked["script"] == '<script src="/test-link/paw.js" defer></script>'
        for index, args in enumerate(({}, {"project": "relative"}, {"project": "/tmp", "github": True},
                                      {"project": "/tmp", "approve": True}, {"project": "/tmp", "target": "bad\nname"})):
            assert invoke(300 + index, "paw_connect_pet", pet="66", **args)["isError"]
        pending = invoke(310, "paw_connect_pet", pet="66", project="/tmp", target="演示网站")["structuredContent"]
        assert pending["status"] == "awaitingApproval" and "url" not in pending
        assert invoke(311, "paw_connection_result", ticket="bad")["isError"]
        assert invoke(312, "paw_connection_result", ticket="a"*64)["isError"]
        done = invoke(313, "paw_connection_result", ticket=pending["ticket"])["structuredContent"]
        assert done["webView"] == "/test-link/pet.html" and "ticket" not in done
        assert invoke(314, "paw_connection_result", ticket=pending["ticket"], cancel=True)["structuredContent"]["status"] == "cancelled"
        assert invoke(315, "paw_connection_result", ticket=pending["ticket"])["isError"]
        catalog = invoke(4, "paw_plugins")["structuredContent"]["plugins"]
        assert catalog[0]["id"] == "paw.companion"
        assert invoke(5, "paw_emit", plugin="paw.companion", event="choose")["isError"]
        assert invoke(6, "paw_emit", plugin="paw.companion", event="typing", action="show")["isError"]
        assert invoke(7, "paw_emit", plugin="paw.companion", event="progress", progress=0.8)["structuredContent"]["action"] == "working"
        assert invoke(8, "paw_emit", plugin="paw.companion", event="clear")["structuredContent"]["status"] == "cleared"
        assert not run("state")["actionCreation"]
        def create(i, **extra):
            return invoke(i, "paw_create_action", pet="bai", prompt="摘一颗星星", **extra)
        assert "允许助手画新动作" in create(9)["content"][0]["text"]
        os.kill(host, signal.SIGINFO)
        eventually(lambda: run("state")["actionCreation"])
        cli_job = run("draw", "create", data=json.dumps({"pet":"bai","prompt":"摘一颗星星"}))
        assert cli_job["status"] == "drawing"
        assert run("draw", "result", data=json.dumps({"ticket":cli_job["ticket"]}))["played"]
        assert run("draw", "result", data=json.dumps({"ticket":cli_job["ticket"],"cancel":True}))["status"] == "cancelled"
        assert create(10, output="/tmp/surprise.png")["isError"]
        assert create(11, provider="other")["isError"]
        receipt = create(12)["structuredContent"]
        assert receipt["status"] == "drawing" and len(receipt["ticket"]) == 64
        assert invoke(13, "paw_action_result", ticket="bad")["isError"]
        assert invoke(14, "paw_action_result", ticket=receipt["ticket"])["structuredContent"]["played"]
        assert receipt["ticket"] not in json.dumps(run("state")) and "摘一颗星星" not in str(run("state"))
        os.kill(host, signal.SIGINFO)
        eventually(lambda: not run("state")["actionCreation"])
        os.kill(host, signal.SIGINFO)
        eventually(lambda: run("state")["actionCreation"])
        assert invoke(15, "paw_action_result", ticket=receipt["ticket"])["isError"]
        receipt = create(16)["structuredContent"]
        assert invoke(17, "paw_action_result", ticket=receipt["ticket"], cancel=True)["structuredContent"]["status"] == "cancelled"
        os.kill(host, signal.SIGINFO)
        eventually(lambda: not run("state")["actionCreation"])
        mcp.stdin.close()
        assert mcp.wait(timeout=3) == 0

    os.kill(host, signal.SIGHUP)
    eventually(lambda: run("state")["interactive"])
    with start("listen", "--source", "editor") as editor:
        eventually(lambda: run("state")["receivers"] == ["editor"])
        os.kill(host, signal.SIGUSR2)
        assert result(editor)["status"] == "received"

    run("say", "事件测试", "--source", "watch-test")
    eventually(lambda: "事件测试" in events_path.read_text(encoding="utf-8"))

events = [json.loads(line) for line in events_path.read_text(encoding="utf-8").splitlines()]
seq = [event["seq"] for event in events]
assert seq == sorted(set(seq))
names = {event["type"] for event in events}
assert {"ask.queued", "ask.resolved", "listen.opened", "listen.closed", "say"}.issubset(names)
assert any(event.get("payload", {}).get("text") == "事件测试" for event in events)
encoded = json.dumps(events, ensure_ascii=False)
for hidden in ("保密问题", "私密回复", "私密选择", "图一, 图二", "只发给编辑器", queued["ticket"], withdrawn["ticket"]):
    assert hidden not in encoded
PY
pass "7. Private replies and one-shot messages, cancellation, timeout, CLI + MCP permissions and recovery"
pass "8. paw watch replay + live SSE, ordered with private messages and receipts withheld"

# 9. Native MCP Server (paw mcp)
mcp_out=$(PAW_BRIDGE_DIR="$bridge_dir" "$PAW_CLI" mcp <<'EOF'
{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"ai-bridge-test","version":"1.0"}}}
{"jsonrpc":"2.0","method":"notifications/initialized"}
{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}
{"jsonrpc":"2.0","id":3,"method":"resources/list","params":{}}
{"jsonrpc":"2.0","id":4,"method":"resources/read","params":{"uri":"paw://state"}}
{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"paw_say","arguments":{"text":"来自MCP的问候","pet":"B84860AE-82F7-44FE-8319-872178503FF4","mood":"happy","id":"mcp-1"}}}
{"jsonrpc":"2.0","id":6,"method":"tools/call","params":{"name":"paw_set_status","arguments":{"source":"mcp-test","state":"working","label":"MCP执行中","progress":0.4}}}
{"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"paw_get_state","arguments":{}}}
{"jsonrpc":"2.0","id":8,"method":"tools/call","params":{"name":"paw_act","arguments":{"pet":"B84860AE-82F7-44FE-8319-872178503FF4","action":"greet"}}}
{"jsonrpc":"2.0","id":9,"method":"tools/call","params":{"name":"paw_act","arguments":{"pet":"B84860AE-82F7-44FE-8319-872178503FF4","action":"custom","value":"击掌"}}}
{"jsonrpc":"2.0","id":10,"method":"tools/call","params":{"name":"paw_act","arguments":{"pet":"fan","action":"custom","value":"击掌"}}}
EOF
)

python3 - "$mcp_out" "$act_log" <<'PY'
import json, sys

lines = [line.strip() for line in sys.argv[1].splitlines() if line.strip()]
assert len(lines) == 10, f"Expected 10 JSON-RPC responses (notification must not reply), got {len(lines)}: {lines}"
resps = {obj["id"]: obj for obj in (json.loads(l) for l in lines)}

# 1: initialize
r1 = resps[1]["result"]
assert r1["serverInfo"]["name"] == "pawside", r1
assert "tools" in r1["capabilities"] and "resources" in r1["capabilities"], r1

# 2: tools/list
tool_names = {t["name"] for t in resps[2]["result"]["tools"]}
expected_tools = {"paw_get_state", "paw_say", "paw_set_status", "paw_ask_user", "paw_act", "paw_ime_hint",
                  "paw_ask_result", "paw_cancel_ask", "paw_listen", "paw_task", "paw_plugins", "paw_emit", "paw_create_action", "paw_action_result",
                  "paw_connect_pet", "paw_connection_result"}
assert expected_tools == tool_names, tool_names

# 3: resources/list
uris = [r["uri"] for r in resps[3]["result"]["resources"]]
assert "paw://state" in uris, uris

# 4: resources/read paw://state
contents = resps[4]["result"]["contents"]
assert contents[0]["uri"] == "paw://state", contents
res_state = json.loads(contents[0]["text"])
assert res_state["protocolVersion"] == 1, res_state

# 5: paw_say
r5 = resps[5]["result"]
assert r5["isError"] is False, r5
say_obj = json.loads(r5["content"][0]["text"])
assert say_obj["id"] == "mcp-1" and say_obj["text"] == "来自MCP的问候", say_obj

# 6: paw_set_status
r6 = resps[6]["result"]
assert r6["isError"] is False, r6
st_obj = json.loads(r6["content"][0]["text"])
assert st_obj["source"] == "mcp-test" and st_obj["state"] == "working", st_obj

# 7: paw_get_state
r7 = resps[7]["result"]
assert r7["isError"] is False, r7
final_state = json.loads(r7["content"][0]["text"])

# 8: Target the custom companion by its own ID.
custom = [item for item in final_state["roster"] if item["name"] == "跳跳"]
assert len(custom) == 1 and custom[0]["isCustom"]
target = custom[0]["id"]
assert say_obj["pet"] == target
assert resps[8]["result"]["structuredContent"]["ok"] is True
assert custom[0]["customActions"] == ["击掌", "High five"]
assert resps[9]["result"]["structuredContent"]["ok"] is True
assert resps[10]["result"]["isError"] is True
with open(sys.argv[2], encoding="utf-8") as log:
    events = list(map(json.loads, log))
    assert any(event.get("pet") == target and event["action"] == "greet" for event in events)
    assert any(event.get("pet") == target and event["action"] == "custom" and event.get("value") == "击掌" for event in events)
    assert all(event.get("pet") == target for event in events if event["action"] == "custom")
assert final_state["activeBubble"]["text"] == "来自MCP的问候", final_state
assert any(s["source"] == "mcp-test" and s["label"] == "MCP执行中" for s in final_state["activeStatuses"]), final_state
PY
pass "9. Native MCP server (initialize, tools/list, resources/list+read, custom paw_act + paw_say, paw_set_status, paw_get_state)"

# A shared pet can tell callers apart even when the model omits source.
PAW_BRIDGE_DIR="$bridge_dir" python3 - "$PAW_CLI" <<'PY'
import json, subprocess, sys

def check(client, expected, default=None, source=None, modern=False):
    info = {"name": client, "version": "1"}
    params = {"name": "paw_say", "arguments": {"text": "穿搭验证"}}
    if source:
        params["arguments"]["source"] = source
    requests = []
    if modern:
        params["_meta"] = {"io.modelcontextprotocol/protocolVersion": "2026-07-28",
                           "io.modelcontextprotocol/clientCapabilities": {}, "io.modelcontextprotocol/clientInfo": info}
    else:
        requests.append(dict(jsonrpc="2.0", id=1, method="initialize",
                             params=dict(protocolVersion="2025-11-25", capabilities={}, clientInfo=info)))
    requests.append(dict(jsonrpc="2.0", id=2, method="tools/call", params=params))
    args = [sys.argv[1], "mcp"] + (["--source", default] if default else [])
    result = subprocess.run(args, input="".join(json.dumps(r) + "\n" for r in requests),
                            text=True, capture_output=True, timeout=10, check=True)
    response = next(r for r in map(json.loads, result.stdout.splitlines()) if r["id"] == 2)
    bubble = json.loads(response["result"]["content"][0]["text"])
    assert bubble["source"] == expected, bubble

check("codex-mcp-client", "codex")
check("Claude Code", "claude-code", modern=True)
check("local private name", "mcp")
check("codex", "绘画助手", default="绘画助手")
check("codex", "文案助手", default="绘画助手", source="文案助手")
for invalid in ["", " ", "agent\n2", "a"*49]:
    result = subprocess.run([sys.argv[1], "mcp", "--source", invalid], input=b"", capture_output=True, timeout=5)
    assert result.returncode != 0 and not result.stdout
PY
pass "9a. Agent display source, configured names, explicit override and private name fallback"

# 10. Claude Code & Codex Hook Adapters + Offline Fail-Safe
printf '%s\n' '{"hook_event_name":"PreToolUse","session_id":"sess-1","tool_name":"Bash","tool_input":{"command":"pytest -q"}}' \
    | paw_cli hook claude
hook_pre_state=$(paw_cli state)

printf '%s\n' '{"hook_event_name":"Stop","session_id":"sess-1"}' \
    | paw_cli hook claude
hook_stop_state=$(paw_cli state)

printf '%s\n' '{"type":"agent-turn-complete","thread-id":"codex-1","last-assistant-message":"All tests passed"}' \
    | paw_cli hook codex
hook_codex_state=$(paw_cli state)

python3 - "$hook_pre_state" "$hook_stop_state" "$hook_codex_state" "$act_log" <<'PY'
import hashlib, json, sys
pre, stop, codex = [json.loads(arg)["activeStatuses"] for arg in sys.argv[1:4]]
acts = [json.loads(line) for line in open(sys.argv[4], encoding="utf-8") if line.strip()]

def check(statuses, source, raw_id, state, label):
    digest = hashlib.sha256(raw_id.encode()).hexdigest()[:24]
    matches = [s for s in statuses if s["source"] == source and s.get("sessionId") == digest]
    assert len(matches) == 1 and matches[0]["state"] == state and matches[0]["label"] == label
    assert not matches[0].get("detail")

check(pre, "claude-code", "sess-1", "working", "正在运行命令")
check(stop, "claude-code", "sess-1", "success", "任务完成啦")
check(codex, "codex", "codex-1", "success", "任务完成啦")
for raw in ("sess-1", "codex-1", "pytest -q", "All tests passed"):
    assert all(raw not in data for data in sys.argv[1:4])
# The runtime reacts to success itself. Hooks must never duplicate that action.
assert all(item.get("source") not in ("claude-code", "codex") for item in acts)
PY

mkdir -p "$tmp/empty-bridge"
printf '%s\n' '{"hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"echo hi"}}' \
    | PAW_BRIDGE_DIR="$tmp/empty-bridge" "$PAW_CLI" hook claude
printf '%s\n' '{"type":"agent-turn-complete","thread-id":"offline-1"}' \
    | PAW_BRIDGE_DIR="$tmp/empty-bridge" "$PAW_CLI" hook codex
pass "10. Claude Code & Codex hooks (private lifecycle status + offline fail-safe exit 0)"

# 11. Clean shutdown
kill -TERM "$host_pid"
wait "$host_pid"
host_exit=$?
host_pid=""
[[ "$host_exit" == "0" ]] || fail "BridgeHost exited with $host_exit on SIGTERM (expected 0)"
[[ ! -e "$bridge_dir/bridge.sock" ]] || fail "bridge.sock was not removed on clean shutdown"
[[ ! -e "$bridge_dir/runtime.json" ]] || fail "runtime.json was not removed on clean shutdown"
pass "11. Clean shutdown on SIGTERM (exit 0, socket & runtime.json cleaned up)"

printf 'ALL AI-BRIDGE E2E TESTS PASSED\n'
