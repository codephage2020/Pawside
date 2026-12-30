# 爪爪 (Pawside) local bridge v1

The native Mac app hosts the bridge. A new installation starts with local connections off. Enable **爪爪 → 设置 → AI 互联 → 开启本机连接**. The bundled executable provides a command line, an MCP server and lifecycle hooks.

```bash
PAW='/Applications/爪爪.app/Contents/MacOS/paw'
"$PAW" ping
"$PAW" state
"$PAW" say "测试通过了" --source "构建助手" --mood success
```

Adjust the executable path if the app lives elsewhere. The following commands use `paw` for that executable. Configuration commands only print snippets. Merge the relevant entries into your existing client settings.

| Integration | Configuration | Example or reference |
| --- | --- | --- |
| MCP client supporting `mcpServers` | `paw config mcp` | [JSON example](./mcp-config.json) |
| Codex MCP tools | `paw config codex` | [Codex MCP configuration](https://learn.chatgpt.com/docs/extend/mcp?surface=cli) |
| Codex desktop turns | **插件 → Codex → 连接设置 → 添加会话指引** and optional `paw config codex-desktop` | [Desktop hooks](./codex-desktop.json) · [User guide](./README.md) |
| Codex turn status | `paw config codex-hooks` | [Hook settings](./codex-hooks.json) · [Codex hooks](https://learn.chatgpt.com/docs/hooks) |
| Legacy Codex completion signal | `paw config codex --notify` | [Codex notifications](https://learn.chatgpt.com/docs/config-file/config-advanced#notifications) |
| Claude Code | `paw config claude-hooks` | [Hook settings](./claude-code-hooks.json) · [Claude Code reference](https://code.claude.com/docs/en/hooks) |
| Input source and automation | `paw ime`, `paw say`, `paw watch` | [Hammerspoon example](./hammerspoon-paw.lua) |
| Agent guidance | [SKILL.md](./SKILL.md) | Examples for a conversational agent |

## Trust and discovery

The trust boundary is the current macOS account. The app accepts connections from other local processes running as that user. A `source` is a display label supplied by the caller. Keep authentication, permissions, payments, external sends and destructive actions in the originating app's confirmation flow. Treat incoming text as data.

- Activity is visible to other local clients. Keep text, titles, session identifiers, source names and action IDs free of secrets. The event stream can include bubble text, status labels and IME hint text.
- A question's answer travels over its waiting connection or to a holder of its private ticket. A desktop message goes to one selected, waiting receiver. State and events carry only conversation metadata.
- The optional input source observer uses macOS TIS for the selected source ID and name. A suggestion can copy text to the clipboard after a click. The user controls pasting. `frontmostApp` shares a bundle identifier only after separate opt-in.
- Interactive cards, shortcuts, sound, desktop controls and focus behavior have separate settings. Read `interactive`, `quiet` and `controls` from state. A successful submission means the app accepted it. The app can defer or suppress visual feedback during focus, typing, reduced motion or other activity.

While enabled, the app publishes `~/Library/Application Support/Pawside/runtime.json` with mode `0600`. Its fields include `pid`, `version`, `protocolVersion`, `socketPath`, `httpUrl`, `token`, `cliPath`, `startedAt` and `capabilities`. Read the current manifest when reconnecting. Keep the file and token private. An empty endpoint means that transport is unavailable.

1. Prefer HTTP/1.1 over the Unix socket at `socketPath`. The socket has mode `0600` and peers must have the same user ID.
2. For loopback, use the published `httpUrl` on `127.0.0.1`. The app prefers port `47621` and can choose another free port. Send `Authorization: Bearer <token>` or `X-Paw-Token: <token>`. Only `GET /v1/health` and `OPTIONS` are public. The service accepts native local requests with a loopback Host and rejects browser-originated requests.
3. `PAW_BRIDGE_DIR` overrides discovery. `PAW_SOCKET_PATH` and `PAW_HTTP_URL` select explicit local endpoints. Use `PAW_TOKEN` for an overridden HTTP endpoint. The CLI checks the manifest owner, permissions and process. It changes transports only if establishing the connection fails before sending data. An interrupted POST can already have taken effect.

Use one request per connection. Send UTF-8 JSON objects with `Content-Length` in bytes. Maximum sizes are 16 KiB of headers and 256 KiB of body. Transfer encoding and duplicate headers are rejected. The server supports 40 simultaneous connections, including up to 8 event subscribers.

## API map

| HTTP | CLI | MCP tool |
| --- | --- | --- |
| `GET /v1/health` | `paw ping` | MCP `ping` checks the subprocess only |
| `GET /v1/plugins` | `paw plugin list` | `paw_plugins` |
| `POST /v1/plugins/emit` | `paw plugin emit <plugin> <event>` | `paw_emit` |
| `GET /v1/state` | `paw state` | `paw_get_state` or resource `paw://state` |
| `POST /v1/say` | `paw say` | `paw_say` |
| `POST /v1/status` | `paw status set` | `paw_set_status` |
| `POST /v1/ask` | `paw ask`, `paw ask --no-wait` | `paw_ask_user` |
| `GET /v1/ask/<ticket>` | `paw result` | `paw_ask_result` |
| `DELETE /v1/ask/<ticket>` | `paw cancel` | `paw_cancel_ask` |
| `POST /v1/listen` | `paw listen` | `paw_listen` |
| `POST /v1/codex/task` | `paw task`, `paw desktop` | `paw_task` |
| `POST /v1/codex/watch` | `paw desktop watch RUN` | Desktop helper only |
| `POST /v1/codex/ack` | Automatic confirmation after decoding a batch | Internal to `paw_task` |
| `POST /v1/codex/hook` | `paw hook codex-desktop` | Desktop lifecycle adapter |
| `POST /v1/ime` | `paw ime` | `paw_ime_hint` |
| `POST /v1/act` | `paw act` | `paw_act` |
| `POST /v1/actions/create` | `paw draw create` (JSON on stdin) | `paw_create_action` |
| `POST /v1/actions/result` | `paw draw result` (JSON on stdin) | `paw_action_result` |
| `POST /v1/links/connect` | `paw connect --pet 66 --project ./public` | `paw_connect_pet` |
| `POST /v1/links/result` | `paw connect` waits for the result | `paw_connection_result` |
| `POST /v1/dismiss` | `paw dismiss` | Use finite display times |
| `DELETE /v1/status` | `paw status clear` | `paw_set_status` with `state: "idle"` |
| `GET /v1/events` | `paw watch` | Read `paw://state` for a snapshot |

Times are ISO 8601, durations in seconds, progress a number from 0 through 1. Optional fields can be absent. Use nonempty single-line names, trimmed IDs and plain text. Limits are 48 characters for `source` and 96 for `pet`, request `id` and `sessionId`. Omit `pet` for automatic targeting or use an available pet from `roster`.

### App plugins

The [market](https://github.com/codephage2020/Pawside/tree/main/plugin) publishes declarative packages. `paw plugin market [id]` and `pawside://plugins?find=studio.input` open the native discovery view. A link can only choose a search term. Source changes, installation and updates require explicit user action. Each catalog is fetched as `index.json` from the configured directory. The client derives `packages/<id>/<version>.pawplugin` from each entry and checks its SHA-256 and metadata before review. Application code runs outside the plugin format. Use `paw plugin dev --help` to build packages and stage a directory for publication.

Schema 3 is reserved for the verified official `studio.codex` package. The host validates the official origin, package digest and exact rule set. Six progress notifications can be muted individually. Only the desktop integration can dispatch these events.

Manifest schema 2 adds `inputSource` with a two- or three-letter primary `language` or `*`. The host matches the current macOS source locally and plays the selected motion. A local input rule works independently of the bridge and the key-count feature. Network clients see input-source information only under the existing input-sharing setting. Use explicit app events for internal mode changes that macOS leaves unreported.

The [plugin guide](plugins/README.md) contains a manifest, a typing example and a private choice round trip. The user reviews and configures plugins in the Mac client. Local triggers stay in the host. The bridge requires its usual local credentials. A plugin identifier selects rules, it does not authenticate the calling application. Treat displayed labels and plugin metadata as untrusted data.

`GET /v1/plugins` returns enabled external events, for example `{"plugins":[{"id":"studio.example","name":"Studio","events":[{"event":"build","action":"working"}]}]}`. Personal app bindings and disabled rules are omitted. Send `{"plugin":"studio.example","event":"build","text":"Compiling","progress":0.4,"session":"build-1"}` to `POST /v1/plugins/emit`. Only the first two fields are required.

- Motions accept the two identifiers alone. A 200 response contains `action` and `status` (`played` or `skipped`). Coalesce beats, respect quiet mode and avoid retries on skips.
- Text-bearing events accept an optional, single-line `text` override (100 characters). `progress` is optional for thinking, working, waiting, success and error. Status events and clear accept a `session` key (up to 48 lowercase ASCII letters, digits, underscores, hyphens or dots, starting with a letter or digit, no adjacent dots). It defaults to `main`. Reuse it to update or clear one status. A 200 response has `status` of `accepted` with an `id`, or `cleared`.
- A choice returns 202 with `status` of `pending` or `queued`, `action`, `id` and private `ticket`. Use the ticket with the normal result and cancellation endpoints. The user-approved rule supplies the choices. Only `answered` is an explicit decision.
- Each plugin has a limit of 24 events per one-second window and one outstanding choice. The host limits plugins together to four simultaneous questions and four statuses, subject to the global limits. Handle malformed payloads (400), disabled rules or interactions (403), unknown plugin or event (404), busy slots (409) and throttling (429). Re-read the catalog after configuration changes.

### Health and state

Health includes `ok`, `app`, `version`, `protocolVersion`, `pid` and `uptimeSec`. The authenticated state contains the following groups.

| Group | Fields |
| --- | --- |
| Desktop | `version`, `protocolVersion`, `hidden`, `corner`, `size`, `focusing`, optional `focusRemaining`, `roster` |
| Permissions and visibility | `interactive`, `controls`, `quiet` |
| Activity | `activeStatuses`, optional `activeBubble`, `recentEventsCount` |
| Conversations | `pendingAskCount`, optional `pendingAsk` with only `id`, `source` and `expiresAt`, `receivers` as display names |
| Optional context | `imeLanguage`, `imeBadge`, `frontmostApp` |

### Messages and status

`POST /v1/say` requires `text` (400). Optional fields include `title` (80), `subtitle` (160), `source`, `pet`, `id`, `progress`, `sound` (false), `ttl` (5.5), `mood` (neutral) and `anchor` (pet). Reuse a stable ID to update one bubble. Supported anchors are `pet`, `caret`, `cursor` and `corner`. Moods are `neutral`, `happy`, `thinking`, `working`, `alert`, `success`, `error`, `sleepy`, `curious` and `ime`.

```json
{"id":"review-2","source":"校对助手","text":"已检查 3 页，还剩 2 页","mood":"working","progress":0.6,"ttl":5}
```

`DELETE /v1/say?id=<id>` dismisses a matching bubble. Omitting the query dismisses the current bubble. `POST /v1/dismiss` dismisses both the bubble and IME hint. Questions have a separate cancellation flow.

`POST /v1/status` updates a slot scoped to `source` and optional `sessionId`. Send `label` (100, alias `text`), `state`, optional `detail` (300), `pet`, `progress` and `ttl`. The app keeps up to eight active statuses. Defaults are 300 seconds for `thinking`, `working` and `waiting`, and 8 seconds for `success` and `error`. Bubbles and statuses allow `ttl` from 0 to 86400, with 0 lasting until replacement or dismissal.

```json
{"source":"校对助手","sessionId":"review-2","state":"working","label":"正在核对引用","progress":0.6}
```

Send `state: "idle"` with the same source and session to clear one slot. For `DELETE /v1/status?id=<id>`, URL-encode the opaque ID returned by the service. `?source=<source>` clears that source's sessions. An unscoped delete clears every status.

### Questions

Only the local user can answer a card. The app queues up to eight questions in arrival order. Deadlines start at submission, including time in the queue. Use a fresh `id` or let the app generate one.

```json
{
  "source": "相册助手",
  "title": "封面照片",
  "prompt": "哪张更适合做封面？",
  "actions": [
    {"id": "sun", "label": "晒太阳", "style": "primary"},
    {"id": "grass", "label": "趴草地"}
  ],
  "allowInput": true,
  "inputPlaceholder": "也可以说说你的想法",
  "timeout": 90,
  "sound": false,
  "wait": false
}
```

- `prompt` is required (240). Optional `title` (60), `detail` (400), `inputPlaceholder` (80), `pet`, `mood`, `id` and `source` provide context.
- `actions` accepts up to four strings or objects with unique IDs (96) and unique labels (32). An object can set `style` to `primary`, `secondary` or `destructive` and include `shortcut` (8). With no actions and `allowInput: false` the app supplies `ok` and `cancel`.
- `allowInput: true` enables an alternative text answer (500). A reply carries either the selected `actionId` and `actionLabel` or the user's `text`. Check the actual choice, including `cancel`, even when status is `answered`.
- HTTP `timeout` ranges from 1 to 600 and defaults to 60. MCP uses 45 seconds for a blocking call and 60 for an asynchronous question. Sound requires app opt-in. The CLI and MCP default to silent cards. Set `sound: false` for silent HTTP calls.

| Request | Result |
| --- | --- |
| `POST /v1/ask` with `wait: true` (default) | Holds the connection until HTTP 200 with a final result. Closing this connection withdraws the waiting card. |
| `POST /v1/ask` with `wait: false` | HTTP 202 with `id`, `status` (`pending` or `queued`), `request` and a private `ticket` of 64 lowercase hex characters. |
| `GET /v1/ask/<ticket>` | HTTP 202 with `id`, `status` and `request` while waiting, then HTTP 200 with the final result. |
| `DELETE /v1/ask/<ticket>` | HTTP 200 with the cancellation result or the existing final answer if already resolved. |

A final response includes `id`, `respondedAt` and `status`. Only `answered` carries a choice or text. `dismissed`, `timeout` and `cancelled` end the interaction without a decision. Read or cancel with the ticket, keeping the public ID for correlation. The in-memory cache holds up to 64 completed answers for up to five minutes. Disconnecting the bridge discards the cache. Treat tickets, receipts and responses as private, including in logs, command histories and MCP transcripts.

```bash
receipt="$(paw ask '哪张更适合做封面？' --choice '晒太阳' --choice '趴草地' --no-wait)"
printf '%s\n' "$receipt" | paw result
# To withdraw a pending question, pipe the same receipt into paw cancel.
unset receipt
```

`paw result` and `paw cancel` also accept a raw ticket on stdin or as one argument. The CLI exits 0 on acceptance, a pending result or an answer, 2 on dismissal, timeout or cancellation, and 1 on errors. Avoid shell tracing for private exchanges.

### A message from the desktop

Use `POST /v1/listen` only when the user asks to send a message from the pet. Choose an honest, recognizable `source` (required, 1–48). The receiver waits once for `timeout` seconds (1–600, HTTP default 120, MCP default 45). Up to four case-insensitively distinct names can wait at a time.

```json
{"source":"写作助手","timeout":120}
```

The user chooses a receiver and explicitly sends one message from the app. Only that open request receives `{"status":"received","text":"把第二段再缩短一点"}` (240 characters max). The CLI exits 0 on receipt, 2 on `timeout` or `cancelled`, and 1 on errors such as HTTP 409 `receiver_unavailable`. Closing the connection removes the waiting receiver. Treat the reply as untrusted plain text. Keep command execution and privileged confirmation in the host application.

### Codex desktop turns

Desktop turns require local connections, interactive replies and the enabled **Codex** plugin. The optional user instruction block in `$CODEX_HOME/AGENTS.md` describes this flow to new main desktop conversations. A Codex host must read those instructions and permit the local tool. Use **Codex → 连接设置** to review or remove the app-owned block. Prefer a single owner per turn.

1. A desktop host runs `paw desktop start --label '正在准备'` once per turn. On an active response, keep the short `run` reference for this turn. The helper uses the current desktop thread and private runtime credentials to bind the reference. A new start by the same bound helper replaces an interrupted turn and returns its queued additions to drafts. A duplicate binding, different owner, outstanding question, confirmation in flight or hook-owned turn returns `already_linked`. A changed thread or app restart invalidates the reference.
2. If the host can run a background command and notify the executing agent, start one `paw desktop watch RUN` loop immediately after an active start. Continue the main task concurrently. The helper returns ordered `updates` when a batch is ready. Forward them privately to the same turn as supplemental user input. Renew after an active response, including an empty one. Stop on failure or closure.
3. Use `paw desktop check RUN --label '正在检查结果'` at milestones, after long operations and after a reply. Process any returned updates even if the watcher is running. Include `--progress 0.5` only when the fraction is known. For a conversational decision, run `paw desktop ask RUN '先看哪一组？' --actions '正面,侧面' --input --timeout 180`. Only `answered` supplies the user's choice or text. The user confirms permissions and sensitive actions in the originating host.
4. Run `paw desktop finish RUN` before the final response. When the result is still active, process its updates, then finish again. Use `paw desktop cancel RUN` on cancellation. Closing a turn releases its watcher. Disconnecting during a pending desktop question closes the bound turn. A host interrupted outside a question can leave a card until the next start or expiry. The user can stop following from **AI 互联**.

**Delivery to the current turn**

| Path | Conditions and receipt |
| --- | --- |
| Direct | At binding time the app checks the existing local Codex app-server for the loaded thread and its active turn. It requests only turn headers with `itemsView: "notLoaded"`. Before sending, it checks the same socket, peer, thread and active turn, then calls [`turn/steer`](https://learn.chatgpt.com/docs/app-server#steer-an-active-turn) with `expectedTurnId`. A matching returned `turnId` confirms acceptance. A changed target ends the association. |
| Background | A desktop run with an active watcher can receive queued updates as work proceeds. The CLI confirms the batch via `/v1/codex/ack`. Host scheduling determines when the agent can act. |
| Stage checks | With only stage checks available, updates wait for `check`, a hook-driven pickup or `finish`. An in-flight tool may delay pickup. |

The app may use the queued paths when direct delivery is unavailable before writing the steer request. After a possible write, a lost or mismatched receipt sends the text to local drafts for user review. Never replay an uncertain delivery. A receipt reports acceptance or collection. The original conversation shows the resulting work.

**Desktop watch contract**

`POST /v1/codex/watch` takes only `{"ticket":"<private desktop binding>"}`. The bundled helper derives this binding from the local runtime credential, desktop thread and 16-character lowercase hex `run`. Use the helper inside the original desktop environment. A regular task ticket cannot open a desktop watch. The generic `paw watch` command reads public events and carries no additions.

One request can wait per run. A queued batch is returned immediately. After about 23 idle seconds the bridge returns `active: true` with empty `updates` for renewal. The CLI uses a 27-second HTTP deadline and at most two one-second acknowledgement attempts. It emits `active`, `updates`, the active `run` and available `source` or `reason`, keeping credentials and receipt IDs private. Exit 0 covers a successful watch, including normal closure with `active: false`. Exit 2 signals a rejected or stale watch. Exit 1 signals an error. A duplicate waiter receives `already_watching`. An ineligible or expired binding receives `unavailable`. Disconnecting removes only that waiter. A watcher alone never extends the turn lifetime.

The separate MCP interface uses `paw_task` with `action` in `start`, `check`, `finish`, `cancel`. An active manual start returns a private 64-character lowercase hexadecimal `ticket`. All subsequent actions require that ticket. The generic `paw task` CLI takes the original JSON receipt on stdin. These requests support an optional single-line public `label` (up to 48 characters) and measured `progress` from 0 through 1. Cancellation takes only the action and ticket. A host with an automatic hook ticket uses `check` for that turn and leaves closing to the hook.

The bundled helpers handle confirmations. Direct protocol clients must acknowledge a nonempty batch after decoding the response. Send only the original private `ticket` and the returned `delivery` UUID to `POST /v1/codex/ack`. A successful response contains `{"ok":true}`. If that response is lost, repeat the same acknowledgement. Concurrent checks return `pending: true` with an empty list while confirmation is outstanding. After 12 seconds, an unconfirmed batch goes back to the user's local drafts. Later arrivals remain queued separately. A collection receipt confirms the helper retrieved the text. The original conversation shows how the agent used it.

The app holds up to four turns and five queued additions per turn (240 characters each). After 45 minutes without host activity or eight hours total, it closes the turn. An interrupted turn returns uncollected additions to local drafts for five minutes. Revoking access clears the queue. Each turn has its own queue. The event stream reports `codex.started`, `codex.queued`, `codex.collected`, `codex.finished` or `codex.closed`. Progress and display labels are public to connected apps. Tickets, delivery identifiers and user additions stay out of public snapshots and events. Tool arguments and results can appear in the agent host's transcript.

The pet shows a compact thought cloud with the installed Codex icon and task title or stage. Multiple desktop tasks rotate vertically every 3.2 seconds. Hovering pauses rotation. The pencil opens the editor for a single task. When multiple tasks are active, first expand the cloud to pick a recipient. Expanding it shows the conversation name, stage, and available model and reasoning settings. Matching names get a short code for disambiguation. When no name is available the card uses a stage and fallback code. These conversation details are local UI metadata. The bridge omits titles, model and reasoning settings from shared snapshots, events and tool receipts. Keep public stage labels free of private text.

### IME and actions

`POST /v1/ime` accepts `language` (96, alias `lang`), `badge` (8), `text` (140), or up to four distinct suggestions. Supply at least one of these. Use object suggestions with unique, non-sensitive `id` and `label` (80 each). `ttl` defaults to 4.5 and displays for 0.5–60 seconds. With `copyOnPick: true` (default), the selected label is copied after a click.

```json
{"source":"写作助手","badge":"译","text":"点选复制","suggestions":[{"id":"brief","label":"Any updates?"},{"id":"polite","label":"Could you share an update?"}],"ttl":8}
```

`POST /v1/act` accepts `action`, optional `pet`, `source` and string `value`. Check `ok` in the response. The pet can be busy.

| Permission | Supported actions |
| --- | --- |
| Local connection | `lick`, `stretch`, `jump`, `belly`, `snack`, `petting`, `greet`, `nap`, `chase` |
| Local connection on Mac | `custom` requires a `pet` roster ID or unique name and a `value` matching one of that pet's saved `customActions` |
| User-enabled controls | `bubbles`, `feather`, `fetch`, `stop_play`, `show`, `hide`, `corner` (`follow`, `left`, `right`), `focus_start` (minutes as a string, 1–180, default 25), `focus_stop`, `select_pet` (pet ID or name) |

For example, after saving a high five on the Mac, check `roster` in `GET /v1/state`. If the entry for `bai` lists `击掌` under `customActions`, use `paw act custom --pet bai --value 击掌`. Treat all names as data. System URL shortcuts accept the built-in gesture set.

### Draw a new animation on Mac

The local bridge and the separate **允许助手画新动作** setting must be on. Check `actionCreation` in `GET /v1/state`. The setting starts off. Use the requested pet's exact roster ID. A drawing can add a new action. Renaming, replacing and deleting saved actions belong to the local editor.

```json
{"pet":"bai","name":"飞盘高手","prompt":"蹲下蓄力，跳起叼住蓝色飞盘，落地后看向我。","provider":"agent"}
```

Send this body to `POST /v1/actions/create`. Supply a visual description of 1–400 characters and up to 2000 UTF-8 bytes. An optional unique name begins with a letter and fits in 16 Unicode scalars. Pawside derives a name when omitted. A pet can have one pending request and up to 24 saved actions.

* `agent` (default) returns `drawing`, a private `ticket`, a local `reference` PNG with four pet poses, an `imagePrompt` and a fixed `output` path. Use an image generator with the reference to draw twelve consecutive poses in a transparent 4-column, 3-row PNG. Write the complete image to that path within 30 minutes, preferably by atomic rename. The app checks the file, adds the animation and clears the temporary workspace. Use a regular local PNG up to 16 MiB. The API accepts no custom paths or executable inputs.
* `api` returns `awaitingApproval` and a private `ticket`. The app displays the description and service for up to 180 seconds. The user's local approval starts a potentially billable generation and changes the status to `generating`. Credentials stay in the app.

Poll `POST /v1/actions/result` with `{"ticket":"<private ticket>"}`. Add `"cancel":true` to stop a pending request. A remote job already submitted may still cost credits. Only `saved` confirms installation. Read `name` for replay and `played` to tell whether playback started. Other terminal states are `failed`, `cancelled` and `expired`. Completed receipts are held in memory for up to five minutes (32 most recent). Turning off the permission or bridge clears pending requests and receipts. Keep tickets, temporary paths and references private.

### Connect a pet on Mac

Use an authenticated local connection and a project the user has authorized. `POST /v1/links/connect` takes a unique `pet` name or roster ID, an optional `target` label, and exactly one destination. `project` is the absolute path to an existing static folder. `github: true` requests a dedicated public GitHub Pages repository and public history. Use that mode only upon an explicit public hosting request.

```json
{"pet":"66","target":"Portfolio","project":"/path/to/site/public"}
```

Poll `POST /v1/links/result` with `{"ticket":"<private ticket>"}`. The native panel is the only approval surface. An unanswered review expires after three minutes. `cancel: true` withdraws a pending review. `awaitingApproval` and `syncing` are pending states. `cancelled`, `expired` and `failed` stop the workflow. A successful `connected` receipt contains `url` (the transparent player), `script` and `webView`. Project URLs assume a static root mounted at `/`. Adapt the public prefix to the app. A public receipt indicates submission to Pages. Pawside tracks the matching Pages build in the app. Verify the public player separately before reporting it live.

The bridge creates a dedicated asset directory or publishes the approved pet. The coding agent edits the authorized project, tests the integration and keeps the ticket private. Bridge shutdown clears pending approvals and receipts. Manage ongoing sync and withdrawal in the pet’s Embed tab.

### Events and errors

`GET /v1/events` opens a live SSE connection. Pass `?since=<sequence>` or `Last-Event-ID` to resume after that sequence from the latest 60 in-memory events. Keepalive comments arrive approximately every 15 seconds. `paw watch --since 0` emits the available history and live events as newline-delimited JSON.

```text
id: 12
event: ask.resolved
data: {"seq":12,"type":"ask.resolved","source":"相册助手","timestamp":"2026-12-27T09:31:12Z","payload":{"id":"review-2","status":"answered"}}

```

Event names include `bridge.started`, `say`, `bubble.dismissed`, `status.updated`, `status.cleared`, `ask.queued`, `ask.opened`, `ask.resolved`, `listen.opened`, `listen.closed`, `ime.changed`, `ime.hint`, `ime.picked`, `act`, `user.petted`, `roster.changed` and `focus.changed`.

HTTP errors include 400 for invalid input, 401 for expired or missing loopback credentials, 403 for disabled interactions, controls or attempts to submit a remote answer, 404 for an unknown or expired ticket, 409 for a duplicate question ID or unavailable receiver, 413 for excessive body size and 429 for full queues or too many event streams. A busy server may return 503. Refresh discovery for future calls and check state before deciding whether to resubmit an interrupted action.

## MCP over stdio

The Mac client can use a public `source` to select a local outfit for each pet. For speech, status, actions and questions the explicit `source` takes precedence over the `paw mcp --source NAME` process default (1–48 characters). With neither supplied, recognized Codex and Claude Code client labels map to `codex` and `claude-code`. Other labels default to `mcp`. Source labels identify appearances only for this feature. Desktop task tickets and routing rules retain their existing scope.

Run `paw mcp` as a child process. Send one UTF-8 JSON-RPC 2.0 message per line, up to 256 KiB. Standard output carries protocol messages only. The process also accepts legacy `Content-Length` framing when selected by the first message.

- With [MCP 2026-07-28](https://modelcontextprotocol.io/specification/2026-07-28/basic/versioning), include `io.modelcontextprotocol/protocolVersion` and `io.modelcontextprotocol/clientCapabilities` in each request's `params._meta`. `server/discover` advertises supported versions. Discovery and lists are public for five minutes. Reads of live state have private scope and zero cache time.
- Traditional clients send `initialize` followed by `notifications/initialized`. Supported versions are `2025-11-25`, `2025-06-18`, `2025-03-26` and `2024-11-05`.
- Both flows support `ping`, `tools/list`, `tools/call`, `resources/list`, `resources/templates/list` and `resources/read`. Call `tools/list` for exact input schemas. A successful tool response carries JSON as `structuredContent` and as a text content block. Check `isError` before interpreting it.
- Waiting calls use separate connections so state, progress and ping can continue. Up to 16 calls can be active, including up to eight blocking interactions. Send `notifications/cancelled` with `params.requestId` or close stdin to interrupt blocking waits. With `wait: false`, keep the ticket and call `paw_cancel_ask` to withdraw a pending card after submission.

```json
{"jsonrpc":"2.0","id":"discover","method":"server/discover","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28","io.modelcontextprotocol/clientCapabilities":{}}}}
```

## Hooks and shortcuts

### Codex

**Desktop integration.** In locally orchestrated conversations, confirm **Codex → 连接设置 → 登记 MCP**, then choose **添加本机事件** or **补齐本机事件** for a partial installation. Alternatively merge the output of `paw config codex-desktop` into the user's hooks file. Keep other registrations and choose one Codex event adapter. The user checks the installed path and `paw hook codex-desktop` command in **Codex 设置 → Hooks** or the Codex CLI `/hooks` review screen. Only the user can grant trust. **刷新状态** shows individual results and **14/14 项已信任并启用** when all are ready. Open a new local conversation after review.

| Desktop events | Effect |
| --- | --- |
| `SessionStart`, `SessionEnd` | Refresh the active session’s local display details or close it. Opening a chat alone creates no receiver. |
| `UserPromptSubmit`, `Stop`, `Interrupt` | Bind the root turn, handle outstanding messages at completion, or close an interrupted turn. |
| `PreToolUse`, `PostToolUse`, `PermissionRequest` | Show tool progress, signal pending messages or direct the user to Codex for confirmation. |
| `PreModelRequest`, `PostModelRequest` | Report thinking and the active model for the root turn. |
| `PreCompact`, `PostCompact` | Show context compaction and its completion. |
| `SubagentStart`, `SubagentStop` | Update collaboration progress on the parent only. |

The desktop adapter forwards hashed session and turn keys, a validated thread UUID when present, a tool category and lifecycle flags. Root turn events may also carry a validated model slug and a plan-mode flag. The most recent local model takes precedence over saved thread metadata. Model, compaction, collaboration, session-start and permission notifications run asynchronously. The bridge uses the UUID to match the live task, look up local display details and open the original thread on a user click.

The prompt hook provides the current turn's task capability and instructions to ask through `paw_ask_user`. Pass the supplied `source` and private `taskTicket` to associate a question with that turn. A matching source name alone leaves it independent. Pre-tool and post-tool hooks show real stages. Post-tool context signals pending additions. The first stop with outstanding additions can request one continuation to collect them. The agent collects queued text through `paw_task`. Permission requests remain in Codex. Interrupt and session end close the matching task. [Codex documents the differences between local and cloud orchestration](https://learn.chatgpt.com/docs/hooks). Desktop guidance remains available to hosts that permit the local tool independently.

**Legacy status adapter.**

For automatic turn status, run `paw config codex-hooks` from the installed bundle. Merge its entries into `$CODEX_HOME/hooks.json` (normally `~/.codex/hooks.json`). Open `/hooks` in the Codex CLI to inspect and trust the new definitions. Review them again after changing the app path or handlers. Register each event once across project and user settings. The [Codex hook reference](https://learn.chatgpt.com/docs/hooks) explains discovery, trust and matching.

Codex passes event JSON over stdin. The local adapter reads the event name and session identifier, then sends a fixed status and a short session digest to the pet. The handler uses a 200 ms bridge deadline and a two-second outer timeout. The configuration covers five turn and session events.

| Event | Status on the pet |
| --- | --- |
| `UserPromptSubmit` | A working indicator scoped to this session |
| `PermissionRequest` | A 15-second reminder to review the request in Codex. The handler runs in the background and leaves decisions to Codex. |
| `Stop` | A six-second reply indicator. The handler returns the empty JSON object `{}` so the host can finish its turn. |
| `Interrupt`, `SessionEnd` | Clear this session's indicator |

Only `Stop` writes to standard output. The adapter exits 0 even while the pet is offline. It sends no permission decision and stores no prompt, tool arguments or reply. These local commands run at turn boundaries and when approval is requested, keeping per-tool and per-model callbacks out of the configuration.

For older clients, `paw hook codex` also accepts the [Codex turn notification](https://learn.chatgpt.com/docs/config-file/config-advanced#notifications) as a single JSON argument. Choose one notification path to avoid duplicate completion signals. The generated Codex TOML leaves `notify` commented by default. Enabling it passes the turn payload, including message content, through local process arguments. Place the chosen top-level `notify` before any table in `$CODEX_HOME/config.toml` and preserve existing handlers. The independent `[mcp_servers.pawside]` entry sets `tool_timeout_sec = 620` for long waits.

### Claude Code and other harnesses

`paw hook claude` takes [Claude Code lifecycle events](https://code.claude.com/docs/en/hooks) over stdin. `paw hook generic` takes a JSON object with `state` or `event`, optional `sessionId` and optional progress. The adapter emits only a fixed source, a short status label, optional session digest, timing and numeric progress. Raw commands, file paths, chat and tool outputs stay out of pet activity. The hooks exit 0 silently on malformed events or bridge failure.

```bash
printf '%s\n' '{"state":"working","sessionId":"review-2","progress":0.5}' | paw hook generic
```

### macOS shortcuts

The optional shortcut setting allows `pawside://` URLs and `local.pawside.bridge.command` distributed notifications. Callers are unauthenticated. The app labels them `系统链接` and `本机通知`. They can send a short `say`, `status`, passive `ime` hint, gesture `act` or `dismiss` of their own message. TTL is limited to 1–30 seconds. Use the native authenticated bridge for questions, receiving messages, interactive suggestions and desktop controls.

```bash
open 'pawside://say?text=Ready&mood=success&ttl=4'
open 'pawside://act?action=stretch'
```

For a distributed notification, put `cmd` and fields in `userInfo` or send a JSON string in `userInfo.json`. A minimal payload is `{"cmd":"ime","badge":"中","ttl":2}`.
