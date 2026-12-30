#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .desktop-build
temp=$(mktemp -d "$PWD/.desktop-build/maker.XXXXXXXX")
trap 'rm -rf "$temp"' EXIT
mkdir -p "$temp/home"
ln -s "$PWD/work/Portraits" "$temp/Portraits"
swiftc -parse-as-library -warnings-as-errors -target "$(uname -m)-apple-macosx14.0" -O \
    macOS/Sources/{CustomPets,OpenPetMaker,PawAgentSetup,PawPhotoDrop,PetAgentLauncher,PetMakerAPI,PetMakerSettings,PetMakerModel}.swift \
    macOS/Sources/{PawBridgeModels,PawActionFrames,PawActionCreation,PawDrawingInbox,PawCustomAction,PawL10n}.swift \
    tests/PetMaker.swift -o "$temp/check"
CFFIXED_USER_HOME="$temp/home" TMPDIR="$temp/" python3 - "$temp/check" --check "$PWD/work/Portraits" <<'PYTHON'
import subprocess, sys
subprocess.run(sys.argv[1:], check=True, timeout=120)
PYTHON
