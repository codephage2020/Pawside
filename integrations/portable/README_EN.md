[Home](../../README_EN.md) · [中文版](README.md) · [AI Integrations](../README_EN.md)

# Embed Your Pawside Pet in Websites & Apps

Export any built-in or photo-generated pet as a standalone JavaScript bundle (`paw.js`) that runs in any website or transparent WebView — no Pawside desktop install required for visitors.

An export includes the pet's name, 48 or 60 base poses, AI-painted 12-frame action sheets, and saved custom actions. Reference photos, voice clips, outfits, tasks, and local credentials never leave your Mac.

## Quick Start for Websites

Open a pet's profile in **My Pets → Embed → Export Embed Pack…**, copy `paw.js` next to your HTML page, and add one tag:

```html
<script src="./paw.js" defer></script>
```

Or mount into a specific container with custom size (48–320 CSS px, default 128):

```html
<div id="buddy"></div>
<script src="./paw.js" data-target="buddy" data-size="160"></script>
<button id="done">Done</button>
<script>
  document.querySelector("#done").onclick = () => PawPet.act("jump", "Done!");
</script>
```

For sites with Content Security Policy (CSP), allow your own script origin and `data:` images.

## Fixed Embed Links & Auto-Sync

From **My Pets → Embed**, you can also create a **fixed embed link** for a local web project directory (with live hot-reload sync as you add actions or rename the pet) or optionally publish via GitHub Pages, with one-click pause, revoke, and public revocation verification. Connected CLI/MCP agents can request link setup with your explicit confirmation.

## JavaScript API

| Method / Property | Description |
| --- | --- |
| `PawPet.ready` | Promise that resolves once sprites are decoded and mounted |
| `PawPet.act("greet", "Hello!")` | Play a built-in or custom action with an optional speech bubble |
| `PawPet.say("Welcome back!")` | Show a speech bubble |
| `PawPet.play({ steps: [...] })` | Run a multi-step choreography (1–12 steps; supports `action`, `text`, `duration`, `to`) |
| `PawPet.moveTo("left")` | Walk to `"left"`, `"center"`, or `"right"` |
| `PawPet.pointAt(el)` | Have the pet point at a DOM element (`pointAt({x, y}, "paw")` for paw cursor) |
| `PawPet.clearPointer()` | Dismiss the pointer overlay immediately |
| `PawPet.stop()` | Stop current action, clear bubble, return to idle |
| `PawPet.destroy()` | Disconnect browser AI and remove the pet |
| `PawPet.labels` / `PawPet.customActions` | Inspect built-in and custom action names |

```js
await PawPet.ready;
await PawPet.play({
  steps: [
    { action: "greet", text: "Welcome back!" },
    { action: "run", to: "center" },
    { action: "type", text: "Organizing notes...", duration: 2200 },
    { action: "jump", text: "All set!" }
  ]
});
```

## AI Control & WebMCP Pet Pointer

- **App-owned AI**: Read `PawPet.tool` (`name`, `description`, `inputSchema`) and `PawPet.pointerTool` to wire tool calls directly into `PawPet.play(args)` and `PawPet.pointAt(...)`. Keep API keys server-side and treat model output as JSON data only.
- **Browser Assistants ([WebMCP](https://developer.chrome.com/docs/ai/webmcp/imperative-api))**: Call `await PawPet.connectAI()` after user consent to register `play_pet`, or pass named pointer targets to also register `point_pet`:

```js
await PawPet.connectAI({
  pointer: "pet", // or "paw"
  targets: { Done: document.querySelector("#done") }
});
```

Call `PawPet.disconnectAI()` to revoke registration.

## Apps & Transparent WebViews

Bundle `pet.html` and `paw.js` in the same app resource directory and load `pet.html` in a transparent WebView (for `WKWebView`, restrict read access to that resource directory):

```swift
let steps = [["action": "greet", "text": "Welcome back!"], ["action": "jump"]]
let completed = try await webView.callAsyncJavaScript(
    "return await window.PawPet.play({steps})",
    arguments: ["steps": steps], in: nil, contentWorld: .page
)
```

## Custom Action JSON Format

Up to 24 custom actions per pet (1–60 beats, total duration 0.4–10 s; `frame` is 1-indexed, `ms` in `50...3000`, optional `mirror: true`):

```json
{"name":"High Five","beats":[{"frame":1,"ms":150},{"frame":3,"ms":150},{"frame":4,"ms":450},{"frame":3,"ms":150},{"frame":1,"ms":200}]}
```
