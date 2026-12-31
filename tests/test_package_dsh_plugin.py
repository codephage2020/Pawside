"""Tests for the immutable pawside-dsh package format."""

import hashlib
import json
import shutil
import subprocess
import sys
import tarfile
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "scripts/package-dsh-plugin.py"
SOURCE = ROOT / "integrations/dsh/pawside-dsh"


class PackageDshPluginTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.repo = self.root / "repo"
        shutil.copytree(ROOT / "scripts", self.repo / "scripts")
        shutil.copytree(SOURCE, self.repo / SOURCE.relative_to(ROOT))
        self.out = self.root / "out"

    def tearDown(self):
        self.temp.cleanup()

    def package(self, *args):
        env = dict(__import__("os").environ, PAW_DSH_PLUGIN_SRC=str(self.repo / SOURCE.relative_to(ROOT)))
        return subprocess.run([sys.executable, "-I", str(self.repo / "scripts/package-dsh-plugin.py"),
                               *map(str, args)], capture_output=True, text=True, env=env)

    def test_deterministic_bundle_and_manifest(self):
        version = json.loads((self.repo / SOURCE.relative_to(ROOT) / "package.json").read_text(encoding="utf-8"))["version"]
        tarball_name = f"pawside-dsh-{version}.tgz"
        first = self.package(self.out)
        self.assertEqual(first.returncode, 0, first.stderr)
        digests = []
        for tag in ("a", "b"):
            target = self.root / tag
            result = self.package(target)
            self.assertEqual(result.returncode, 0, result.stderr)
            digests.append(hashlib.sha256((target / tarball_name).read_bytes()).hexdigest())
        self.assertEqual(digests[0], digests[1])
        manifest = json.loads((self.out / "latest.json").read_text(encoding="utf-8"))
        self.assertEqual(manifest["version"], version)
        self.assertEqual(manifest["sha256"], digests[0])
        self.assertEqual((self.out / "SHA256SUMS").read_text(encoding="utf-8"),
                         f"{digests[0]}  {tarball_name}\n")
        check = self.package("--check", self.out)
        self.assertEqual(check.returncode, 0, check.stderr)
        with tarfile.open(self.out / tarball_name, "r:gz") as archive:
            self.assertEqual([m.name for m in archive.getmembers()],
                             [f"pawside-dsh/{name}" for name in
                              ("package.json", "cordis.patch.yml", "index.js", "README.md")])
            patch = archive.extractfile("pawside-dsh/cordis.patch.yml").read().decode("utf-8")
            self.assertIn('/Applications/爪爪.app/Contents/MacOS/paw', patch)

    def test_version_bump_required_after_change(self):
        self.assertEqual(self.package(self.out).returncode, 0)
        (self.repo / SOURCE.relative_to(ROOT) / "index.js").write_text("export const name = 'pawside-dsh'\n")
        second = self.package(self.out)
        self.assertNotEqual(second.returncode, 0)
        self.assertIn("bump", second.stderr)
        package_json = self.repo / SOURCE.relative_to(ROOT) / "package.json"
        data = json.loads(package_json.read_text(encoding="utf-8"))
        data["version"] = "1.0.1"
        package_json.write_text(json.dumps(data), encoding="utf-8")
        bumped = self.root / "bumped"
        self.assertEqual(self.package(bumped).returncode, 0)
        self.assertEqual(json.loads((bumped / "latest.json").read_text())["version"], "1.0.1")

    def test_rejects_non_self_contained_patch(self):
        patch = self.repo / SOURCE.relative_to(ROOT) / "cordis.patch.yml"
        patch.write_text(patch.read_text(encoding="utf-8").replace("/Applications/爪爪.app/Contents/MacOS/paw",
                                                                   "./relative/paw"))
        result = self.package(self.out)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("absolute", result.stderr)


if __name__ == "__main__":
    unittest.main()
