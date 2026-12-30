<a href="https://codephage2020.github.io/Pawside/"><img src=".github/images/pawside.jpg" width="100%" alt="Pawside — Bring your pet to your desktop and pair them with your AI agents."></a>

# Pawside (爪爪)

**Bring your pet to your desktop.** Turn one photo into a companion that follows your pointer, types along with you and dozes off by your keyboard. Connect Codex or Claude Code to get progress updates from the same pet.

<p align="center">
  <a href="README.md">简体中文</a>
  · <strong>English</strong>
  · <a href="https://codephage2020.github.io/Pawside/">Live Demo</a>
  · <a href="#try-the-built-in-companions">Download Previews</a>
  · <a href="https://github.com/codephage2020/Pawside/releases">Releases</a>
  · <a href="LICENSE">License</a>
</p>

## Make a pet from photos on Mac

[Download Mac Preview 3](https://github.com/codephage2020/Pawside/releases/tag/v1.0.0-preview.3) and open the Pawside window.

1. Press **⌘N** or drag one to four photos of the same cat or dog into **My pets**.
2. Enter a name, check the species and confirm you have permission to use the photos. Use your image API or an agent with image generation tools to draw four groups of 12 poses.
3. Select a finished group to preview the animation. Once all 48 poses are ready, click **接回家** to bring your pet home.

[Build from source](#build-from-source) for the English creation screen, optional key storage and the option to preview the first 12 poses before generating the rest.

AI projects store copies of up to four photos in Documents, which may sync through iCloud. Your provider may process the photos in the cloud and charge for previews and final artwork. Preview 3 saves API keys locally. In a source build, keys stay in memory unless you choose to save them in a private, plain-text file. Reopening a project checks existing artwork before you resume. [Photo settings and privacy](macOS/README.md#照片桌宠源码版)

## Try the Built-in Companions

[Play with Bai, 66 and Fantuan in your browser](https://codephage2020.github.io/Pawside/#meadow) or install a preview to meet them on your desktop.

| Preview | Requirements | Download |
| --- | --- | --- |
| macOS Preview 3 | Apple Silicon, macOS 14+ | [DMG](https://github.com/codephage2020/Pawside/releases/download/v1.0.0-preview.3/Pawside-macOS-arm64.dmg) · [Install & Verify](macOS/README.md#安装与使用) |
| Windows Preview 4 | Windows 10/11 x64, WebView2 | [Installer](https://github.com/codephage2020/Pawside/releases/download/windows-v1.0.0-preview.4/Pawside-Windows-x64-Setup.exe) · [Portable ZIP](https://github.com/codephage2020/Pawside/releases/download/windows-v1.0.0-preview.4/Pawside-Windows-x64-Portable.zip) · [Install & Verify](windows/README.md#安装与校验) |

The Mac preview uses an ad hoc signature and has yet to be notarized by Apple. The Windows preview is unsigned. Check the downloads against the matching release’s `SHA256SUMS` before opening them.

<details>
<summary>Preview the Windows console meadow (Day / Night)</summary>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset=".github/images/meadow-night.jpg">
  <img src=".github/images/meadow-day.jpg" alt="Built-in companions Bai, 66, and Fantuan resting on the meadow" width="100%">
</picture>
</details>

## See It in Action

| Pet Cursor for Codex Computer Use | Per-Agent Outfits | Paint New Actions with One Prompt |
| :---: | :---: | :---: |
| <img src=".github/images/demo-codex-pointer.gif" alt="Pet following Codex Computer Use cursor on macOS" width="280"> | <img src=".github/images/demo-agent-looks.gif" alt="Pet automatically switching outfits per AI agent" width="280"> | <img src=".github/images/demo-ai-action.gif" alt="Custom AI-generated pet action playback" width="280"> |
| [Codex Pet Cursor](integrations/README.md#让宠物跟随-codex-指针) | [Agent Outfits](integrations/README.md#给同一只宠物设置不同的-agent-穿搭) | [AI Actions & Web Embed](integrations/portable/README.md) |

## Spend a day together

- **At work** — [Connect an agent](integrations/README.md) to see progress, answer questions and add instructions. The local bridge is off by default. You can pick a different outfit for each agent.
- **On a break** — Press **Option + P** on Mac or **Alt + P** on Windows to play with bubbles, a feather or a tennis ball. Press **Esc** to put the toys away.
- **When sharing** — Make stickers, draw an action or [export a pet for the web](integrations/portable/README.md).

When built from source on Mac, Pawside follows the system language by default. It uses Chinese on Chinese-language systems and English otherwise. To keep using a specific language, choose Chinese or English in **Settings → Desktop**. The photo editor, meadow, pet profiles, wardrobe, sticker and action editors, and focus timer are available in English. Some advanced controls are still in Chinese.

## Build from Source

### macOS (Apple Silicon, macOS 14+)

Install the Xcode Command Line Tools and Python 3.9 or later. Run the following commands in Terminal.

```bash
git clone https://github.com/codephage2020/Pawside.git
cd Pawside
bash macOS/package.sh
open .desktop-build/macOS/Pawside-macOS-arm64.dmg
```

Quit any running copy of Pawside before installing the new one. The local build uses an ad hoc signature. See the [distribution guide](macOS/README.md#开发者签名与公证) for Developer ID signing and notarization. Run `bash scripts/ci-macos.sh --release` on an Apple silicon Mac to test the mounted image.

To build the standalone `paw` CLI and MCP server with SwiftPM, run the following command.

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
