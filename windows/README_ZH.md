[爪爪首页](../README_ZH.md) · [English](README.md) · [Mac 版](../macOS/README_ZH.md) · [反馈问题](https://github.com/codephage2020/Pawside/issues/new/choose)

# 爪爪 Windows 版

**[下载安装版 · 46.6 MB](https://github.com/codephage2020/Pawside/releases/download/windows-v0.1.0-preview.1/Pawside-Windows-x64-Setup.exe)**　·　[下载便携版 · 47.7 MB](https://github.com/codephage2020/Pawside/releases/download/windows-v0.1.0-preview.1/Pawside-Windows-x64-Portable.zip)　·　[预览版 1 发布说明](https://github.com/codephage2020/Pawside/releases/tag/windows-v0.1.0-preview.1)

适用于 Windows 10 / 11 x64。桌面伙伴由 Win32 绘制，控制台需要 [Microsoft Edge WebView2 运行时](https://developer.microsoft.com/microsoft-edge/webview2/)。

Windows 版提供内置桌宠，可体验跟随、换装、表情包、专注与本机 AI 互联。用自家猫狗的照片制作桌宠，可下载 [Mac 预览版 1](https://github.com/codephage2020/Pawside/releases/tag/v0.1.0-preview.1)（[Mac 指南](../macOS/README_ZH.md#照片桌宠源码版)）。打开「设置」可查看预览序号和安装类型。

## 安装与校验

预览版尚未签名，Windows 可能提示发布者未知。在下载目录打开 PowerShell，运行对应文件的命令，将结果与 [SHA256SUMS](https://github.com/codephage2020/Pawside/releases/download/windows-v0.1.0-preview.1/SHA256SUMS) 中同名文件的值核对。仅在校验值一致时运行。

```powershell
Get-FileHash .\Pawside-Windows-x64-Setup.exe -Algorithm SHA256
Get-FileHash .\Pawside-Windows-x64-Portable.zip -Algorithm SHA256
```

- **安装版**　双击安装程序，为当前用户安装。更新时沿用原安装目录和设置。
- **便携版**　完整解压 ZIP，双击解压目录中以 `-Glass.exe` 结尾的主程序。请保留同目录的 `paw.exe` 和 `WebView2Loader.dll`。便携版独立保存设置与陪伴记录。

切换版本前，在任务栏通知区域右键点击爪印，选择「退出爪爪」，避免两套伙伴同时出场。

## 开始使用

在任务栏通知区域点击爪印打开控制台，右键点击可打开快捷菜单。按 **Alt + P** 叫出玩耍盘，按 **Esc** 收起玩具。控制台中按 **Ctrl + 1** 到 **Ctrl + 7** 切换页面，按 **Ctrl + W** 收起窗口，伙伴会留在桌面上。

## Windows 预览版 3 新功能

本机连接默认关闭。开启后，本机助手可查看公开进度与气泡。你发给助手的内容可能由其云端服务处理。

- **高帧率跟随**　在「设置 → 桌面」或托盘中开关，默认开启。快速跟随时按屏幕刷新率更新位置，最高 120 Hz，原画绘制最高 60 帧。空闲降至 30 Hz，休眠降至 12 Hz。系统节能、关闭动画或持续负载较高时上限为 60 Hz。
- **动作扩帧**　在「设置 → 桌面」开启。三只伙伴各从 48 张扩到 60 张原画，包含步行、跑步、刹车与转身。到「伙伴 → 姿势图鉴 → 动作扩帧」逐张查看。
- **AI 互联**　用 `Ctrl + 7` 打开，默认关闭。开启「本机连接」，复制 Codex 或通用 MCP 配置，合并到客户端设置后重启客户端。Codex 桌面任务还要开启「允许提问和留言」「Codex」，并把「桌面钩子」配置合并进 Codex 的 hooks 配置。Claude Code 使用「Claude Code」按钮生成的钩子配置。点击桌面提示可回到任务卡。
- **输入法搭子**　按前台窗口的键盘布局语言触发动作。共享键盘语言和允许控制桌宠分别授权。专注、打字或静默接收期间，可从 AI 互联页查看任务。

保留主程序旁的 `paw.exe`。进入相应程序目录，在 PowerShell 中测试本机连接。

```powershell
.\paw.exe ping
.\paw.exe say "构建完成"
.\paw.exe ask "继续检查哪一项？" --actions "动作,换装" --input
```

本机服务仅监听 `127.0.0.1` 的动态端口。新装源码版的连接文件在 `%LOCALAPPDATA%\Pawside\Bridge`，便携版使用 `%LOCALAPPDATA%\PawsideGlass\Bridge`。预览版 4 和升级用户沿用原数据目录。请妥善保管连接文件、问题票据和任务票据。已连接程序可以读取公开状态和进度，提问正文与回复仅在对应任务或问题中传递。请在原应用中确认权限、付款和外发操作。关闭连接时会结束当前会话并清空内存中的任务和回复。

## Windows 预览版 4 新功能

**插件市场**　按 `Ctrl + 7`，点「插件市场」。官方插件随程序提供。点「刷新」获取目录，按名称、作者或分类筛选。安装和更新前，请核对来源、作者、摘要、触发条件和动作。支持 GitHub 的 `作者/仓库/目录`、HTTPS 静态目录和本机开发目录 `http://127.0.0.1:端口`。切换来源后，原有插件和规则继续保留。更新要求来源和作者一致，版本号递增。

「管理规则」可修改动作、停用单条规则或卸载插件。应用规则需要绑定 Windows 可执行文件名，例如 `Code.exe`。输入法规则使用前台窗口的键盘布局语言，可设置标记、布局名称和停留时间。这些规则在本地运行，关闭本机连接后仍可使用。应用名和打字信号仅通过程序内部管道传递。启用共享键盘语言后，助手才能看到语言类别。

开启本机连接后，通过 `paw.exe plugin list` 查看已启用的外部事件，使用 `paw.exe plugin emit <插件标识> <事件名>` 触发。MCP 对应工具为 `paw_plugins` 和 `paw_emit`。本地规则与 Codex 钩子由客户端调度。插件包采用[声明式规则](../plugin/schema.json)，安装时校验 SHA-256、元数据和规则。Codex 事件限定为已核验的官方包。

**活跃会话直投**　开启「本机连接」「允许提问和留言」「Codex」，复制新的「桌面钩子」配置并合并到 Codex。建议使用同一 Windows 用户，以普通权限运行两个程序。开始新任务后，在「当前任务」查看投递方式。

- 显示「活跃会话直投」时，任务已绑定本机 Codex 的会话与轮次。发送前会再次核对进程、会话与轮次。收到匹配回执后显示「已直投当前轮次」。
- 显示「任务队列」时，原任务可通过监听、工具调用或阶段检查领取补充。直投通道在写入前暂时不可用时，也会使用原任务队列。
- 轮次变化或回执无法确认时，补充会作为本地草稿保留 5 分钟。请先核对 Codex 中的消息，再决定是否手动补发。关闭本机连接会清空草稿。

## 在 Windows 上构建

使用 Windows 10 / 11 x64 和 Git for Windows 自带的 Git Bash。把 Zig、NSIS、Python x64、Go 1.22+ 和 Node.js 加入构建进程的 `PATH`。已验证的组合为 Zig 0.17.1、NSIS 3.13、Python 3.14.11 和 Node.js 26。本地构建缺少 Go 时，脚本会下载并校验 Go 1.27.5。GitHub 工作流先在托管环境中下载并校验官方工具链，再交给 Windows x64 真机复核和构建。首次构建会从 NuGet 下载固定版本的 WebView2 SDK，并核对 SHA-256。

在仓库根目录执行完整验证和打包。

```bash
bash scripts/ci-windows.sh
```

[验证脚本](../scripts/ci-windows.sh) 在 Windows 上运行发布规则、声音处理、接球和窗口避让测试。打包后，Windows 图像组件会直接读取两个程序的资源，解码动作图及换装图，逐帧验证合成效果。测试期间可继续使用桌面上的爪爪。

验证通过的安装程序、便携包和 `SHA256SUMS` 位于 `.desktop-build/windows-release/`。

## Windows 验证与发布

仓库所有者推送到 `main` 时，[Windows x64 工作流](../.github/workflows/windows.yml) 会在专用 Windows 电脑上运行完整验证。普通提交只运行测试和打包。

在 [Actions → Windows x64](https://github.com/codephage2020/Pawside/actions/workflows/windows.yml) 选择 **Run workflow**，选定 `main` 并填写当前版本尚未使用的预览序号。

| 选择 | 结果 |
| --- | --- |
| 保持默认 | 只读演练。上传并重新下载三份构建产物，复核文件、主分支提交与标签。产物保留 3 天。 |
| 勾选「发布 Windows 预览版」 | 在同一台 Windows 电脑上重新校验产物，上传至 GitHub 草稿，核对远端摘要后公开预览版。 |

[发布脚本](../scripts/release-windows.py) 从 [安装程序](build/installer.nsi) 读取版本号。Windows 使用独立标签 `windows-v版本号-preview.序号`。遇到已有标签或构建期间主分支发生变化时，发布会停止。

### 更新换装素材与图标

Windows 直接使用 [预渲染 PNG](assets/)。[素材清单](assets/SHA256SUMS) 会一起校验原画、图标、Swift 渲染源码和导出的 PNG。改动这些输入时，在 Mac 上运行 `python3 -I windows/build/assets.py --refresh`，把更新后的素材和清单随源码一起提交。

## 在 Mac 上构建

在 macOS 上准备 Xcode 命令行工具、Swift、Zig、NSIS、Go 1.22+、Python 3、curl 和 unzip。已测试 Zig 0.17.1 和 NSIS 3.13。构建期间会校验预渲染服饰素材，首次运行还会从 NuGet 下载固定版本的 WebView2 SDK 并核对 SHA-256。

在仓库根目录运行以下命令。

```sh
bash windows/build/package-glass.sh
```

[打包脚本](build/package-glass.sh) 校验安装程序和便携包，并将文件写入 `.desktop-build/Windows/`。

| 文件 | 用法 |
| --- | --- |
| `爪爪-Windows-Setup.exe` | 在 Windows 上运行，为当前用户安装 |
| `Pawside-Glass.zip` | 完整解压，保持 `Pawside-Glass.exe`、`paw.exe` 与 `WebView2Loader.dll` 同目录，运行 EXE |

## 源码入口

| 模块 | 文件 |
| --- | --- |
| 桌面窗口、鼠标和快捷键 | [main.cpp](src/main.cpp) · [quickplay.hpp](src/quickplay.hpp) |
| 控制台和草地互动 | [console.hpp](src/console.hpp) · [ui.html](src/ui.html) · [house.js](src/house.js) · [stage.js](src/stage.js) |
| AI 互联 | [本机服务与 MCP](bridge/) · [桌面连接](src/bridge.hpp) · [任务卡片](src/bridge.js) |
| 换装和表情包 | [wardrobe.js](src/wardrobe.js) · [stickers.js](src/stickers.js) |
| 共用的接球模拟与声音处理 | [Fetch.cpp](../work/Fetch.cpp) · [Voice.cpp](../voice/Voice.cpp) |
| 素材与安装包 | [resources.py](build/resources.py) · [installer.nsi](build/installer.nsi) |
