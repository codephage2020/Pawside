"""Publish only the installer and portable archive verified by Windows x64 CI."""
import os
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from release_common import (REPO, ROOT, SUMS, check_context, check_target, publish_preview,
                            release_files, require, validate_preview)

SETUP = "Pawside-Windows-x64-Setup.exe"
PORTABLE = "Pawside-Windows-x64-Portable.zip"
RUNNER = "pawside-windows-x64"


def version_tag(preview):
    validate_preview(preview)
    source = (ROOT / "windows/build/installer.nsi").read_text(encoding="utf-8-sig")
    versions = re.findall(r'^!define APP_VERSION "(\d+\.\d+\.\d+)"$', source, re.M | re.ASCII)
    require(len(versions) == 1 and f'!define APP_VERSION_FULL "{versions[0]}.0"' in source.splitlines(),
            "Invalid or inconsistent installer version.")
    return versions[0], f"windows-v{versions[0]}-preview.{preview}"


def verified_files(folder):
    return release_files(folder, {SETUP: os.environ.get("SETUP_SHA256", ""),
                                  PORTABLE: os.environ.get("PORTABLE_SHA256", "")})


def publish(folder):
    env = os.environ
    sha = check_context(RUNNER)
    require(env.get("RUNNER_OS") == "Windows" and env.get("RUNNER_ARCH") == "X64"
            and env.get("GITHUB_WORKFLOW_REF") == f"{REPO}/.github/workflows/windows.yml@refs/heads/main"
            and env.get("GITHUB_WORKFLOW_SHA") == sha, "Expected the Windows x64 workflow on main.")
    version, tag = version_tag(env["PREVIEW"])
    files = verified_files(folder)
    notes = (
        "**统一 Pawside 体验与清爽衣橱**　完善全套爪爪光标适配、统一安装版与便携版 `Pawside-Glass.exe` 命名（升级自动兼容旧目录和设置），并精简衣橱去除冗余评分横幅，更聚焦日常穿搭与表情包。\n\n"
        "**AI 互联与插件市场**　按 **Ctrl + 7** 打开「AI 互联」，进入「插件市场」搜索、安装、更新插件，或为不同键盘布局和应用选择桌宠动作。开启「本机连接」「允许提问和留言」和「Codex」插件，合并新版桌面钩子配置即可在任务卡片直接补充要求（活跃会话直投，回执异常保留草稿 5 分钟）。\n\n"
        "本机连接默认关闭。输入法与应用规则可独立运行。安装版和便携版均在 Windows x64 上构建并验证。\n\n"
        "**系统**　Windows 10 / 11 x64。控制台需要 [Microsoft Edge WebView2 运行时]"
        "(https://developer.microsoft.com/microsoft-edge/webview2/)。\n\n"
        f"**安装版**　下载 `{SETUP}`，运行安装程序。更新时会沿用原来的安装目录和设置。\n\n"
        f"**便携版**　完整解压 `{PORTABLE}`，运行其中的 `Pawside-Glass.exe`。请保留同目录的 paw.exe 和 WebView2Loader.dll。便携版独立保存设置。\n\n"
        "**签名**　预览版尚未签名，Windows 可能提示发布者未知。\n\n"
        f"**校验**　在 PowerShell 里运行 `Get-FileHash .\\文件名 -Algorithm SHA256`，与 `{SUMS}` 逐项核对。\n\n"
        f"安装版 SHA-256 `{env['SETUP_SHA256']}`\n\n便携版 SHA-256 `{env['PORTABLE_SHA256']}`\n\n"
        f"[源码](https://github.com/{REPO}/commit/{sha}) · "
        f"[Windows x64 构建记录](https://github.com/{REPO}/actions/runs/{env['GITHUB_RUN_ID']})"
    )
    publish_preview(sha, tag, f"爪爪 {version} · Windows 预览版 {env['PREVIEW']}", notes, files)


if __name__ == "__main__":
    if len(sys.argv) == 2 and sys.argv[1] == "--check-version":
        print(version_tag(os.environ["PREVIEW"])[1])
    elif len(sys.argv) == 3 and sys.argv[1] == "--rehearse":
        verified_files(Path(sys.argv[2]))
        tag = version_tag(os.environ["PREVIEW"])[1]
        check_target(os.environ["GITHUB_SHA"], tag)
        print(f"Verified {tag} and all three files. Rehearsal complete, no release created.")
    elif len(sys.argv) == 2:
        publish(Path(sys.argv[1]))
    else:
        raise SystemExit("Use the Windows x64 release workflow.")
