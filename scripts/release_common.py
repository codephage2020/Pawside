"""Shared gates for publishing verified desktop artifacts from our own runners."""

import hashlib
import json
import os
import re
import urllib.error
import urllib.request
from pathlib import Path

REPO = "codephage2020/Pawside"
SUMS = "SHA256SUMS"
ROOT = Path(__file__).resolve().parents[1]


def require(ok, message):
    if not ok:
        raise SystemExit(message)


def validate_preview(preview):
    require(re.fullmatch(r"[1-9][0-9]{0,5}", preview), "Use a positive preview number.")


def release_files(folder, expected):
    require(expected and all(re.fullmatch("[0-9a-f]{64}", value) for value in expected.values()),
            "Missing build digest.")
    require(not folder.is_symlink() and folder.is_dir(), "Missing release directory.")
    require({p.name for p in folder.iterdir()} == {*expected, SUMS}, "Unexpected release files.")
    files = {}
    for name in (*expected, SUMS):
        path = folder / name
        require(path.is_file() and not path.is_symlink(), "Invalid release file.")
        files[name] = path.read_bytes()
    for name, value in expected.items():
        require(files[name] and hashlib.sha256(files[name]).hexdigest() == value, f"{name} hash mismatch.")
    sums = "".join(f"{value}  {name}\n" for name, value in expected.items()).encode()
    require(files[SUMS] == sums, "Invalid checksum file.")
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
        # Installer uploads can take several minutes on the Windows runner.
        with urllib.request.build_opener(NoRedirect).open(request, timeout=360 if upload else 150) as response:
            body = response.read()
            if response.status == 204 or not body:
                return None
            return json.loads(body.decode("utf-8"))
    except urllib.error.HTTPError as exc:
        if missing_ok and exc.code == 404:
            return None
        raise SystemExit(f"GitHub {method} {path} returned HTTP {exc.code}.") from None


def check_target(sha, tag):
    require(github("GET", "/git/ref/heads/main")["object"]["sha"] == sha, "Main has advanced.")
    require(github("GET", "/git/ref/tags/" + tag, missing_ok=True) is None, "Tag already exists.")


def check_context(runner):
    env = os.environ
    require(env.get("GITHUB_REPOSITORY") == REPO and env.get("GITHUB_REPOSITORY_ID") == "1514975554"
            and env.get("GITHUB_ACTOR_ID") == "39155160" and env.get("GITHUB_TRIGGERING_ACTOR") == "codephage2020"
            and env.get("GITHUB_REF") == "refs/heads/main" and env.get("GITHUB_EVENT_NAME") == "workflow_dispatch"
            and env.get("GITHUB_JOB") == "publish" and env.get("RUNNER_NAME") == runner,
            "Release requires the owner's workflow on main and the designated runner.")
    sha = env["GITHUB_SHA"]
    require(re.fullmatch("[0-9a-f]{40}", sha), "Invalid source revision.")
    return sha


def publish_preview(sha, tag, title, notes, files):
    check_target(sha, tag)
    draft = github("POST", "/releases", {
        "tag_name": tag, "target_commitish": sha, "name": title,
        "body": notes, "draft": True, "prerelease": True,
    })
    require(draft["draft"] and draft["tag_name"] == tag and draft["target_commitish"] == sha, "Unexpected draft.")
    path = f"/releases/{int(draft['id'])}"
    for name, data in files.items():
        asset = github("POST", f"{path}/assets?name={name}", data, upload=True)
        require(asset["name"] == name and asset["state"] == "uploaded" and asset["size"] == len(data)
                and asset.get("digest") == "sha256:" + hashlib.sha256(data).hexdigest(),
                "Uploaded asset did not match. Draft retained.")
    check_target(sha, tag)
    release = github("GET", path)
    require(release["draft"] and release["tag_name"] == tag and release["target_commitish"] == sha
            and {a["name"]: a["digest"] for a in release["assets"]}
            == {name: "sha256:" + hashlib.sha256(data).hexdigest() for name, data in files.items()},
            "Release changed during upload. Draft retained.")
    published = github("PATCH", path, {
        "tag_name": tag, "target_commitish": sha, "draft": False, "prerelease": True, "make_latest": "false",
    })
    require(not published["draft"] and published["prerelease"] and published["tag_name"] == tag
            and published["target_commitish"] == sha, "Publication failed.")
    print(published["html_url"])
