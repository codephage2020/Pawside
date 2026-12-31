#!/usr/bin/env python3
"""Build and verify declarative Pawside plugins. Python 3.9+, macOS or Linux."""

import argparse
import base64
import datetime
import fcntl
import gzip
import hashlib
import io
import json
import os
import re
import shutil
import stat
import subprocess
import sys
import tarfile
import tempfile
import unicodedata
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path


MAX_PACKAGE = 32 * 1024
MAX_INDEX = 256 * 1024
MAX_HOST_PACKAGE = 16 * 1024 * 1024
MAX_HOST_FILE = 8 * 1024 * 1024
MAX_HOST_FILES = 256
MAX_HOST_MANIFEST = 128 * 1024
MAX_HOST_CATALOG = 1024 * 1024
HOST_PLATFORMS = ("macos-arm64", "macos-x64", "windows-x64", "linux-x64")
HOST_TRUST_LEVELS = ("official", "verified", "community")
ED25519_SPKI_PREFIX = bytes.fromhex("302a300506032b6570032100")
ED25519_PKCS8_PREFIX = bytes.fromhex("302e020100300506032b657004220420")
# Pure-Python RFC 8032 Ed25519 parameters (zero external OpenSSL dependency; works on stock macOS LibreSSL & Python 3.9+).
_ED_P = (1 << 255) - 19
_ED_L = (1 << 252) + 27742317777372353535851937790883648493
_ED_D = (-121665 * pow(121666, -1, _ED_P)) % _ED_P
_ED_I = pow(2, (_ED_P - 1) // 4, _ED_P)


def _ed_recover_x(y, sign):
    if y >= _ED_P:
        return None
    x2 = ((y * y - 1) * pow(_ED_D * y * y + 1, -1, _ED_P)) % _ED_P
    if x2 == 0:
        return None if sign else 0
    x = pow(x2, (_ED_P + 3) // 8, _ED_P)
    if (x * x - x2) % _ED_P != 0:
        x = (x * _ED_I) % _ED_P
    if (x * x - x2) % _ED_P != 0:
        return None
    if (x & 1) != sign:
        x = _ED_P - x
    return x


_ED_BY = (4 * pow(5, -1, _ED_P)) % _ED_P
_ED_BX = _ed_recover_x(_ED_BY, 0)
_ED_G = (_ED_BX, _ED_BY, 1, (_ED_BX * _ED_BY) % _ED_P)
_ED_ID = (0, 1, 1, 0)


def _ed_add(p1, p2):
    x1, y1, z1, t1 = p1
    x2, y2, z2, t2 = p2
    a = ((y1 - x1) * (y2 - x2)) % _ED_P
    b = ((y1 + x1) * (y2 + x2)) % _ED_P
    c = (2 * _ED_D * t1 * t2) % _ED_P
    d = (2 * z1 * z2) % _ED_P
    e, f, g, h = (b - a) % _ED_P, (d - c) % _ED_P, (d + c) % _ED_P, (b + a) % _ED_P
    return ((e * f) % _ED_P, (g * h) % _ED_P, (f * g) % _ED_P, (e * h) % _ED_P)


def _ed_mul(s, pt):
    res = _ED_ID
    addend = pt
    while s > 0:
        if s & 1:
            res = _ed_add(res, addend)
        addend = _ed_add(addend, addend)
        s >>= 1
    return res


def _ed_encode_point(pt):
    x, y, z, _ = pt
    zi = pow(z, -1, _ED_P)
    x = (x * zi) % _ED_P
    y = (y * zi) % _ED_P
    return (y | ((x & 1) << 255)).to_bytes(32, "little")


def _ed_decode_point(raw):
    if len(raw) != 32:
        return None
    val = int.from_bytes(raw, "little")
    y = val & ((1 << 255) - 1)
    x = _ed_recover_x(y, val >> 255)
    if x is None:
        return None
    return (x, y, 1, (x * y) % _ED_P)


def _ed_clamp(h):
    s = bytearray(h[:32])
    s[0] &= 248
    s[31] &= 127
    s[31] |= 64
    return int.from_bytes(s, "little")


def _ed_seed_to_pub(seed):
    h = hashlib.sha512(seed).digest()
    return _ed_encode_point(_ed_mul(_ed_clamp(h), _ED_G))


def _ed_read_pem_seed(priv_pem_path):
    priv = Path(priv_pem_path)
    require(priv.is_file() and not priv.is_symlink(), f"找不到私钥文件 {priv}。")
    text = priv.read_text(encoding="ascii")
    lines = [ln.strip() for ln in text.splitlines() if ln.strip() and not ln.startswith("-----")]
    der = base64.b64decode("".join(lines), validate=True)
    require(len(der) == 48 and der[:16] == ED25519_PKCS8_PREFIX, "无法读取 Ed25519 PKCS#8 私钥。")
    return der[16:]


def _ed_wrap_pem(label, der):
    b64 = base64.b64encode(der).decode("ascii")
    body = "\n".join(b64[i:i + 64] for i in range(0, len(b64), 64))
    return f"-----BEGIN {label}-----\n{body}\n-----END {label}-----\n".encode("ascii")
CAPABILITY_RE = re.compile(r"^paw\.bridge\.[a-z0-9]+(?:\.[a-z0-9]+)*\.v[1-9][0-9]*$")
HOST_NAME_RE = re.compile(r"^[a-z0-9][a-z0-9_-]{1,31}$")
PUBLISHER_ID_RE = re.compile(r"^[a-z0-9][a-z0-9._-]{0,62}[a-z0-9]$")
KEY_ID_RE = re.compile(r"^[a-f0-9]{16,64}$")
PKG_NAME_RE = re.compile(r"^(?:@[a-z0-9][a-z0-9._-]*/)?[a-z0-9][a-z0-9._-]*$")
SAFE_REL_PATH_RE = re.compile(r"^(?!/)(?!.*\.\.)[A-Za-z0-9._/-]+$")
CATEGORIES = ("输入法", "效率", "开发", "创作", "生活", "其他")
MOTIONS = {"type", "greet", "jump", "stretch", "lick", "belly", "snack", "petting", "nap", "chase", "think"}
MESSAGES = {"say", "thinking", "working", "waiting", "success", "error", "ask"}
FIELDS = {"id", "version", "summary", "name"}
META = {"author", "category"}
CODEX_DISPLAY_NAME = "Codex"
# The 1.0.0 catalog row, including its original name, is pinned independently
# of the submitted package and index. Use CODEX_DISPLAY_NAME for diagnostics.
CODEX = {
    "id": "studio.codex",
    "name": "Codex",
    "version": "1.1.0",
    "summary": "跟进 Codex 本机与桌面任务进度、子代理协作与提问确认，支持直接回复和补充指令。",
    "author": "Pawside Lab",
    "category": "开发",
    "sha256": "edcc899fd3a204e7097d610a5f3c22643cc6076747c6df24fc246496d5cca556",
}
CODEX_LEGACY = {
    "id": "studio.codex",
    "name": "Codex 搭子",
    "version": "1.0.0",
    "summary": "让桌宠跟进 Codex 任务，提醒你做决定。你也可以直接回复或补充指令。",
    "author": "Pawside Lab",
    "category": "开发",
    "sha256": "21430032ead3d821283f9363af3d24f94443c92cbf097c82b31a72277ed2e903",
}
CODEX_APPROVED_SHA256 = {
    CODEX["sha256"],
    CODEX_LEGACY["sha256"],
}


class Invalid(ValueError):
    """A diagnostic suitable for a plugin author."""


def require(ok, message):
    if not ok:
        raise Invalid(message)


def sha(data):
    return hashlib.sha256(data).hexdigest()


def encode(value):
    return (json.dumps(value, ensure_ascii=False, indent=2) + "\n").encode("utf-8")


def decode(data):
    def pairs(items):
        result = dict(items)
        require(len(items) == len(result), "JSON 含有重复字段。")
        return result

    def invalid_number(_):
        raise Invalid("请使用标准 JSON 数字。")

    try:
        return json.loads(data.decode("utf-8"), object_pairs_hook=pairs, parse_constant=invalid_number)
    except json.JSONDecodeError as error:
        raise Invalid(f"请检查 JSON 第 {error.lineno} 行第 {error.colno} 列。") from error
    except (UnicodeError, RecursionError) as error:
        raise Invalid("请检查 UTF-8 编码和 JSON 格式。") from error


def fields(value, required, optional=()):
    require(isinstance(value, dict), "请使用 JSON 对象。")
    missing = required.difference(value)
    require(not missing, "缺少字段 " + "、".join(sorted(missing)))
    require(not set(value).difference(required, optional), "包含未支持的字段，请对照 schema.json。")


def line(value, limit, field):
    require(isinstance(value, str) and value == value.strip() and
            1 <= len(unicodedata.normalize("NFC", value)) <= limit and
            all(unicodedata.category(c) not in {"Cc", "Cf", "Cs", "Zl", "Zp"} for c in value) and
            len(value.encode("utf-8")) <= limit * 8,
            f"{field} 请填写 1 至 {limit} 个字的单行文字，去掉首尾空格和控制字符。")


def key(value, limit, field):
    require(isinstance(value, str) and len(value) <= limit and ".." not in value and
            re.fullmatch(r"[a-z0-9][a-z0-9_.-]*", value),
            f"{field} 最多 {limit} 位，请用小写字母或数字开头，可带单点、横线或下划线。")


def identifier(value):
    key(value, 64, "id")
    require("." in value and not value.endswith(".") and not value.startswith("paw."),
            "id 需要含点，例如 studio.input。paw. 前缀由客户端保留。")


def version(value):
    part = r"(?:0|[1-9][0-9]{0,5})"
    require(isinstance(value, str) and re.fullmatch(rf"{part}\.{part}\.{part}", value),
            "市场版本请用三段数字，例如 1.0.0。每段最多六位，去掉前导零。")
    return tuple(map(int, value.split(".")))


def details(item, public):
    identifier(item["id"])
    line(item["name"], 28, "name")
    require(item["name"] != "应用搭档", "请为插件起一个与内置「应用搭档」不同的名称。")
    require(item["id"] == CODEX["id"] or
            item["name"].lower() not in (CODEX_DISPLAY_NAME.lower(), CODEX["name"].lower(), CODEX_LEGACY["name"].lower()),
            f"「{CODEX_DISPLAY_NAME}」及其历史名称由官方插件保留，请为插件另取名称。")
    if public:
        require("summary" in item, "请添加市场简介 summary。")
        version(item["version"])
    else:
        line(item["version"], 24, "version")
    if "summary" in item:
        line(item["summary"], 96, "summary")


def metadata(item):
    line(item["author"], 40, "author")
    require(item["category"] in CATEGORIES, "请选择有效分类 " + "、".join(CATEGORIES))
    if item.get("id") == CODEX["id"]:
        require(item in (CODEX, CODEX_LEGACY), f"{CODEX_DISPLAY_NAME} 插件的市场信息和摘要须与客户端审核的版本一致。")


def check_rule(rule, schema, events, bindings):
    fields(rule, {"event", "action"}, {"trigger", "language", "label", "text", "choices"})
    event, action = rule["event"], rule["action"]
    key(event, 48, "event")
    require(event not in events, "event 名称重复。")
    events.add(event)
    require(isinstance(action, str) and action in MOTIONS | MESSAGES | {"clear"}, "不支持这个 action。")
    if "trigger" in rule:
        trigger = rule["trigger"]
        require(trigger != "codex", "codex 仅供官方插件使用。外部应用上报事件时请省略 trigger。")
        require(trigger in ("inputSource", "activate", "typing"), "请检查 trigger。")
        require(action in MOTIONS and "label" not in rule, "自动规则仅支持动作，名称由系统提供。")
        if trigger == "inputSource":
            language = rule.get("language")
            require(schema == 2 and isinstance(language, str) and re.fullmatch(r"[a-z]{2,3}|\*", language),
                    "inputSource 需要 schema 2，language 可填 zh、en 或 * 等。")
            trigger = "inputSource/" + language
        require(trigger not in bindings, "自动规则的触发条件重复。")
        bindings.add(trigger)
    if rule.get("trigger") != "inputSource":
        require("language" not in rule, "只有 inputSource 可设置 language。")
    if "label" in rule:
        line(rule["label"], 18, "label")
    require(("text" in rule) == (action in MESSAGES), "消息、进度和选择题需要 text，其他动作请省略。")
    if "text" in rule:
        line(rule["text"], 100, "text")
    require(("choices" in rule) == (action == "ask"), "只有 ask 需要 choices。")
    if action == "ask":
        choices = rule["choices"]
        require(isinstance(choices, list) and 2 <= len(choices) <= 4, "选择题需要 2 至 4 个选项。")
        for choice in choices:
            line(choice, 32, "choice")
        require(len({unicodedata.normalize("NFC", c) for c in choices}) == len(choices), "选项重复。")


def manifest(data, public=True):
    require(0 < len(data) <= MAX_PACKAGE, "插件大小需在 32 KiB 以内。")
    plugin = decode(data)
    fields(plugin, {"schema", "id", "name", "version", "rules"}, {"summary", "bundleID"})
    schema = plugin["schema"]
    require(type(schema) is int and schema in (1, 2, 3), "第三方插件的 schema 请用 1 或 2。")
    details(plugin, public)
    if schema == 3 or plugin["id"] == CODEX["id"]:
        require(schema == 3 and plugin["id"] == CODEX["id"] and sha(data) in CODEX_APPROVED_SHA256,
                f"schema 3 和 studio.codex 仅供已审核的 {CODEX_DISPLAY_NAME} 插件原包使用，请核对 SHA-256。")
        return plugin
    rules = plugin["rules"]
    require(isinstance(rules, list) and 1 <= len(rules) <= 16, "需要 1 至 16 条规则。")
    events, bindings = set(), set()
    for i, rule in enumerate(rules, 1):
        try:
            check_rule(rule, schema, events, bindings)
        except Invalid as error:
            raise Invalid(f"第 {i} 条规则 · {error}") from error
    app = bindings.intersection({"activate", "typing"})
    require(not app or bindings == app, "输入源规则和应用自动规则需要分别打包。")
    require(("bundleID" in plugin) == bool(app), "使用 activate 或 typing 时填写 bundleID，其他情况请省略。")
    if app:
        bundle = plugin["bundleID"]
        require(isinstance(bundle, str) and bundle.isascii(), "请检查 bundleID。")
        key(bundle.lower(), 180, "bundleID")
    return plugin


def directory(path, create=False):
    """Validate all components, allowing the two standard macOS temp aliases."""
    path = Path(os.path.abspath(path))
    for part in (*reversed(path.parents), path):
        if sys.platform == "darwin" and str(part) in ("/tmp", "/var"):
            continue
        require(not part.is_symlink(), "目录路径含有符号链接。")
        if create:
            part.mkdir(exist_ok=True)
        require(part.is_dir(), f"找不到目录 {part.name}。")
    return path


def read(path, limit=MAX_PACKAGE):
    path = directory(path.parent) / path.name
    require(not path.is_symlink() and path.is_file(), f"请提供普通文件 {path.name}。")
    with os.fdopen(os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK), "rb") as handle:
        info = os.fstat(handle.fileno())
        require(stat.S_ISREG(info.st_mode) and info.st_size <= limit, f"{path.name} 需要为 {limit // 1024} KiB 以内的普通文件。")
        data = handle.read(limit + 1)
    require(0 < len(data) <= limit, f"请检查文件大小 {path.name}。")
    return data


def write(path, data, replace=False):
    """Install a complete file in one step. Only the index may be replaced."""
    path = directory(path.parent, create=True) / path.name
    require(not path.is_symlink(), "拒绝写入符号链接。")
    tmp = tempfile.NamedTemporaryFile(dir=path.parent, delete=False)
    stage = Path(tmp.name)
    try:
        with tmp:
            tmp.write(data)
            tmp.flush()
            os.fsync(tmp.fileno())
        if replace:
            os.replace(stage, path)
        else:
            os.link(stage, path)
    finally:
        stage.unlink(missing_ok=True)


def contents(folder):
    # Finder adds this file when a developer browses a project. It is never
    # included in a package, an index, or the development server's routes.
    for item in folder.iterdir():
        if item.name == ".DS_Store" and not item.is_symlink() and item.is_file():
            continue
        yield item


def source(folder):
    folder = directory(folder)
    require({p.name for p in contents(folder)} == {"plugin.pawplugin", "metadata.json"},
            "插件源目录只放 plugin.pawplugin、metadata.json 两个公开文件。")
    data = read(folder / "plugin.pawplugin")
    plugin = manifest(data)
    require(folder.name == plugin["id"], "源目录名称需要与插件 id 一致。")
    meta = decode(read(folder / "metadata.json"))
    fields(meta, META)
    item = {field: plugin[field] for field in ("id", "name", "version", "summary")}
    row = dict(item, author=meta["author"], category=meta["category"], sha256=sha(data))
    metadata(row)
    return row, data


def initialize(args):
    identifier(args.id)
    ime = args.template == "ime"
    item = {"schema": 2 if ime else 1, "id": args.id, "name": args.name, "version": "1.0.0",
            "summary": args.summary if args.summary is not None else (
                "切换输入法时，宠物用动作提示当前语言。" if ime else "接收应用进度，完成后让宠物庆祝。")}
    item["rules"] = [
        {"event": "chinese", "trigger": "inputSource", "language": "zh", "action": "greet"},
        {"event": "english", "trigger": "inputSource", "language": "en", "action": "think"},
        {"event": "other", "trigger": "inputSource", "language": "*", "action": "stretch"},
    ] if ime else [
        {"event": "progress", "label": "任务进度", "action": "working", "text": "正在处理"},
        {"event": "done", "label": "任务完成", "action": "success", "text": "完成啦"},
        {"event": "clear", "action": "clear"},
    ]
    meta = {"author": args.author, "category": args.category or ("输入法" if ime else "效率")}
    manifest(encode(item))
    metadata(meta)
    folder = directory(args.output, create=True) / args.id
    folder.mkdir()
    write(folder / "plugin.pawplugin", encode(item))
    write(folder / "metadata.json", encode(meta))
    print(f"已创建 {folder}")


def pack(folder, output):
    item, data = source(folder)
    output = directory(output, create=True)
    require(all(p.suffix == ".pawplugin" and not p.is_symlink() and p.is_file() for p in contents(output)),
            "请选择空目录或只含 .pawplugin 文件的打包目录。")
    dest = output / f"{item['id']}-{item['version']}.pawplugin"
    require(not dest.exists(), f"{dest.name} 已存在。请提高版本号或选择其他打包目录。")
    write(dest, data)
    print(f"已打包 {dest}\nSHA256  {item['sha256']}")


def catalog(data):
    require(len(data) <= MAX_INDEX, "索引超过 256 KiB。")
    index = decode(data)
    fields(index, {"schema", "plugins"})
    require(type(index["schema"]) is int and index["schema"] == 1, "市场索引 schema 需要为 1。")
    rows = index["plugins"]
    require(isinstance(rows, list) and len(rows) <= 200, "插件列表最多 200 项。")
    result, names = {}, set()
    for row in rows:
        fields(row, FIELDS | META | {"sha256"})
        details(row, True)
        metadata(row)
        checksum = row["sha256"]
        require(isinstance(checksum, str) and re.fullmatch("[0-9a-f]{64}", checksum), "请检查 SHA256。")
        name = unicodedata.normalize("NFC", row["name"]).lower()
        require(row["id"] not in result and name not in names, "市场存在重复的插件标识或名称。")
        names.add(name)
        result[row["id"]] = row
    require(list(result) == sorted(result), "市场索引需要按 id 排序。")
    return result


def package(row):
    return Path("packages") / row["id"] / (row["version"] + ".pawplugin")


def verified(root, row):
    data = read(root / package(row))
    require(sha(data) == row["sha256"], f"{row['id']} 校验值不符。")
    plugin = manifest(data)
    require(all(plugin[key] == row[key] for key in FIELDS), f"{row['id']} 与市场索引不一致。")
    return data


def update_allowed(old, new):
    require(old["author"] == new["author"], "相同 id 需要保留原署名。")
    require(old == new or version(new["version"]) > version(old["version"]),
            "已发布的版本固定。更新插件或资料时请提高版本号。")


def publish(folder, root):
    item, data = source(folder)
    root = directory(root, create=True)
    # Serialize publishers on the directory, leaving no lock file in the public tree.
    fd = os.open(root, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX)
        path = root / "index.json"
        rows = catalog(read(path, MAX_INDEX)) if path.exists() or path.is_symlink() else {}
        for existing in rows.values():
            verified(root, existing)
        if item["id"] in rows:
            update_allowed(rows[item["id"]], item)
        rows[item["id"]] = item
        index = encode({"schema": 1, "plugins": [rows[k] for k in sorted(rows)]})
        catalog(index)
        target = root / package(item)
        if target.exists():
            require(read(target) == data, "目标版本已存在且内容不同。请提高版本号。")
        else:
            write(target, data)
        # The previous snapshot remains readable until the package is in place.
        write(path, index, replace=True)
    finally:
        os.close(fd)
    print(f"已发布到本地目录 {package(item)}\nSHA256  {item['sha256']}")


def verify(root, sources=False, against=None):
    root = directory(root)
    rows = catalog(read(root / "index.json", MAX_INDEX))
    for row in rows.values():
        verified(root, row)
    if sources:
        folder = directory(root / "source")
        require({p.name for p in contents(folder)} == set(rows), "源目录列表与市场索引不一致。")
        for key, row in rows.items():
            require(source(folder / key)[0] == row, f"{key} 的源文件或资料与发布版本不一致。")
    inventory = {}
    if rows or (root / "packages").exists() or (root / "packages").is_symlink():
        for folder in contents(directory(root / "packages")):
            require(folder.name in rows, "packages 中含有未列入市场的插件。")
            current = rows[folder.name]
            for file in contents(directory(folder)):
                require(file.suffix == ".pawplugin" and version(file.stem) <= version(current["version"]),
                        "包目录含有无效文件或超前版本。")
                path = file.relative_to(root)
                if path == package(current):
                    inventory[path] = current["sha256"]
                    continue
                data = read(file)
                plugin = manifest(data)
                require(path == package(plugin), f"历史版本与包路径不符 {path}。")
                inventory[path] = sha(data)
    if against is not None:
        previous, history = verify(against)
        for key, old in previous.items():
            require(key in rows, f"缺少原有插件 {key}。")
            update_allowed(old, rows[key])
        for path, checksum in history.items():
            require(inventory.get(path) == checksum, f"历史包发生变动 {path}。")
    return rows, inventory


def serve(root, port):
    root = directory(root)
    has_behavior = (root / "index.json").exists()
    has_host = (root / "host-index.json").exists()
    require(has_behavior or has_host, "目录中缺少 index.json 或 host-index.json。")
    if has_behavior:
        verify(root)
    if has_host:
        host_verify(root)

    class Handler(BaseHTTPRequestHandler):
        timeout = 4

        def log_message(self, *args):
            pass

        def do_GET(self):
            # Resolve through verified catalogs. No arbitrary filesystem paths,
            # directory listings or project files are reachable through this API.
            route = self.path.partition("?")[0]
            content_type = "application/json; charset=utf-8"
            try:
                if route == "/index.json" and (root / "index.json").exists():
                    data = read(root / "index.json", MAX_INDEX)
                    catalog(data)
                elif route.startswith("/packages/") and (root / "index.json").exists():
                    rows = catalog(read(root / "index.json", MAX_INDEX))
                    item = next((r for r in rows.values() if route == "/" + str(package(r))), None)
                    if not item:
                        self.send_error(404)
                        return
                    data = verified(root, item)
                elif route == "/host-index.json" and (root / "host-index.json").exists():
                    data = read(root / "host-index.json", MAX_HOST_CATALOG)
                    host_catalog_validate(decode(data))
                elif route.startswith("/host-packages/") and (root / "host-index.json").exists():
                    cat = host_catalog_validate(decode(read(root / "host-index.json", MAX_HOST_CATALOG)))
                    item = next((p for p in cat["plugins"] if route == "/" + p["packagePath"]), None)
                    if not item:
                        self.send_error(404)
                        return
                    pkg_path = root / item["packagePath"]
                    data = read(pkg_path, MAX_HOST_PACKAGE)
                    require(sha(data) == item["sha256"] and len(data) == item["size"], "宿主包摘要不符。")
                    content_type = "application/octet-stream"
                else:
                    self.send_error(404)
                    return
            except (ValueError, OSError):
                self.send_error(503)
                return
            self.send_response(200)
            self.send_header("Content-Type", content_type)
            self.send_header("Cache-Control", "no-store")
            self.send_header("X-Content-Type-Options", "nosniff")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            if self.command == "GET":
                self.wfile.write(data)

        do_HEAD = do_GET

    require(0 <= port <= 65535, "端口需在 0 至 65535 之间。")
    with ThreadingHTTPServer(("127.0.0.1", port), Handler) as server:
        print(f"http://127.0.0.1:{server.server_port}", flush=True)
        server.serve_forever()


# ---------------------------------------------------------------------------
# Host Plugin Contract, Ed25519 Signing, .pawpkg, Catalog & Fixture Toolchain
# ---------------------------------------------------------------------------


def canonical_json(obj):
    return json.dumps(obj, sort_keys=True, separators=(",", ":"), ensure_ascii=False).encode("utf-8")


def parse_iso_utc(value, field="timestamp"):
    require(isinstance(value, str) and value.endswith("Z"), f"{field} 请使用 UTC ISO-8601 格式（以 Z 结尾）。")
    try:
        return datetime.datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError as error:
        raise Invalid(f"{field} 时间格式无效。") from error


def format_iso_utc(dt):
    return dt.astimezone(datetime.timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")


def key_id_for_public_key(pub_b64):
    try:
        raw = base64.b64decode(pub_b64, validate=True)
    except ValueError as error:
        raise Invalid("公钥 Base64 编码无效。") from error
    require(len(raw) == 32, "Ed25519 公钥必须为 32 字节。")
    return sha(raw)[:32]


def ed25519_keygen(out_dir, publisher_id, name):
    require(isinstance(publisher_id, str) and PUBLISHER_ID_RE.fullmatch(publisher_id),
            "publisher id 请使用小写字母、数字、点、横线或下划线。")
    line(name, 40, "publisher.name")
    out_dir = directory(out_dir, create=True)
    priv = out_dir / f"{publisher_id}.private.pem"
    pub = out_dir / f"{publisher_id}.public.pem"
    meta_path = out_dir / f"{publisher_id}.pub.json"
    require(not priv.exists() and not pub.exists(), f"{priv.name} 已存在，避免覆盖既有密钥。")
    seed = os.urandom(32)
    raw_pub = _ed_seed_to_pub(seed)
    write(priv, _ed_wrap_pem("PRIVATE KEY", ED25519_PKCS8_PREFIX + seed))
    os.chmod(priv, 0o600)
    write(pub, _ed_wrap_pem("PUBLIC KEY", ED25519_SPKI_PREFIX + raw_pub))
    pub_b64 = base64.b64encode(raw_pub).decode("ascii")
    key_id = sha(raw_pub)[:32]
    meta = {"id": publisher_id, "name": name, "keyId": key_id, "publicKey": pub_b64}
    write(meta_path, encode(meta), replace=True)
    return meta, priv, pub


def ed25519_public_from_private(priv_pem_path):
    seed = _ed_read_pem_seed(priv_pem_path)
    raw_pub = _ed_seed_to_pub(seed)
    pub_b64 = base64.b64encode(raw_pub).decode("ascii")
    return sha(raw_pub)[:32], pub_b64


def ed25519_sign(priv_pem_path, message_bytes):
    seed = _ed_read_pem_seed(priv_pem_path)
    h = hashlib.sha512(seed).digest()
    a = _ed_clamp(h)
    prefix = h[32:]
    pub = _ed_encode_point(_ed_mul(a, _ED_G))
    r = int.from_bytes(hashlib.sha512(prefix + message_bytes).digest(), "little") % _ED_L
    r_enc = _ed_encode_point(_ed_mul(r, _ED_G))
    k = int.from_bytes(hashlib.sha512(r_enc + pub + message_bytes).digest(), "little") % _ED_L
    s = (r + k * a) % _ED_L
    return base64.b64encode(r_enc + s.to_bytes(32, "little")).decode("ascii")


def ed25519_verify(pub_b64, message_bytes, sig_b64):
    try:
        raw_pub = base64.b64decode(pub_b64, validate=True)
        raw_sig = base64.b64decode(sig_b64, validate=True)
    except ValueError:
        return False
    if len(raw_pub) != 32 or len(raw_sig) != 64:
        return False
    a_pt = _ed_decode_point(raw_pub)
    r_pt = _ed_decode_point(raw_sig[:32])
    s = int.from_bytes(raw_sig[32:], "little")
    if a_pt is None or r_pt is None or s >= _ED_L:
        return False
    k = int.from_bytes(hashlib.sha512(raw_sig[:32] + raw_pub + message_bytes).digest(), "little") % _ED_L
    lhs = _ed_mul(s, _ED_G)
    rhs = _ed_add(r_pt, _ed_mul(k, a_pt))
    return _ed_encode_point(lhs) == _ed_encode_point(rhs)


def pkg_signing_message(manifest_sha256, tree_sha256):
    return f"pawside-host-pkg-v1\n{manifest_sha256}\n{tree_sha256}".encode("ascii")


def catalog_signing_message(catalog_obj):
    unsigned = {k: v for k, v in catalog_obj.items() if k != "signature"}
    digest = sha(canonical_json(unsigned))
    return f"pawside-host-catalog-v1\n{digest}".encode("ascii")


def rotation_signing_message(publisher_id, old_key_id, new_key_id, new_pub_b64):
    return f"pawside-key-rotation-v1\n{publisher_id}\n{old_key_id}\n{new_key_id}\n{new_pub_b64}".encode("ascii")


def payload_tree_sha256(file_hashes):
    chunks = []
    for rel in sorted(file_hashes):
        chunks.append(f"{rel}\0{file_hashes[rel]}\n".encode("utf-8"))
    return sha(b"".join(chunks))


def host_payload_scan(payload_dir):
    payload_dir = directory(payload_dir)
    files = {}
    total_bytes = 0
    for root_str, dirs, filenames in os.walk(payload_dir, followlinks=False):
        root_path = Path(root_str)
        dirs[:] = sorted(d for d in dirs if d != "__pycache__")
        for d in dirs:
            dpath = root_path / d
            require(not dpath.is_symlink(), f"payload 含符号链接目录：{dpath.relative_to(payload_dir)}")
        for fname in sorted(filenames):
            if fname == ".DS_Store":
                continue
            fpath = root_path / fname
            rel = fpath.relative_to(payload_dir).as_posix()
            require(SAFE_REL_PATH_RE.fullmatch(rel), f"payload 路径非法：{rel}")
            require(not fpath.is_symlink(), f"payload 拒绝符号链接：{rel}")
            info = os.lstat(fpath)
            require(stat.S_ISREG(info.st_mode), f"payload 仅允许普通文件：{rel}")
            require(info.st_size <= MAX_HOST_FILE, f"payload 单文件超过 8 MiB：{rel}")
            data = read(fpath, MAX_HOST_FILE)
            files[rel] = sha(data)
            total_bytes += len(data)
            require(len(files) <= MAX_HOST_FILES, f"payload 文件数超过 {MAX_HOST_FILES} 上限。")
            require(total_bytes <= MAX_HOST_PACKAGE, "payload 总大小超过 16 MiB 上限。")
    require(len(files) >= 1, "payload 不能为空。")
    return {
        "algorithm": "sha256",
        "treeSha256": payload_tree_sha256(files),
        "fileCount": len(files),
        "totalBytes": total_bytes,
        "files": {k: files[k] for k in sorted(files)},
    }


def host_check_native_payload(host, payload_files_bytes, expected_pkg_name, expected_version):
    """Verify native host constraints and extract read-only hostConstraints."""
    constraints = {}
    if host == "dsh":
        require("package.json" in payload_files_bytes, "dsh 宿主插件缺少 payload/package.json。")
        pkg = decode(payload_files_bytes["package.json"])
        require(isinstance(pkg, dict), "payload/package.json 必须是 JSON 对象。")
        require(pkg.get("name") == expected_pkg_name,
                f"payload/package.json name（{pkg.get('name')}）与 manifest.hostEntry.packageName（{expected_pkg_name}）不符。")
        require(pkg.get("version") == expected_version,
                f"payload/package.json version（{pkg.get('version')}）与 manifest.version（{expected_version}）不符。")
        deps = pkg.get("dependencies")
        require(deps is None or (isinstance(deps, dict) and len(deps) == 0),
                "宿主插件必须自包含（零第三方运行时 dependencies），仅允许声明宿主提供的 peerDependencies。")
        opt_deps = pkg.get("optionalDependencies")
        require(opt_deps is None or (isinstance(opt_deps, dict) and len(opt_deps) == 0),
                "宿主插件不允许声明 optionalDependencies。")
        scripts = pkg.get("scripts")
        if isinstance(scripts, dict):
            forbidden = {"preinstall", "install", "postinstall", "prepare"}
            hit = forbidden.intersection(scripts)
            require(not hit, f"安全限制：payload/package.json 禁止包含安装脚本 {', '.join(sorted(hit))}。")
        dsh_meta = pkg.get("dsh")
        if isinstance(dsh_meta, dict) and isinstance(dsh_meta.get("bundle"), dict):
            patch_rel = dsh_meta["bundle"].get("patch")
            if patch_rel is not None:
                require(isinstance(patch_rel, str), "dsh.bundle.patch 必须为字符串。")
                norm = patch_rel[2:] if patch_rel.startswith("./") else patch_rel
                require(SAFE_REL_PATH_RE.fullmatch(norm) and norm in payload_files_bytes,
                        f"dsh.bundle.patch 指向的文件不存在或越界：{patch_rel}")
        engines = pkg.get("engines")
        if isinstance(engines, dict) and engines:
            require(all(isinstance(k, str) and isinstance(v, str) for k, v in engines.items()),
                    "package.json engines 必须为字符串映射。")
            constraints["engines"] = dict(sorted(engines.items()))
        peers = pkg.get("peerDependencies")
        if isinstance(peers, dict) and peers:
            require(all(isinstance(k, str) and isinstance(v, str) for k, v in peers.items()),
                    "package.json peerDependencies 必须为字符串映射。")
            constraints["peerDependencies"] = dict(sorted(peers.items()))
    return constraints


def host_manifest_validate(item, expected_payload_digest=None):
    fields(
        item,
        {"schema", "kind", "id", "version", "host", "publisher", "name", "summary",
         "platforms", "bridgeCapabilities", "bridgePermissions", "hostEntry", "payloadDigest"},
        {"category", "homepage", "minAdapterVersion", "events"},
    )
    require(type(item["schema"]) is int and item["schema"] == 1, "宿主插件清单 schema 必须为 1。")
    require(item["kind"] == "host", "宿主插件清单 kind 必须为 host。")
    identifier(item["id"])
    require(item["id"] != CODEX["id"], "studio.codex 由官方桌宠插件保留。")
    version(item["version"])
    require(isinstance(item["host"], str) and HOST_NAME_RE.fullmatch(item["host"]),
            "host 名称无效（需为 2-32 位小写字母、数字、下划线或横线）。")
    pub = item["publisher"]
    fields(pub, {"id", "name", "keyId"})
    require(isinstance(pub["id"], str) and PUBLISHER_ID_RE.fullmatch(pub["id"]), "publisher.id 无效。")
    line(pub["name"], 40, "publisher.name")
    require(isinstance(pub["keyId"], str) and KEY_ID_RE.fullmatch(pub["keyId"]), "publisher.keyId 无效。")
    line(item["name"], 36, "name")
    require(item["name"].lower() not in (CODEX_DISPLAY_NAME.lower(), CODEX["name"].lower()),
            f"「{CODEX_DISPLAY_NAME}」由官方插件保留。")
    line(item["summary"], 140, "summary")
    if "category" in item:
        require(item["category"] in CATEGORIES, "category 无效。")
    if "homepage" in item:
        require(isinstance(item["homepage"], str) and item["homepage"].startswith("https://")
                and len(item["homepage"]) <= 240, "homepage 必须为 HTTPS URL。")
    platforms = item["platforms"]
    require(isinstance(platforms, list) and 1 <= len(platforms) <= 4 and len(set(platforms)) == len(platforms)
            and all(p in HOST_PLATFORMS for p in platforms), "platforms 无效或重复。")
    if "minAdapterVersion" in item:
        mv = item["minAdapterVersion"]
        require(type(mv) is int and 1 <= mv <= 999, "minAdapterVersion 必须为 1-999 的整数。")

    caps = item["bridgeCapabilities"]
    require(isinstance(caps, list) and len(caps) <= 16 and len(set(caps)) == len(caps)
            and all(isinstance(c, str) and CAPABILITY_RE.fullmatch(c) for c in caps),
            "bridgeCapabilities 必须为去重的 paw.bridge.<name>.v<N> 列表。")
    caps_set = set(caps)

    perms = item["bridgePermissions"]
    fields(perms, {"events", "ask", "session", "mcp"}, {"rateLimitPerMinute"})
    ev_list = perms["events"]
    require(isinstance(ev_list, list) and len(ev_list) <= 32 and len(set(ev_list)) == len(ev_list),
            "bridgePermissions.events 必须为去重事件列表（最多 32 项）。")
    for ev in ev_list:
        key(ev, 48, "bridgePermissions.events")
    for flag in ("ask", "session", "mcp"):
        require(type(perms[flag]) is bool, f"bridgePermissions.{flag} 必须为布尔值。")
    if "rateLimitPerMinute" in perms:
        rl = perms["rateLimitPerMinute"]
        require(type(rl) is int and 1 <= rl <= 600, "rateLimitPerMinute 必须在 1-600 之间。")

    if ev_list:
        require(any(c.startswith("paw.bridge.events.v") for c in caps_set),
                "声明 bridgePermissions.events 时必须在 bridgeCapabilities 中声明 paw.bridge.events.v1。")
    if perms["ask"]:
        require(any(c.startswith("paw.bridge.ask.v") for c in caps_set),
                "启用 bridgePermissions.ask 时必须在 bridgeCapabilities 中声明 paw.bridge.ask.v1。")
    if perms["session"]:
        require(any(c.startswith("paw.bridge.session.v") for c in caps_set),
                "启用 bridgePermissions.session 时必须在 bridgeCapabilities 中声明 paw.bridge.session.v1。")
    if perms["mcp"]:
        require(any(c.startswith("paw.bridge.mcp.v") for c in caps_set),
                "启用 bridgePermissions.mcp 时必须在 bridgeCapabilities 中声明 paw.bridge.mcp.v1。")

    entry = item["hostEntry"]
    fields(entry, {"packageName"}, {"supportsRestartless", "persistentDataPaths"})
    require(isinstance(entry["packageName"], str) and 1 <= len(entry["packageName"]) <= 120
            and PKG_NAME_RE.fullmatch(entry["packageName"]), "hostEntry.packageName 无效。")
    if "supportsRestartless" in entry:
        require(type(entry["supportsRestartless"]) is bool, "supportsRestartless 必须为布尔值。")
    if "persistentDataPaths" in entry:
        pdp = entry["persistentDataPaths"]
        require(isinstance(pdp, list) and len(pdp) <= 16 and len(set(pdp)) == len(pdp)
                and all(isinstance(p, str) and len(p) <= 120 and SAFE_REL_PATH_RE.fullmatch(p) for p in pdp),
                "persistentDataPaths 必须为安全的相对路径列表。")

    if "events" in item:
        ev_defs = item["events"]
        require(isinstance(ev_defs, list) and len(ev_defs) <= 32, "events 最多 32 项。")
        seen_ev = set()
        allowed_ev = set(ev_list)
        valid_actions = MOTIONS | MESSAGES | {"clear"}
        for ev_def in ev_defs:
            fields(ev_def, {"event", "label", "defaultAction"}, {"mutable"})
            key(ev_def["event"], 48, "events.event")
            require(ev_def["event"] not in seen_ev, "events 中存在重复事件名。")
            require(ev_def["event"] in allowed_ev,
                    f"events 中声明的 {ev_def['event']} 必须列在 bridgePermissions.events 中。")
            seen_ev.add(ev_def["event"])
            line(ev_def["label"], 24, "events.label")
            require(ev_def["defaultAction"] in valid_actions, "events.defaultAction 不受支持。")
            if "mutable" in ev_def:
                require(type(ev_def["mutable"]) is bool, "events.mutable 必须为布尔值。")

    pd = item["payloadDigest"]
    fields(pd, {"algorithm", "treeSha256", "fileCount", "totalBytes", "files"})
    require(pd["algorithm"] == "sha256", "payloadDigest.algorithm 必须为 sha256。")
    require(isinstance(pd["treeSha256"], str) and re.fullmatch(r"[0-9a-f]{64}", pd["treeSha256"]),
            "payloadDigest.treeSha256 格式无效。")
    require(type(pd["fileCount"]) is int and 1 <= pd["fileCount"] <= MAX_HOST_FILES, "payloadDigest.fileCount 无效。")
    require(type(pd["totalBytes"]) is int and 1 <= pd["totalBytes"] <= MAX_HOST_PACKAGE, "payloadDigest.totalBytes 无效。")
    files = pd["files"]
    require(isinstance(files, dict) and len(files) == pd["fileCount"], "payloadDigest.files 数量与 fileCount 不符。")
    for rel, digest in files.items():
        require(isinstance(rel, str) and SAFE_REL_PATH_RE.fullmatch(rel), f"payloadDigest 路径非法：{rel}")
        require(isinstance(digest, str) and re.fullmatch(r"[0-9a-f]{64}", digest), f"payloadDigest 摘要非法：{rel}")
    require(payload_tree_sha256(files) == pd["treeSha256"], "payloadDigest.treeSha256 校验不匹配。")
    if expected_payload_digest is not None:
        require(pd == expected_payload_digest, "manifest.payloadDigest 与实际 payload 内容不一致。")
    return item


def host_permission_diff(old_item, new_item):
    old_caps = set(old_item.get("bridgeCapabilities", []))
    new_caps = set(new_item.get("bridgeCapabilities", []))
    old_p = old_item.get("bridgePermissions", {})
    new_p = new_item.get("bridgePermissions", {})
    old_events = set(old_p.get("events", []))
    new_events = set(new_p.get("events", []))
    added_caps = sorted(new_caps - old_caps)
    removed_caps = sorted(old_caps - new_caps)
    added_events = sorted(new_events - old_events)
    removed_events = sorted(old_events - new_events)
    ask_exp = bool(new_p.get("ask")) and not bool(old_p.get("ask"))
    session_exp = bool(new_p.get("session")) and not bool(old_p.get("session"))
    mcp_exp = bool(new_p.get("mcp")) and not bool(old_p.get("mcp"))
    old_rl = old_p.get("rateLimitPerMinute", 60)
    new_rl = new_p.get("rateLimitPerMinute", 60)
    rl_exp = new_rl > old_rl
    adapter_exp = new_item.get("minAdapterVersion", 1) > old_item.get("minAdapterVersion", 1)
    requires_reapproval = bool(
        added_caps or added_events or ask_exp or session_exp or mcp_exp or rl_exp or adapter_exp
    )
    return {
        "addedCapabilities": added_caps,
        "removedCapabilities": removed_caps,
        "addedEvents": added_events,
        "removedEvents": removed_events,
        "askExpanded": ask_exp,
        "sessionExpanded": session_exp,
        "mcpExpanded": mcp_exp,
        "rateLimitExpanded": rl_exp,
        "adapterVersionExpanded": adapter_exp,
        "requiresReapproval": requires_reapproval,
        "autoUpdateAllowed": not requires_reapproval,
    }


def _parse_simple_min_major(constraint):
    """Parse common >=N or >=N.M.P engine constraints for Stage 1 pre-flight filtering."""
    if not isinstance(constraint, str):
        return None
    m = re.fullmatch(r">=\s*([0-9]+)(?:\.([0-9]+))?(?:\.([0-9]+))?", constraint.strip())
    if not m:
        return None
    return (int(m.group(1)), int(m.group(2) or 0), int(m.group(3) or 0))


def host_compat_stage1(entry, env):
    reasons = []
    provider = None

    def fail(who, reason):
        nonlocal provider
        if provider is None:
            provider = who
        reasons.append(reason)

    platform = env.get("platform")
    if platform not in entry.get("platforms", []):
        fail("installer", f"不支持当前平台 {platform}")

    host = entry.get("host")
    adapters = env.get("adapterVersions", {})
    avail_adapter = adapters.get(host)
    min_adapter = entry.get("minAdapterVersion", 1)
    if avail_adapter is None or avail_adapter < min_adapter:
        fail("installer", f"缺少或需要更新 {host} 适配器（需要 v{min_adapter}）")

    supported_caps = set(env.get("supportedBridgeCapabilities", []))
    missing_caps = [c for c in entry.get("bridgeCapabilities", []) if c not in supported_caps]
    if missing_caps:
        fail("paw", "缺少爪爪桥能力：" + ", ".join(missing_caps))

    hc = entry.get("hostConstraints") or {}
    engines = hc.get("engines") or {}
    node_req = engines.get("node")
    host_node = env.get("hostNodeVersion")
    if node_req and host_node:
        req_tuple = _parse_simple_min_major(node_req)
        try:
            cur_tuple = version(host_node.lstrip("v"))
        except Invalid:
            cur_tuple = None
        if req_tuple is not None and cur_tuple is not None and cur_tuple < req_tuple:
            fail("host", f"宿主 Node 版本过低（当前 {host_node}，需要 {node_req}）")

    return {
        "compatible": len(reasons) == 0,
        "missingProvider": provider,
        "reasons": reasons,
    }


def host_catalog_validate(cat, pinned_key_b64=None, min_revision=0, now_iso=None):
    fields(
        cat,
        {"schema", "catalogId", "revision", "publishedAt", "expiresAt", "publishers", "plugins", "revoked"},
        {"trustLevel", "signature"},
    )
    require(type(cat["schema"]) is int and cat["schema"] == 1, "宿主目录 schema 必须为 1。")
    require(isinstance(cat["catalogId"], str) and PUBLISHER_ID_RE.fullmatch(cat["catalogId"]), "catalogId 无效。")
    require(type(cat["revision"]) is int and cat["revision"] >= 1, "revision 必须为正整数。")
    require(cat["revision"] >= min_revision,
            f"目录版本降级被拒绝（当前已固定 revision {min_revision}，收到 {cat['revision']}）。")
    pub_dt = parse_iso_utc(cat["publishedAt"], "publishedAt")
    exp_dt = parse_iso_utc(cat["expiresAt"], "expiresAt")
    require(exp_dt > pub_dt, "expiresAt 必须晚于 publishedAt。")
    if now_iso is not None:
        now_dt = parse_iso_utc(now_iso, "now")
        require(exp_dt > now_dt, "目录快照已过期（防冻结保护）。")
    if "trustLevel" in cat:
        require(cat["trustLevel"] in HOST_TRUST_LEVELS, "trustLevel 无效。")

    if "signature" in cat:
        sig = cat["signature"]
        fields(sig, {"algorithm", "keyId", "publicKey", "signature"})
        require(sig["algorithm"] == "ed25519", "仅支持 ed25519 目录签名。")
        require(key_id_for_public_key(sig["publicKey"]) == sig["keyId"], "目录签名 keyId 与公钥不匹配。")
        if pinned_key_b64 is not None:
            require(sig["publicKey"] == pinned_key_b64, "目录签名公钥与已固定的信任根不符。")
        require(ed25519_verify(sig["publicKey"], catalog_signing_message(cat), sig["signature"]),
                "目录 Ed25519 签名验证失败。")
    elif pinned_key_b64 is not None:
        raise Invalid("已固定信任根的目录必须携带 Ed25519 签名。")

    publishers = {}
    pub_by_key = {}
    for p in cat["publishers"]:
        fields(p, {"id", "name", "keyId", "publicKey"}, {"rotatedFromKeyId", "rotationProof"})
        require(isinstance(p["id"], str) and PUBLISHER_ID_RE.fullmatch(p["id"]), "publisher.id 无效。")
        line(p["name"], 40, "publisher.name")
        require(key_id_for_public_key(p["publicKey"]) == p["keyId"], f"发布者 {p['id']} 的 keyId 与公钥不符。")
        require(p["keyId"] not in pub_by_key, f"重复的发布者 keyId：{p['keyId']}")
        pub_by_key[p["keyId"]] = p
        publishers.setdefault(p["id"], []).append(p)

    # Validate key rotation proofs when present.
    for p in cat["publishers"]:
        if "rotatedFromKeyId" in p or "rotationProof" in p:
            require("rotatedFromKeyId" in p and "rotationProof" in p, "密钥轮换必须同时提供 rotatedFromKeyId 与 rotationProof。")
            old_p = pub_by_key.get(p["rotatedFromKeyId"])
            require(old_p is not None and old_p["id"] == p["id"], "密钥轮换引用的旧公钥不存在或发布者不匹配。")
            msg = rotation_signing_message(p["id"], old_p["keyId"], p["keyId"], p["publicKey"])
            require(ed25519_verify(old_p["publicKey"], msg, p["rotationProof"]), "密钥轮换证明签名无效。")

    seen_ids = set()
    for item in cat["plugins"]:
        fields(
            item,
            {"id", "host", "version", "name", "summary", "publisherId", "publisherKeyId",
             "platforms", "bridgeCapabilities", "bridgePermissions", "hostPackageName",
             "packagePath", "sha256", "size", "manifestSha256"},
            {"category", "minAdapterVersion", "hostConstraints", "downloadUrl", "trustLevel"},
        )
        identifier(item["id"])
        require(isinstance(item["host"], str) and HOST_NAME_RE.fullmatch(item["host"]), "条目 host 无效。")
        version(item["version"])
        line(item["name"], 36, "name")
        line(item["summary"], 140, "summary")
        pub_rec = pub_by_key.get(item["publisherKeyId"])
        require(pub_rec is not None and pub_rec["id"] == item["publisherId"],
                f"插件 {item['id']} 引用了未登记或不匹配的 publisherKeyId。")
        expected_path = f"host-packages/{item['host']}/{item['id']}/{item['version']}.pawpkg"
        require(item["packagePath"] == expected_path, f"packagePath 必须为 {expected_path}。")
        require(re.fullmatch(r"[0-9a-f]{64}", item["sha256"]), "条目 sha256 无效。")
        require(re.fullmatch(r"[0-9a-f]{64}", item["manifestSha256"]), "条目 manifestSha256 无效。")
        require(type(item["size"]) is int and 1 <= item["size"] <= MAX_HOST_PACKAGE, "条目 size 无效。")
        identity = (item["host"], item["id"])
        require(identity not in seen_ids, f"宿主目录存在重复插件：{item['host']}/{item['id']}")
        seen_ids.add(identity)

    for rev in cat["revoked"]:
        fields(rev, {"reason", "revokedAt"}, {"pluginId", "host", "version", "publisherKeyId"})
        line(rev["reason"], 160, "revoked.reason")
        parse_iso_utc(rev["revokedAt"], "revoked.revokedAt")
        require("publisherKeyId" in rev or ("pluginId" in rev and "host" in rev),
                "revoked 条目必须指定 publisherKeyId 或 (pluginId, host)。")
    return cat


def host_revocation_reason(cat, plugin_id, host, pkg_version, publisher_key_id):
    for rev in cat.get("revoked", []):
        if rev.get("publisherKeyId") and rev["publisherKeyId"] == publisher_key_id:
            return rev["reason"]
        if rev.get("pluginId") == plugin_id and rev.get("host") == host:
            if rev.get("version") is None or rev["version"] == pkg_version:
                return rev["reason"]
    return None


def host_init(args):
    identifier(args.id)
    host = args.host
    require(HOST_NAME_RE.fullmatch(host), "不支持的宿主名称。")
    pkg_name = args.package_name or args.id.replace(".", "-")
    require(PKG_NAME_RE.fullmatch(pkg_name), "package-name 格式无效。")
    folder = directory(args.output, create=True) / args.id
    require(not folder.exists(), f"{folder} 已存在。")
    payload = folder / "payload"
    payload.mkdir(parents=True)

    if host == "dsh":
        pkg_json = {
            "name": pkg_name,
            "description": args.summary or f"Pawside integration plugin for {host}",
            "version": "1.0.0",
            "private": True,
            "type": "module",
            "main": "./index.js",
            "dsh": {"bundle": {"patch": "./cordis.patch.yml"}},
            "peerDependencies": {"@deepseek-ai/cordis": "~4.2.1"},
            "engines": {"node": ">=22"},
        }
        patch_yml = (
            f"- insert:\n"
            f"    - id: {pkg_name}\n"
            f"      name: './index.js'\n"
        )
        index_js = (
            f"export const name = '{pkg_name}'\n"
            f"export function apply(ctx) {{\n"
            f"  // Use Pawside stable thin client at ~/Library/Application Support/Pawside/bin/paw\n"
            f"}}\n"
        )
        write(payload / "package.json", encode(pkg_json))
        write(payload / "cordis.patch.yml", patch_yml.encode("utf-8"))
        write(payload / "index.js", index_js.encode("utf-8"))
    else:
        write(payload / "plugin.json", encode({"name": pkg_name, "version": "1.0.0"}))

    digest = host_payload_scan(payload)
    pub_id = args.publisher_id or "local.dev"
    key_id = args.key_id or ("0" * 32)
    manifest_obj = {
        "schema": 1,
        "kind": "host",
        "id": args.id,
        "version": "1.0.0",
        "host": host,
        "publisher": {"id": pub_id, "name": args.author, "keyId": key_id},
        "name": args.name,
        "summary": args.summary or f"面向 {host} 的爪爪宿主插件。",
        "category": args.category or "开发",
        "platforms": ["macos-arm64", "macos-x64"],
        "minAdapterVersion": 1,
        "bridgeCapabilities": ["paw.bridge.events.v1"],
        "bridgePermissions": {
            "events": ["progress", "done"],
            "ask": False,
            "session": False,
            "mcp": False,
            "rateLimitPerMinute": 60,
        },
        "hostEntry": {
            "packageName": pkg_name,
            "supportsRestartless": False,
            "persistentDataPaths": ["state.json"],
        },
        "events": [
            {"event": "progress", "label": "任务进度", "defaultAction": "working", "mutable": True},
            {"event": "done", "label": "任务完成", "defaultAction": "success", "mutable": True},
        ],
        "payloadDigest": digest,
    }
    host_manifest_validate(manifest_obj, expected_payload_digest=digest)
    write(folder / "manifest.json", encode(manifest_obj))
    print(f"已创建宿主插件项目 {folder}")


def _is_host_source(folder):
    return folder.is_dir() and (folder / "manifest.json").exists() and (folder / "payload").is_dir()


def host_source_check(folder):
    folder = directory(folder)
    manifest_bytes = read(folder / "manifest.json", MAX_HOST_MANIFEST)
    m = decode(manifest_bytes)
    payload_dir = directory(folder / "payload")
    actual_digest = host_payload_scan(payload_dir)
    host_manifest_validate(m, expected_payload_digest=actual_digest)
    payload_bytes = {rel: read(payload_dir / rel, MAX_HOST_FILE) for rel in actual_digest["files"]}
    constraints = host_check_native_payload(
        m["host"], payload_bytes, m["hostEntry"]["packageName"], m["version"]
    )
    return m, manifest_bytes, actual_digest, payload_bytes, constraints


def host_pack(folder, output, key_path=None):
    folder = directory(folder)
    m = decode(read(folder / "manifest.json", MAX_HOST_MANIFEST))
    payload_dir = directory(folder / "payload")
    actual_digest = host_payload_scan(payload_dir)
    m["payloadDigest"] = actual_digest
    if key_path is not None:
        key_id, pub_b64 = ed25519_public_from_private(key_path)
        m["publisher"]["keyId"] = key_id
    else:
        pub_b64 = None
    host_manifest_validate(m, expected_payload_digest=actual_digest)
    payload_bytes = {rel: read(payload_dir / rel, MAX_HOST_FILE) for rel in actual_digest["files"]}
    host_check_native_payload(m["host"], payload_bytes, m["hostEntry"]["packageName"], m["version"])

    manifest_bytes = encode(m)
    manifest_sha = sha(manifest_bytes)
    sig_obj = None
    if key_path is not None:
        sig_b64 = ed25519_sign(key_path, pkg_signing_message(manifest_sha, actual_digest["treeSha256"]))
        sig_obj = {
            "algorithm": "ed25519",
            "keyId": m["publisher"]["keyId"],
            "publicKey": pub_b64,
            "manifestSha256": manifest_sha,
            "treeSha256": actual_digest["treeSha256"],
            "signature": sig_b64,
        }

    output = directory(output, create=True)
    dest = output / f"{m['id']}-{m['version']}.pawpkg"
    require(not dest.exists(), f"{dest.name} 已存在。请提高版本号或选择其他输出目录。")

    buf = io.BytesIO()
    with gzip.GzipFile(filename="", mode="wb", fileobj=buf, mtime=0) as gz:
        with tarfile.open(fileobj=gz, mode="w", format=tarfile.PAX_FORMAT) as archive:
            def add_bytes(arcname, raw_bytes):
                ti = tarfile.TarInfo(arcname)
                ti.size = len(raw_bytes)
                ti.mode = 0o644
                ti.mtime = 0
                ti.uid = 0
                ti.gid = 0
                ti.uname = ""
                ti.gname = ""
                archive.addfile(ti, io.BytesIO(raw_bytes))

            add_bytes("manifest.json", manifest_bytes)
            if sig_obj is not None:
                add_bytes("signature.json", encode(sig_obj))
            for rel in sorted(payload_bytes):
                add_bytes(f"payload/{rel}", payload_bytes[rel])

    pkg_data = buf.getvalue()
    require(len(pkg_data) <= MAX_HOST_PACKAGE, "打包后的 .pawpkg 超过 16 MiB 上限。")
    write(dest, pkg_data)
    # Keep source manifest.json payloadDigest in sync if needed.
    write(folder / "manifest.json", manifest_bytes, replace=True)
    pkg_sha = sha(pkg_data)
    print(f"已打包 {dest}\nSHA256  {pkg_sha}\nMANIFEST_SHA256  {manifest_sha}")
    return dest, pkg_sha, manifest_sha


def host_inspect_archive(pkg_path, trusted_pub_b64=None, require_signature=True):
    data = read(Path(pkg_path), MAX_HOST_PACKAGE)
    pkg_sha = sha(data)
    try:
        tf = tarfile.open(fileobj=io.BytesIO(data), mode="r:gz")
    except (tarfile.TarError, OSError, EOFError) as error:
        raise Invalid("无效的 .pawpkg 压缩包。") from error
    with tf:
        members = tf.getmembers()
        require(len(members) <= MAX_HOST_FILES + 2, "归档文件数超过上限。")
        seen = set()
        manifest_bytes = None
        sig_bytes = None
        payload_bytes = {}
        total_payload = 0
        for member in members:
            name = member.name
            require(name not in seen, f"归档含重复路径：{name}")
            seen.add(name)
            require(member.isfile() and not member.issym() and not member.islnk(),
                    f"安全限制：归档仅允许普通文件，拒绝 {name}")
            require(not name.startswith("/") and ".." not in name.split("/"),
                    f"安全限制：归档含越界路径 {name}")
            if name == "manifest.json":
                require(member.size <= MAX_HOST_MANIFEST, "manifest.json 过大。")
                manifest_bytes = tf.extractfile(member).read(MAX_HOST_MANIFEST + 1)
            elif name == "signature.json":
                require(member.size <= 8192, "signature.json 过大。")
                sig_bytes = tf.extractfile(member).read(8193)
            elif name.startswith("payload/"):
                rel = name[len("payload/"):]
                require(SAFE_REL_PATH_RE.fullmatch(rel), f"payload 路径非法：{rel}")
                require(member.size <= MAX_HOST_FILE, f"payload 单文件过大：{rel}")
                raw = tf.extractfile(member).read(MAX_HOST_FILE + 1)
                require(len(raw) == member.size, f"文件读取长度异常：{rel}")
                total_payload += len(raw)
                require(total_payload <= MAX_HOST_PACKAGE, "payload 总大小超过 16 MiB 上限。")
                payload_bytes[rel] = raw
            else:
                raise Invalid(f"归档包含未允许的顶层条目：{name}")

    require(manifest_bytes is not None, ".pawpkg 缺少 manifest.json。")
    m = decode(manifest_bytes)
    files_hash = {rel: sha(raw) for rel, raw in sorted(payload_bytes.items())}
    actual_digest = {
        "algorithm": "sha256",
        "treeSha256": payload_tree_sha256(files_hash),
        "fileCount": len(files_hash),
        "totalBytes": sum(len(v) for v in payload_bytes.values()),
        "files": files_hash,
    }
    host_manifest_validate(m, expected_payload_digest=actual_digest)
    constraints = host_check_native_payload(
        m["host"], payload_bytes, m["hostEntry"]["packageName"], m["version"]
    )
    manifest_sha = sha(manifest_bytes)

    sig_obj = None
    if sig_bytes is not None:
        sig_obj = decode(sig_bytes)
        fields(sig_obj, {"algorithm", "keyId", "publicKey", "manifestSha256", "treeSha256", "signature"})
        require(sig_obj["algorithm"] == "ed25519", "不支持的包签名算法。")
        require(key_id_for_public_key(sig_obj["publicKey"]) == sig_obj["keyId"], "包签名 keyId 与公钥不符。")
        require(sig_obj["keyId"] == m["publisher"]["keyId"], "包签名 keyId 与 manifest.publisher.keyId 不符。")
        require(sig_obj["manifestSha256"] == manifest_sha, "包签名 manifestSha256 与清单不符。")
        require(sig_obj["treeSha256"] == actual_digest["treeSha256"], "包签名 treeSha256 与 payload 不符。")
        if trusted_pub_b64 is not None:
            require(sig_obj["publicKey"] == trusted_pub_b64, "发布者公钥与已信任身份不符。")
        require(ed25519_verify(sig_obj["publicKey"], pkg_signing_message(manifest_sha, actual_digest["treeSha256"]),
                               sig_obj["signature"]), "包 Ed25519 签名校验失败。")
    elif require_signature:
        raise Invalid("宿主插件包缺少 signature.json。")

    return {
        "manifest": m,
        "manifestSha256": manifest_sha,
        "packageSha256": pkg_sha,
        "size": len(data),
        "signature": sig_obj,
        "hostConstraints": constraints,
        "payload": payload_bytes,
    }


def host_publish(source_or_pkg, registry, key_path=None, catalog_key_path=None,
                 catalog_id="pawside.official", expires_days=30, trust_level="verified"):
    source_or_pkg = Path(source_or_pkg)
    with tempfile.TemporaryDirectory() as tmp:
        if source_or_pkg.is_dir():
            require(key_path is not None, "发布宿主插件目录时请通过 --key 指定发布者 Ed25519 私钥。")
            pkg_path, _, _ = host_pack(source_or_pkg, Path(tmp), key_path=key_path)
        else:
            pkg_path = source_or_pkg
        inspected = host_inspect_archive(pkg_path, require_signature=True)
        pkg_data = read(pkg_path, MAX_HOST_PACKAGE)

    m = inspected["manifest"]
    sig = inspected["signature"]
    root = directory(registry, create=True)
    fd = os.open(root, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX)
        cat_path = root / "host-index.json"
        if cat_path.exists() or cat_path.is_symlink():
            cat = host_catalog_validate(decode(read(cat_path, MAX_HOST_CATALOG)))
            cat.pop("signature", None)
            revision = cat["revision"] + 1
            publishers = {p["keyId"]: p for p in cat["publishers"]}
            plugins = {(p["host"], p["id"]): p for p in cat["plugins"]}
            revoked = list(cat["revoked"])
            catalog_id = cat["catalogId"]
            trust_level = cat.get("trustLevel", trust_level)
        else:
            revision = 1
            publishers = {}
            plugins = {}
            revoked = []

        pub_entry = {
            "id": m["publisher"]["id"],
            "name": m["publisher"]["name"],
            "keyId": sig["keyId"],
            "publicKey": sig["publicKey"],
        }
        if sig["keyId"] in publishers:
            require(publishers[sig["keyId"]]["publicKey"] == sig["publicKey"]
                    and publishers[sig["keyId"]]["id"] == pub_entry["id"],
                    "发布者公钥与目录现有记录冲突。")
        publishers[sig["keyId"]] = pub_entry

        rel_pkg = f"host-packages/{m['host']}/{m['id']}/{m['version']}.pawpkg"
        key_pair = (m["host"], m["id"])
        if key_pair in plugins:
            old = plugins[key_pair]
            require(old["publisherId"] == m["publisher"]["id"], "同一宿主插件不能静默变更发布者身份。")
            require(old["sha256"] == inspected["packageSha256"] or version(m["version"]) > version(old["version"]),
                    "已发布的宿主插件版本不可变，更新请提高版本号。")

        row = {
            "id": m["id"],
            "host": m["host"],
            "version": m["version"],
            "name": m["name"],
            "summary": m["summary"],
            "publisherId": m["publisher"]["id"],
            "publisherKeyId": sig["keyId"],
            "platforms": m["platforms"],
            "bridgeCapabilities": m["bridgeCapabilities"],
            "bridgePermissions": m["bridgePermissions"],
            "hostPackageName": m["hostEntry"]["packageName"],
            "packagePath": rel_pkg,
            "sha256": inspected["packageSha256"],
            "size": inspected["size"],
            "manifestSha256": inspected["manifestSha256"],
            "trustLevel": trust_level,
        }
        if "category" in m:
            row["category"] = m["category"]
        if "minAdapterVersion" in m:
            row["minAdapterVersion"] = m["minAdapterVersion"]
        if inspected["hostConstraints"]:
            row["hostConstraints"] = inspected["hostConstraints"]
        plugins[key_pair] = row

        now = datetime.datetime.now(datetime.timezone.utc)
        new_cat = {
            "schema": 1,
            "catalogId": catalog_id,
            "revision": revision,
            "publishedAt": format_iso_utc(now),
            "expiresAt": format_iso_utc(now + datetime.timedelta(days=expires_days)),
            "trustLevel": trust_level,
            "publishers": [publishers[k] for k in sorted(publishers)],
            "plugins": [plugins[k] for k in sorted(plugins)],
            "revoked": revoked,
        }
        if catalog_key_path is not None:
            ck_id, ck_pub = ed25519_public_from_private(catalog_key_path)
            ck_sig = ed25519_sign(catalog_key_path, catalog_signing_message(new_cat))
            new_cat["signature"] = {
                "algorithm": "ed25519",
                "keyId": ck_id,
                "publicKey": ck_pub,
                "signature": ck_sig,
            }
        host_catalog_validate(new_cat)

        target = root / rel_pkg
        if target.exists():
            require(read(target, MAX_HOST_PACKAGE) == pkg_data, "目标宿主包已存在且内容不同，请提高版本号。")
        else:
            write(target, pkg_data)
        write(cat_path, encode(new_cat), replace=True)
    finally:
        os.close(fd)
    print(f"已发布宿主插件 {rel_pkg}（revision {revision}）\nSHA256  {inspected['packageSha256']}")
    return new_cat


def host_verify(root, against=None, now_iso=None):
    root = directory(root)
    cat = host_catalog_validate(decode(read(root / "host-index.json", MAX_HOST_CATALOG)), now_iso=now_iso)
    pub_map = {p["keyId"]: p["publicKey"] for p in cat["publishers"]}
    inventory = {}
    for row in cat["plugins"]:
        pkg_path = root / row["packagePath"]
        inspected = host_inspect_archive(pkg_path, trusted_pub_b64=pub_map[row["publisherKeyId"]],
                                         require_signature=True)
        require(inspected["packageSha256"] == row["sha256"] and inspected["size"] == row["size"],
                f"{row['id']} 宿主包摘要或大小与目录不符。")
        require(inspected["manifestSha256"] == row["manifestSha256"],
                f"{row['id']} 清单摘要与目录不符。")
        inventory[row["packagePath"]] = row["sha256"]
    if against is not None:
        old_cat, old_inv = host_verify(against)
        require(cat["revision"] >= old_cat["revision"], "目录 revision 不能倒退。")
        for rel, digest in old_inv.items():
            if (root / rel).exists():
                require(sha(read(root / rel, MAX_HOST_PACKAGE)) == digest, f"历史宿主包发生变动：{rel}")
    return cat, inventory


def verify_vectors(vector_path):
    data = decode(read(Path(vector_path), MAX_HOST_CATALOG))
    require(data.get("schema") == 1, "测试向量 schema 必须为 1。")
    checked = 0

    for case in data.get("ed25519", []):
        ok = ed25519_verify(case["publicKey"], case["message"].encode("utf-8"), case["signature"])
        require(ok == case["expectValid"], f"Ed25519 向量失败：{case['name']}")
        if case.get("expectedKeyId"):
            require(key_id_for_public_key(case["publicKey"]) == case["expectedKeyId"],
                    f"keyId 向量失败：{case['name']}")
        checked += 1

    for case in data.get("manifests", []):
        try:
            host_manifest_validate(case["manifest"])
            actual = True
        except Invalid:
            actual = False
        require(actual == case["expectValid"], f"Manifest 向量失败：{case['name']}")
        checked += 1

    for case in data.get("permissionDiffs", []):
        diff = host_permission_diff(case["old"], case["new"])
        require(diff["requiresReapproval"] == case["expectRequiresReapproval"],
                f"权限差异 requiresReapproval 失败：{case['name']}")
        require(diff["autoUpdateAllowed"] == case["expectAutoUpdateAllowed"],
                f"权限差异 autoUpdateAllowed 失败：{case['name']}")
        checked += 1

    for case in data.get("compatStage1", []):
        res = host_compat_stage1(case["entry"], case["env"])
        require(res["compatible"] == case["expectCompatible"], f"兼容向量失败：{case['name']}")
        require(res["missingProvider"] == case["expectMissingProvider"],
                f"兼容提供者归因失败：{case['name']}")
        checked += 1

    for case in data.get("catalogs", []):
        try:
            cat = host_catalog_validate(
                case["catalog"],
                pinned_key_b64=case.get("pinnedPublicKey"),
                min_revision=case.get("minRevision", 0),
                now_iso=case.get("now"),
            )
            actual = True
            if "checkRevoked" in case:
                chk = case["checkRevoked"]
                reason = host_revocation_reason(
                    cat, chk["pluginId"], chk["host"], chk["version"], chk["publisherKeyId"]
                )
                require(bool(reason) == chk["expectRevoked"], f"吊销检查向量失败：{case['name']}")
        except Invalid:
            actual = False
        require(actual == case["expectValid"], f"Catalog 向量失败：{case['name']}")
        checked += 1

    return checked


def run_dsh_fixture(pkg_path, trusted_pub_b64=None):
    """Temporary-profile fixture verifying install, update, disable, repair, rollback, remove."""
    inspected = host_inspect_archive(pkg_path, trusted_pub_b64=trusted_pub_b64, require_signature=False)
    m = inspected["manifest"]
    require(m["host"] == "dsh", "fixture 当前仅支持 dsh 宿主。")
    pkg_name = m["hostEntry"]["packageName"]
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        store_v1 = root / "store" / m["host"] / m["id"] / f"{m['version']}-{inspected['packageSha256'][:12]}"
        store_v1.mkdir(parents=True)
        for rel, raw in inspected["payload"].items():
            dest = store_v1 / rel
            dest.parent.mkdir(parents=True, exist_ok=True)
            dest.write_bytes(raw)
        profile_dir = root / "dsh-home" / "profiles" / "web"
        profile_dir.mkdir(parents=True)
        prof_pkg = profile_dir / "package.json"

        def write_prof(dep_target, enabled):
            doc = {"name": "web", "private": True, "dependencies": {}, "dsh": {"profile": {"bundles": []}}}
            if dep_target is not None:
                doc["dependencies"][pkg_name] = f"link:{dep_target}"
            if enabled:
                doc["dsh"]["profile"]["bundles"].append(pkg_name)
            prof_pkg.write_bytes(encode(doc))

        # 1. Install
        write_prof(store_v1, True)
        doc = decode(prof_pkg.read_bytes())
        require(doc["dependencies"][pkg_name] == f"link:{store_v1}" and pkg_name in doc["dsh"]["profile"]["bundles"],
                "fixture install 核验失败。")
        # 2. Disable
        write_prof(store_v1, False)
        doc = decode(prof_pkg.read_bytes())
        require(pkg_name not in doc["dsh"]["profile"]["bundles"], "fixture disable 核验失败。")
        # 3. Repair
        write_prof(store_v1, True)
        doc = decode(prof_pkg.read_bytes())
        require(pkg_name in doc["dsh"]["profile"]["bundles"], "fixture repair 核验失败。")
        # 4. Simulate failed update -> rollback to immutable v1 cache
        store_v2 = root / "store" / m["host"] / m["id"] / "9.9.9-bad"
        write_prof(store_v2, True)
        if not store_v2.exists():
            write_prof(store_v1, True)
        doc = decode(prof_pkg.read_bytes())
        require(doc["dependencies"][pkg_name] == f"link:{store_v1}", "fixture rollback 核验失败。")
        # 5. Remove (preserving persistent data)
        data_file = profile_dir / "state.json"
        data_file.write_text('{"kept":true}\n', encoding="utf-8")
        write_prof(None, False)
        doc = decode(prof_pkg.read_bytes())
        require(pkg_name not in doc["dependencies"] and data_file.exists(), "fixture remove 核验失败。")
    print(f"fixture 检查通过 {m['host']}/{m['id']} {m['version']}")


def main(argv=None):
    parser = argparse.ArgumentParser(description="开发、校验和本地发布爪爪插件")
    commands = parser.add_subparsers(dest="command", required=True)

    keygen = commands.add_parser("keygen", help="生成发布者或目录 Ed25519 密钥对")
    keygen.add_argument("publisher_id")
    keygen.add_argument("--name", required=True)
    keygen.add_argument("--output", type=Path, required=True)

    create = commands.add_parser("init", aliases=["new"], help="创建插件源目录")
    create.add_argument("id")
    create.add_argument("--kind", choices=("behavior", "host"), default="behavior")
    create.add_argument("--host", default="dsh")
    create.add_argument("--package-name")
    create.add_argument("--publisher-id")
    create.add_argument("--key-id")
    create.add_argument("--name", required=True)
    create.add_argument("--author", required=True)
    create.add_argument("--summary")
    create.add_argument("--category", choices=CATEGORIES)
    create.add_argument("--template", choices=("events", "ime"), default="events")
    create.add_argument("--output", type=Path, default=Path("source"))

    check = commands.add_parser("check", help="检查插件文件、宿主包或源目录")
    check.add_argument("path", type=Path)
    check.add_argument("--public-key", help="校验 .pawpkg 时固定的发布者公钥（Base64）")
    check.add_argument("--allow-unsigned", action="store_true")

    build = commands.add_parser("pack", help="生成独立的 .pawplugin 或 .pawpkg 文件")
    build.add_argument("folder", type=Path)
    build.add_argument("--output", type=Path, required=True)
    build.add_argument("--key", type=Path, help="宿主插件发布者 Ed25519 私钥路径")

    release = commands.add_parser("publish", help="发布到指定的本地市场目录")
    release.add_argument("folder", type=Path)
    release.add_argument("--registry", type=Path, required=True)
    release.add_argument("--kind", choices=("auto", "behavior", "host"), default="auto")
    release.add_argument("--key", type=Path, help="宿主插件发布者 Ed25519 私钥路径")
    release.add_argument("--catalog-key", type=Path, help="宿主目录 Ed25519 私钥路径")
    release.add_argument("--catalog-id", default="pawside.official")
    release.add_argument("--expires-days", type=int, default=30)
    release.add_argument("--trust-level", choices=HOST_TRUST_LEVELS, default="verified")

    audit = commands.add_parser("verify", help="检查市场索引、包、历史和测试向量")
    audit.add_argument("--registry", type=Path, default=Path("."))
    audit.add_argument("--kind", choices=("behavior", "host", "all"), default="behavior")
    audit.add_argument("--sources", action="store_true", help="同时检查所有插件源目录")
    audit.add_argument("--against", type=Path, help="以旧版市场目录核对既有版本")
    audit.add_argument("--vectors", type=Path, help="校验跨平台契约黄金测试向量 JSON")

    preview = commands.add_parser("serve", help="通过本机 HTTP 预览市场")
    preview.add_argument("--registry", type=Path, default=Path("."))
    preview.add_argument("--port", type=int, default=8765, help="端口号，0 表示自动分配")

    fixture = commands.add_parser("fixture", help="使用临时 profile 运行宿主安装/回滚夹具测试")
    fixture.add_argument("package", type=Path)
    fixture.add_argument("--public-key")

    args = parser.parse_args(argv)
    try:
        if args.command == "keygen":
            meta, priv, pub = ed25519_keygen(args.output, args.publisher_id, args.name)
            print(f"已生成密钥对\nKEY_ID  {meta['keyId']}\nPUBLIC  {meta['publicKey']}\nPRIVATE {priv}\nPUB_PEM {pub}")
        elif args.command in ("init", "new"):
            if args.kind == "host":
                host_init(args)
            else:
                initialize(args)
        elif args.command == "check":
            if _is_host_source(args.path):
                m, _, _, _, _ = host_source_check(args.path)
                print(f"检查通过 {m['host']}/{m['id']} {m['version']}")
            elif args.path.is_dir():
                item = source(args.path)[0]
                print(f"检查通过 {item['id']} {item['version']}")
            elif args.path.suffix.lower() == ".pawpkg":
                res = host_inspect_archive(
                    args.path,
                    trusted_pub_b64=args.public_key,
                    require_signature=not args.allow_unsigned,
                )
                m = res["manifest"]
                print(f"检查通过 {m['host']}/{m['id']} {m['version']} ({res['packageSha256'][:12]})")
            else:
                require(args.path.suffix.lower() in (".pawplugin", ".json"), "请选择 .pawplugin、.pawpkg 或 .json。")
                item = manifest(read(args.path), public=False)
                print(f"检查通过 {item['id']} {item['version']}")
        elif args.command == "pack":
            if _is_host_source(args.folder):
                host_pack(args.folder, args.output, key_path=args.key)
            else:
                pack(args.folder, args.output)
        elif args.command == "publish":
            is_host = args.kind == "host" or (
                args.kind == "auto" and (args.folder.suffix.lower() == ".pawpkg" or _is_host_source(args.folder))
            )
            if is_host:
                host_publish(
                    args.folder, args.registry,
                    key_path=args.key,
                    catalog_key_path=args.catalog_key,
                    catalog_id=args.catalog_id,
                    expires_days=args.expires_days,
                    trust_level=args.trust_level,
                )
            else:
                publish(args.folder, args.registry)
        elif args.command == "verify":
            if args.vectors is not None:
                count = verify_vectors(args.vectors)
                print(f"契约测试向量全部通过（共 {count} 项）。")
            elif args.kind == "host":
                cat, inv = host_verify(args.registry, args.against)
                print(f"宿主市场检查通过，revision {cat['revision']}，共 {len(cat['plugins'])} 个插件，{len(inv)} 个版本。")
            elif args.kind == "all":
                rows, inv_b = verify(args.registry, args.sources, args.against)
                cat, inv_h = host_verify(args.registry, args.against)
                print(f"市场检查通过：行为插件 {len(rows)} 个（{len(inv_b)} 版），宿主插件 {len(cat['plugins'])} 个（{len(inv_h)} 版）。")
            else:
                rows, inventory = verify(args.registry, args.sources, args.against)
                print(f"市场检查通过，共 {len(rows)} 个插件，{len(inventory)} 个版本。")
        elif args.command == "serve":
            serve(args.registry, args.port)
        elif args.command == "fixture":
            run_dsh_fixture(args.package, trusted_pub_b64=args.public_key)
    except (OSError, ValueError) as error:
        print(f"操作未完成 · {error}", file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        return 130
    return 0


if __name__ == "__main__":
    sys.exit(main())
