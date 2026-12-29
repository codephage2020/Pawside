"""Exercise the packaged Windows helper without contacting a running pet."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile


def exercise(executable, directory):
    env = dict(os.environ, PAW_BRIDGE_DIR=directory, CODEX_THREAD_ID="isolated-test")
    options = dict(env=env, encoding="utf-8")

    def cli(*args, data=None):
        return json.loads(subprocess.check_output(
            [executable, *args], input=data, timeout=8, **options))

    with subprocess.Popen([executable, "market-host"], stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, **options) as market:
        market.stdin.write('{"type":"market","op":"show"}\n{"type":"poll"}\n')
        market.stdin.flush()
        view = json.loads(market.stdout.readline().split("\t")[2])["market"]
        assert set(view["installed"]) == {"studio.codex", "studio.input"}
        assert not (Path(directory) / "runtime.json").exists()
        market.stdin.close()
        assert market.wait(timeout=5) == 0

    with subprocess.Popen([executable, "serve"], stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, **options) as app:
        def send(**message):
            app.stdin.write(json.dumps(message) + "\n")
            app.stdin.flush()

        def poll():
            send(type="poll")
            _, _, body = app.stdout.readline().split("\t")
            return json.loads(body)["bridgeCards"]

        try:
            send(type="settings", interactive=True, codex=True, controls=False)
            assert poll() == []
            assert cli("ping")["ok"]
            assert cli("plugin", "list")["plugins"] == []
            tools = cli("mcp", data=json.dumps({"id": 1, "method": "tools/list"}) + "\n")
            assert {"paw_plugins", "paw_emit"} <= {t["name"] for t in tools["result"]["tools"]}
            assert cli("say", "你好")["ok"] and poll()[0]["label"] == "你好"
            run = cli("desktop", "start", "--label", "运行检查")["run"]
            card = next(c for c in poll() if c["kind"] == "task")
            send(type="reply", id=card["id"], text="补充一")
            assert cli("desktop", "watch", run)["updates"] == ["补充一"]
            assert cli("desktop", "check", run)["updates"] == []
            question = cli("ask", "请选择", "--actions", "A,B", "--no-wait")
            assert "请选择" not in json.dumps(cli("state"), ensure_ascii=False)
            send(type="reply", id=question["id"], choice="B")
            poll()
            assert cli("result", data=json.dumps(question))["actionLabel"] == "B"
            assert not cli("desktop", "finish", run)["active"]
            req = {"id": 1, "method": "tools/call", "params": {"name": "paw_get_state"}}
            assert not cli("mcp", data=json.dumps(req) + "\n")["result"]["isError"]
            hook = json.dumps({"session_id": "test", "hook_event_name": "UserPromptSubmit"})
            first = cli("hook", "codex-desktop", data=hook)
            assert first != cli("hook", "codex-desktop", data=hook)
            same = json.dumps({"session_id": "test", "turn_id": "one", "hook_event_name": "UserPromptSubmit"})
            assert cli("hook", "codex-desktop", data=same) == cli("hook", "codex-desktop", data=same)
            assert len([c for c in poll() if c["kind"] == "task"]) == 1
        finally:
            app.stdin.close()
            try:
                assert app.wait(timeout=5) == 0
            except subprocess.TimeoutExpired:
                app.kill()
                raise
    assert not (Path(directory) / "runtime.json").exists()


if __name__ == "__main__":
    for path in sys.argv[1:]:
        with tempfile.TemporaryDirectory() as tmp:
            exercise(Path(path).resolve(), tmp)
            print(f"{path} passed bridge smoke tests.")
