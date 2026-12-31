"""Offline tests for the preview publishing gate. These never contact GitHub."""

import hashlib
import importlib.util
import os
import re
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch


def load_release(platform):
    script = Path(__file__).resolve().parents[1] / "scripts" / f"release-{platform}.py"
    spec = importlib.util.spec_from_file_location("release_" + platform, script)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


mac = load_release("macos")
windows = load_release("windows")
import release_common as common


class DownloadTest(unittest.TestCase):
    def test_mac_preview_links(self):
        prefix = f"https://github.com/{common.REPO}/releases/"
        readme = (common.ROOT / "README.md").read_text(encoding="utf-8")
        tags = re.findall(re.escape(prefix + "download/") + r"(v[\d.]+-preview\.\d+)/" + re.escape(mac.DMG), readme)
        if not tags:
            # No published preview links configured yet; ensure no stale preview download URLs remain.
            pattern = re.compile(re.escape(prefix) + r"(?:download|tag)/(?:windows-)?v[\d.]+-preview\.\d+")
            for rel in ("README.md", "README_ZH.md", "macOS/README.md", "macOS/README_ZH.md",
                        "windows/README.md", "windows/README_ZH.md"):
                self.assertIsNone(pattern.search((common.ROOT / rel).read_text(encoding="utf-8")), rel)
            return
        self.assertEqual(len(set(tags)), 1, "Expected one Mac preview in README.md")
        tag = tags[0]
        download = prefix + "download/" + tag + "/"
        self.assertIn(download + mac.DMG, (common.ROOT / "README_ZH.md").read_text(encoding="utf-8"))
        for platform in ("macOS", "windows"):
            for filename in ("README.md", "README_ZH.md"):
                self.assertIn(prefix + "tag/" + tag, (common.ROOT / platform / filename).read_text(encoding="utf-8"))

        # A separate gh-pages checkout and the matching public release can be
        # supplied for a full offline check, without fetching assets during CI.
        if "PAW_PAGES_DIR" in os.environ:
            pages = Path(os.environ["PAW_PAGES_DIR"])
            for name in ("index.html", "try.html"):
                html = (pages / name).read_text(encoding="utf-8")
                links = re.findall(r'href="([^"]+\.dmg)"', html)
                self.assertEqual(links, [download + mac.DMG], name)
                self.assertIn("Mac 预览版 " + tag.split(".")[-1], html)
                self.assertIn(f'href="{download}{common.SUMS}"', html)
                if "PAW_MAC_DOWNLOAD_DIR" in os.environ:
                    folder = Path(os.environ["PAW_MAC_DOWNLOAD_DIR"])
                    data = (folder / mac.DMG).read_bytes()
                    self.assertIn(f"{len(data) / 1_000_000:.1f} MB", html)
                    self.assertEqual((folder / common.SUMS).read_text().split(),
                                     [hashlib.sha256(data).hexdigest(), mac.DMG])


class ReleaseTest(unittest.TestCase):
    release = mac
    runner = "pawside-mac-mini"
    assets = {mac.DMG: "DMG_SHA256"}

    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.folder = Path(temp.name)
        self.sha = "a" * 40
        digests = {}
        sums = []
        for name, key in self.assets.items():
            fixture = f"verified preview fixture {name}".encode()
            digest = hashlib.sha256(fixture).hexdigest()
            (self.folder / name).write_bytes(fixture)
            digests[key] = digest
            sums.append(f"{digest}  {name}\n")
        (self.folder / common.SUMS).write_bytes("".join(sums).encode())
        env = patch.dict(os.environ, dict(
            GITHUB_REPOSITORY=common.REPO, GITHUB_REPOSITORY_ID="1514975554",
            GITHUB_ACTOR_ID="39155160", GITHUB_TRIGGERING_ACTOR="codephage2020",
            GITHUB_REF="refs/heads/main", GITHUB_EVENT_NAME="workflow_dispatch",
            GITHUB_JOB="publish", GITHUB_SHA=self.sha, GITHUB_RUN_ID="100",
            GITHUB_WORKFLOW_REF=f"{common.REPO}/.github/workflows/windows.yml@refs/heads/main",
            GITHUB_WORKFLOW_SHA=self.sha, RUNNER_OS="Windows", RUNNER_ARCH="X64",
            RUNNER_NAME=self.runner, PREVIEW="1", **digests,
        ), clear=True)
        env.start()
        self.addCleanup(env.stop)
        self.calls = []
        self.draft = {}
        self.tag_exists = self.bad_digest = self.advance = False
        api = patch.object(common, "github", self.api)
        api.start()
        self.addCleanup(api.stop)

    def api(self, method, path, data=None, *, upload=False, missing_ok=False):
        self.calls.append((method, path))
        if path == "/git/ref/heads/main":
            return {"object": {"sha": "b" * 40 if self.advance and self.draft else self.sha}}
        if path.startswith("/git/ref/tags/") and missing_ok:
            return {} if self.tag_exists else None
        if (method, path) == ("POST", "/releases"):
            self.assertTrue(data["draft"] and data["prerelease"])
            self.draft = dict(data, id=42, assets=[], html_url="offline preview")
            return self.draft
        if method == "POST" and upload and path.startswith("/releases/42/assets?name="):
            digest = "mismatch" if self.bad_digest else hashlib.sha256(data).hexdigest()
            asset = dict(name=path.split("=")[1], digest="sha256:" + digest, state="uploaded", size=len(data))
            self.draft["assets"].append(asset)
            return asset
        if path == "/releases/42" and method in ("GET", "PATCH"):
            if method == "PATCH":
                self.assertEqual(data["tag_name"], self.draft["tag_name"])
                self.assertEqual(data["target_commitish"], self.sha)
                self.assertEqual(data["make_latest"], "false")
            self.draft.update(data or {})
            return self.draft
        self.fail(f"Unexpected request {method} {path}")

    def test_only_releases_verified_app_and_checksums(self):
        self.release.publish(self.folder)
        self.assertFalse(self.draft["draft"])
        self.assertTrue(self.draft["prerelease"])
        self.assertEqual(self.sha, self.draft["target_commitish"])
        self.assertEqual([a["name"] for a in self.draft["assets"]], [*self.assets, common.SUMS])
        self.assertEqual(self.calls[-1], ("PATCH", "/releases/42"))

    def test_untrusted_events_never_reach_the_api(self):
        for key, value in (
            ("GITHUB_EVENT_NAME", "pull_request"), ("GITHUB_EVENT_NAME", "push"),
            ("GITHUB_ACTOR_ID", "2"), ("GITHUB_TRIGGERING_ACTOR", "other"),
            ("GITHUB_REF", "refs/heads/test"), ("GITHUB_REPOSITORY_ID", "2"),
            ("GITHUB_JOB", "verify"), ("RUNNER_NAME", "other"),
            ("PREVIEW", "0"), ("PREVIEW", "1\n2"), ("PREVIEW", "../1"),
        ):
            with self.subTest(key=key), patch.dict(os.environ, {key: value}), self.assertRaises(SystemExit):
                self.release.publish(self.folder)
        self.assertEqual(self.calls, [])

    def test_extra_file(self):
        extra = self.folder / "extra"
        extra.write_text("extra")
        with self.assertRaises(SystemExit):
            self.release.publish(self.folder)
        self.assertEqual(self.calls, [])

    def test_symlink(self):
        asset = self.folder / next(iter(self.assets))
        asset.unlink()
        try:
            asset.symlink_to(self.folder / common.SUMS)
        except OSError as exc:
            if getattr(exc, "winerror", None) != 1314:
                raise
            # Standard Windows accounts often lack permission to create symlinks.
            asset.write_bytes(f"verified preview fixture {asset.name}".encode())
            with patch.object(Path, "is_symlink", lambda path: path == asset), self.assertRaises(SystemExit):
                self.release.publish(self.folder)
            self.assertEqual(self.calls, [])
            return
        with self.assertRaises(SystemExit):
            self.release.publish(self.folder)
        self.assertEqual(self.calls, [])

    def test_changed_checksum_or_image(self):
        for name in (common.SUMS, *self.assets):
            path = self.folder / name
            data = path.read_bytes()
            path.write_bytes(data + b"!")
            with self.assertRaises(SystemExit):
                self.release.publish(self.folder)
            path.write_bytes(data)
        self.assertEqual(self.calls, [])

    def test_protect_existing_tag(self):
        self.tag_exists = True
        with self.assertRaises(SystemExit):
            self.release.publish(self.folder)
        self.assertFalse(self.draft)

    def test_stop_before_publication_on_remote_digest_failure(self):
        self.bad_digest = True
        with self.assertRaises(SystemExit):
            self.release.publish(self.folder)
        self.assertTrue(self.draft["draft"])

    def test_stop_before_publication_if_main_advances(self):
        self.advance = True
        with self.assertRaises(SystemExit):
            self.release.publish(self.folder)
        self.assertTrue(self.draft["draft"])


class WindowsReleaseTest(ReleaseTest):
    release = windows
    runner = "pawside-windows-x64"
    assets = {windows.SETUP: "SETUP_SHA256", windows.PORTABLE: "PORTABLE_SHA256"}

    def test_distinct_namespace(self):
        version, tag = windows.version_tag("2")
        self.assertEqual(tag, f"windows-v{version}-preview.2")
        self.assertNotEqual(tag, mac.version_tag("2")[1])

    def test_wrong_runner_or_workflow(self):
        for key, value in (
            ("RUNNER_NAME", "pawside-mac-mini"), ("RUNNER_OS", "Linux"), ("RUNNER_ARCH", "ARM64"),
            ("GITHUB_WORKFLOW_REF", "other"), ("GITHUB_WORKFLOW_SHA", "b" * 40),
            ("SETUP_SHA256", ""), ("PORTABLE_SHA256", ""),
        ):
            with self.subTest(key=key), patch.dict(os.environ, {key: value}), self.assertRaises(SystemExit):
                windows.publish(self.folder)
        self.assertEqual(self.calls, [])
