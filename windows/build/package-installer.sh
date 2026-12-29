#!/bin/bash
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)
BUILD_DIR="$ROOT/windows/build"
source "$BUILD_DIR/tools.sh"
EXE="$BUILD_DIR/PawTrio.exe"
WV2="$BUILD_DIR/WebView2Loader.dll"
OUTPUT="${PAW_WIN_OUTPUT:-$ROOT/爪爪-Windows-Setup.exe}"

if [[ ! -f "$EXE" || ! -f "$WV2" ]]; then
    echo "缺少 $EXE 或 $WV2，请先运行 bash windows/build/build.sh 编译 Windows 主程序。" >&2
    exit 1
fi

if ! command -v makensis >/dev/null 2>&1; then
    echo "未找到 makensis，请先安装 NSIS（例如 brew install makensis）。" >&2
    exit 1
fi

verify_windows_app() {
    echo "==> 校验 $(basename "$1")、WebView2、离线资源与三只内置宠物"
    "${python_cmd[@]}" -IB - "$ROOT" "$1" "$WV2" "$2" <<'PY'
import pathlib, struct, sys

root = pathlib.Path(sys.argv[1])
exe_path = pathlib.Path(sys.argv[2])
wv2_path = pathlib.Path(sys.argv[3])
portable = sys.argv[4] == "portable"
sys.path.insert(0, str(root / "windows/build"))
from resources import resources, ui_files

# Verify WebView2Loader.dll is valid x86_64 PE DLL
wv2 = wv2_path.read_bytes()
assert wv2 == (root / ".desktop-build/webview2/sdk/build/native/x64/WebView2Loader.dll").read_bytes(), "WebView2 SDK mismatch"
assert wv2[:2] == b"MZ"
pe_wv2 = struct.unpack_from("<I", wv2, 0x3C)[0]
assert wv2[pe_wv2:pe_wv2 + 4] == b"PE\0\0"
assert struct.unpack_from("<H", wv2, pe_wv2 + 4)[0] == 0x8664, "WebView2Loader.dll must be x86_64"
assert struct.unpack_from("<H", wv2, pe_wv2 + 22)[0] & 0x2000, "Expected DLL flag"

data = exe_path.read_bytes()
assert data[:2] == b"MZ"
pe_off = struct.unpack_from("<I", data, 0x3C)[0]
assert data[pe_off:pe_off + 4] == b"PE\0\0", "Invalid PE header"
machine, nsec = struct.unpack_from("<HH", data, pe_off + 4)
opt_size = struct.unpack_from("<H", data, pe_off + 20)[0]
subsystem = struct.unpack_from("<H", data, pe_off + 24 + 68)[0]
assert machine == 0x8664, f"Expected x86_64 (0x8664), got 0x{machine:04x}"
assert struct.unpack_from("<H", data, pe_off + 24)[0] == 0x20b, "Expected PE32+"
assert not struct.unpack_from("<H", data, pe_off + 22)[0] & 0x2000, "Unexpected DLL flag"
assert subsystem == 2, f"Expected GUI subsystem (2), got {subsystem}"

sec_off = pe_off + 24 + opt_size
sections = {}
rsrc_vaddr = rsrc_rptr = rsrc_rsize = 0
for i in range(nsec):
    s = data[sec_off + i * 40 : sec_off + (i + 1) * 40]
    name = s[:8].rstrip(b"\0").decode("ascii", "replace")
    vsize, vaddr, rsize, rptr = struct.unpack_from("<IIII", s, 8)
    assert rptr + rsize <= len(data), f"Truncated section: {name}"
    sections[name] = data[rptr : rptr + rsize]
    if name == ".rsrc":
        rsrc_vaddr, rsrc_rptr, rsrc_rsize = vaddr, rptr, rsize

# Network transport lives in paw.exe. The GUI stays offline and excludes payment and custom pets.
assert {".text", ".rdata", ".rsrc"} <= sections.keys(), "Missing PE sections"
code_and_data = b"".join(sections[k] for k in (".text", ".rdata", ".data") if k in sections)
for is_portable, mutex, key in (
    (False, r"Local\PawTrioDesktopPet", r"Software\PawTrio"),
    (True, r"Local\PawTrioGlass", r"Software\PawTrioGlass"),
):
    for marker in (mutex, key):
        present = (marker + "\0").encode("utf-16le") in code_and_data
        assert present == (portable == is_portable), f"Invalid application profile: {exe_path.name} ({marker})"
forbidden_ascii = [
    b"winhttp", b"wininet", b"ws2_32", b"http://",
    b"wechat", b"OrderBook", b"OrderService", b"PawBridge",
    b"PawCreator", b"PetArchive",
]
lower_blob = code_and_data.lower()
for token in forbidden_ascii:
    assert token.lower() not in lower_blob, f"Forbidden token found in binary: {token!r}"

forbidden_zh = [
    "微信支付", "扫码支付", "我的订单", "用照片创建", "创建宠物",
    "添加宠物", "宠物档案", "试画", "结账", "付款", "用照片接回家",
]
for word in forbidden_zh:
    assert word.encode("utf-16le") not in code_and_data, f"Forbidden Chinese string in code/data: {word}"

# Parse .rsrc
rsrc = data[rsrc_rptr : rsrc_rptr + rsrc_rsize]
def read_dir(off):
    n_named, n_id = struct.unpack_from("<HH", rsrc, off + 12)
    entries = []
    pos = off + 16
    for _ in range(n_named + n_id):
        name_or_id, data_or_sub = struct.unpack_from("<II", rsrc, pos)
        pos += 8
        if name_or_id & 0x80000000:
            noff = name_or_id & 0x7FFFFFFF
            nlen = struct.unpack_from("<H", rsrc, noff)[0]
            key = rsrc[noff + 2 : noff + 2 + nlen * 2].decode("utf-16le")
        else:
            key = name_or_id
        entries.append((key, bool(data_or_sub & 0x80000000), data_or_sub & 0x7FFFFFFF))
    return entries

res_map = {}
for tkey, tis_dir, tval in read_dir(0):
    assert tis_dir and tkey not in res_map
    items = {}
    for ikey, iis_dir, ival in read_dir(tval):
        assert iis_dir and ikey not in items
        ((_, lis_dir, lval),) = read_dir(ival)
        assert not lis_dir
        rva, size, _, _ = struct.unpack_from("<IIII", rsrc, lval)
        assert 0 <= rva - rsrc_vaddr < rva - rsrc_vaddr + size <= len(rsrc)
        items[ikey] = rsrc[rva - rsrc_vaddr : rva - rsrc_vaddr + size]
    res_map[tkey] = items

looks = {600 + 32 * pet + item for pet in range(3) for item in range(1, 25)}
expected = {
    1: {501, 502, 503} | set(range(2000, 2000 + 3 * 17 * 8)),
    12: {1000 + 100 * pet + role for pet in range(3) for role in range(17)},
    21: {1000 + 100 * pet + role for pet in range(3) for role in (2, 12)},
    3: set(range(1, 6)), 14: {101}, 24: {1}, "WAVE": {102, 103, 104},
    10: set(range(201, 218)) | {301, 302} | set(range(401, 413)) | looks,
}
assert {kind: set(items) for kind, items in res_map.items()} == expected, "Unexpected PE resource IDs"
for kind, ident, raw in resources():
    assert res_map[kind][ident] == raw, f"Embedded bytes differ from source: {kind}/{ident}"

for ident, name in enumerate(ui_files, 401):
    ui_text = res_map[10][ident].decode("utf-8")
    for word in forbidden_zh:
        assert word not in ui_text, f"Forbidden string in {name}: {word}"
    # SVG namespaces and the intercepted WebView origin are local identifiers.
    stripped = ui_text.lower().replace("http://www.w3.org/2000/svg", "").replace("https://paw.local/", "")
    for token in [*forbidden_ascii, b"https://"]:
        assert token.decode().lower() not in stripped, f"Forbidden token in {name}: {token!r}"
print("校验通过，x64 GUI + WebView2，17 张动作图、3 套各 17 种光标（8 档分辨率）、日夜草坪、3 段叫声、12 个界面文件、72 张换装图及图标和清单。")
PY
}

verify_windows_app "$EXE" installed
if [[ -n "${PAW_PORTABLE_EXE:-}" ]]; then
    verify_windows_app "$PAW_PORTABLE_EXE" portable
fi

echo "==> 生成安装程序图标 PawTrio.ico"
"${python_cmd[@]}" -I "$BUILD_DIR/make_ico.py"

echo "==> 打包 Windows 安装程序 -> $OUTPUT"
if [[ ${OS:-} == Windows_NT ]]; then
    MSYS2_ARG_CONV_EXCL='*' makensis /V2 /INPUTCHARSET UTF8 "/DOUTPUT_FILE=$(cygpath -w "$OUTPUT")" "$(cygpath -w "$BUILD_DIR/installer.nsi")"
else
    makensis -V2 "-DOUTPUT_FILE=$OUTPUT" "$BUILD_DIR/installer.nsi"
fi

echo "==> 校验最终安装包"
"${python_cmd[@]}" -I - "$OUTPUT" "$EXE" "$WV2" <<'PY'
import lzma, pathlib, struct, sys, zlib

# NSIS /SOLID lzma stores a length-prefixed header followed by file blocks.
# Verify the actual payload locally without launching the installer.
setup, exe, dll = map(pathlib.Path, sys.argv[1:])
data = setup.read_bytes()
assert data[:2] == b"MZ"
pe = struct.unpack_from("<I", data, 0x3C)[0]
assert data[pe:pe+4] == b"PE\0\0" and struct.unpack_from("<H", data, pe+24+68)[0] == 2
assert zlib.crc32(data[512:-4]) == struct.unpack_from("<I", data, len(data)-4)[0], "NSIS CRC mismatch"
start = data.index(b"\xef\xbe\xad\xdeNullsoftInst") - 4
header_size, total_size = struct.unpack_from("<II", data, start + 20)
assert start + total_size == len(data), "Truncated NSIS archive"
props, dictionary = struct.unpack_from("<BI", data, start + 28)
filters = [dict(id=lzma.FILTER_LZMA1, dict_size=dictionary, lc=props%9, lp=props//9%5, pb=props//45)]
payload = lzma.decompress(data[start+33:-4], format=lzma.FORMAT_RAW, filters=filters)
assert struct.unpack_from("<I", payload)[0] == header_size
offset = header_size + 4
helper = exe.with_name("paw.exe")
pending = {p.stat().st_size: p for p in (exe, dll, helper)}
assert len(pending) == 3
while offset < len(payload):
    size = struct.unpack_from("<I", payload, offset)[0]
    offset += 4
    assert offset + size <= len(payload), "Truncated NSIS file"
    if size in pending:
        path = pending.pop(size)
        assert payload[offset:offset + size] == path.read_bytes(), f"Installer payload mismatch: {path.name}"
    offset += size
assert not pending, f"Missing installer payloads: {list(pending.values())}"
print("安装包校验通过，主程序、paw.exe 与 WebView2Loader.dll 内容一致。")
PY
file "$OUTPUT"
ls -lh "$OUTPUT"
"${sha_cmd[@]}" "$OUTPUT"
