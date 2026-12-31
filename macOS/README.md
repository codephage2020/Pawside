[Home](../README.md) · [简体中文](README_ZH.md) · [Download Preview 1](https://github.com/codephage2020/Pawside/releases/tag/v0.1.0-preview.1) · [Windows Guide](../windows/README.md)

# Pawside for macOS

[![Mac mini CI](https://github.com/codephage2020/Pawside/actions/workflows/mac-mini.yml/badge.svg?branch=main&event=push)](https://github.com/codephage2020/Pawside/actions/workflows/mac-mini.yml)

Native desktop companion built with SwiftUI and AppKit for **Apple Silicon** Macs running **macOS 14+**. Follows the system language automatically (Chinese on Chinese systems, English everywhere else) and can be switched anytime in **Settings → Desktop**.

## Photo-to-Pet (48 Frames)

Open the Pawside window, press **⌘N**, or drag 1–4 photos of the same cat or dog (JPG, PNG, HEIC, or WebP, minimum short edge 128 px) into **My Pets**.

1. **Choose photos & species** — Confirm the pet's name, species, and photo rights. Photos are auto-oriented locally with EXIF and GPS metadata stripped.
2. **Choose a generator**:
   - **Image API (BYOK)** — Use the APIMart (`gpt-image-2.6-sunburst`, `1536x1152`) or OpenAI `/images/edits` (`gpt-image-1`, `1536x1024`) preset, or any compatible HTTPS endpoint (`http://` allowed for localhost only). API keys stay **in memory by default** unless you explicitly choose to save them to a private `0600` file under `~/Library/Application Support/爪爪/Maker/` (created atomically with `O_NOFOLLOW`). Redirects are rejected; keys are never sent during image downloads or copied into Agent workspaces.
   - **Local Agent** — Launch detected **Codex** or **Claude Code** into an isolated workspace under `~/Documents/爪爪创作任务/` containing `README.md`, `brief.json`, `prompt.md`, `reference/`, and `templates/`.
3. **Preview, compare & refine** — Optionally preview the first 12 poses before generating the remaining 36, compare animations side-by-side with your reference photos, redraw any individual group, and click **Bring Home** once all 4 groups (48 poses) pass validation.

> Your chosen API provider or Agent may process photos in the cloud and bill for previews and final renders.

## Paint New Actions & Embed Anywhere

Open any pet's profile in **My Pets**:
- **Actions → AI Action** — Describe a motion (e.g., *"Hold up a red heart, hand it to me, wink, then hug it back"*). Pawside sends 4 appearance references and slices/validates a new 12-pose transparent sheet.
- **Actions → Custom Actions** — Sequence built-in and AI-painted frames, flip horizontally, and tune per-frame timings.
- **Embed** — Export a self-contained website/WebView bundle (`paw.js` + `index.html` + `pet.html`) or set up a fixed embed link with local project auto-sync and optional GitHub Pages publishing. See [Portable Embed Guide](../integrations/portable/README.md).

## High-Refresh Follow, 60-Frame Artwork & Cursors

Open **Settings → Desktop** (or right-click the menu bar paw icon):

| Option | Default | Effect |
| --- | --- | --- |
| High-Refresh Follow | On | Position updates up to **120 Hz** on ProMotion displays; throttles to 60 Hz in Low Power Mode, thermal pressure, or Reduce Motion. Sprite rendering caps at 60 FPS (30 FPS idle, 12 FPS asleep). |
| 60-Frame Artwork | Off | Expands Bai, 66, and Fantuan from 48 to 60 hand-crafted poses (+4 walk, +4 run, +4 turn frames). |
| Paw Cursor | Off | Experimental cursor set matching your lead pet; restores system cursor when disabled or hidden. |

You can also enable the **Codex Pet Cursor** in **Settings → Plugins → Installed → Codex → Pet Cursor** so your pet follows and covers the Codex Computer Use pointer. See [AI Integrations Guide](../integrations/README.md#codex-pet-cursor).

## AI Hub & Plugins

Local connection is **off by default**. Press **⇧⌘A** to open **AI Hub**:
- Try offline interactive bubbles right on the meadow with no external services.
- Install **Codex** or **Input Buddy** from **Settings → Plugins → Discover**, or connect **Claude Code** and any stdio MCP client.
- See [AI Integrations & Privacy Guide](../integrations/README.md).

## Build from Source

Requires an Apple Silicon Mac (macOS 14+), Xcode Command Line Tools (`swiftc`, `clang++`), and Python 3.9+:

```bash
git clone https://github.com/codephage2020/Pawside.git
cd Pawside
bash macOS/package.sh
open .desktop-build/macOS/Pawside-macOS-arm64.dmg
```

Drag **爪爪 (Pawside)** into **Applications** (quit any running instance first when updating).

To build only the standalone `paw` CLI and MCP server via SwiftPM:

```bash
swift build --product paw
```

## Developer ID Signing & Apple Notarization

By default, `bash macOS/package.sh` uses an ad-hoc signature. For public distribution with a **Developer ID Application** certificate and Apple notarization (`xcrun notarytool store-credentials`):

```bash
export PAW_DEVELOPER_ID='Developer ID Application: Your Name (TEAMID)'
bash macOS/package.sh --developer-id .desktop-build/signed

# Submits the signed DMG to Apple notarization and staples the ticket
export PAW_NOTARY_PROFILE='your-keychain-profile'
bash macOS/package.sh --notarize .desktop-build/notarized
```

Run `bash tests/mac-signing.sh` to exercise credential checks and notarization approval/rejection paths offline.

## Local Verification & Release CI

Run the full native verification suite on any Apple Silicon Mac:

```bash
bash scripts/ci-macos.sh            # Run all unit, C++, WebView, maker, and AI bridge E2E tests
bash scripts/ci-macos.sh --release  # Also build, mount read-only, verify DMG & write SHA256SUMS
```

When verifying a downloaded release DMG against `SHA256SUMS`, run:

```bash
shasum -a 256 -c SHA256SUMS
```
