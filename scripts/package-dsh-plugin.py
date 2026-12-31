"""Build and verify an immutable pawside-dsh plugin release bundle."""

import hashlib
import gzip
import json
import os
import re
import subprocess
import sys
import tarfile
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PLUGIN = ROOT / "integrations/dsh/pawside-dsh"
FILES = ("package.json", "cordis.patch.yml", "index.js", "README.md")
API_VERSION = 1
COMPAT = "1"


def require(ok, message):
    if not ok:
        raise SystemExit(message)


def tar_info(path, arcname, mtime):
    info = tarfile.TarInfo(arcname)
    info.size = path.stat().st_size
    info.mode = 0o644
    info.mtime = mtime
    info.uid = 0
    info.gid = 0
    info.uname = ""
    info.gname = ""
    return info


def build(folder, paw_bin="/Applications/爪爪.app/Contents/MacOS/paw", mtime=0):
    source = Path(os.environ.get("PAW_DSH_PLUGIN_SRC", PLUGIN))
    require(source.is_dir() and not source.is_symlink(), "Missing plugin source.")
    require(all(path.is_file() and not path.is_symlink() for path in source.iterdir()),
            "Plugin directory contains unexpected entries.")
    manifest = json.loads((source / "package.json").read_text(encoding="utf-8"))
    require(manifest.get("name") == "pawside-dsh", "Invalid package name.")
    version = manifest.get("version")
    require(isinstance(version, str) and re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version),
            "Plugin version must be numeric major.minor.patch.")

    patch = (source / "cordis.patch.yml").read_text(encoding="utf-8")
    command = re.findall(r"(?m)^(\s*command:\s*)(.+?)\s*$", patch)
    require(len(command) == 1 and "serverName: pawside" in patch,
            "Bundle patch must contain exactly one pawside MCP command.")
    require(command[0][1].startswith("/"), "Bundle patch MCP command must be an absolute path.")

    folder = Path(folder)
    folder.mkdir(parents=True, exist_ok=True)
    require(not folder.is_symlink() and folder.is_dir(), "Invalid output folder.")
    name = f"pawside-dsh-{version}.tgz"
    tarball = folder / name
    entries = []
    with tempfile.TemporaryDirectory() as staging:
        stage = Path(staging) / "pawside-dsh"
        stage.mkdir()
        for filename in FILES:
            data = (source / filename).read_bytes()
            if filename == "cordis.patch.yml":
                original = data.decode("utf-8")
                updated = re.sub(r"(?m)^(\s*command:\s*).+$",
                                 lambda match: match.group(1) + json.dumps(paw_bin, ensure_ascii=False),
                                 original, count=1)
                require(re.findall(r"(?m)^\s*command:\s*(.+?)\s*$", updated)[0] == json.dumps(paw_bin, ensure_ascii=False),
                        "Could not rewrite the MCP command.")
                data = updated.encode("utf-8")
            (stage / filename).write_bytes(data)
            entries.append((stage / filename, f"pawside-dsh/{filename}"))
        with tarball.open("wb") as raw, gzip.GzipFile(filename="", mode="wb", fileobj=raw, mtime=mtime) as gz:
            with tarfile.open(fileobj=gz, mode="w", format=tarfile.PAX_FORMAT) as archive:
                for path, arcname in entries:
                    with path.open("rb") as source_file:
                        archive.addfile(tar_info(path, arcname, mtime), source_file)

    data = tarball.read_bytes()
    digest = hashlib.sha256(data).hexdigest()
    latest = {
        "apiVersion": API_VERSION,
        "name": "pawside-dsh",
        "version": version,
        "compat": COMPAT,
        "url": f"https://github.com/codephage2020/Pawside/releases/download/pawside-dsh-v{version}/{name}",
        "sha256": digest,
        "size": len(data),
    }
    latest_text = json.dumps(latest, ensure_ascii=False, indent=2) + "\n"
    old_manifest = folder / "latest.json"
    if old_manifest.exists():
        old = json.loads(old_manifest.read_text(encoding="utf-8"))
        require(old.get("version") == version and old.get("sha256") == digest,
                "Published plugin version is immutable: bump package.json version.")
    (folder / "latest.json").write_text(latest_text, encoding="utf-8")
    (folder / "SHA256SUMS").write_text(f"{digest}  {name}\n", encoding="utf-8")
    return name, digest, latest


def verify(tarball, expected_sha256, expected_version):
    data = Path(tarball).read_bytes()
    require(hashlib.sha256(data).hexdigest() == expected_sha256, "Tarball digest mismatch.")
    with tarfile.open(tarball, "r:gz") as archive:
        members = archive.getmembers()
        require([member.name for member in members] == [f"pawside-dsh/{name}" for name in FILES],
                "Unexpected tarball entries.")
        require(all(member.isfile() and member.size <= 2_000_000 for member in members),
                "Invalid tarball member.")
        package = json.loads(archive.extractfile("pawside-dsh/package.json").read().decode("utf-8"))
        require(package.get("name") == "pawside-dsh" and package.get("version") == expected_version
                and package.get("dsh", {}).get("bundle", {}).get("patch") == "./cordis.patch.yml",
                "Tarball package identity mismatch.")
        patch = archive.extractfile("pawside-dsh/cordis.patch.yml").read().decode("utf-8")
        require(len(re.findall(r"(?m)^\s*command:\s*.+$", patch)) == 1 and "serverName: pawside" in patch,
                "Tarball MCP patch is invalid.")
        require(self_contained(patch), "Tarball MCP command is not self-contained.")


def self_contained(patch):
    command = re.findall(r"(?m)^\s*command:\s*(.+?)\s*$", patch)
    if len(command) != 1:
        return False
    raw = command[0]
    try:
        value = json.loads(raw)
    except ValueError:
        return False
    return isinstance(value, str) and value.startswith("/") and "Contents/MacOS/paw" in value


def build_pawpkg(folder, key_path=None):
    """Also build a companion .pawpkg for the unified host plugin system."""
    sys.path.insert(0, str(ROOT / "plugin"))
    import pawkit

    source = Path(os.environ.get("PAW_DSH_PLUGIN_SRC", PLUGIN))
    pkg = json.loads((source / "package.json").read_text(encoding="utf-8"))
    version = pkg["version"]
    with tempfile.TemporaryDirectory() as staging:
        stage = Path(staging) / "pawside.dsh"
        payload = stage / "payload"
        payload.mkdir(parents=True)
        for filename in FILES:
            (payload / filename).write_bytes((source / filename).read_bytes())
        digest = pawkit.host_payload_scan(payload)
        key_id = pawkit.ed25519_public_from_private(key_path)[0] if key_path else ("0" * 32)
        manifest = {
            "schema": 1,
            "kind": "host",
            "id": "pawside.dsh",
            "version": version,
            "host": "dsh",
            "publisher": {"id": "pawside.lab", "name": "Pawside Lab", "keyId": key_id},
            "name": "DeepSeek Harness 联动",
            "summary": "为 dsh 提供与 Codex 桌面端一致的桌宠进度、提问和补充指令联动。",
            "category": "开发",
            "platforms": ["macos-arm64", "macos-x64"],
            "minAdapterVersion": 1,
            "bridgeCapabilities": [
                "paw.bridge.events.v1",
                "paw.bridge.ask.v1",
                "paw.bridge.session.v1",
                "paw.bridge.mcp.v1",
            ],
            "bridgePermissions": {
                "events": [
                    "session.start", "prompt.submit", "tool.pre", "tool.post",
                    "model.pre", "model.post", "compact.pre", "compact.post",
                    "subagent.start", "subagent.stop", "permission.request",
                    "turn.stop", "turn.interrupt", "session.end",
                ],
                "ask": True,
                "session": True,
                "mcp": True,
                "rateLimitPerMinute": 240,
            },
            "hostEntry": {
                "packageName": "pawside-dsh",
                "supportsRestartless": False,
                "persistentDataPaths": [],
            },
            "events": [
                {"event": "model.pre", "label": "模型思考提醒", "defaultAction": "thinking", "mutable": True},
                {"event": "compact.pre", "label": "整理上下文提醒", "defaultAction": "working", "mutable": True},
                {"event": "subagent.start", "label": "子任务提醒", "defaultAction": "working", "mutable": True},
                {"event": "turn.stop", "label": "本轮完成提醒", "defaultAction": "success", "mutable": True},
            ],
            "payloadDigest": digest,
        }
        (stage / "manifest.json").write_bytes(pawkit.encode(manifest))
        dest, pkg_sha, _ = pawkit.host_pack(stage, Path(folder), key_path=key_path)
        return dest, pkg_sha


def main():
    args = sys.argv[1:]
    emit_pawpkg = False
    key_path = None
    filtered = []
    i = 0
    while i < len(args):
        if args[i] == "--pawpkg":
            emit_pawpkg = True
        elif args[i] == "--key" and i + 1 < len(args):
            key_path = Path(args[i + 1])
            i += 1
        else:
            filtered.append(args[i])
        i += 1

    require(len(filtered) in (1, 2), "Usage: package-dsh-plugin.py <output-dir> [--check] [--pawpkg] [--key <pem>]")
    check = len(filtered) == 2 and filtered[0] == "--check"
    folder = Path(filtered[1] if check else filtered[0])
    if check:
        latest = json.loads((folder / "latest.json").read_text(encoding="utf-8"))
        sums = (folder / "SHA256SUMS").read_text(encoding="utf-8").strip()
        require(latest.get("apiVersion") == API_VERSION and latest.get("name") == "pawside-dsh",
                "Invalid latest manifest.")
        require(latest["url"].startswith("https://github.com/codephage2020/Pawside/releases/download/"),
                "Invalid download URL.")
        name, digest, version = f"pawside-dsh-{latest['version']}.tgz", latest["sha256"], latest["version"]
        require(sums.splitlines() == [f"{digest}  {name}"], "Invalid SHA256SUMS.")
        require(latest["size"] == (folder / name).stat().st_size, "Invalid manifest size.")
        verify(folder / name, digest, version)
        print(f"pawside-dsh {version} · {digest}")
        return
    name, digest, latest = build(folder)
    verify(folder / name, digest, latest["version"])
    if emit_pawpkg:
        build_pawpkg(folder, key_path=key_path)
    print(f"{name} · {digest}")


if __name__ == "__main__":
    main()
