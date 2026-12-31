[爪爪首页](../README.md) · [行为插件索引](index.json) · [宿主插件索引](host-index.json) · [开发指南](CONTRIBUTING.md) · [系统设计](DESIGN.md)

# 爪爪插件市场

本目录提供插件源文件、版本包和开发工具。[Mac 预览版 2](../macOS/README.md)支持通过 **设置 → 插件** 管理插件。

在 **设置 → 插件 → 发现** 可预览动作、安装插件和检查更新。开发者可直接使用 [PawKit](pawkit.py) 在本机创建和校验插件。

## 用 Codex 插件跟进任务

在 **发现 → 开发** 找到 **Codex**，核对发布者 **Pawside Lab**，点 **安装并设置**。客户端只从官方市场或随应用提供的同版本包启用这项联动。安装后，按需在 **已安装 → Codex → 连接设置** 完成配置。

Mac 源码版支持独立开启[宠物鼠标](../integrations/README.md#让宠物跟随-codex-指针)。进入 **已安装 → Codex → 宠物鼠标**，选 **宠物** 或 **爪爪指针**，在草地上轻点、拖球，再点 **保存设置**。宠物会在原桌面跟随并遮住 Codex 的电脑操作指针。已授权「辅助功能」时跟随更快，快速移动或切换窗口时仍可能短暂看到箭头。点 **开启精确动作…** 并允许「输入监控」可让宠物在点击时伸爪、拖动时按住、松开时收爪。此项默认关闭，停用插件时一并暂停。

1. **跟进日常任务**　打开 **本机连接** 和 **允许提问和传话**，点 **添加会话指引** 并核对内容。在 Codex 新开一个桌面会话，试着让它整理一份出游清单，动笔前问你想去海边还是山里。回复可能交给云端模型处理。权限和付款等敏感决定请在 Codex 中确认。
2. **查看与补充**　桌宠耳边的小云朵会显示 Codex 图标和任务名。多条任务每 3.2 秒向上轮换，指针移入时暂停。点云朵查看各会话的阶段和可用的模型、模式信息。点对应的铅笔给该任务补充一句。只有一条任务时可以直接点云朵旁的铅笔。
3. **接入本机事件**　对[本机执行的会话](https://learn.chatgpt.com/docs/hooks)，可额外点 **登记 MCP**，确认后点 **添加本机事件** 或 **补齐本机事件**。打开 Codex 设置，或在 Codex CLI 里输入 `/hooks`，核对爪爪安装路径和 `paw hook codex-desktop` 命令并确认信任。回到插件点 **刷新状态**，在 **本机事件** 查看 14 项事件的信任状态和本次启动以来的触发时间。
4. **减少打扰**　模型请求、上下文整理、子任务各有开始和结束两条提醒。关闭想静音的提醒，点 **保存设置**，Codex 会继续执行任务。

云端编排的会话可以通过会话指引联动。实际提醒取决于会话提供的事件。随时可在 **已安装** 暂停或移除插件。移除后，原有的 Codex 配置会保留。可在 **设置 → AI 互联 → Codex → 管理外部配置** 查看和清理。

[查看 Codex 事件规则](source/studio.codex/plugin.pawplugin) · [核对发布资料](source/studio.codex/metadata.json)

## 试试输入法搭子

| macOS 输入源切换 | 桌宠的默认反应 |
| --- | --- |
| 中文 | 挥爪 |
| 英文 | 歪头 |
| 日文 | 跳一下 |
| 韩文 | 舔爪 |
| 其他语言 | 伸懒腰 |

搜索 `studio.input`，点 **输入法搭子**。核对发布者、来源和规则，点每行的播放图标试动作。选好以后点 **安装并启用**。从 macOS 菜单栏切换输入源，桌宠就会做出反应。到 **已安装** 可为每种语言更换动作、暂停某条规则、显示输入法名称或调整停留时间。

插件使用 macOS 的输入源变更通知，只处理输入源标识、语言和名称。键入内容留在原应用。输入法内部的中英文模式变化取决于该输入法是否通知 macOS。专注静音时，桌宠会保持安静。

支持插件的 Mac 客户端也可以从终端打开搜索结果。每次安装和更新都在客户端确认。

```sh
open 'pawside://plugins?find=studio.input'
```

[查看输入法规则](source/studio.input/plugin.pawplugin) · [查看市场索引](index.json) · [开发与发布指南](CONTRIBUTING.md)

## 开发一个插件

插件包是一个小型 JSON 文件。用 [schema.json](schema.json) 获得编辑提示，用 [pawkit.py](pawkit.py) 创建项目、校验和打包。工具适用于 macOS 和 Linux，使用 Python 3.9 或更高版本的标准库。

在仓库的 `plugin/` 目录执行以下命令。示例源文件放在个人市场 `my-market/source/`，打包结果放在 `dist/`。这两个目录均由 Git 忽略，默认市场的源文件和索引保持原样。

```sh
python3 pawkit.py init demo.language --template ime --name '语言小助手' --author '示例作者' --output my-market/source
python3 pawkit.py check my-market/source/demo.language
python3 pawkit.py pack my-market/source/demo.language --output dist
```

把生成的 `.pawplugin` 拖进爪爪即可试用。要响应应用发来的进度、结果或问题，使用 `--template events`。插件以规则描述交互，动作和界面由客户端执行。第三方应用可以使用本机 CLI 或 MCP 上报事件。

## 发布与分发

- **推荐插件**　在 [Issues](https://github.com/codephage2020/Pawside/issues/new?template=02-idea.yml) 介绍使用场景，附上公开源文件和版本链接。默认市场由仓库协作者按[发布指南](CONTRIBUTING.md#发布或更新)维护。
- **独立发布**　按[发布指南](CONTRIBUTING.md#发布或更新)生成并校验个人市场。将 `my-market/` 中的 `packages/` 和 `index.json` 发布到公开 GitHub 仓库的 `main` 分支或 HTTPS 静态目录。自托管时先上传包，最后替换索引。
- **指定来源**　在发现页点市场地址，可填 `用户名/仓库`、`用户名/仓库/子目录`、GitHub 的 `tree/main` 目录链接、HTTPS 目录，或开发工具给出的本机地址。留空保存即可回到 `codephage2020/Pawside/plugin`。

请使用可信的市场来源。客户端核对包的 SHA-256、版本、标识和说明，同版本的包保持原样。市场的维护者负责核实作者身份。切换市场会保留已装插件，来自其他来源的同名标识需要用户先处理旧版。外部应用的权限、支付等敏感操作仍在原应用确认。
