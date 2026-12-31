[爪爪首页](../README_ZH.md) · [English](README.md) · [下载预览版 1](https://github.com/codephage2020/Pawside/releases/tag/v1.0.0-preview.1) · [Windows 版](../windows/README_ZH.md)

# 爪爪 Mac 版

[![Mac mini 构建状态](https://github.com/codephage2020/Pawside/actions/workflows/mac-mini.yml/badge.svg?branch=main&event=push)](https://github.com/codephage2020/Pawside/actions/workflows/mac-mini.yml)

支持 Apple 芯片和 macOS 14 及以上版本。客户端使用 SwiftUI 和 AppKit，入口在 [main.swift](Sources/main.swift)。[PawTheme.swift](Sources/PawTheme.swift) 管理界面材质，在支持的系统上使用 Liquid Glass。

## 照片桌宠（源码版）

以下步骤对应当前主分支代码，支持分组预览、原照对照、单组重画与临时内存密钥。全新统一预览版即将发布于 [Releases](https://github.com/codephage2020/Pawside/releases)。

源码版默认跟随系统语言。可以在「设置 → 桌面偏好」固定使用中文或 English。首次制作时，也可以在「毛孩子」右上角切换语言。

制作需要自备生图 API 或能画图的助手，服务商可能收费。也可在「毛孩子」点「先去草地玩」，直接体验内置伙伴。

在「毛孩子」按 **⌘N** 或拖入同一只猫狗的 1–4 张照片。支持 JPG、PNG、HEIC 和 WebP。请选一张脸部清楚、短边至少 128 像素的照片。爪爪综合所选照片预选种类，识别结果不明确时请手动选猫咪或狗狗。填写名字并确认照片使用权，点按钮旁的提示可跳到待填写的位置。

### 用 AI 画 48 个姿态

所有选中的照片都会作为参考。每组 12 帧，共四组。制作前核对即将接收照片的服务以及费用。

- **生图 API**　选择 APIMart、OpenAI，或展开接口详情设置地址、模型和尺寸。输入自己的密钥，点「生成四组动作」。也可以勾选「先画 1 组」，点「生成 12 帧预览」，看完再决定是否继续生成三组。预览本身也可能计费。
- **本机助手**　选择检测到的 Codex 或 Claude Code，爪爪会打开终端，传入绘图提示词并复制到剪贴板。也可以点「创建工作区」，把提示词交给其他能生图和写入本机文件的助手。

点已完成的组可暂停和逐帧查看。点「对照」或照片缩略图，放大核对脸型、花纹和体型。用 API 时可在预览后点「重画本组…」，本机助手可在四组完成后按单组提示词重画。每次重画 12 帧，可能另行计费。对照新旧结果后，点「使用新组」才会替换选中的一组，也可以保留原组。四组通过校验后点 **接回家**。

「收起窗口」保留后台处理，回到「毛孩子」点「查看进度」可继续。重启后，爪爪检查本机已有文件，API 任务等你确认后才会继续。已保存的 APIMart 任务号会用于查询进度。有待取回的任务时请保持原接口。「取消制作」停止本机处理并保留工作区，已经提交的远程任务仍可能计费。

在「毛孩子」打开自家宠物档案，点左下角的「管理档案」可改名、在访达中定位或将档案移到废纸篓。确认移除会把档案和宠物图一起移走，已出场的桌宠小队会相应更新。原始照片、单独保存的录音、自定义动作和创作工作区会保留。

### 接口与工作区

| 方式 | 要求 |
| --- | --- |
| APIMart | 向 `https://api.apimart.ai/v1/images/generations` 提交 JSON，按返回的任务号轮询 `/v1/tasks/<任务ID>`。预设模型为 `gpt-image-2.6-sunburst`，尺寸为 `1536x1152`。 |
| Images Edits | 向兼容的 `/images/edits` 接口提交 multipart 表单，使用 `image[]` 依次附上姿态模板和参考照片。支持 `data[0].b64_json`、`data[0].url` 等单图响应。 |
| Agent | 工作区包含 `README.md`、`brief.json`、`prompt.md`、`reference/` 和 `templates/`。在 `output/` 写入 `companion.png`、`motion.png`、`hunt.png` 和 `flow.png`。每张图为 4 列 3 行、12 个不同完整姿态的透明 PNG。 |

照片在本机转正并去掉 EXIF 和定位信息。模板用于姿态和布局，宠物外观取自照片。你选择的服务或 Agent 可能将照片和提示词发送至云端，费用和数据处理规则由服务商决定。API 和助手都使用「文稿/爪爪创作任务」下的独立工作区，保留处理过的照片副本和结果。文稿目录可能通过 iCloud 同步。安装完成后可在 Finder 中移走或删除对应工作区，桌宠保留在应用支持目录。

制作时输入的临时密钥默认仅在当前窗口使用，重新打开时需要再输入。任务记录包含接口地址、模型、尺寸和预览选择。勾选「在本机文件中记住配置和密钥」或在设置中保存后，密钥按接口地址分别保存在当前账户的 `~/Library/Application Support/爪爪/Maker/` 下，文件为权限 `0600` 的明文。可用密钥输入框旁的废纸篓按钮删除当前地址的密钥。请仅配置可信接口。远程接口使用 HTTPS，本机回环地址可使用 HTTP。爪爪拒绝重定向，密钥仅用于向指定接口提交和查询任务。图片下载和 Agent 工作区均省略密钥。

### 给它添个动作

打开「毛孩子」里它的档案，点「动作 → AI 画动作」，写下「抱起一颗红心，递给我，眨眨眼再抱回怀里」。选生图 API 或具备生图能力的 Codex、Claude Code，点「生成动作」。爪爪取四张原画作为参考，校验并试播 12 个新姿势。调整名称和节奏后，点「保存动作」，从「播放」菜单调用。

生成时请保持爪爪打开。动作描述和参考图可能交由云端处理，停止后已提交的请求仍可能计费。新画的帧保留画面中的道具，播放时会暂时收起单独佩戴的服饰。也可以[让已连接的助手画动作](../integrations/README_ZH.md#让已连接的助手为宠物画一段新动作)。

在「动作 → 自定义动作」里可混排日常原画和「新画」帧，逐帧调整位置、方向和停留时间。在宠物档案的「嵌入」页选择 HTML 网页或项目静态目录，也可对已连接的编程助手说「把 66 接入这个网站，点击时挥爪」。确认一次目标后，名字、日常穿搭和动作会同步到固定路径。支持 GitHub Pages 公开部署和独立离线导出。[查看网站、WebView 和宠物鼠标接入指南](../integrations/portable/README_ZH.md)

运行 `bash tests/pet-maker.sh` 可用模拟接口测试照片处理、任务恢复、Agent 启动和安装。测试使用独立目录和模拟密钥。

## 安装与使用

全新统一预览版即将发布在 [Releases](https://github.com/codephage2020/Pawside/releases)，已内置 AI 照片制宠、AI 画动作、Agent 穿搭、Codex 宠物鼠标、固定嵌入链接与默认跟随系统的中英双语切换。当前可直接按下方[从源码构建](#从源码构建)体验最新功能。

1. 在 [Releases](https://github.com/codephage2020/Pawside/releases) 选择一个版本，下载 `Pawside-macOS-arm64.dmg` 和同版本的 `SHA256SUMS`。
2. 打开 DMG，把「爪爪」拖到「应用程序」。更新时，先右键点菜单栏爪印，选择「退出爪爪」。
3. 启动后点菜单栏爪印打开快捷面板。右键点爪印，选择「打开爪爪小屋…」可进入完整界面。关闭小屋后，伙伴会留在桌面上。

当前预览版使用本地临时签名，尚未经过 Apple 公证，macOS 可能会阻止启动。

## 高帧率与原画

Mac 版提供两个独立开关。打开小屋的「设置 → 桌面偏好」，或右键点击菜单栏爪印，修改后立即生效，重启后保留选择。

| 选项 | 默认 | 开启后的效果 |
| --- | --- | --- |
| 高帧率跟随 | 开 | 在支持的屏幕上，快速移动时位置更新最高 120 Hz。关闭后最高 60 Hz。 |
| 动作扩帧 | 关 | 小白、66、饭团各从 48 张原画增加至 60 张，走路、跑步和转身各增加 4 张。60 Hz 屏幕也能使用。 |

两档跟随模式的宠物绘制上限均为 60 帧/秒，静止时降到 30 帧/秒，熟睡后降到 12 帧/秒。低电量模式、系统温度过高或开启「减少动态效果」时，跟随上限为 60 Hz。动作快慢由「动作速度」单独控制。

升级会沿用之前为 66 保存的扩帧选择。每只伙伴独立加载扩帧图，缺图时该伙伴沿用 48 张原画。

同一菜单里的「爪爪指针」跟随领队切换图案。用左上尖端点击，在文本、链接、调整窗口大小或拖拽时使用系统指针。隐藏桌宠会一并还原指针。

Mac 预览版 3 和源码版还可以单独设置 [Codex 宠物鼠标](../integrations/README_ZH.md#让宠物跟随-codex-指针)。在「设置 → 插件 → 已安装 → Codex → 宠物鼠标」选择宠物或小爪子，在草地上轻点、拖球，满意后保存。宠物在原桌面跟随并遮住 Codex 的电脑操作指针，已授权「辅助功能」时跟随更快。快速移动或切换窗口时，箭头仍可能短暂出现。点「开启精确动作…」并允许「输入监控」可让宠物响应实际的点击和拖动。

## AI 互联与插件

Mac 版提供本机互联功能。首次安装时本机连接关闭，以前保存的选择会沿用。

- **本机体验**　在小屋按 ⇧⌘A，选择「到草坪体验」，在宠物旁点选答案。
- **任务提醒**　前往「设置 → 插件 → 发现」安装「Codex」插件。启用本机连接后，按[接入指南](../integrations/README_ZH.md)选择联动方式。Claude Code 和其他本机 MCP 助手也可从「AI 互联」接入。
- **输入法与应用**　在「插件」中关联常用应用或安装输入法搭子。输入源切换动作可以独立使用。
- **隐私**　同一 Mac 账户下的本机应用可查看联动中的气泡和进度。发送的回复和选文可能由外部助手交给云端处理。可在「AI 互联」关闭本机连接，或在「插件 → 已安装」暂停指定插件。

## 校验安装包

将两个下载文件放在同一目录，打开终端，在该目录运行以下命令。

```sh
shasum -a 256 -c SHA256SUMS
```

结果应为 `Pawside-macOS-arm64.dmg: OK`。如校验失败，请从同一个版本页面重新下载两个文件，再核对一次。

## 从源码构建

在已登录图形桌面的 Apple 芯片 Mac 上准备 Xcode 命令行工具、Swift、Clang 和 Python 3.9 或更高版本。首次构建时，打开终端运行以下命令。已有源码时，在仓库根目录直接运行最后两行。

```sh
git clone https://github.com/codephage2020/Pawside.git
cd Pawside
bash macOS/package.sh
open .desktop-build/macOS/Pawside-macOS-arm64.dmg
```

把「爪爪」拖进「应用程序」，启动后在小屋按 **⌘N** [选择照片](#照片桌宠源码版)。更新前先退出正在运行的爪爪。

[打包脚本](package.sh) 编译 Swift 和共享 C++ 模块，检查架构、资源和签名，再运行应用自检。默认输出为 `.desktop-build/macOS/Pawside-macOS-arm64.dmg`。同名安装包已存在时，可以指定新目录，例如 `bash macOS/package.sh .desktop-build/another-build`。

## 开发者签名与公证

普通的 `bash macOS/package.sh` 在本机临时签名。现有的 GitHub 预览工作流也沿用此模式。以下选项只在手动指定时启用，分别用于 Developer ID 签名以及签名后提交 Apple 公证。

准备钥匙串中有效的 **Developer ID Application** 证书和私钥。用 `security find-identity -v -p codesigning` 查看完整证书名称或 40 位指纹，填入下方变量。公证额外需要带有 `notarytool` 和 `stapler` 的 Xcode，以及通过 `xcrun notarytool store-credentials` 保存的钥匙串配置。[Apple 公证说明](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)

```sh
export PAW_DEVELOPER_ID='Developer ID Application: Your Name (TEAMID)'
bash macOS/package.sh --developer-id .desktop-build/signed

# 这一步会将签名后的 DMG 提交给 Apple
export PAW_NOTARY_PROFILE='your-keychain-profile'
bash macOS/package.sh --notarize .desktop-build/notarized
```

两个选项都为应用和内置命令行工具启用加固运行时与时间戳，并对 DMG 签名。`--notarize` 等待 Apple 接受，装订公证票据，校验票据、签名与磁盘映像后才输出安装包及最终 SHA-256。用 `bash tests/mac-signing.sh` 可离线模拟凭据检查、公证通过与拒绝路径。

## Mac mini 验证与发布

仓库所有者推送到 `main` 时，[Mac mini 工作流](../.github/workflows/mac-mini.yml) 自动运行验证。它会检查插件市场、互联问答与 MCP、发布规则、声音处理、接球模拟、动作图和应用交互。

本机验证可在已登录桌面的 Apple 芯片 Mac 上运行。GitHub 工作流要求使用指定的 Mac mini。

| 命令 | 执行内容 |
| --- | --- |
| `bash scripts/ci-macos.sh` | 运行测试、构建应用并启动自检 |
| `bash scripts/ci-macos.sh --release` | 完成上述检查，再生成 DMG，以只读方式挂载并核对签名和安装快捷方式 |

第二条命令把 DMG 和 `SHA256SUMS` 写入 `.desktop-build/release/`，仅用于本机验收。

更新官网下载入口时，将 `PAW_PAGES_DIR` 设为 `gh-pages` 检出目录，`PAW_MAC_DOWNLOAD_DIR` 设为同一公开版本的 DMG 与 `SHA256SUMS` 所在目录，运行 `python3 -IB -m unittest discover -s tests -p 'test_release.py'`。检查会比对中英文说明、官网两个下载入口、文件大小与 SHA-256。

发布到 GitHub 时，仓库所有者在 [Actions → Mac mini](https://github.com/codephage2020/Pawside/actions/workflows/mac-mini.yml) 选择 **Run workflow**，选定 `main`，勾选发布选项，填写当前版本尚未使用的预览序号。

[发布脚本](../scripts/release-macos.py) 从 [Info.plist](Info.plist) 读取版本号，将安装包和校验文件上传至草稿。它会再次确认主分支提交、版本标签和两份文件的 SHA-256，全部通过后公开预览版。
