<p align="center"><img src="work/icon.png" alt="爪爪" width="100"></p>

# 爪爪 · Pawside

小白、66 和饭团住在桌面上。点一下爪印，可以让它们一起出场、轮流值班，或陪你玩接球和泡泡。换装、做贴纸、设置叫声和专注计时都在本机完成。

[下载 Mac 预览版](https://github.com/codephage2020/Pawside/releases) · [Mac 构建](#mac-构建) · [Windows 构建](#windows-构建) · [插件开发](plugin/README.md)

## 开始使用

Mac 预览版面向搭载 Apple 芯片的 Mac，要求 macOS 14 或更新版本。打开 DMG，将「爪爪」拖进「应用程序」。启动后点菜单栏的爪印打开控制台。关闭控制台后伙伴会留在桌面上。切换版本前先从爪印菜单退出当前版本。

预览版使用本地临时签名，尚未经过 Apple 公证。下载后可将安装包和同一版本的 `SHA256SUMS` 放入一个目录，在该目录执行 `shasum -a 256 -c SHA256SUMS` 核对文件。系统可能会阻止启动。

公开客户端提供三只内置伙伴和离线互动。[插件市场](plugin/) 独立维护，插件安装需要支持插件的客户端。

## Mac 构建

需要 Apple 芯片的 Mac、Xcode 命令行工具、Swift、Clang 和 Python 3.9 以上版本。在仓库根目录运行以下命令。

```bash
bash macOS/package.sh
```

脚本编译 Swift 和共享 C++ 模块，核对资源、架构与签名，并运行应用自检。安装包保存在 `.desktop-build/macOS/Pawside-macOS-arm64.dmg`。如需保留旧包，可传入新的输出目录。

### Mac mini CI 与发布

仓库所有者推送到 `main` 时，[Mac mini 工作流](https://github.com/codephage2020/Pawside/actions/workflows/mac-mini.yml)会运行测试和应用自检。维护者可从同一页面选择 **Run workflow**，选定 `main`，勾选发布选项并填写预览序号。工作流默认只运行验证。

手动发布时，Mac mini 会校验 DMG、上传两个发布文件，再比对 GitHub 返回的文件摘要。只有主分支仍指向这次构建、版本标签可用且两份文件都一致时，草稿才会转为公开预览版。发布步骤单独申请写入权限。

要在已经登录图形界面的 Apple 芯片 Mac mini 上复现检查，请执行以下命令。第一条验证发布规则、插件市场、音频、接球模拟、动作图和应用交互。第二条还会创建并挂载磁盘映像，检查应用签名及安装快捷方式。

```bash
bash scripts/ci-macos.sh
bash scripts/ci-macos.sh --release
```

发布产物为 `.desktop-build/release/Pawside-macOS-arm64.dmg` 和同目录的 `SHA256SUMS`。构建机只运行维护者审核过的提交。

## Windows 构建

在 macOS 上交叉编译 Windows x64 客户端。需要 Swift、Zig、NSIS、Python 3、curl 和 unzip。已测试 Zig 0.17.1 和 NSIS 3.13。构建脚本从 NuGet 获取固定版本的 Microsoft WebView2 SDK 并核对 SHA-256。目标电脑需要 WebView2 Runtime。

```bash
bash windows/build/package-glass.sh
```

安装程序与便携 ZIP 位于 `.desktop-build/Windows/`。运行便携版前请完整解压，保留同目录的 `WebView2Loader.dll`。

## 项目结构

| 目录 | 内容 |
| --- | --- |
| [macOS](macOS/) | SwiftUI 和 AppKit 客户端、应用配置及打包脚本 |
| [windows](windows/) | Win32 客户端、WebView2 界面、服装渲染与安装脚本 |
| [work](work/) | 两端共享的接球模拟、三只伙伴的动作图、草坪与应用图标 |
| [voice](voice/) | 叫声音频、信号处理与 Mac 导入面板 |
| [plugin](plugin/) | 插件市场索引、示例、开发工具与测试 |
| [scripts](scripts/) · [tests](tests/) | Mac mini 验证入口和测试用例 |
