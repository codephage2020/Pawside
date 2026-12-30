<a href="https://codephage2020.github.io/Pawside/"><img src=".github/images/pawside.jpg" width="100%" alt="爪爪 Pawside · 把你的毛孩子带回桌面。照片里的饭团从纸箱探出头，桌面上的饭团抬爪打招呼。"></a>

# 爪爪 · Pawside

> **桌面毛孩子 × AI Agent 搭子** —— 用自家猫狗的照片生成 48 帧原生桌宠，陪你打字、玩耍、专注，并把 Codex、Claude Code 与 MCP 助手变成桌面上的有温度伙伴。

<p align="center">
  <strong>简体中文</strong>
  · <a href="README_EN.md">English</a>
  · <a href="https://codephage2020.github.io/Pawside/">在线体验</a>
  · <a href="#体验内置桌宠">下载预览版</a>
  · <a href="https://github.com/codephage2020/Pawside/releases">版本记录</a>
  · <a href="LICENSE">开源协议</a>
</p>

## 实机效果

| 宠物跟随 Codex 电脑操作指针 | 不同 Agent 自动切换专属穿搭 | 一句话让 AI 画一段新动作 |
| :---: | :---: | :---: |
| <img src=".github/images/demo-codex-pointer.gif" alt="宠物在桌面跟随 Codex Computer Use 指针" width="280"> | <img src=".github/images/demo-agent-looks.gif" alt="66 根据不同 Agent 切换不同穿搭" width="280"> | <img src=".github/images/demo-ai-action.gif" alt="用一句话为小白画新动作" width="280"> |
| [Codex 宠物鼠标](integrations/README.md#让宠物跟随-codex-指针) | [Agent 穿搭](integrations/README.md#给同一只宠物设置不同的-agent-穿搭) | [AI 画动作与网页嵌入](integrations/portable/README.md) |

## 用照片制作桌宠（Mac 预览版 3）

在搭载 Apple 芯片、运行 macOS 14 或以上版本的 Mac 上下载 [Mac 预览版 3](https://github.com/codephage2020/Pawside/releases/tag/v1.0.0-preview.3)（或[从源码构建](macOS/README.md#从源码构建)）。准备一个生图 API 密钥，或使用能生成图片、写入文件的本机助手。

1. **选照片**　在小屋按 **⌘N**，或把同一只猫狗的 1–4 张照片拖到「毛孩子」。挑一张能看清脸和花纹的，再补一张能看见尾巴的全身照。
2. **填名字**　确认宠物种类和照片使用权，选择生图 API 或本机 Agent。爪爪按照片里的外形生成日常陪伴、跑跳伸展、互动扑抓和转身休息四组动作。
3. **接回家**　逐组预览，每组 12 帧。通过校验后点「接回家」，它就会出现在桌面上。以后可以在「我的毛孩子」里打开它的档案，查看全部 48 帧。

生成时，照片和提示词可能由所选服务在云端处理并产生费用。请先阅读[制作方式、密钥存储与任务恢复](macOS/README.md#照片桌宠源码版)。

## 一起过一天

- **工作时**　让它跟着鼠标走，或在屏幕角落陪你专注。按[互联指南](integrations/README.md)连接 Codex、Claude Code 或其他 MCP 助手后，桌宠会用耳边气泡汇报多任务进度、弹出选项供你确认、支持直接补充要求，并可按不同 Agent 自动换上专属穿搭。Mac 版还支持在「设置 → 桌面偏好」切换 **中文 / English / 跟随系统**。
- **休息时**　按 **Option + P**（Mac）或 **Alt + P**（Windows）打开玩耍盘，选泡泡、羽毛或网球。按 **Esc** 收起玩具。
- **想念它时**　在 Mac 预览版 3 打开档案，给它换装、做表情包，或[画一个它惯用的小动作](macOS/README.md#给它添个动作)。还可以[把它放进自己的网站或应用](integrations/portable/README.md)。

## 体验内置桌宠

[网页互动](https://codephage2020.github.io/Pawside/#meadow)和下列预览版使用小白、66 和饭团作为示例，日常互动可在本机完成。

| 预览版 | 系统要求 | 下载与安装 |
| --- | --- | --- |
| Mac 预览版 3 | Apple 芯片，macOS 14+ | [DMG](https://github.com/codephage2020/Pawside/releases/download/v1.0.0-preview.3/Pawside-macOS-arm64.dmg) · [安装与校验](macOS/README.md#安装与使用) |
| Windows 预览版 4 | Windows 10 / 11 x64，WebView2 | [安装版](https://github.com/codephage2020/Pawside/releases/download/windows-v1.0.0-preview.4/Pawside-Windows-x64-Setup.exe) · [便携版](https://github.com/codephage2020/Pawside/releases/download/windows-v1.0.0-preview.4/Pawside-Windows-x64-Portable.zip) · [安装与校验](windows/README.md#安装与校验) |

Mac 预览版使用临时签名，尚未经过 Apple 公证。Windows 预览版尚未签名。请按对应平台的说明校验安装包。

<details>
<summary>查看 Windows 控制台中的内置示例</summary>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset=".github/images/meadow-night.jpg">
  <img src=".github/images/meadow-day.jpg" alt="Windows 控制台中的三只内置桌宠在草地上休息" width="100%">
</picture>
</details>

## 开发导航

| 想做什么 | 从这里开始 |
| --- | --- |
| 构建 Mac 版 | [构建与发布](macOS/README.md) · [SwiftUI 与 AppKit 源码](macOS/Sources/) |
| 构建 Windows 版 | [构建指南](windows/README.md) · [Win32 与 WebView2 源码](windows/src/) |
| 查看两端共用的代码和素材 | [接球模拟](work/Fetch.cpp) · [动作图](work/Portraits/) · [草地](work/Meadow/) · [声音](voice/) |
| 开发插件 | [插件市场](plugin/README.md) · [开发指南](plugin/CONTRIBUTING.md) · [PawKit](plugin/pawkit.py) |
| 查看测试与发布流程 | [测试](tests/) · [构建脚本](scripts/) · [Mac mini CI](https://github.com/codephage2020/Pawside/actions/workflows/mac-mini.yml) · [Windows x64 CI](https://github.com/codephage2020/Pawside/actions/workflows/windows.yml) |

Mac 在「设置 → 插件」中管理插件，Windows 按 **Ctrl + 7** 进入「AI 互联 → 插件市场」。本机连接默认关闭，开启前请阅读[隐私说明](integrations/README.md#隐私和断开)。

欢迎在 [Issues](https://github.com/codephage2020/Pawside/issues) 反馈问题或提出建议。创建 Pull Request 的权限仅向仓库协作者开放。

## 许可协议

本仓库采用**代码与素材分离许可**：源码、构建脚本、测试与文档遵循 **MIT License**；原创角色原画、草坪背景、预渲染换装素材、声音录制与品牌标识保留所有权利（仅允许随本软件个人非商业使用）。详见 [LICENSE](LICENSE)。
