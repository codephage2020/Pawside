<a href="https://codephage2020.github.io/Pawside/"><img src=".github/images/pawside.jpg" width="100%" alt="爪爪 Pawside · 把你的毛孩子带回桌面。照片里的饭团从纸箱探出头，桌面上的饭团抬爪打招呼。"></a>

# 爪爪 · Pawside

**把你的毛孩子带回桌面。** 一张照片，就能让它跟着鼠标跑、陪你打字、打个盹。连上 Codex 或 Claude Code，它还会带着任务进度来找你。

<p align="center">
  <strong>简体中文</strong>
  · <a href="README.md">English</a>
  · <a href="https://codephage2020.github.io/Pawside/">在线体验</a>
  · <a href="#体验内置桌宠">下载预览版</a>
  · <a href="https://github.com/codephage2020/Pawside/releases">版本记录</a>
  · <a href="LICENSE">开源协议</a>
</p>

## 用照片制作桌宠（Mac）

在搭载 Apple 芯片、运行 macOS 14 或以上版本的 Mac 上下载 [Mac 预览版 1](https://github.com/codephage2020/Pawside/releases/tag/v1.0.0-preview.1)（或[从源码构建](macOS/README_ZH.md#从源码构建)），打开爪爪小屋。

1. 按 **⌘N**，选择同一只猫狗的 1–4 张照片，或把照片拖到「毛孩子」。
2. 填写名字，核对种类和照片使用权。用自己的生图 API 或能画图的助手绘制四组动作，共 48 个姿态；也可先预览第一组 12 个姿态再决定是否继续。
3. 支持原照对照和单组重画验收。四组通过检查后，点 **接回家**。

API 密钥默认仅保留在内存中，也可按需保存在受保护的本机私密文件。所选服务可能把照片上传云端，预览和生成都可能计费。[照片制作与隐私说明](macOS/README_ZH.md#照片桌宠源码版)

## 体验内置桌宠

[网页互动](https://codephage2020.github.io/Pawside/#meadow)使用小白、66 和饭团作为示例，无需安装即可试玩；也可下载桌面预览版：

| 平台 | 系统要求 | 下载与安装 |
| --- | --- | --- |
| Mac 预览版 1 | Apple 芯片，macOS 14+ | [DMG](https://github.com/codephage2020/Pawside/releases/download/v1.0.0-preview.1/Pawside-macOS-arm64.dmg) · [安装与校验](macOS/README_ZH.md#安装与使用) |
| Windows 预览版 1 | Windows 10 / 11 x64，WebView2 | [安装版](https://github.com/codephage2020/Pawside/releases/download/windows-v1.0.0-preview.1/Pawside-Windows-x64-Setup.exe) · [便携版](https://github.com/codephage2020/Pawside/releases/download/windows-v1.0.0-preview.1/Pawside-Windows-x64-Portable.zip) · [安装与校验](windows/README_ZH.md#安装与校验) |

Mac 预览版采用临时签名、尚未经过 Apple 公证；Windows 预览版尚未签名。请核对同版本 `SHA256SUMS` 后运行。

<details>
<summary>查看 Windows 控制台中的内置示例</summary>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset=".github/images/meadow-night.jpg">
  <img src=".github/images/meadow-day.jpg" alt="Windows 控制台中的三只内置桌宠在草地上休息" width="100%">
</picture>
</details>

## 实机效果

| 宠物跟随 Codex 电脑操作指针 | 不同 Agent 自动切换专属穿搭 | 一句话让 AI 画一段新动作 |
| :---: | :---: | :---: |
| <img src=".github/images/demo-codex-pointer.gif" alt="宠物在桌面跟随 Codex Computer Use 指针" width="280"> | <img src=".github/images/demo-agent-looks.gif" alt="66 根据不同 Agent 切换不同穿搭" width="280"> | <img src=".github/images/demo-ai-action.gif" alt="用一句话为小白画新动作" width="280"> |
| [Codex 宠物鼠标](integrations/README_ZH.md#让宠物跟随-codex-指针) | [Agent 穿搭](integrations/README_ZH.md#给同一只宠物设置不同的-agent-穿搭) | [AI 画动作与网页嵌入](integrations/portable/README_ZH.md) |

## 一起过一天

- **工作时**　按[互联指南](integrations/README_ZH.md)接入 Codex、Claude Code 或其他 MCP 助手。点宠物耳边的气泡看任务进度、回答问题、追加要求。可给每个助手配一套专属穿搭。
- **休息时**　按 **Option + P**（Mac）或 **Alt + P**（Windows）打开玩耍盘，选泡泡、羽毛或网球。按 **Esc** 收起玩具。
- **分享时**　在 Mac 的宠物档案里做表情包、[画新动作](macOS/README_ZH.md#给它添个动作)，或[把它放进网站或应用](integrations/portable/README_ZH.md)。

Mac 默认跟随系统语言（中文系统显示中文，其他系统显示英文），也可在「设置 → 桌面偏好」手动切换中文或 English。

## 开发导航

| 想做什么 | 从这里开始 |
| --- | --- |
| 构建 Mac 版 | [构建与发布](macOS/README_ZH.md) · [SwiftUI 与 AppKit 源码](macOS/Sources/) |
| 构建 Windows 版 | [构建指南](windows/README_ZH.md) · [Win32 与 WebView2 源码](windows/src/) |
| 查看两端共用的代码和素材 | [接球模拟](work/Fetch.cpp) · [动作图](work/Portraits/) · [草地](work/Meadow/) · [声音](voice/) |
| 开发插件 | [插件市场](plugin/README.md) · [开发指南](plugin/CONTRIBUTING.md) · [PawKit](plugin/pawkit.py) |
| 查看测试与发布流程 | [测试](tests/) · [构建脚本](scripts/) · [Mac mini CI](https://github.com/codephage2020/Pawside/actions/workflows/mac-mini.yml) · [Windows x64 CI](https://github.com/codephage2020/Pawside/actions/workflows/windows.yml) |

Mac 在「设置 → 插件」中管理插件，Windows 按 **Ctrl + 7** 进入「AI 互联 → 插件市场」。本机连接默认关闭，开启前请阅读[隐私说明](integrations/README_ZH.md#隐私和断开)。

欢迎在 [Issues](https://github.com/codephage2020/Pawside/issues) 反馈问题或提出建议。创建 Pull Request 的权限仅向仓库协作者开放。

## 许可协议

本仓库采用**代码与素材分离许可**：源码、构建脚本、测试与文档遵循 **MIT License**；原创角色原画、草坪背景、预渲染换装素材、声音录制与品牌标识保留所有权利（仅允许随本软件个人非商业使用）。详见 [LICENSE](LICENSE)。
