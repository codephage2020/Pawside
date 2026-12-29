#!/bin/bash
# Run from Git Bash on Windows x64 or Terminal on macOS.
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)
cd "$ROOT"
D=windows/build
source "$D/tools.sh"
mkdir -p .desktop-build
stage=$(mktemp -d "$ROOT/.desktop-build/glass-windows.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT

export PAW_PORTABLE_EXE="$stage/PawTrio-Glass.exe"
bash "$D/build.sh"
setup="$stage/爪爪-Windows-Setup.exe"
PAW_WIN_OUTPUT="$setup" bash "$D/package-installer.sh"

"${python_cmd[@]}" -I - "$setup" "$PAW_PORTABLE_EXE" "$D/WebView2Loader.dll" <<'PY'
from pathlib import Path
import shutil, sys, zipfile

setup, executable, loader = map(Path, sys.argv[1:])
stage = setup.parent
portable = stage / "PawTrio-Glass"
archive = stage / "PawTrio-Glass.zip"
portable.mkdir()
files = {"PawTrio-Glass.exe": executable, "WebView2Loader.dll": loader, "paw.exe": loader.with_name("paw-glass.exe")}
with zipfile.ZipFile(archive, "w") as z:
    for name, source in files.items():
        copy = portable / name
        shutil.copyfile(source, copy)
        # Fixed timestamps and no local metadata or AppleDouble entries.
        entry = zipfile.ZipInfo(f"{portable.name}/{name}")
        entry.create_system = 0
        entry.external_attr = 0x20
        z.writestr(entry, copy.read_bytes(), compress_type=zipfile.ZIP_DEFLATED)

with zipfile.ZipFile(archive) as z:
    assert z.namelist() == [f"{portable.name}/{name}" for name in files]
    for name, source in files.items():
        assert z.read(f"{portable.name}/{name}") == (portable / name).read_bytes() == source.read_bytes(), name

# Publish only the verified Windows artifacts. Leave older releases untouched.
out = Path(".desktop-build/Windows")
folder = out / portable.name
for path in (out.parent, out, folder):
    if path.is_symlink():
        raise SystemExit(f"输出目录为符号链接，已停止发布：{path}")
folder.mkdir(parents=True, exist_ok=True)
extra = {f.name for f in folder.iterdir()} - files.keys()
if extra:
    raise SystemExit(f"便携版目录含其他文件，已保留原目录：{folder}")
for name in files:
    (portable / name).replace(folder / name)
for artifact in (archive, setup):
    artifact.replace(out / artifact.name)
print(f"便携版与 ZIP 已逐字节校验。输出目录为 {out}")
PY

"${sha_cmd[@]}" ".desktop-build/Windows/"{爪爪-Windows-Setup.exe,PawTrio-Glass.zip}
