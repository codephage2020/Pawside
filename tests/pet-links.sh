#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .desktop-build
temp=$(mktemp -d "$PWD/.desktop-build/links.XXXXXXXX")
trap 'rm -rf "$temp"' EXIT
swiftc -warnings-as-errors -target arm64-apple-macosx14.0 \
    macOS/Sources/{PawCustomAction,PawL10n,PawPortablePet,PawLinkPackage,PawPages}.swift \
    tests/PawLinkCheck.swift -o "$temp/check"
python3 - "$temp" <<'PY'
import functools, http.server, pathlib, subprocess, sys, threading
temp = pathlib.Path(sys.argv[1])
www = temp / "site with spaces"
www.mkdir()
class Static(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *args): pass
serve = functools.partial(Static, directory=www)
with http.server.ThreadingHTTPServer(("127.0.0.1", 0), serve) as server:
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    try:
        subprocess.run([str(temp / "check"), str(www), f"http://127.0.0.1:{server.server_port}/"],
                       check=True, timeout=90)
    finally:
        server.shutdown()
PY
