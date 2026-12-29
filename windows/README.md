[爪爪首页](../README.md) · [Mac 版](../macOS/README.md) · [反馈问题](https://github.com/codephage2020/Pawside/issues/new?template=01-bug.yml)

# 爪爪 Windows 版

**[下载安装版 · 33.3 MB](https://github.com/codephage2020/Pawside/releases/download/windows-v1.0.0-preview.2/Pawside-Windows-x64-Setup.exe)**　·　[下载便携版 · 33.1 MB](https://github.com/codephage2020/Pawside/releases/download/windows-v1.0.0-preview.2/Pawside-Windows-x64-Portable.zip)　·　[预览版 2 发布说明](https://github.com/codephage2020/Pawside/releases/tag/windows-v1.0.0-preview.2)

适用于 Windows 10 / 11 x64。桌面伙伴由 Win32 绘制，控制台需要 [Microsoft Edge WebView2 运行时](https://developer.microsoft.com/microsoft-edge/webview2/)。

预览版 2 的安装版与便携版均在 Windows x64 上构建和验证。打开「设置」可查看预览序号和安装类型。

## 安装与校验

预览版尚未签名，Windows 可能提示发布者未知。在下载目录打开 PowerShell，运行对应文件的命令，将结果与 [SHA256SUMS](https://github.com/codephage2020/Pawside/releases/download/windows-v1.0.0-preview.2/SHA256SUMS) 中同名文件的值核对。仅在校验值一致时运行。

```powershell
Get-FileHash .\Pawside-Windows-x64-Setup.exe -Algorithm SHA256
Get-FileHash .\Pawside-Windows-x64-Portable.zip -Algorithm SHA256
```

- **安装版**　双击安装程序，为当前用户安装。更新时沿用原安装目录和设置。
- **便携版**　完整解压 ZIP，双击 `PawTrio-Glass.exe`。请保留同目录的 `WebView2Loader.dll`。便携版独立保存设置与陪伴记录。

切换版本前，在任务栏通知区域右键点击爪印，选择「退出爪爪」，避免两套伙伴同时出场。

## 在 Windows 上构建

使用 Windows 10 / 11 x64 和 Git for Windows 自带的 Git Bash。把 Zig、NSIS、Python x64 和 Node.js 加入构建进程的 `PATH`。已验证的组合为 Zig 0.17.1、NSIS 3.13、Python 3.14.11 和 Node.js 26。首次构建会从 NuGet 下载固定版本的 WebView2 SDK，并核对 SHA-256。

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

在 macOS 上准备 Xcode 命令行工具、Swift、Zig、NSIS、Python 3、curl 和 unzip。已测试 Zig 0.17.1 和 NSIS 3.13。构建期间会用 Swift 渲染服饰素材，首次运行还会从 NuGet 下载固定版本的 WebView2 SDK 并核对 SHA-256。

在仓库根目录运行以下命令。

```sh
bash windows/build/package-glass.sh
```

[打包脚本](build/package-glass.sh) 校验安装程序和便携包，并将文件写入 `.desktop-build/Windows/`。

| 文件 | 用法 |
| --- | --- |
| `爪爪-Windows-Setup.exe` | 在 Windows 上运行，为当前用户安装 |
| `PawTrio-Glass.zip` | 完整解压，保持 `PawTrio-Glass.exe` 与 `WebView2Loader.dll` 同目录，运行 EXE |

## 开始使用

在任务栏通知区域点击爪印打开控制台，右键点击可打开快捷菜单。按 **Alt + P** 叫出玩耍盘，按 **Esc** 收起玩具。控制台中按 **Ctrl + 1** 到 **Ctrl + 6** 切换页面，按 **Ctrl + W** 收起窗口，伙伴会留在桌面上。

## 源码入口

| 模块 | 文件 |
| --- | --- |
| 桌面窗口、鼠标和快捷键 | [main.cpp](src/main.cpp) · [quickplay.hpp](src/quickplay.hpp) |
| 控制台和草地互动 | [console.hpp](src/console.hpp) · [ui.html](src/ui.html) · [house.js](src/house.js) · [stage.js](src/stage.js) |
| 换装和表情包 | [wardrobe.js](src/wardrobe.js) · [stickers.js](src/stickers.js) |
| 共用的接球模拟与声音处理 | [Fetch.cpp](../work/Fetch.cpp) · [Voice.cpp](../voice/Voice.cpp) |
| 素材与安装包 | [resources.py](build/resources.py) · [installer.nsi](build/installer.nsi) |
