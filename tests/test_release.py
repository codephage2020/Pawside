"""Offline tests for the preview publishing gate. These never contact GitHub."""

import hashlib
import importlib.util
import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

SCRIPT = Path(__file__).resolve().parents[1] / "scripts" / "release-macos.py"
spec = importlib.util.spec_from_file_location("release", SCRIPT)
release = importlib.util.module_from_spec(spec)
spec.loader.exec_module(release)


class ReleaseTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.folder = Path(temp.name)
        self.sha = "a" * 40
        image = b"verified preview fixture"
        digest = hashlib.sha256(image).hexdigest()
        (self.folder / release.DMG).write_bytes(image)
        (self.folder / release.SUMS).write_text(f"{digest}  {release.DMG}\n")
        env = patch.dict(os.environ, dict(
            GITHUB_REPOSITORY=release.REPO, GITHUB_REPOSITORY_ID="1514975554",
            GITHUB_ACTOR_ID="39155160", GITHUB_TRIGGERING_ACTOR="codephage2020",
            GITHUB_REF="refs/heads/main", GITHUB_EVENT_NAME="workflow_dispatch",
            GITHUB_JOB="publish", GITHUB_SHA=self.sha, GITHUB_RUN_ID="100",
            RUNNER_NAME="pawside-mac-mini", PREVIEW="1", DMG_SHA256=digest,
        ), clear=True)
        env.start()
        self.addCleanup(env.stop)
        self.calls = []
        self.draft = {}
        self.tag_exists = self.bad_digest = self.advance = False
        api = patch.object(release, "github", self.api)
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
            self.draft.update(data or {})
            return self.draft
        self.fail(f"Unexpected request {method} {path}")

    def test_only_releases_verified_app_and_checksums(self):
        release.publish(self.folder)
        self.assertFalse(self.draft["draft"])
        self.assertTrue(self.draft["prerelease"])
        self.assertEqual(self.sha, self.draft["target_commitish"])
        self.assertEqual([a["name"] for a in self.draft["assets"]], [release.DMG, release.SUMS])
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
                release.publish(self.folder)
        self.assertEqual(self.calls, [])

    def test_extra_file_and_symlink(self):
        extra = self.folder / "extra"
        extra.write_text("extra")
        with self.assertRaises(SystemExit):
            release.publish(self.folder)
        extra.unlink()
        (self.folder / release.DMG).unlink()
        (self.folder / release.DMG).symlink_to(self.folder / release.SUMS)
        with self.assertRaises(SystemExit):
            release.publish(self.folder)
        self.assertEqual(self.calls, [])

    def test_changed_checksum_or_image(self):
        for name in (release.SUMS, release.DMG):
            path = self.folder / name
            data = path.read_bytes()
            path.write_bytes(data + b"!")
            with self.assertRaises(SystemExit):
                release.publish(self.folder)
            path.write_bytes(data)
        self.assertEqual(self.calls, [])

    def test_protect_existing_tag(self):
        self.tag_exists = True
        with self.assertRaises(SystemExit):
            release.publish(self.folder)
        self.assertFalse(self.draft)

    def test_stop_before_publication_on_remote_digest_failure(self):
        self.bad_digest = True
        with self.assertRaises(SystemExit):
            release.publish(self.folder)
        self.assertTrue(self.draft["draft"])

    def test_stop_before_publication_if_main_advances(self):
        self.advance = True
        with self.assertRaises(SystemExit):
            release.publish(self.folder)
        self.assertTrue(self.draft["draft"])
