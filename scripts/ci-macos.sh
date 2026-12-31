#!/bin/bash
# Native macOS checks and optional release packaging on Apple silicon.
# Set PAW_REQUIRE_MAC_MINI=1 (enabled in GitHub Actions) to enforce the Mac mini runner.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "$(uname -s)" != Darwin || "$(uname -m)" != arm64 ]]; then
    echo 'macOS CI requires an Apple silicon Mac.' >&2
    exit 1
fi
model=$(system_profiler SPHardwareDataType -json | python3 -c 'import json, sys; print(json.load(sys.stdin)["SPHardwareDataType"][0]["machine_name"])')
if [[ "${PAW_REQUIRE_MAC_MINI:-0}" == 1 || "${GITHUB_ACTIONS:-false}" == true ]]; then
    [[ "$model" == 'Mac mini' ]] || { echo 'Release CI must run on the Mac mini runner.' >&2; exit 1; }
fi
printf '%s · %s · %s\n' "$model" "$(uname -m)" "$(sw_vers -productVersion)"
xcrun swiftc --version
python3 --version

if [[ $# -gt 1 || ( $# -eq 1 && "$1" != --release ) ]]; then
    echo "Usage: bash scripts/ci-macos.sh [--release]" >&2
    exit 2
fi
mkdir -p .desktop-build
temp=$(mktemp -d "$PWD/.desktop-build/ci.XXXXXXXX")
trap 'rm -rf "$temp"' EXIT
python3 -B -m unittest discover -s plugin/tests
python3 -B plugin/pawkit.py verify --registry plugin --kind all --sources
python3 -B plugin/pawkit.py verify --vectors plugin/vectors/host-contract.json
python3 -IB -m unittest discover -s tests -p 'test_release.py'
python3 -IB -m unittest discover -s tests -p 'test_package_dsh_plugin.py'
if command -v node >/dev/null 2>&1; then
    node --check integrations/dsh/pawside-dsh/index.js
    node integrations/dsh/pawside-dsh/test.mjs
else
    echo 'node unavailable; plugin JS tests run in the plugin release job.'
fi
bash tests/paw-dsh-store.sh
bash tests/paw-dsh-setup.sh
bash tests/paw-host-plugin.sh
clang++ -O2 -std=c++17 -Wall -Wextra -Werror tests/VoiceDSP.cpp voice/Voice.cpp -o "$temp/dsp"
"$temp/dsp"
clang++ -O2 -std=c++17 windows/src/fetch_check.cpp work/Fetch.cpp -o "$temp/fetch"
"$temp/fetch"
swiftc -target arm64-apple-macosx14.0 -warnings-as-errors macOS/Sources/{PawCustomAction,PawL10n,PawPortablePet}.swift tests/PawPortableCheck.swift -o "$temp/portable"
"$temp/portable"
bash tests/pet-links.sh

bash tests/mac-signing.sh
bash tests/pet-maker.sh
if [[ $# -eq 0 ]]; then
    bash tests/ai-bridge.sh
else
    out="$PWD/.desktop-build/release"
    name=Pawside-macOS-arm64.dmg
    PAW_LITE_STAGE_ONLY=0 bash macOS/package.sh "$temp"
    mkdir -p "$temp/mounted"
    (
        hdiutil attach "$temp/$name" -nobrowse -noautoopen -readonly -mountpoint "$temp/mounted"
        trap 'hdiutil detach "$temp/mounted"' EXIT
        [[ "$(readlink "$temp/mounted/Applications")" == /Applications ]]
        codesign --verify --deep --strict --verbose "$temp/mounted/爪爪.app"
        PAW_TEST_APP="$temp/mounted/爪爪.app" bash tests/ai-bridge.sh
    )
    mkdir -p "$out"
    mv "$temp/$name" "$out/$name"
    (cd "$out" && shasum -a 256 "$name" > SHA256SUMS && shasum -a 256 -c SHA256SUMS)
    printf 'Release files in %s\n' "$out"
fi
echo 'macOS CI passed.'
