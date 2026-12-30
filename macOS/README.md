[爪爪首页](../README.md) · [下载预览版 2](https://github.com/codephage2020/Pawside/releases/tag/v1.0.0-preview.2) · [Windows 版](../windows/README.md)

# 爪爪 Mac 版

[![Mac mini 构建状态](https://github.com/codephage2020/Pawside/actions/workflows/mac-mini.yml/badge.svg?branch=main&event=push)](https://github.com/codephage2020/Pawside/actions/workflows/mac-mini.yml)

支持 Apple 芯片和 macOS 14 及以上版本。客户端使用 SwiftUI 和 AppKit，入口在 [main.swift](Sources/main.swift)。[PawTheme.swift](Sources/PawTheme.swift) 管理界面材质，在支持的系统上使用 Liquid Glass。

## 安装与使用

1. 在 [Releases](https://github.com/codephage2020/Pawside/releases) 选择一个版本，下载 `Pawside-macOS-arm64.dmg` 和同版本的 `SHA256SUMS`。
2. 打开 DMG，把「爪爪」拖到「应用程序」。更新时，先右键点菜单栏爪印，选择「退出爪爪」。
3. 启动后点菜单栏爪印打开快捷面板。右键点爪印，选择「打开爪爪小屋…」可进入完整界面。关闭小屋后，伙伴会留在桌面上。

当前预览版使用本地临时签名，尚未经过 Apple 公证，macOS 可能会阻止启动。

## 高帧率与原画

Mac 预览版 2 提供两个独立开关。打开小屋的「设置 → 桌面偏好」，或右键点击菜单栏爪印，修改后立即生效，重启后保留选择。

| 选项 | 默认 | 开启后的效果 |
| --- | --- | --- |
| 高帧率跟随 | 开 | 在支持的屏幕上，快速移动时位置更新最高 120 Hz。关闭后最高 60 Hz。 |
| 动作扩帧 | 关 | 小白、66、饭团各从 48 张原画增加至 60 张，走路、跑步和转身各增加 4 张。60 Hz 屏幕也能使用。 |

两档跟随模式的宠物绘制上限均为 60 帧/秒，静止时降到 30 帧/秒，熟睡后降到 12 帧/秒。低电量模式、系统温度过高或开启「减少动态效果」时，跟随上限为 60 Hz。动作快慢由「动作速度」单独控制。

升级会沿用之前为 66 保存的扩帧选择。每只伙伴独立加载扩帧图，缺图时该伙伴沿用 48 张原画。

同一菜单里的「爪爪指针」跟随领队切换图案。用左上尖端点击，在文本、链接、调整窗口大小或拖拽时使用系统指针。隐藏桌宠会一并还原指针。

## 照片桌宠（源码版）

构建当前源码后，在小屋按 **⌘N** 或打开「毛孩子」，选择或拖入 1–4 张猫狗照片。使用自己的生图 API 或本机 Codex、Claude Code 完成 48 帧桌宠。查看[配置说明、工作区和费用提示](../README.md#用照片制作桌宠mac-源码版)。

运行 `bash tests/pet-maker.sh` 可用模拟接口测试照片处理、任务恢复、Agent 启动和安装。测试使用独立目录和模拟密钥。

## AI 互联与插件

Mac 预览版 2 提供免费互联功能。首次安装时本机连接关闭，以前保存的选择会沿用。

- **本机体验**　在小屋按 ⇧⌘A，选择「到草坪体验」，在宠物旁点选答案。
- **任务提醒**　前往「设置 → 插件 → 发现」安装 Codex 搭子。启用本机连接后，按[接入指南](../integrations/README.md)选择联动方式。Claude Code 和其他本机 MCP 助手也可从「AI 互联」接入。
- **输入法与应用**　在「插件」中关联常用应用或安装输入法搭子。输入源切换动作可以独立使用。
- **隐私**　同一 Mac 账户下的本机应用可查看联动中的气泡和进度。发送的回复和选文可能由外部助手交给云端处理。可在「AI 互联」关闭本机连接，或在「插件 → 已安装」暂停指定插件。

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

仓库所有者推送到 `main` 时，[Mac mini 工作流](../.github/workflows/mac-mini.yml) 自动运行验证。它会检查插件市场、互联问答与 MCP、发布规则、声音处理、接球模拟、动作图和应用交互。

在 Mac mini 上可按需要选择一条命令。

| 命令 | 执行内容 |
| --- | --- |
| `bash scripts/ci-macos.sh` | 运行测试、构建应用并启动自检 |
| `bash scripts/ci-macos.sh --release` | 完成上述检查，再生成 DMG，以只读方式挂载并核对签名和安装快捷方式 |

第二条命令把 DMG 和 `SHA256SUMS` 写入 `.desktop-build/release/`，仅用于本机验收。

发布到 GitHub 时，仓库所有者在 [Actions → Mac mini](https://github.com/codephage2020/Pawside/actions/workflows/mac-mini.yml) 选择 **Run workflow**，选定 `main`，勾选发布选项，填写当前版本尚未使用的预览序号。

[发布脚本](../scripts/release-macos.py) 从 [Info.plist](Info.plist) 读取版本号，将安装包和校验文件上传至草稿。它会再次确认主分支提交、版本标签和两份文件的 SHA-256，全部通过后公开预览版。
