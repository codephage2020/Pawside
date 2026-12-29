"""Stage verified icon and wardrobe PNGs for Windows, or refresh them on a Mac."""
import hashlib
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
ASSETS = ROOT / "windows/assets"
STAGE = ROOT / ".desktop-build"
SUMS = ASSETS / "SHA256SUMS"
INPUTS = [
    ROOT / "work/icon.png",
    ROOT / "macOS/Sources/PawWardrobe.swift",
    ROOT / "windows/build/wardrobe.swift",
    *(ROOT / f"work/Portraits/{pet}{suffix}.png" for pet in ("bai", "liu", "fan")
      for suffix in ("", "-motion", "-hunt", "-flow", "-between")),
]
PNGS = [
    *(f"win-icons/icon_{name}.png" for name in ("16x16", "32x32", "32x32@2x", "128x128", "256x256")),
    *(f"win-looks/{pet}-{item}.png" for pet in range(3) for item in range(1, 25)),
]


def manifest():
    lines = []
    for path in INPUTS + [ASSETS / name for name in PNGS]:
        if path.is_symlink() or not path.is_file():
            raise SystemExit(f"Missing or invalid artwork: {path.name}")
        data = path.read_bytes()
        if path.suffix == ".swift":
            data = data.replace(b"\r\n", b"\n")
        lines.append(f"{hashlib.sha256(data).hexdigest()}  {path.relative_to(ROOT).as_posix()}\n")
    return "".join(lines).encode("ascii")


def copy_art(source, destination):
    for name in PNGS:
        path = destination / name
        if path.is_symlink() or path.parent.is_symlink() or destination.is_symlink():
            raise SystemExit("Refusing to stage artwork through a symlink.")
        path.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source / name, path)


if __name__ == "__main__":
    if sys.argv[1:] == ["--refresh"] and sys.platform == "darwin":
        subprocess.run(["bash", "windows/build/prepare.sh"], cwd=ROOT, check=True)
        subprocess.run(["bash", "windows/build/wardrobe.sh", ".desktop-build/win-looks"], cwd=ROOT, check=True)
        copy_art(STAGE, ASSETS)
        SUMS.write_bytes(manifest())
    elif len(sys.argv) != 1:
        raise SystemExit("Use assets.py on Windows, or assets.py --refresh on macOS.")
    if manifest() != SUMS.read_bytes():
        raise SystemExit("Artwork changed. Regenerate on macOS with python3 -I windows/build/assets.py --refresh")
    copy_art(ASSETS, STAGE)
    print("Verified 72 wardrobe atlases and 5 icons against their source manifest.")
