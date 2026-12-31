[Home](../README.md) · [简体中文](README_ZH.md) · [macOS Guide](../macOS/README.md)

# Pawside for Windows

**[Download Installer · 46.6 MB](https://github.com/codephage2020/Pawside/releases/download/windows-v1.0.0-preview.1/Pawside-Windows-x64-Setup.exe)** · [Download Portable · 47.7 MB](https://github.com/codephage2020/Pawside/releases/download/windows-v1.0.0-preview.1/Pawside-Windows-x64-Portable.zip) · [Preview 1 Release Notes](https://github.com/codephage2020/Pawside/releases/tag/windows-v1.0.0-preview.1)

Native **Win32** desktop pet overlay with a **Microsoft Edge WebView2** console and a local **Go** AI bridge for **Windows 10 / 11 x64**. Includes the three built-in companions (Bai, 66, and Fantuan) with 48/60-frame artwork, outfits, GIF/JPG sticker maker, focus timer, high-refresh follow, plugin market, and local AI bridge.

> Photo-to-pet generation is currently available in [macOS Preview 1](https://github.com/codephage2020/Pawside/releases/tag/v1.0.0-preview.1) ([macOS Guide](../macOS/README.md#photo-to-pet-48-frames)).

## Install & Verify

Preview releases are currently unsigned, so Windows SmartScreen may show an unknown publisher warning. Always verify your download against [SHA256SUMS](https://github.com/codephage2020/Pawside/releases/download/windows-v1.0.0-preview.1/SHA256SUMS) from the same release before running:

```powershell
Get-FileHash .\Pawside-Windows-x64-Setup.exe -Algorithm SHA256
Get-FileHash .\Pawside-Windows-x64-Portable.zip -Algorithm SHA256
```

- **Installer (`Setup.exe`)** — Installs for the current user and preserves existing preferences on upgrade.
- **Portable (`Portable.zip`)** — Extract the entire archive and run `Pawside-Glass.exe` (keep `paw.exe` and `WebView2Loader.dll` in the same folder). Uses isolated portable storage.

Quit any running instance from the system tray paw icon before switching versions.

## Everyday Controls

- Click the system tray paw icon to open the console (`Ctrl + 1` to `Ctrl + 7` switch tabs; `Ctrl + W` hides the window while pets stay on your desktop).
- Press **Alt + P** anywhere to open the Quick Play wheel (bubbles, feather, fetch); press **Esc** to put toys away.
- Toggle **High-Refresh Follow** (up to 120 Hz active, 30 Hz idle, 12 Hz sleep) and **60-Frame Artwork** in **Settings → Desktop**.

## AI Hub, Plugin Market & Codex Steering

Local connection is **off by default**. Press **Ctrl + 7** to open **AI Hub**:
- **Plugin Market** — Browse, verify (SHA-256 + declarative JSON schema), install, and update plugins. App rules bind to executable names (e.g. `Code.exe`) and keyboard layout rules run completely locally even when the AI bridge is off.
- **Codex Active-Turn Steering** — Enable Local Connection, Questions & Messages, and the official Codex plugin, then merge the desktop hooks config. Follow-up messages verify the live process/session/turn before delivery and retain a 5-minute local draft if a receipt cannot be confirmed.
- **CLI & MCP** — Test from PowerShell next to the app binary:

```powershell
.\paw.exe ping
.\paw.exe say "Build succeeded"
.\paw.exe ask "Which step next?" --actions "Actions,Outfits" --input
```

The bridge listens on `127.0.0.1` only (dynamic port) with connection credentials under `%LOCALAPPDATA%\Pawside\Bridge` (or `PawsideGlass\Bridge` for portable; existing `PawTrio` upgrades are preserved automatically).

## Build from Source

### On Windows 10 / 11 x64 (Git Bash)

Requires Zig, NSIS, Python x64, Go 1.22+, and Node.js on `PATH` (WebView2 SDK is downloaded with pinned SHA-256 verification on first build):

```bash
bash scripts/ci-windows.sh
```

Verified installer, portable archive, and `SHA256SUMS` are written to `.desktop-build/windows-release/`.

### Cross-Compile on macOS

With Xcode CLT, Swift, Zig, NSIS, Go 1.22+, Python 3, `curl`, and `unzip`:

```bash
bash windows/build/package-glass.sh
```

When modifying shared wardrobe art or cursors on macOS, refresh the verified Windows asset manifest first:

```bash
python3 -I windows/build/assets.py --refresh
```
