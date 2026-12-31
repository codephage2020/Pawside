[Home](../README.md) · [简体中文](README_ZH.md) · [Protocol Spec](PROTOCOL.md) · [Agent Skill](SKILL.md)

# Connect Pawside to AI Agents (macOS)

Pawside includes a free, local-first HTTP/Unix-socket bridge, `paw` CLI, and native stdio **MCP server** (`paw mcp`) so your desktop pet can relay progress, ask choices, take follow-up instructions, switch outfits per agent, and follow Codex Computer Use pointers.

**Local connection is off by default.**

## 1. Per-Agent Outfits

In **Wardrobe → Select Pet → Agent Outfits**, assign distinct outfits to **Codex**, **Claude Code**, or any custom agent `source` name (e.g. `paw mcp --source Writer`). When that agent sends progress, bubbles, questions, or actions, your pet automatically changes into its outfit and returns to daily wear afterward. Parallel Codex desktop tasks and Computer Use pointers support up to 8 independent slots.

## 2. Codex Pet Cursor

Turn the Codex [Computer Use](https://learn.chatgpt.com/docs/computer-use) pointer into your pet or a paw cursor (macOS, off by default):

1. Install the official **Codex** plugin (`Pawside Lab`) under **Settings → Plugins → Discover → Development**.
2. Open **Installed → Codex → Pet Cursor**, choose **Pet** or **Paw Cursor**, test moving/clicking/dragging on the meadow preview, and save.
3. Granting macOS **Accessibility** reduces follow latency. Clicking **Enable Precise Actions…** and allowing **Input Monitoring** lets your pet tap on clicks, hold during drags, and release on drop.

Clicks pass straight through the pet to the real target. Screen pixels, keystrokes, and your personal cursor are never read.

## 3. Everyday Codex Desktop Tasks

1. Open **AI Hub** (**⇧⌘A**), enable **Local Connection**, and ensure **Questions & Messages** is on.
2. Open **Settings → Plugins → Installed → Codex → Connection Setup → Add Session Guidance**. Review both paths and confirm to append a marked section to `~/.codex/AGENTS.md` (preserving existing content).
3. Start a **new Codex desktop session**. A thought bubble appears beside your pet's ear showing task progress (rotating every 3.2 s across up to 4 concurrent tasks; hover to pause).
4. Click the bubble to inspect tasks or jump back to the thread, answer choices inline, or click the pencil icon to send a follow-up (up to 240 chars, 5 queued per turn). Unconfirmed messages are preserved as drafts for 5 minutes.

For locally orchestrated [Codex Hooks](https://learn.chatgpt.com/docs/hooks) sessions, click **Register MCP** and **Add Local Events** (14 hooks in `$CODEX_HOME/hooks.json`), then trust them in Codex Settings (`/hooks`).

## 4. Connect Claude Code & Other MCP Clients

- **Claude Code**: In **AI Hub → Connect Apps**, click **Add to Claude Code**, or copy the auto-progress hooks JSON into `~/.claude/settings.json`.
- **Any stdio MCP Client**: Copy the JSON snippet under **Other MCP** (launches `/Applications/爪爪.app/Contents/MacOS/paw mcp`).
- **Let Agents Paint Actions**: Enable **Allow Agents to Paint New Actions** under **AI Hub → Interaction & Privacy**, then ask your connected agent to draw a named 12-frame action for an active pet. API-backed draws always ask for your explicit confirmation first.

## 5. Call from Your Own Scripts or Agents

```bash
PAW="/Applications/爪爪.app/Contents/MacOS/paw"
"$PAW" state
"$PAW" status set --source "BuildBot" --session ci --state working --text "Running tests" --progress 0.6
if "$PAW" ask "Deploy to staging?" --source "BuildBot" --actions "Yes,Wait" --input --timeout 90; then
    "$PAW" status set --source "BuildBot" --session ci --state success --text "Got it!"
else
    "$PAW" status set --source "BuildBot" --session ci --state idle
fi
```

One-shot message listening (`paw listen`), IME hints (`paw ime`), macOS Services (*Services → Send Selection with Pawside…*), and [Hammerspoon Lua integration](hammerspoon-paw.lua) are also included. See [PROTOCOL.md](PROTOCOL.md) for the complete schema.

## Privacy & Disconnect

- Only connect trusted local applications. Connections are scoped to the current macOS user account (`0700` directory + `0600` socket and `runtime.json`).
- Public task/bubble state is visible to connected local apps on the same user account; question bodies, choices, replies, and private tickets are isolated from shared events.
- Replies you send are forwarded to the selected assistant and may be processed by its cloud provider. Always confirm sensitive actions (auth, payments, deletion, external sends) in the original app.
- Toggling **Local Connection** off immediately terminates the bridge and clears in-memory tasks, replies, and drafts.
