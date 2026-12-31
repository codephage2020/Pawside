"""Publish the verified pawside-dsh tarball and rolling latest manifest."""

import json
import hashlib
import os
import shutil
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from release_common import github, release_files, require

PLUGIN_TAG = "pawside-dsh-latest"
LATEST = "latest.json"
SUMS = "SHA256SUMS"


def release_by_tag(tag):
    return github("GET", f"/releases/tags/{tag}", missing_ok=True)


def upload_asset(release_id, name, data):
    asset = github("POST", f"/releases/{int(release_id)}/assets?name={name}", data, upload=True)
    require(asset["name"] == name and asset["state"] == "uploaded" and asset["size"] == len(data),
            f"Upload of {name} did not match.")


def delete_asset(asset_id):
    github("DELETE", f"/releases/assets/{int(asset_id)}")


def publish(folder, sha):
    require(github("GET", "/git/ref/heads/main")["object"]["sha"] == sha, "Main has advanced.")
    latest = json.loads((folder / LATEST).read_text(encoding="utf-8"))
    version = latest["version"]
    require(latest.get("apiVersion") == 1 and latest.get("name") == "pawside-dsh"
            and latest.get("compat") == "1", "Invalid plugin manifest.")
    tarball = f"pawside-dsh-{version}.tgz"
    expected = {tarball: latest["sha256"]}
    with tempfile.TemporaryDirectory() as temp:
        checked = Path(temp)
        shutil.copyfile(folder / tarball, checked / tarball)
        shutil.copyfile(folder / SUMS, checked / SUMS)
        files = release_files(checked, expected)
    files[LATEST] = (folder / LATEST).read_bytes()
    require(latest["size"] == len(files[tarball]), "Manifest size mismatch.")
    require(latest["url"] == f"https://github.com/codephage2020/Pawside/releases/download/"
                             f"pawside-dsh-v{version}/{tarball}", "Manifest URL mismatch.")

    version_tag = f"pawside-dsh-v{version}"
    existing_version_release = release_by_tag(version_tag)
    if existing_version_release is not None:
        existing_assets = {a["name"]: a.get("digest") for a in existing_version_release.get("assets", [])}
        wanted_assets = {name: "sha256:" + expected.get(name, hashlib.sha256(files[name]).hexdigest())
                         for name in (tarball, SUMS)}
        require(existing_assets == wanted_assets,
                "Plugin version tag already exists with different assets.")
    else:
        require(github("GET", "/git/ref/tags/" + version_tag, missing_ok=True) is None,
                "Plugin version tag already exists.")
        draft = github("POST", "/releases", {
            "tag_name": version_tag, "target_commitish": sha,
            "name": f"pawside-dsh {version}",
            "body": f"Immutable pawside-dsh plugin release {version}. Check `latest.json` from the `pawside-dsh-latest` release for automatic updates.",
            "draft": True, "prerelease": False,
        })
        version_path = f"/releases/{int(draft['id'])}"
        for name in (tarball, SUMS):
            asset = github("POST", f"{version_path}/assets?name={name}", files[name], upload=True)
            digest = expected.get(name, hashlib.sha256(files[name]).hexdigest())
            require(asset["name"] == name and asset["state"] == "uploaded" and asset["size"] == len(files[name])
                    and asset.get("digest") == "sha256:" + digest,
                    f"Uploaded asset {name} did not match.")
        require(github("GET", "/git/ref/heads/main")["object"]["sha"] == sha, "Main has advanced.")
        release = github("PATCH", version_path, {"draft": False, "prerelease": False, "make_latest": "false"})
        require(not release["draft"] and release["tag_name"] == version_tag, "Version release publication failed.")
        require(github("GET", "/git/ref/tags/" + version_tag, missing_ok=True) is not None,
                "Version tag was not created.")

    rolling = release_by_tag(PLUGIN_TAG)
    if rolling is None:
        rolling = github("POST", "/releases", {
            "tag_name": PLUGIN_TAG, "target_commitish": sha,
            "name": "pawside-dsh latest",
            "body": "Rolling pointer to the latest published pawside-dsh plugin. `latest.json` contains the verified download URL and SHA-256.",
            "draft": False, "prerelease": False,
        })
        updated = github("PATCH", f"/releases/{int(rolling['id'])}", {"make_latest": "false"})
        require(updated["tag_name"] == PLUGIN_TAG, "Unexpected rolling release.")
    rolling_id = int(rolling["id"])
    existing = {a["name"]: a["id"] for a in rolling["assets"]}
    if LATEST in existing:
        delete_asset(existing[LATEST])
    upload_asset(rolling_id, LATEST, files[LATEST])
    require(release_by_tag(PLUGIN_TAG)["assets"][0]["name"] == LATEST, "Rolling release contains extra assets.")
    print(f"Published {version_tag} and updated {PLUGIN_TAG}/{LATEST}")


if __name__ == "__main__":
    require(len(sys.argv) == 2, "Usage: release-dsh-plugin.py <verified-folder>")
    folder = Path(sys.argv[1])
    require(folder.is_dir() and not folder.is_symlink(), "Invalid verified folder.")
    publish(folder, os.environ["GITHUB_SHA"])
