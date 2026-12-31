"""Publish only the installer and portable archive verified by Windows x64 CI."""
import os
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from release_common import (REPO, ROOT, SUMS, check_context, check_target, publish_preview,
                            release_files, require, validate_preview)

SETUP = "Pawside-Windows-x64-Setup.exe"
PORTABLE = "Pawside-Windows-x64-Portable.zip"
RUNNER = "pawside-windows-x64"


def version_tag(preview):
    validate_preview(preview)
    source = (ROOT / "windows/build/installer.nsi").read_text(encoding="utf-8-sig")
    versions = re.findall(r'^!define APP_VERSION "(\d+\.\d+\.\d+)"$', source, re.M | re.ASCII)
    require(len(versions) == 1 and f'!define APP_VERSION_FULL "{versions[0]}.0"' in source.splitlines(),
            "Invalid or inconsistent installer version.")
    return versions[0], f"windows-v{versions[0]}-preview.{preview}"


def verified_files(folder):
    return release_files(folder, {SETUP: os.environ.get("SETUP_SHA256", ""),
                                  PORTABLE: os.environ.get("PORTABLE_SHA256", "")})


def publish(folder):
    env = os.environ
    sha = check_context(RUNNER)
    require(env.get("RUNNER_OS") == "Windows" and env.get("RUNNER_ARCH") == "X64"
            and env.get("GITHUB_WORKFLOW_REF") == f"{REPO}/.github/workflows/windows.yml@refs/heads/main"
            and env.get("GITHUB_WORKFLOW_SHA") == sha, "Expected the Windows x64 workflow on main.")
    version, tag = version_tag(env["PREVIEW"])
    files = verified_files(folder)
    notes = (
        "**Native Win32 + WebView2 desktop companion** — Includes Bai, 66, and Fantuan with 48/60-frame artwork, high-refresh follow (up to 120 Hz), full Paw cursor themes, streamlined wardrobe, GIF/JPG sticker maker, focus timer, and unified `Pawside` / `Pawside-Glass.exe` packaging (preserving existing upgrades automatically).\n\n"
        "**Local AI Hub, Plugin Market & Codex Active-Turn Steering** — Press **Ctrl + 7** to open AI Hub, browse/install SHA-256 verified declarative plugins, and bind local app or keyboard-layout rules. Enable Local Connection, Questions & Messages, and the official Codex plugin to steer active Codex turns directly (with 5-minute draft preservation on unconfirmed receipts).\n\n"
        "Local connection is off by default. App and keyboard rules work completely offline. Both installer and portable builds are compiled and verified natively on Windows x64.\n\n"
        "**Requirements** — Windows 10 / 11 x64 and [Microsoft Edge WebView2 Runtime](https://developer.microsoft.com/microsoft-edge/webview2/).\n\n"
        f"**Installer** — Download and run `{SETUP}`. Upgrades preserve your existing install path and preferences.\n\n"
        f"**Portable** — Extract `{PORTABLE}` completely and run `Pawside-Glass.exe` (keep `paw.exe` and `WebView2Loader.dll` in the same folder). Uses isolated portable storage.\n\n"
        "**Signature** — This preview is unsigned, so Windows SmartScreen may show an unknown publisher warning.\n\n"
        f"**Verify** — Run `Get-FileHash .\\<filename> -Algorithm SHA256` in PowerShell and compare with `{SUMS}`.\n\n"
        f"Installer SHA-256 `{env['SETUP_SHA256']}`\n\nPortable SHA-256 `{env['PORTABLE_SHA256']}`\n\n"
        f"[Source commit](https://github.com/{REPO}/commit/{sha}) · "
        f"[Windows x64 build log](https://github.com/{REPO}/actions/runs/{env['GITHUB_RUN_ID']})"
    )
    publish_preview(sha, tag, f"Pawside {version} · Windows Preview {env['PREVIEW']}", notes, files)


if __name__ == "__main__":
    if len(sys.argv) == 2 and sys.argv[1] == "--check-version":
        print(version_tag(os.environ["PREVIEW"])[1])
    elif len(sys.argv) == 3 and sys.argv[1] == "--rehearse":
        verified_files(Path(sys.argv[2]))
        tag = version_tag(os.environ["PREVIEW"])[1]
        check_target(os.environ["GITHUB_SHA"], tag)
        print(f"Verified {tag} and all three files. Rehearsal complete, no release created.")
    elif len(sys.argv) == 2:
        publish(Path(sys.argv[1]))
    else:
        raise SystemExit("Use the Windows x64 release workflow.")
