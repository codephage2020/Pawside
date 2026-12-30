<h1 align="center"><img src="work/icon.png" alt="" width="44" align="absmiddle"> 爪爪 · Pawside</h1>

<p align="center">小白、66 和饭团住在你的桌面上。让它们一起出场，或者轮流值班。</p>

<p align="center">
  <strong><a href="https://github.com/codephage2020/Pawside/releases/download/v1.0.0-preview.2/Pawside-macOS-arm64.dmg">下载 Mac 预览版 2</a></strong>
  · <strong><a href="https://github.com/codephage2020/Pawside/releases/download/windows-v1.0.0-preview.4/Pawside-Windows-x64-Setup.exe">下载 Windows 预览版 4</a></strong>
  · <a href="https://github.com/codephage2020/Pawside/releases">版本记录</a>
  · <a href="https://github.com/codephage2020/Pawside/issues/new/choose">反馈问题或建议</a>
</p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset=".github/images/meadow-night.jpg">
  <img src=".github/images/meadow-day.jpg" alt="爪爪 Windows 控制台的草地上，从左到右是萨摩耶小白、孟加拉豹猫 66 和暹罗猫饭团。" width="100%">
</picture>
<p align="center"><sub>Windows 控制台 · 小白、66 和饭团</sub></p>

## 开始使用

**Mac**　[预览版 2](https://github.com/codephage2020/Pawside/releases/tag/v1.0.0-preview.2) 适用于搭载 Apple 芯片、运行 macOS 14 或更高版本的 Mac。打开 DMG，把「爪爪」拖进「应用程序」。启动后点菜单栏的爪印，点小屋图标进入草坪。

预览版采用临时签名，尚未经过 Apple 公证，系统可能会阻止启动。[查看安装包校验方法](macOS/README.md#校验安装包)

**Windows**　[预览版 4](https://github.com/codephage2020/Pawside/releases/tag/windows-v1.0.0-preview.4) 适用于 Windows 10 / 11 x64。运行安装程序后，点任务栏通知区域的爪印打开控制台。也可以[下载便携版](https://github.com/codephage2020/Pawside/releases/download/windows-v1.0.0-preview.4/Pawside-Windows-x64-Portable.zip)。

控制台需要 Microsoft Edge WebView2 运行时。预览版尚未签名，系统可能提示发布者未知。[查看安装与校验方法](windows/README.md#安装与校验)

## 和它们玩一会儿

按 **Option + P**（Mac）或 **Alt + P**（Windows）叫出玩耍盘，选泡泡、羽毛或网球。甩动鼠标把球抛出去，按 **Esc** 收起玩具。

想安静工作时，可以让伙伴待在屏幕角落，开一轮专注计时。休息时，给它们换身衣服，再做一张表情包。三只伙伴的日常互动都在本机完成。

## Windows 预览版 4 新功能

按 **Ctrl + 7** 打开「AI 互联」，进入「插件市场」搜索、安装和更新插件。点「管理规则」可为不同键盘布局或前台应用选择桌宠动作。本地规则在关闭 AI 连接后仍可使用。

开启「本机连接」「允许提问和留言」「Codex 搭子」，合并新版桌面钩子配置。任务卡片显示「活跃会话直投」时，可以直接补充本轮要求。回执异常时，草稿保留 5 分钟。[查看 Windows 配置与隐私说明](windows/README.md#windows-预览版-4-新功能)

## Mac 预览版 2 新功能

在「设置 → 桌面偏好」分别调整[高帧率跟随和动作扩帧](macOS/README.md#高帧率与原画)。支持高刷新率的屏幕上，跟随位置更新最高可达 120 Hz。三只伙伴都能从 48 张原画扩展到 60 张。

在小屋按 **⇧⌘A**，点「到草坪体验」试一次本机问答。打开「设置 → 插件」可以安装 Codex 搭子或输入法搭子。接入 Codex、Claude Code 或其他 MCP 助手后，点宠物旁的气泡看进度、回答提问或补充要求。

本机连接默认关闭。开启后，同一 Mac 账户下的应用可以查看任务状态和气泡。回复会交给所选助手，可能由云端处理。爪爪免费提供互联功能，外部助手按各自的服务条款计费。[查看连接与隐私说明](integrations/README.md)

## 用照片制作桌宠（Mac 源码版）

用 `bash macOS/package.sh` [构建 Mac 版](macOS/README.md)，在小屋点右上角的「＋」或按 **⌘N**，也可在「毛孩子」拖入 1–4 张同一只猫狗的照片。填写名字、选择种类并确认照片使用权后，选择一种制作方式。

- **生图 API**　选择 APIMart 或 OpenAI 预设，或填写兼容接口的完整地址、模型和尺寸。输入自己的密钥，点「保存并生成四组动作」。也可以在「设置 → 桌宠制作」保存配置或删除当前地址的密钥。
- **本机 Agent**　点检测到的 Codex 或 Claude Code。爪爪会在「文稿/爪爪创作任务」下创建独立工作区，在默认终端中启动对应的命令行工具，将完整提示词传给新会话并复制到剪贴板。也可点「创建工作区」，把任务交给其他具备生图和文件写入能力的 Agent。

每组包含 12 帧。预览先显示你选的照片，生成后可逐组查看动作。四组通过校验后，点「接回家」切换到新桌宠。「收起窗口」保留后台任务，点右上角的进度图标可继续查看。「取消制作」停止本机处理并保留工作区，已提交的远程任务可能继续计费。重启后，已完成的组会保留，点「继续未完成动作」可恢复 API 任务。

### 接口与工作区

| 方式 | 要求 |
| --- | --- |
| APIMart | 向 `https://api.apimart.ai/v1/images/generations` 提交 JSON，按返回的任务号轮询 `/v1/tasks/<任务ID>`。预设模型为 `gpt-image-2.6-sunburst`，尺寸为 `1536x1152`。 |
| Images Edits | 向兼容的 `/images/edits` 接口提交 multipart 表单，使用 `image[]` 依次附上姿态模板和参考照片。支持 `data[0].b64_json`、`data[0].url` 等单图响应。 |
| Agent | 工作区包含 `README.md`、`brief.json`、`prompt.md`、`reference/` 和 `templates/`。在 `output/` 写入 `companion.png`、`motion.png`、`hunt.png` 和 `flow.png`。每张图为 4 列 3 行、12 个不同完整姿态的透明 PNG。 |

照片在本机转正并去掉 EXIF 和定位信息。模板用于姿态和布局，宠物外观取自照片。你选择的服务或 Agent 可能将照片和提示词发送至云端，费用和数据处理规则由服务商决定。工作区保留照片副本和结果，文稿目录可能通过 iCloud 同步。安装完成后可在 Finder 中移走或删除对应工作区，桌宠保留在应用支持目录。

源码构建使用临时签名，密钥按接口地址分别保存在当前账户的 `~/Library/Application Support/爪爪/Maker/` 下，文件为权限 `0600` 的明文。请仅配置可信接口。远程接口使用 HTTPS，本机回环地址可使用 HTTP。爪爪拒绝重定向，密钥仅用于向指定接口提交和查询任务。图片下载和 Agent 工作区均省略密钥。

## 开发导航

| 想做什么 | 从这里开始 |
| --- | --- |
| 构建 Mac 版 | [构建与发布](macOS/README.md) · [SwiftUI 与 AppKit 源码](macOS/Sources/) |
| 构建 Windows 版 | [构建指南](windows/README.md) · [Win32 与 WebView2 源码](windows/src/) |
| 查看两端共用的代码和素材 | [接球模拟](work/Fetch.cpp) · [动作图](work/Portraits/) · [草地](work/Meadow/) · [声音](voice/) |
| 开发插件 | [插件市场](plugin/README.md) · [开发指南](plugin/CONTRIBUTING.md) · [PawKit](plugin/pawkit.py) |
| 查看测试与发布流程 | [测试](tests/) · [构建脚本](scripts/) · [Mac mini CI](https://github.com/codephage2020/Pawside/actions/workflows/mac-mini.yml) · [Windows x64 CI](https://github.com/codephage2020/Pawside/actions/workflows/windows.yml) |

插件市场独立维护。Mac 预览版 2 支持在「设置 → 插件」中安装和管理插件。Windows 预览版 4 的入口在「AI 互联 → 插件市场」。

欢迎在 [Issues](https://github.com/codephage2020/Pawside/issues) 反馈问题或提出建议。创建 Pull Request 的权限仅向仓库协作者开放。
