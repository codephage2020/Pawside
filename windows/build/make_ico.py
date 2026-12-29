#!/usr/bin/env python3
"""Build a multi-resolution Windows .ico file from .desktop-build/win-icons."""
import pathlib
import struct

ROOT = pathlib.Path(__file__).resolve().parent.parent.parent
ICONSET = ROOT / ".desktop-build" / "win-icons"
OUTPUT = pathlib.Path(__file__).resolve().parent / "PawTrio.ico"

SIZES = [
    (16, "icon_16x16.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_256x256.png"),
]


def make_ico(output: pathlib.Path = OUTPUT) -> None:
    images = []
    for size, filename in SIZES:
        raw = (ICONSET / filename).read_bytes()
        assert raw[:8] == b"\x89PNG\r\n\x1a\n", f"Invalid PNG: {filename}"
        w, h = struct.unpack(">II", raw[16:24])
        assert (w, h) == (size, size), f"Expected {size}x{size}, got {w}x{h} for {filename}"
        images.append((size, raw))

    header = struct.pack("<HHH", 0, 1, len(images))
    offset = 6 + 16 * len(images)
    entries = bytearray()
    payload = bytearray()
    for size, raw in images:
        dim = 0 if size >= 256 else size
        entries += struct.pack("<BBBBHHII", dim, dim, 0, 0, 1, 32, len(raw), offset)
        payload += raw
        offset += len(raw)

    output.write_bytes(header + bytes(entries) + bytes(payload))


if __name__ == "__main__":
    make_ico()
    print(f"Generated {OUTPUT} ({OUTPUT.stat().st_size} bytes)")
