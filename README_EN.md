<a href="https://codephage2020.github.io/Pawside/"><img src=".github/images/pawside.jpg" width="100%" alt="Pawside — Bring your pet to your desktop and pair them with your AI agents."></a>

# Pawside (爪爪)

> **Your desktop pet × AI Agent companion** — Turn photos of your own cat or dog into a 48-frame native desktop companion that follows your work, plays fetch, relays progress & prompts from Codex, Claude Code, and MCP agents, and exports into your websites or apps.

<p align="center">
  <a href="README.md">简体中文</a>
  · <strong>English</strong>
  · <a href="https://codephage2020.github.io/Pawside/">Live Demo</a>
  · <a href="#try-the-built-in-companions">Download Previews</a>
  · <a href="https://github.com/codephage2020/Pawside/releases">Releases</a>
  · <a href="LICENSE">License</a>
</p>

## See It in Action

| Pet Cursor for Codex Computer Use | Per-Agent Outfits | Paint New Actions with One Prompt |
| :---: | :---: | :---: |
| <img src=".github/images/demo-codex-pointer.gif" alt="Pet following Codex Computer Use cursor on macOS" width="280"> | <img src=".github/images/demo-agent-looks.gif" alt="Pet automatically switching outfits per AI agent" width="280"> | <img src=".github/images/demo-ai-action.gif" alt="Custom AI-generated pet action playback" width="280"> |
| [Codex Pet Cursor](integrations/README.md#让宠物跟随-codex-指针) | [Agent Outfits](integrations/README.md#给同一只宠物设置不同的-agent-穿搭) | [AI Actions & Web Embed](integrations/portable/README.md) |

## Why Pawside

- **Native & Lightweight (No Electron)** — Built natively in **SwiftUI + AppKit** on macOS (Apple Silicon, macOS 14+, up to 120 Hz follow, throttles to 30 Hz idle / 12 Hz sleep) and **Win32 + WebView2 + Go** on Windows 10/11 x64, sharing C++17 fetch physics (`work/Fetch.cpp`) and voice DSP (`voice/Voice.cpp`).
- **Embodied AI Agent Companion (Free & Local-First)** — Local HTTP/Unix-socket bridge, `paw` CLI, and native stdio **MCP server** (`paw mcp`). Connect **Codex**, **Claude Code**, or any MCP agent to show multi-task thought bubbles, answer choice prompts, steer active turns, switch outfits per agent, or follow Codex Computer Use cursors. Local connection is **opt-in and off by default**.
- **Bring Your Own Pet from Photos (macOS Preview 3+)** — Drop 1–4 photos of your cat or dog (EXIF & GPS stripped locally) and generate a 48-frame desktop companion using your own image API key (APIMart / OpenAI `/images/edits` compatible) or a local **Codex / Claude Code** workspace.
- **Custom Actions, Stickers & Web/WebView Embed** — Compose custom frame sequences, generate new 12-frame motions from a prompt, export animated GIF/JPG stickers, or export a standalone `paw.js` bundle with [WebMCP](integrations/portable/README.md) support for websites and apps.
- **Bilingual Ready** — Switch between **中文 / English / System** in macOS `Settings → Desktop`, or launch with `PAW_LANG=en`.

## Try the Built-in Companions

The [interactive web demo](https://codephage2020.github.io/Pawside/#meadow) and preview installers include three built-in companions (**Bai** the Samoyed, **66** the Bengal, and **Fantuan** the Siamese) with 48/60-frame artwork, outfits, toys (`Option + P` on macOS / `Alt + P` on Windows), focus timer, and local AI bridge.

| Preview | Requirements | Download |
| --- | --- | --- |
| macOS Preview 3 | Apple Silicon, macOS 14+ | [DMG](https://github.com/codephage2020/Pawside/releases/download/v1.0.0-preview.3/Pawside-macOS-arm64.dmg) · [Install & Verify](macOS/README.md#安装与使用) |
| Windows Preview 4 | Windows 10/11 x64, WebView2 | [Installer](https://github.com/codephage2020/Pawside/releases/download/windows-v1.0.0-preview.4/Pawside-Windows-x64-Setup.exe) · [Portable ZIP](https://github.com/codephage2020/Pawside/releases/download/windows-v1.0.0-preview.4/Pawside-Windows-x64-Portable.zip) · [Install & Verify](windows/README.md#安装与校验) |

> **Note:** Preview binaries are currently ad-hoc signed / unsigned (not yet Apple-notarized or Authenticode-signed). Verify the downloaded files against `SHA256SUMS` before running. macOS Preview 3 includes photo-to-pet, AI action painting, Agent outfits, Codex pet cursor, bilingual UI, and Web/WebView export out of the box.

<details>
<summary>Preview the Windows console meadow (Day / Night)</summary>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset=".github/images/meadow-night.jpg">
  <img src=".github/images/meadow-day.jpg" alt="Built-in companions Bai, 66, and Fantuan resting on the meadow" width="100%">
</picture>
</details>

## Build from Source

### macOS (Apple Silicon, macOS 14+)

Requires Xcode Command Line Tools (`swiftc`, `clang++`) and Python 3.9+:

```bash
# Build, sign (ad-hoc), verify bundle & run headless self-checks
bash macOS/package.sh

# Or run the full local verification suite (any Apple Silicon Mac)
bash scripts/ci-macos.sh
```

To build only the standalone `paw` CLI / MCP server via SwiftPM:

```bash
swift build --product paw
```

### Windows (x64)

See the [Windows Build Guide](windows/README.md) (`bash scripts/ci-windows.sh` on Windows x64, or `bash windows/build/package-glass.sh` for cross-compilation on macOS with Zig, NSIS, and Go).

## Repository Map

| Area | Entry Points |
| --- | --- |
| macOS App (SwiftUI + AppKit) | [macOS/README.md](macOS/README.md) · [macOS/Sources/](macOS/Sources/) · [macOS/package.sh](macOS/package.sh) |
| Windows App (Win32 + WebView2 + Go) | [windows/README.md](windows/README.md) · [windows/src/](windows/src/) · [windows/bridge/](windows/bridge/) |
| Local AI Bridge, CLI & MCP | [tools/paw-cli/main.swift](tools/paw-cli/main.swift) · [integrations/PROTOCOL.md](integrations/PROTOCOL.md) · [integrations/README.md](integrations/README.md) |
| Web / WebView Portable Embed | [integrations/portable/README.md](integrations/portable/README.md) · [integrations/portable/paw.js](integrations/portable/paw.js) |
| Shared C++ Physics & Voice DSP | [work/Fetch.cpp](work/Fetch.cpp) · [voice/Voice.cpp](voice/Voice.cpp) |
| Declarative Plugins | [plugin/README.md](plugin/README.md) · [plugin/pawkit.py](plugin/pawkit.py) · [plugin/schema.json](plugin/schema.json) |
| Tests & CI | [tests/](tests/) · [scripts/](scripts/) · [macOS CI](.github/workflows/mac-mini.yml) · [Windows CI](.github/workflows/windows.yml) |

## Feedback & License

- Bug reports and ideas are welcome in [Issues](https://github.com/codephage2020/Pawside/issues) (PRs are currently limited to repository collaborators).
- **Dual License**: Source code, scripts, tests, and documentation are licensed under the **MIT License**. Original character artwork, backgrounds, pre-rendered outfits, voice recordings, and brand assets are **All Rights Reserved** (permitted for personal, non-commercial use with this software). See [LICENSE](LICENSE) for details.
