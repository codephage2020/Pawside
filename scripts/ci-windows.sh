#!/bin/bash
# Run natively on 64-bit Windows with Git Bash and portable build tools on PATH.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ ${OS:-} == Windows_NT && $(uname -m) == x86_64 ]] || { echo 'Windows x64 with Git Bash required.' >&2; exit 1; }
source windows/build/tools.sh
export LANG=C.UTF-8
"${python_cmd[@]}" -IB -c 'import struct, sys; assert sys.platform=="win32" and struct.calcsize("P")==8; print(sys.version)'
zig version
MSYS2_ARG_CONV_EXCL='*' makensis /VERSION
echo
"${python_cmd[@]}" -IB -m unittest discover -s tests -p test_release.py
for script in windows/src/*.js; do node.exe --check "$script"; done
node.exe tests/windows-wardrobe.js

mkdir -p .desktop-build
temp=$(mktemp -d .desktop-build/windows-ci.XXXXXXXX)
trap 'rm -rf "$temp"' EXIT
export ZIG_LOCAL_CACHE_DIR=$(cygpath -m "$PWD/.desktop-build/zig-cache")
cxx=(zig c++ -target x86_64-windows-gnu -std=c++17 -O2 -UNDEBUG -DUNICODE -D_UNICODE)
"${cxx[@]}" tests/VoiceDSP.cpp voice/Voice.cpp -o "$temp/voice.exe"
"$temp/voice.exe"
"${cxx[@]}" windows/src/fetch_check.cpp work/Fetch.cpp -o "$temp/fetch.exe"
"$temp/fetch.exe"
"${cxx[@]}" -municode tests/WindowsResources.cpp -lole32 -lwindowscodecs -luuid -luser32 -lgdi32 -o "$temp/resources.exe"

bash windows/build/package-glass.sh
out=.desktop-build/Windows
"${python_cmd[@]}" -IB tests/windows_bridge.py windows/build/paw.exe "$out/Pawside-Glass/paw.exe"
"$temp/resources.exe" windows/build/Pawside.exe "$out/Pawside-Glass/Pawside-Glass.exe"

release=.desktop-build/windows-release
mkdir -p "$release"
cp "$out/爪爪-Windows-Setup.exe" "$release/Pawside-Windows-x64-Setup.exe"
cp "$out/Pawside-Glass.zip" "$release/Pawside-Windows-x64-Portable.zip"
(
    cd "$release"
    # Keep the same two-space format as the published checksum files.
    sha256sum -b Pawside-Windows-x64-Setup.exe Pawside-Windows-x64-Portable.zip | sed 's/ [*]/  /' > SHA256SUMS
    sha256sum -c SHA256SUMS
    cat SHA256SUMS
)
echo 'Windows x64 CI passed.'
