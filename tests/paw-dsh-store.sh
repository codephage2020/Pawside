#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .desktop-build
tmp=$(mktemp -d "$PWD/.desktop-build/paw-dsh-store.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT

export PAW_DSH_STORE_TEST_ROOT="$tmp/isolated"
export CLANG_MODULE_CACHE_PATH="$tmp/clang"
mkdir -p "$PAW_DSH_STORE_TEST_ROOT"

swiftc -warnings-as-errors -parse-as-library \
    macOS/Sources/PawDshPluginStore.swift tests/PawDshPluginStoreCheck.swift -o "$tmp/check"
"$tmp/check"
