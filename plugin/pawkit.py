#!/usr/bin/env python3
"""Build and verify declarative Pawside plugins. Python 3.9+, macOS or Linux."""

import argparse
import fcntl
import hashlib
import json
import os
import re
import stat
import sys
import tempfile
import unicodedata
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path


MAX_PACKAGE = 32 * 1024
MAX_INDEX = 256 * 1024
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
    "name": "Codex 搭子",
    "version": "1.0.0",
    "summary": "让桌宠跟进 Codex 任务，提醒你做决定。你也可以直接回复或补充指令。",
    "author": "Pawside Lab",
    "category": "开发",
    "sha256": "21430032ead3d821283f9363af3d24f94443c92cbf097c82b31a72277ed2e903",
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
            item["name"].lower() not in (CODEX_DISPLAY_NAME.lower(), CODEX["name"].lower()),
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
        require(item == CODEX, f"{CODEX_DISPLAY_NAME} 插件的市场信息和摘要须与客户端审核的版本一致。")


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
        require(schema == 3 and plugin["id"] == CODEX["id"] and sha(data) == CODEX["sha256"],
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
    verify(root)

    class Handler(BaseHTTPRequestHandler):
        timeout = 4

        def log_message(self, *args):
            pass

        def do_GET(self):
            # Resolve through the verified index. No arbitrary filesystem paths,
            # directory listings or project files are reachable through this API.
            route = self.path.partition("?")[0]
            try:
                data = read(root / "index.json", MAX_INDEX)
                rows = catalog(data)
                if route != "/index.json":
                    item = next((r for r in rows.values() if route == "/" + str(package(r))), None)
                    if not item:
                        self.send_error(404)
                        return
                    data = verified(root, item)
            except (ValueError, OSError):
                self.send_error(503)
                return
            self.send_response(200)
            self.send_header("Content-Type", "application/json; charset=utf-8")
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


def main(argv=None):
    parser = argparse.ArgumentParser(description="开发、校验和本地发布爪爪插件")
    commands = parser.add_subparsers(dest="command", required=True)
    create = commands.add_parser("init", aliases=["new"], help="创建插件源目录")
    create.add_argument("id")
    create.add_argument("--name", required=True)
    create.add_argument("--author", required=True)
    create.add_argument("--summary")
    create.add_argument("--category", choices=CATEGORIES)
    create.add_argument("--template", choices=("events", "ime"), default="events")
    create.add_argument("--output", type=Path, default=Path("source"))
    check = commands.add_parser("check", help="检查插件文件或源目录")
    check.add_argument("path", type=Path)
    build = commands.add_parser("pack", help="生成独立的 .pawplugin 文件")
    build.add_argument("folder", type=Path)
    build.add_argument("--output", type=Path, required=True)
    release = commands.add_parser("publish", help="发布到指定的本地市场目录")
    release.add_argument("folder", type=Path)
    release.add_argument("--registry", type=Path, required=True)
    audit = commands.add_parser("verify", help="检查市场索引、包和历史")
    audit.add_argument("--registry", type=Path, default=Path("."))
    audit.add_argument("--sources", action="store_true", help="同时检查所有插件源目录")
    audit.add_argument("--against", type=Path, help="以旧版市场目录核对既有版本")
    preview = commands.add_parser("serve", help="通过本机 HTTP 预览市场")
    preview.add_argument("--registry", type=Path, default=Path("."))
    preview.add_argument("--port", type=int, default=8765, help="端口号，0 表示自动分配")
    args = parser.parse_args(argv)
    try:
        if args.command in ("init", "new"):
            initialize(args)
        elif args.command == "check":
            if args.path.is_dir():
                item = source(args.path)[0]
            else:
                require(args.path.suffix.lower() in (".pawplugin", ".json"), "请选择 .pawplugin 或 .json。")
                item = manifest(read(args.path), public=False)
            print(f"检查通过 {item['id']} {item['version']}")
        elif args.command == "pack":
            pack(args.folder, args.output)
        elif args.command == "publish":
            publish(args.folder, args.registry)
        elif args.command == "verify":
            rows, inventory = verify(args.registry, args.sources, args.against)
            print(f"市场检查通过，共 {len(rows)} 个插件，{len(inventory)} 个版本。")
        elif args.command == "serve":
            serve(args.registry, args.port)
    except (OSError, ValueError) as error:
        print(f"操作未完成 · {error}", file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        return 130
    return 0


if __name__ == "__main__":
    sys.exit(main())
