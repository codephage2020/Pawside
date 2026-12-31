#!/bin/bash
# From the repository root: bash windows/build/wardrobe.sh .desktop-build/win-looks
set -euo pipefail
if [[ $# != 1 ]]; then
    echo "Usage: $0 OUTPUT_DIRECTORY" >&2
    exit 2
fi
mkdir -p .desktop-build
stage=$(mktemp -d "$PWD/.desktop-build/windows-wardrobe.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-$PWD/.desktop-build/wardrobe-module-cache}"
swiftc -O -whole-module-optimization -parse-as-library -warnings-as-errors \
    macOS/Sources/PawWardrobe.swift macOS/Sources/PawWardrobeAnatomy.swift windows/build/wardrobe.swift -o "$stage/render"
"$stage/render" "$1"
