#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .desktop-build
tmp=$(mktemp -d "$PWD/.desktop-build/paw-dsh-setup.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT

export PAW_DSH_TEST_ROOT="$tmp/isolated"
export HOME="$PAW_DSH_TEST_ROOT/home"
export DSH_HOME="$PAW_DSH_TEST_ROOT/dsh-default"
export PAW_DSH_FAKE_LOG="$PAW_DSH_TEST_ROOT/fake-dsh.log"
export CLANG_MODULE_CACHE_PATH="$tmp/clang"
mkdir -p "$HOME" "$DSH_HOME"
: > "$PAW_DSH_FAKE_LOG"

python=$(command -v python3)
dsh=$(command -v dsh || true)
swiftc -warnings-as-errors -parse-as-library \
    macOS/Sources/PawDshSetup.swift tests/PawDshSetupCheck.swift -o "$tmp/check"
cd "$HOME"
"$tmp/check" "$python" "$dsh"
