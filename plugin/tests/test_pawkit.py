"""Run with python3 -B -m unittest discover -s tests -v from the registry root."""

import contextlib
import hashlib
import http.client
import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
from urllib.parse import urlsplit

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
import pawkit


def ime():
    return {
        "schema": 2,
        "id": "demo.input",
        "name": "输入提示",
        "summary": "切换时挥爪",
        "version": "1.2.0",
        "rules": [
            {"event": "zh", "trigger": "inputSource", "language": "zh", "action": "greet"},
            {"event": "other", "trigger": "inputSource", "language": "*", "action": "stretch"},
        ],
    }


class FormatTests(unittest.TestCase):
    def test_input_language_and_events(self):
        doc = ime()
        doc["rules"].extend([
            {"event": "choice", "label": "选择", "action": "ask", "text": "用哪种语言？", "choices": ["中文", "英文"]},
            {"event": "english", "trigger": "inputSource", "language": "eng", "action": "think"},
        ])
        self.assertEqual(pawkit.manifest(pawkit.encode(doc)), doc)

    def test_schema_1_check_allows_local_version(self):
        doc = dict(ime(), schema=1, version="1.0", bundleID="com.apple.TextEdit", rules=[
            {"event": "write", "trigger": "typing", "action": "type"},
            {"event": "open", "trigger": "activate", "action": "greet"},
            {"event": "note", "action": "say", "text": "准备好了"},
        ])
        del doc["summary"]
        data = pawkit.encode(doc)
        self.assertEqual(pawkit.manifest(data, public=False), doc)
        with self.assertRaises(pawkit.Invalid):
            pawkit.manifest(data)

    def test_input_source_rules(self):
        base = ime()
        rule = base["rules"][0]
        for fields in [
            {"language": value} for value in ["", "ZH", "zh-CN", "a", 7, ["zh"], None]
        ] + [
            {"label": "中文"}, {"action": "ask", "text": "选择", "choices": ["a", "b"]},
            {"action": "say", "text": "文字"}, {"trigger": "typing"}, {"trigger": "not-real"},
            {"action": "run"}, {"text": "文字"}, {"choices": []}, {"action": []},
        ]:
            with self.subTest(fields=fields), self.assertRaises(pawkit.Invalid):
                pawkit.manifest(pawkit.encode(dict(base, rules=[dict(rule, **fields)])))
        for doc in [
            dict(base, schema=1), dict(base, bundleID="app.example"),
            dict(base, rules=[rule, dict(rule, event="repeat")]),
            dict(base, rules=[rule, dict(rule, language="ja")]),
            dict(base, rules=[{"event": "beat", "action": "type", "language": None}]),
            dict(base, rules=[rule, {"event": "press", "trigger": "typing", "action": "type"}],
                 bundleID="app.example"),
        ]:
            with self.subTest(doc=doc), self.assertRaises(pawkit.Invalid):
                pawkit.manifest(pawkit.encode(doc))

    def test_rules_commands_and_limits(self):
        for rules in [
            [], [{"event": f"beat{i}", "action": "type"} for i in range(17)],
            [{"event": "beat", "action": "type", "script": "extra"}],
            [{"event": "open", "trigger": "activate", "action": "think"}],
            [{"event": "question", "action": "ask", "text": "选一个", "choices": ["A", "A"]}],
            [{"event": "choice", "action": "ask", "text": "选一个", "choices": ["é", "e\u0301"]}],
            [{"event": "note", "action": "say"}], [{"event": "job", "action": "clear", "text": "全文"}],
            [{"event": "name", "action": "type", "label": "x" * 19}],
            [{"event": "bad..name", "action": "snack"}],
        ]:
            with self.subTest(rules=rules), self.assertRaises(pawkit.Invalid):
                pawkit.manifest(pawkit.encode(dict(ime(), rules=rules)))

    def test_json_fields_paths_versions(self):
        for fields in [
            {"id": value} for value in ["plain", "paw.system", "a..b", "../bad", "x./b", "x.", "q.x\n", "x."+64*"y"]
        ] + [
            {"version": value} for value in ["1.0", "01.0.0", "0.2.\u0661", "0.2.1234567", "1.0.0-beta", True]
        ] + [
            {"schema": True}, {"schema": 2.0}, {"options": {}}, {"url": "hidden"}, {"token": "hidden"},
            {"name": " \u202e"}, {"summary": "多\n行"}, {"name": 5}, {"name": "abc\u202d"}, {"name": "\t"},
            {"name": "应用搭档"},
        ]:
            with self.subTest(fields=fields), self.assertRaises(pawkit.Invalid):
                pawkit.manifest(pawkit.encode(dict(ime(), **fields)))
        good = pawkit.encode(ime())
        for bad in [
            good.replace(b'"schema": 2', b'"schema": 1, "schema": 2'),
            good.replace(b'"event": "zh"', b'"event": "xx", "event": "zh"'),
            good.replace(b'"schema": 2', b'"schema": NaN'),
            good + b" " * 32768, b"\xff", b"", b"[]",
        ]:
            with self.assertRaises(pawkit.Invalid):
                pawkit.manifest(bad)

    def test_catalog_limits_sort_and_metadata(self):
        row = {"id": "demo.input", "name": "切换", "version": "1.0.0", "summary": "切换简介",
               "author": "演示", "category": "输入法", "sha256": "0" * 64}
        def encoded(rows):
            return pawkit.encode({"schema": 1, "plugins": rows})
        self.assertEqual(pawkit.catalog(encoded([row])), {row["id"]: row})
        for rows in [
            [row, row], [row, dict(row, id="other.app")],
            [row, dict(row, id="a.b", name="第二")],
            [dict(row, url="untrusted")], [dict(row, sha256="A"*64)], [dict(row, category="隐藏")],
            [dict(row, author="字"*41)], [row] * 201,
        ]:
            with self.subTest(rows=rows[:2]), self.assertRaises(pawkit.Invalid):
                pawkit.catalog(encoded(rows))
        with self.assertRaises(pawkit.Invalid):
            pawkit.catalog(encoded([]) + b" " * 262144)


class WorkflowTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="pawkit-test-")
        self.addCleanup(temp.cleanup)
        self.tmp = Path(temp.name)
        self.root = self.tmp / "market"
        self.parent = self.root / "source"
        self.init("demo.input", "切换", "ime")
        self.src = self.parent / "demo.input"
        self.manifest = self.src / "plugin.pawplugin"
        self.meta = self.src / "metadata.json"
        self.index = self.root / "index.json"
        self.package = self.root / "packages" / "demo.input" / "1.0.0.pawplugin"

    def invoke(self, *args, ok=True):
        output = io.StringIO()
        with contextlib.redirect_stdout(output), contextlib.redirect_stderr(output):
            rc = pawkit.main([str(arg) for arg in args])
        self.assertEqual(rc, 0 if ok else 1, output.getvalue())
        return output.getvalue()

    def init(self, key, name, template="events"):
        self.invoke("init", key, "--name", name, "--author", "演示", "--template", template, "--output", self.parent)

    def publish(self, ok=True):
        return self.invoke("publish", self.src, "--registry", self.root, ok=ok)

    def set_version(self, version):
        plugin = json.loads(self.manifest.read_bytes())
        plugin["version"] = version
        self.manifest.write_bytes(pawkit.encode(plugin))

    def test_init_pack_publish_verify(self):
        doc = json.loads(self.manifest.read_bytes())
        self.assertEqual([(rule["event"], rule["language"], rule["action"]) for rule in doc["rules"]], [
            ("chinese", "zh", "greet"), ("english", "en", "think"), ("other", "*", "stretch")])
        self.invoke("check", self.src)
        self.invoke("check", self.manifest)
        dist = self.tmp / "dist"
        self.invoke("pack", self.src, "--output", dist)
        self.assertEqual((dist / "demo.input-1.0.0.pawplugin").read_bytes(), self.manifest.read_bytes())
        self.invoke("pack", self.src, "--output", dist, ok=False)
        self.publish()
        original = self.index.read_bytes()
        self.publish()
        self.assertEqual(original, self.index.read_bytes())
        self.invoke("verify", "--registry", self.root, "--sources")
        self.assertEqual(self.package.read_bytes(), self.manifest.read_bytes())
        self.assertEqual(json.loads(original)["plugins"][0]["sha256"], hashlib.sha256(self.manifest.read_bytes()).hexdigest())
        self.assertEqual(set(self.root.iterdir()), {self.parent, self.index, self.root / "packages"})

    def test_finder_metadata_and_multiple_packages(self):
        dist = self.tmp / "dist"
        self.init("demo.progress", "进度")
        for folder in [self.parent, self.src]:
            (folder / ".DS_Store").write_bytes(b"finder")
        self.invoke("pack", self.src, "--output", dist)
        (dist / ".DS_Store").write_bytes(b"finder")
        self.invoke("pack", self.parent / "demo.progress", "--output", dist)
        self.set_version("1.1.0")
        self.invoke("pack", self.src, "--output", dist)
        self.assertEqual(len(list(dist.glob("*.pawplugin"))), 3)
        self.assertIn("已存在", self.invoke("pack", self.src, "--output", dist, ok=False))
        self.publish()
        self.invoke("publish", self.parent / "demo.progress", "--registry", self.root)
        for folder in [self.root / "packages", self.package.parent]:
            (folder / ".DS_Store").write_bytes(b"finder")
        self.invoke("verify", "--registry", self.root, "--sources")
        self.assertNotIn(b"finder", self.index.read_bytes())
        self.assertEqual((self.package.parent / "1.1.0.pawplugin").read_bytes(), self.manifest.read_bytes())
        (self.src / ".DS_Store").unlink()
        (self.src / ".DS_Store").symlink_to(self.meta)
        self.invoke("check", self.src, ok=False)

    def test_private_source_fields_and_files(self):
        original = self.meta.read_bytes()
        self.meta.write_bytes(original.replace(b'"author":', b'"private":true,"author":'))
        self.publish(ok=False)
        self.meta.write_bytes(original)
        (self.src / ".extra").write_bytes(b"extra")
        self.publish(ok=False)
        self.assertFalse(self.index.exists())

    def test_tampering_mismatch_and_incomplete_catalog(self):
        self.publish()
        expected = self.package.read_bytes()
        self.package.write_bytes(expected + b" ")
        self.invoke("verify", "--registry", self.root, ok=False)
        self.set_version("1.1.0")
        self.publish(ok=False)
        self.package.write_bytes(expected)
        self.invoke("verify", "--registry", self.root, "--sources", ok=False)
        bad = json.loads(self.index.read_bytes())
        bad["plugins"][0]["name"] = "与包名称不同"
        self.index.write_bytes(pawkit.encode(bad))
        self.invoke("verify", "--registry", self.root, ok=False)
        self.index.write_bytes(b"{}")
        self.publish(ok=False)
        self.assertEqual(self.index.read_bytes(), b"{}")

    def test_immutability_ownership_and_history(self):
        self.publish()
        original = self.index.read_bytes()
        old = self.tmp / "old"
        shutil.copytree(self.root, old)
        self.manifest.write_bytes(self.manifest.read_bytes() + b"\n")
        self.publish(ok=False)
        self.set_version("0.9.9")
        self.publish(ok=False)
        self.set_version("1.0.1")
        meta = self.meta.read_bytes()
        self.meta.write_bytes(pawkit.encode({"author": "另一作者", "category": "输入法"}))
        self.publish(ok=False)
        self.assertEqual(self.index.read_bytes(), original)
        self.meta.write_bytes(meta)
        self.publish()
        self.set_version("1.0.10")
        self.publish()
        self.invoke("verify", "--registry", self.root, "--sources", "--against", old)
        self.package.write_bytes(self.package.read_bytes() + b"\n")
        self.invoke("verify", "--registry", self.root, "--against", old, ok=False)
        self.package.unlink()
        self.invoke("verify", "--registry", self.root, "--against", old, ok=False)

    def test_index_replace_failure_keeps_previous_snapshot(self):
        self.publish()
        previous = self.index.read_bytes()
        self.set_version("1.1.0")
        with patch.object(os, "replace", side_effect=OSError("interruption")):
            self.publish(ok=False)
        self.assertEqual(self.index.read_bytes(), previous)
        self.assertEqual(pawkit.verified(self.root, json.loads(previous)["plugins"][0]), self.package.read_bytes())
        self.publish()
        self.invoke("verify", "--registry", self.root, "--sources")

    def test_symbolic_links(self):
        link = self.tmp / "link"
        link.symlink_to(self.root, target_is_directory=True)
        self.invoke("check", link / "source/demo.input", ok=False)
        self.invoke("publish", self.src, "--registry", link, ok=False)
        original = self.tmp / "original"
        self.manifest.rename(original)
        self.manifest.symlink_to(original)
        self.publish(ok=False)
        self.manifest.unlink()
        original.rename(self.manifest)
        self.package.parent.parent.symlink_to(self.tmp, target_is_directory=True)
        self.publish(ok=False)
        self.assertFalse((self.tmp / "demo.input").exists())
        self.package.parent.parent.unlink()
        self.index.symlink_to(self.tmp / "missing")
        self.publish(ok=False)
        self.assertFalse((self.tmp / "missing").exists())

    def test_concurrent_publishers(self):
        self.init("a.events", "应用消息")
        procs = [subprocess.Popen([sys.executable, "-B", ROOT / "pawkit.py", "publish", item,
                                  "--registry", self.root], stdout=subprocess.DEVNULL) for item in self.parent.iterdir()]
        self.assertEqual([proc.wait(timeout=10) for proc in procs], [0, 0])
        self.assertEqual([row["id"] for row in json.loads(self.index.read_bytes())["plugins"]], ["a.events", "demo.input"])
        self.invoke("verify", "--registry", self.root, "--sources")

    def test_local_server_only_serves_verified_assets(self):
        self.publish()
        with subprocess.Popen([sys.executable, "-B", ROOT / "pawkit.py", "serve", "--registry",
                               self.root, "--port", "0"], stdout=subprocess.PIPE, text=True) as proc:
            try:
                url = urlsplit(proc.stdout.readline().strip())
                self.assertEqual((url.scheme, url.hostname, url.path), ("http", "127.0.0.1", ""))
                def fetch(route, expected, method="GET"):
                    conn = http.client.HTTPConnection(url.hostname, url.port, timeout=4)
                    try:
                        conn.request(method, route)
                        res = conn.getresponse()
                        self.assertEqual(res.status, expected, route)
                        return res.read()
                    finally:
                        conn.close()
                self.assertEqual(fetch("/index.json?refresh=1", 200), self.index.read_bytes())
                path = "/packages/demo.input/1.0.0.pawplugin"
                self.assertEqual(fetch(path, 200), self.package.read_bytes())
                self.assertEqual(fetch(path, 200, "HEAD"), b"")
                for route in ["/", "/.git/config", "/source/demo.input/plugin.pawplugin",
                              "/packages/demo.input/../../index.json", "/%69ndex.json", "/pawkit.py"]:
                    fetch(route, 404)
                fetch("/index.json", 501, "POST")
                self.set_version("1.1.0")
                self.publish()
                new_path = path.replace("1.0.0", "1.1.0")
                self.assertEqual(fetch(new_path, 200), self.manifest.read_bytes())
                (self.root / new_path[1:]).write_bytes(b"{}")
                fetch(new_path, 503)
            finally:
                proc.terminate()
                proc.wait(timeout=5)


if __name__ == "__main__":
    unittest.main()
