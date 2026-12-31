"""Stage verified art for Windows, or refresh it from the shared Mac renderers."""
import hashlib
import shutil
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import cursors

ROOT = Path(__file__).resolve().parents[2]
ASSETS = ROOT / "windows/assets"
STAGE = ROOT / ".desktop-build"
SUMS = ASSETS / "SHA256SUMS"
INPUTS = [
    ROOT / "work/icon.png",
    ROOT / "macOS/Sources/PawWardrobe.swift",
    ROOT / "macOS/Sources/PawWardrobeAnatomy.swift",
    ROOT / "windows/build/wardrobe.swift",
    *(ROOT / f"work/Portraits/{pet}{suffix}.png" for pet in cursors.PETS
      for suffix in ("", "-motion", "-hunt", "-flow", "-between")),
    ROOT / "work/PawCursorArt.swift",
    ROOT / "windows/build/cursors.swift",
    ROOT / "windows/build/cursors.py",
    *(ROOT / f"work/Portraits/{pet}-paw.png" for pet in cursors.PETS),
]
ART = [
    *(f"win-icons/icon_{name}.png" for name in ("16x16", "32x32", "32x32@2x", "128x128", "256x256")),
    *(f"win-looks/{pet}-{item}.png" for pet in range(3) for item in range(1, 25)),
    *(f"win-cursors/{name}" for name in cursors.FILES),
]


def manifest():
    lines = []
    for path in INPUTS + [ASSETS / name for name in ART]:
        if path.is_symlink() or not path.is_file():
            raise SystemExit(f"Missing or invalid artwork: {path.name}")
        data = path.read_bytes()
        if path.suffix in (".swift", ".py"):
            data = data.replace(b"\r\n", b"\n")
        lines.append(f"{hashlib.sha256(data).hexdigest()}  {path.relative_to(ROOT).as_posix()}\n")
    return "".join(lines).encode("ascii")


def copy_art(source, destination):
    for name in ART:
        path = destination / name
        if path.is_symlink() or path.parent.is_symlink() or destination.is_symlink():
            raise SystemExit("Refusing to stage artwork through a symlink.")
        path.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source / name, path)


if __name__ == "__main__":
    if sys.argv[1:] == ["--refresh"] and sys.platform == "darwin":
        subprocess.run(["bash", "windows/build/prepare.sh"], cwd=ROOT, check=True)
        subprocess.run(["bash", "windows/build/wardrobe.sh", ".desktop-build/win-looks"], cwd=ROOT, check=True)
        cursors.render(ROOT, STAGE / "win-cursors")
        copy_art(STAGE, ASSETS)
        SUMS.write_bytes(manifest())
    elif len(sys.argv) != 1:
        raise SystemExit("Use assets.py on Windows, or assets.py --refresh on macOS.")
    if manifest() != SUMS.read_bytes():
        raise SystemExit("Artwork changed. Regenerate on macOS with python3 -I windows/build/assets.py --refresh")
    copy_art(ASSETS, STAGE)
    print("Verified 72 wardrobe atlases, 5 icons and 51 cursors against their source manifest.")
