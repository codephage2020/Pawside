#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .desktop-build
tmp=$(mktemp -d "$PWD/.desktop-build/paw-host-plugin.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT

export CLANG_MODULE_CACHE_PATH="$tmp/clang"
mkdir -p "$tmp/work"
python=$(command -v python3)

swiftc -target arm64-apple-macosx14.0 -warnings-as-errors -parse-as-library \
    macOS/Sources/PawBridgeThinClient.swift \
    macOS/Sources/PawHostPluginContract.swift \
    macOS/Sources/PawHostPackageStore.swift \
    macOS/Sources/PawHostAdapter.swift \
    macOS/Sources/PawDshSetup.swift \
    macOS/Sources/PawDshHostAdapter.swift \
    tests/PawHostPluginCheck.swift -o "$tmp/check"

"$tmp/check" "$PWD" "$tmp/work" "$python"
