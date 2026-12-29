[爪爪首页](../README.md) · [下载预览版](https://github.com/codephage2020/Pawside/releases) · [Windows 版](../windows/README.md)

# 爪爪 Mac 版

[![Mac mini 构建状态](https://github.com/codephage2020/Pawside/actions/workflows/mac-mini.yml/badge.svg?branch=main&event=push)](https://github.com/codephage2020/Pawside/actions/workflows/mac-mini.yml)

支持 Apple 芯片和 macOS 14 及以上版本。客户端使用 SwiftUI 和 AppKit，入口在 [main.swift](Sources/main.swift)。[PawTheme.swift](Sources/PawTheme.swift) 管理界面材质，在支持的系统上使用 Liquid Glass。

## 安装与使用

1. 在 [Releases](https://github.com/codephage2020/Pawside/releases) 选择一个版本，下载 `Pawside-macOS-arm64.dmg` 和同版本的 `SHA256SUMS`。
2. 打开 DMG，把「爪爪」拖到「应用程序」。更新时，先右键点菜单栏爪印，选择「退出爪爪」。
3. 启动后点菜单栏爪印打开快捷面板。右键点爪印，选择「打开爪爪小屋…」可进入完整界面。关闭小屋后，伙伴会留在桌面上。

当前预览版使用本地临时签名，尚未经过 Apple 公证，macOS 可能会阻止启动。

## 校验安装包

将两个下载文件放在同一目录，打开终端，在该目录运行以下命令。

```sh
shasum -a 256 -c SHA256SUMS
```

结果应为 `Pawside-macOS-arm64.dmg: OK`。如校验失败，请从同一个版本页面重新下载两个文件，再核对一次。

## 从源码构建

在已登录图形桌面的 Apple 芯片 Mac 上准备 Xcode 命令行工具、Swift、Clang 和 Python 3.9 或更高版本。以下构建命令都在仓库根目录运行。

```sh
bash macOS/package.sh
```

[打包脚本](package.sh) 编译 Swift 和共享 C++ 模块，检查架构、资源和签名，再运行应用自检。默认输出为 `.desktop-build/macOS/Pawside-macOS-arm64.dmg`。同名安装包已存在时，可以指定新目录，例如 `bash macOS/package.sh .desktop-build/another-build`。

## Mac mini 验证与发布

仓库所有者推送到 `main` 时，[Mac mini 工作流](../.github/workflows/mac-mini.yml) 自动运行验证。它会检查插件市场、发布规则、声音处理、接球模拟、动作图和应用交互。

在 Mac mini 上可按需要选择一条命令。

| 命令 | 执行内容 |
| --- | --- |
| `bash scripts/ci-macos.sh` | 运行测试、构建应用并启动自检 |
| `bash scripts/ci-macos.sh --release` | 完成上述检查，再生成 DMG，以只读方式挂载并核对签名和安装快捷方式 |

第二条命令把 DMG 和 `SHA256SUMS` 写入 `.desktop-build/release/`，仅用于本机验收。

发布到 GitHub 时，仓库所有者在 [Actions → Mac mini](https://github.com/codephage2020/Pawside/actions/workflows/mac-mini.yml) 选择 **Run workflow**，选定 `main`，勾选发布选项，填写当前版本尚未使用的预览序号。

[发布脚本](../scripts/release-macos.py) 从 [Info.plist](Info.plist) 读取版本号，将安装包和校验文件上传至草稿。它会再次确认主分支提交、版本标签和两份文件的 SHA-256，全部通过后公开预览版。
