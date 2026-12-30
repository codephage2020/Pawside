"""Publish exactly the verified Mac mini artifact as a GitHub prerelease."""

import os
import plistlib
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from release_common import (REPO, ROOT, SUMS, check_context, publish_preview, release_files,
                            require, validate_preview)

DMG = "Pawside-macOS-arm64.dmg"


def version_tag(preview):
    validate_preview(preview)
    with (ROOT / "macOS/Info.plist").open("rb") as source:
        version = plistlib.load(source)["CFBundleShortVersionString"]
    require(re.fullmatch(r"[0-9]+\.[0-9]+(?:\.[0-9]+)?", version), "Invalid app version.")
    normalized = version + ".0" if version.count(".") == 1 else version
    return version, f"v{normalized}-preview.{preview}"


def publish(folder):
    env = os.environ
    sha = check_context("pawside-mac-mini")
    version, tag = version_tag(env["PREVIEW"])
    expected = env["DMG_SHA256"]
    files = release_files(folder, {DMG: expected})
    notes = (
        "**把你的毛孩子带回桌面**　在小屋按 **⌘N** 选 1–4 张自家猫狗的照片，填写名字，用自己的生图 API 或本机 Codex / Claude Code 生成 48 帧动作后点「接回家」。\n\n"
        f"制作需要你自己的生图 API 或具备生图能力的 Agent。照片可能交由云端处理并产生费用。[制作与隐私说明](https://github.com/{REPO}/blob/{sha}/macOS/README.md#照片桌宠源码版)\n\n"
        "**桌面毛孩子 × AI Agent 搭子**　支持一句话让 AI 画新动作、自定义动作编排与导出网站/WebView 嵌入包（含 WebMCP）、按不同 Agent 自动切换专属穿搭，以及 Codex 电脑操作「宠物鼠标」。在「设置 → 桌面偏好」还支持切换 **中文 / English / 跟随系统**。\n\n"
        f"本机连接默认关闭。启用后，同一 Mac 账户下的应用可以查看进度与气泡。回复可能交由外部助手在云端处理。[接入与隐私说明](https://github.com/{REPO}/blob/{sha}/integrations/README.md)\n\n"
        "**适用系统**　Apple 芯片的 Mac，macOS 14 或更新版本。\n\n"
        f"**安装**　下载 `{DMG}`，打开后将「爪爪」拖进「应用程序」。启动后点菜单栏的爪印。\n\n"
        "**签名**　此预览版采用本地临时签名，尚未经过 Apple 公证，系统可能会阻止启动。\n\n"
        f"**文件校验**　下载同一版本的 `{SUMS}`，在两个文件所在的目录执行 `shasum -a 256 -c {SUMS}`。\n\n"
        f"SHA-256 `{expected}`\n\n[源码](https://github.com/{REPO}/commit/{sha}) · "
        f"[Mac mini 构建记录](https://github.com/{REPO}/actions/runs/{env['GITHUB_RUN_ID']})"
    )
    publish_preview(sha, tag, f"爪爪 {version} · Mac 预览版 {env['PREVIEW']}", notes, files)


if __name__ == "__main__":
    require(len(sys.argv) == 2, "Use the Mac mini release workflow.")
    if sys.argv[1] == "--check-version":
        print(version_tag(os.environ["PREVIEW"])[1])
    else:
        publish(Path(sys.argv[1]))
