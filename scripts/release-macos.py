"""Publish exactly the verified Mac mini artifact as a GitHub prerelease."""

import hashlib
import json
import os
import plistlib
import re
import sys
import urllib.error
import urllib.request
from pathlib import Path

REPO = "codephage2020/Pawside"
DMG = "Pawside-macOS-arm64.dmg"
SUMS = "SHA256SUMS"
ROOT = Path(__file__).resolve().parents[1]


def require(ok, message):
    if not ok:
        raise SystemExit(message)


def version_tag(preview):
    require(re.fullmatch(r"[1-9][0-9]{0,5}", preview), "Use a positive preview number.")
    with (ROOT / "macOS/Info.plist").open("rb") as source:
        version = plistlib.load(source)["CFBundleShortVersionString"]
    require(re.fullmatch(r"[0-9]+\.[0-9]+(?:\.[0-9]+)?", version), "Invalid app version.")
    normalized = version + ".0" if version.count(".") == 1 else version
    return version, f"v{normalized}-preview.{preview}"


def release_files(folder, expected):
    require(re.fullmatch("[0-9a-f]{64}", expected), "Missing build digest.")
    require(not folder.is_symlink() and folder.is_dir(), "Missing release directory.")
    require({p.name for p in folder.iterdir()} == {DMG, SUMS}, "Unexpected release files.")
    files = {}
    for name in (DMG, SUMS):
        path = folder / name
        require(path.is_file() and not path.is_symlink(), "Invalid release file.")
        files[name] = path.read_bytes()
    require(files[DMG] and hashlib.sha256(files[DMG]).hexdigest() == expected, "DMG hash mismatch.")
    require(files[SUMS] == f"{expected}  {DMG}\n".encode(), "Invalid checksum file.")
    return files


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


def github(method, path, data=None, *, upload=False, missing_ok=False):
    host = "uploads.github.com" if upload else "api.github.com"
    headers = {
        "Authorization": "Bearer " + os.environ["GH_TOKEN"],
        "Accept": "application/vnd.github+json",
        "X-GitHub-Api-Version": "2026-03-10",
    }
    if upload:
        headers["Content-Type"] = "application/octet-stream"
    elif data is not None:
        data = json.dumps(data).encode()
        headers["Content-Type"] = "application/json"
    request = urllib.request.Request(f"https://{host}/repos/{REPO}{path}", data, headers, method=method)
    try:
        with urllib.request.build_opener(NoRedirect).open(request, timeout=150) as response:
            return json.load(response)
    except urllib.error.HTTPError as exc:
        if missing_ok and exc.code == 404:
            return None
        raise SystemExit(f"GitHub {method} {path} returned HTTP {exc.code}.") from None


def publish(folder):
    env = os.environ
    require(env.get("GITHUB_REPOSITORY") == REPO and env.get("GITHUB_REPOSITORY_ID") == "1514975554"
            and env.get("GITHUB_ACTOR_ID") == "39155160" and env.get("GITHUB_TRIGGERING_ACTOR") == "codephage2020"
            and env.get("GITHUB_REF") == "refs/heads/main" and env.get("GITHUB_EVENT_NAME") == "workflow_dispatch"
            and env.get("GITHUB_JOB") == "publish" and env.get("RUNNER_NAME") == "pawside-mac-mini",
            "Release requires the owner's Mac mini workflow on main.")
    sha = env["GITHUB_SHA"]
    require(re.fullmatch("[0-9a-f]{40}", sha), "Invalid source revision.")
    version, tag = version_tag(env["PREVIEW"])
    expected = env["DMG_SHA256"]
    files = release_files(folder, expected)

    def check_target():
        require(github("GET", "/git/ref/heads/main")["object"]["sha"] == sha, "Main has advanced.")
        require(github("GET", "/git/ref/tags/" + tag, missing_ok=True) is None, "Tag already exists.")

    check_target()
    notes = (
        "小白、66 和饭团可以一起出场、轮流值班，陪你接球、换装和制作贴纸。三只伙伴的互动均在本机完成。\n\n"
        "**适用系统**　Apple 芯片的 Mac，macOS 14 或更新版本。\n\n"
        f"**安装**　下载 `{DMG}`，打开后将「爪爪」拖进「应用程序」。启动后点菜单栏的爪印。\n\n"
        "**签名**　此预览版采用本地临时签名，尚未经过 Apple 公证，系统可能会阻止启动。\n\n"
        f"**文件校验**　下载同一版本的 `{SUMS}`，在两个文件所在的目录执行 `shasum -a 256 -c {SUMS}`。\n\n"
        f"SHA-256 `{expected}`\n\n[源码](https://github.com/{REPO}/commit/{sha}) · "
        f"[Mac mini 构建记录](https://github.com/{REPO}/actions/runs/{env['GITHUB_RUN_ID']})"
    )
    draft = github("POST", "/releases", {
        "tag_name": tag, "target_commitish": sha, "name": f"爪爪 {version} · Mac 预览版 {env['PREVIEW']}",
        "body": notes, "draft": True, "prerelease": True,
    })
    require(draft["draft"] and draft["tag_name"] == tag and draft["target_commitish"] == sha, "Unexpected draft.")
    path = f"/releases/{int(draft['id'])}"
    for name, data in files.items():
        asset = github("POST", f"{path}/assets?name={name}", data, upload=True)
        require(asset["name"] == name and asset["state"] == "uploaded" and asset["size"] == len(data)
                and asset.get("digest") == "sha256:" + hashlib.sha256(data).hexdigest(),
                "Uploaded asset did not match. Draft retained.")
    check_target()
    release = github("GET", path)
    require(release["draft"] and release["tag_name"] == tag and release["target_commitish"] == sha
            and {a["name"]: a["digest"] for a in release["assets"]}
            == {name: "sha256:" + hashlib.sha256(data).hexdigest() for name, data in files.items()},
            "Release changed during upload. Draft retained.")
    published = github("PATCH", path, {"draft": False, "prerelease": True, "make_latest": "false"})
    require(not published["draft"] and published["prerelease"], "Publication failed.")
    print(published["html_url"])


if __name__ == "__main__":
    require(len(sys.argv) == 2, "Use the Mac mini release workflow.")
    if sys.argv[1] == "--check-version":
        print(version_tag(os.environ["PREVIEW"])[1])
    else:
        publish(Path(sys.argv[1]))
