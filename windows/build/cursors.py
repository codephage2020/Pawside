"""Windows CUR/ANI artwork, shared by both package builds and the Mac exporter."""
import struct
import subprocess
import tempfile
from pathlib import Path

PETS = ("bai", "liu", "fan")
# Index follows cursor_detail::roles in pawcursor.hpp. Preserve the ID of each role.
ROLES = ("arrow", "iBeam", "busy", "crosshair", "upArrow", "resizeNWSE", "resizeNESW",
         "resizeEW", "resizeNS", "move", "notAllowed", "pointingHand", "appStarting",
         "help", "pin", "person", "pen")
SIZES = (32, 40, 48, 56, 64, 80, 96, 128)
ANIMATED = ("busy", "appStarting")
FILES = [f"{pet}-{role}." + ("ani" if role in ANIMATED else "cur") for pet in PETS for role in ROLES]
CUR_HEADER = struct.pack("<HHH", 0, 2, len(SIZES))


def _frame(raw, stem, index):
    entries, pixels = bytearray(CUR_HEADER), bytearray()
    for edge in SIZES:
        image = (raw / f"{stem}-{index}-{edge}").read_bytes()
        offset = len(CUR_HEADER) + 16 * len(SIZES) + len(pixels)
        entries += struct.pack("<BBBB4sII", edge, edge, 0, 0, image[:4], len(image) - 4, offset)
        pixels += image[4:]
    return bytes(entries + pixels)


def _chunk(tag, body):
    return tag + struct.pack("<I", len(body)) + body + b"\0" * (len(body) % 2)


def _animation(frames):
    # AF_ICON: each step is one complete multiresolution CUR. 5 jiffies = 1/12 s.
    header = _chunk(b"anih", struct.pack("<9I", 36, 8, 8, 0, 0, 0, 0, 5, 1))
    sequence = _chunk(b"LIST", b"fram" + b"".join(_chunk(b"icon", frame) for frame in frames))
    return _chunk(b"RIFF", b"ACON" + header + sequence)


def render(root, folder):
    folder.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=folder.parent) as temp:
        raw = Path(temp)
        tool = raw / "export"
        subprocess.run(["swiftc", "-O", "-whole-module-optimization", "-parse-as-library",
                        "-warnings-as-errors", "work/PawCursorArt.swift", "windows/build/cursors.swift",
                        "-o", tool], cwd=root, check=True)
        subprocess.run([tool, raw, ",".join(map(str, SIZES)), *ROLES], cwd=root, check=True)
        for name in FILES:
            path = folder / name
            body = (_animation([_frame(raw, path.stem, i) for i in range(8)]) if path.suffix == ".ani"
                    else _frame(raw, path.stem, 0))
            path.write_bytes(body)


def _images(frame):
    assert frame.startswith(CUR_HEADER)
    start = len(CUR_HEADER) + 16 * len(SIZES)
    for i, edge in enumerate(SIZES):
        width, height, colors, x, y, length, offset = struct.unpack_from("<BBHHHII", frame, 6 + 16 * i)
        assert (width, height, colors) == (edge, edge, 0) and offset == start
        png = frame[offset:offset + length]
        assert png.startswith(b"\x89PNG\r\n\x1a\n") and len(png) == length
        assert struct.unpack_from(">IIBB", png, 16) == (edge, edge, 8, 6)
        if i == 0:
            origin = (x, y)
        assert x < edge and y < edge and (x, y) == tuple((a * edge + 16) // 32 for a in origin)
        yield struct.pack("<HH", x, y) + png
        start += length
    assert start == len(frame)


def _frames(data):
    # Our exporter deliberately emits no optional metadata, rate or sequence chunks.
    frames, start = [], 68
    for _ in range(8):
        size = struct.unpack_from("<I", data, start + 4)[0]
        frames.append(data[start + 8:start + 8 + size])
        start += 8 + size + size % 2
    assert len(set(frames)) == 8 and _animation(frames) == data
    return frames


def resources(folder):
    for index, name in enumerate(FILES):
        pet, role = divmod(index, len(ROLES))
        group_id = 1000 + 100 * pet + role
        data = (folder / name).read_bytes()
        if ROLES[role] in ANIMATED:
            # Each animation also has an independently loadable, static first frame.
            frames = [list(_images(frame)) for frame in _frames(data)]
            for sizes in zip(*frames):
                assert len({image[:4] for image in sizes}) == 1 and len(set(sizes)) == 8
            yield 21, group_id, data
            images = frames[0]
        else:
            images = list(_images(data))
        group = bytearray(CUR_HEADER)
        for pos, (edge, image) in enumerate(zip(SIZES, images)):
            image_id = 2000 + index * len(SIZES) + pos
            group += struct.pack("<HHHHIH", edge, edge, 1, 32, len(image), image_id)
            yield 1, image_id, image
        yield 12, group_id, bytes(group)
