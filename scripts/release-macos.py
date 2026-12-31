"""Publish exactly the verified Mac mini artifact as a GitHub prerelease."""

import os
import plistlib
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from release_common import (REPO, ROOT, SUMS, check_context, publish_preview, release_files,
                            require, validate_preview)

DMG = "Pawside-macOS-arm64.dmg"


def version_tag(preview):
    validate_preview(preview)
    with (ROOT / "macOS/Info.plist").open("rb") as source:
        version = plistlib.load(source)["CFBundleShortVersionString"]
    require(re.fullmatch(r"[0-9]+\.[0-9]+(?:\.[0-9]+)?", version), "Invalid app version.")
    normalized = version + ".0" if version.count(".") == 1 else version
    return version, f"v{normalized}-preview.{preview}"


def publish(folder):
    env = os.environ
    sha = check_context("pawside-mac-mini")
    version, tag = version_tag(env["PREVIEW"])
    expected = env["DMG_SHA256"]
    files = release_files(folder, {DMG: expected})
    notes = (
        "**Bring your pet to your desktop** — Press **⌘N** in the Pawside window, drop 1–4 photos of your cat or dog, and generate 48 native poses using your own image API (with optional 12-pose preview, photo comparison, single-group redraw, and memory-only keys by default) or a local **Codex / Claude Code** agent.\n\n"
        f"Your chosen provider or agent may process photos in the cloud and bill for previews and final renders. [Photo-to-pet & privacy guide](https://github.com/{REPO}/blob/{sha}/macOS/README.md#photo-to-pet-48-frames)\n\n"
        "**Desktop pet × AI Agent companion** — Connect **Codex**, **Claude Code**, or any stdio **MCP** agent for multi-task thought bubbles, inline choices, follow-up steering, per-agent outfits, Codex Computer Use pet cursor, AI-painted actions, and standalone Web/WebView/WebMCP embedding. Follows your system language automatically (English & Chinese).\n\n"
        f"Local connection is off by default. When enabled, apps under this Mac account can read public status and bubbles; replies are sent to the chosen agent and may be processed in the cloud. [AI integrations & privacy](https://github.com/{REPO}/blob/{sha}/integrations/README.md)\n\n"
        "**Requirements** — Apple Silicon Mac, macOS 14 or later.\n\n"
        f"**Install** — Download `{DMG}`, open it, and drag **爪爪 (Pawside)** into **Applications**. Click the menu bar paw icon to start.\n\n"
        "**Signature** — This preview uses an ad-hoc signature and has not yet been notarized by Apple, so macOS Gatekeeper may block first launch.\n\n"
        f"**Verify** — Download `{SUMS}` from the same release and run `shasum -a 256 -c {SUMS}` in the download folder.\n\n"
        f"SHA-256 `{expected}`\n\n[Source commit](https://github.com/{REPO}/commit/{sha}) · "
        f"[Mac mini build log](https://github.com/{REPO}/actions/runs/{env['GITHUB_RUN_ID']})"
    )
    publish_preview(sha, tag, f"Pawside {version} · macOS Preview {env['PREVIEW']}", notes, files)


if __name__ == "__main__":
    require(len(sys.argv) == 2, "Use the Mac mini release workflow.")
    if sys.argv[1] == "--check-version":
        print(version_tag(os.environ["PREVIEW"])[1])
    else:
        publish(Path(sys.argv[1]))
