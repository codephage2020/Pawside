# Pawside dsh 插件

`pawside-dsh` 为 DeepSeek Harness 提供与 Codex 桌面端一致的爪爪联动：会话进度、工具阶段、模型状态、补充指令、原生提问、权限提醒、压缩、中断、会话结束和子代理协作。插件同时注册 `pawside` MCP 服务与 `/paw` 命令。

## 推荐安装：爪爪 App

macOS 版爪爪内置了 `pawside-dsh`，并把它作为离线种子放进由爪爪管理的稳定目录：

```text
~/Library/Application Support/Pawside/dsh/pawside-dsh
```

打开 **设置 → AI 互联 → 连接其他应用 → dsh**：

1. 需要时点 **更改…** 选择 `dsh` 命令行工具，爪爪会记住这个位置。
2. 在 `web`、`acp` 或其他自建 profile 旁点 **安装**。爪爪会执行 `dsh plugin --profile <profile> add link:<管理目录>`，再读取 `package.json` 核对依赖和 bundle 登记都已生效。
3. 页面显示当前插件版本。点 **检查更新** 从官方发布入口读取 `latest.json`；有新版时点 **安装 vX**。爪爪会下载对应 tarball，核对大小与 SHA-256，安全解开后检查包名、版本和文件清单，再原子替换管理目录。校验或写入失败时旧版本保持不变。
4. 已启用但指向旧仓库或旧 App 内置目录的 profile 会显示 **更新链接**。点一次即可迁到稳定目录，后续插件升级无需再次安装。
5. **修复** 用于补齐缺失的依赖或 bundle 登记、修复失效链接。缺少依赖时直接补回依赖；需要重装时先移除再安装。每次操作都会重新读取 profile 核对最终状态。
6. **移除** 会删除这个 profile 中的 `pawside-dsh` 依赖和 bundle 登记，其他插件与设置会保留。

`desktop` profile 由 DSH Desktop 管理。点该行的 **复制插件目录**，会复制稳定管理目录；再到 DSH Desktop 的插件页选择本地插件目录并粘贴这个路径。爪爪会在原地更新这个目录；DSH Desktop 中重新载入或重新选择该目录即可使用新版。

安装、更新或移除后，新开一轮 dsh 会话或重启宿主后生效。首次使用时，爪爪把 App 内置版本复制到管理目录；已经存在的有效管理目录会保留，离线也能使用。

## 独立发布

插件版本以 `integrations/dsh/pawside-dsh/package.json` 的 `version` 为准。修改插件后，先增加版本号，再把改动推送到 `main`。`.github/workflows/mac-mini.yml` 的 verify 任务会检测插件目录变更并运行插件测试和打包。需要发布时，维护者在 [Mac mini 工作流](https://github.com/codephage2020/Pawside/actions/workflows/mac-mini.yml) 选择 **Run workflow**，勾选 **Publish the current pawside-dsh plugin version**。发布任务会创建：

- 不可变版本 release：`pawside-dsh-v<version>`，包含 `pawside-dsh-<version>.tgz` 与 `SHA256SUMS`。
- 固定滚动入口：`pawside-dsh-latest/latest.json`，包含版本、下载地址、大小、SHA-256 与兼容标记。

同一版本号的内容发生变化时，打包脚本会失败并要求增加版本号，保证已发布制品不可变。插件升级沿用现有 App 管理界面和更新器，发布插件无需重新构建主程序。

`latest.json` 的 `apiVersion` 描述清单格式，`compat` 描述插件与 Pawside 事件/MCP 协议的兼容代际。当前两者都是 `1`。App 只接受自己支持的兼容代际；底层协议契约改变时，需要同时发布支持新代际的主程序。

## 命令行安装

普通用户可把爪爪管理的稳定目录链接进目标 profile：

```bash
DSH_PLUGIN="$HOME/Library/Application Support/Pawside/dsh/pawside-dsh"
dsh plugin --profile web add "link:$DSH_PLUGIN"
dsh plugin --profile acp add "link:$DSH_PLUGIN"
dsh --profile web --dump-config | grep -E 'pawside-dsh|pawside-mcp'
```

源码开发时把 `DSH_PLUGIN` 指向当前仓库的 `integrations/dsh/pawside-dsh` 即可。`dsh plugin` 会识别包内的 `dsh.bundle` 并自动启用 bundle。已有会话需新开一轮或重启宿主后加载插件。

正式安装包默认放在 `/Applications/爪爪.app`，发布 tarball 的 MCP command 使用 `/Applications/爪爪.app/Contents/MacOS/paw`。爪爪把插件写入管理目录时会把 command 重写为当前 `paw` 的绝对路径，因此移动 App 或从其他位置运行爪爪后，重新检查更新或更新链接即可刷新路径。App 内的 hooks、`/paw` 命令和提问会优先使用当前 `paw`。dsh 的 patch 会整体替换条目的 `config`，覆盖 `pawside-mcp` 时需要保留全部字段：

```yaml
- id: pawside-dsh
  config:
    pawBin: /path/to/paw
    hookTimeoutMs: 1500
    askTimeoutSec: 45
    source: dsh

- id: pawside-mcp
  config:
    serverName: pawside
    transport: stdio
    command: /path/to/paw
    args: [mcp, --source, dsh]
    failOnStartupError: false
    toolCallTimeoutMs: 620000
```

## 使用

- 直接命令：`/paw say 任务完成`、`/paw act greet 66 1`。`act` 同时接受 `--pet <name>` 与 `--value <value>`。
- MCP 工具：`mcp__pawside__paw_ask_user`、`mcp__pawside__paw_task`、`mcp__pawside__paw_say`、`mcp__pawside__paw_act`。MCP 工具由 dsh 原生注册，可在工具发现中查看。
- 自动联动：dsh 会话启动后，插件把 14 个桌面生命周期事件发送给 `paw hook codex-desktop`。`UserPromptSubmit` 与 `PostToolUse` 返回的上下文进入当前模型步骤；`Stop` 请求的续接通过 `agent.steer` 留在同一 turn。
- 子代理：`SubagentStart` 与 `SubagentStop` 归属于根会话和根会话当前 turn，子代理不会创建独立爪爪任务。
- 提问：普通单选或无选项的 dsh 用户问题可在爪爪卡片中回答，`header` 作为卡片标题。多选问题、计划审批、权限类 intent、超出爪爪卡片字数或选项数量限制以及超时、取消或离线情况自动回退 dsh 原生界面。
- 权限：`approval/request` 只向爪爪发送 `PermissionRequest` 状态，最终决定始终来自 dsh 原生审批。
- 故障隔离：Paw 离线、超时或输出无效时，插件返回空上下文并保持 dsh 正常工作。MCP 启动失败也不会阻塞 harness。

## 配置

| 字段 | 默认值 | 说明 |
| --- | --- | --- |
| `pawBin` | 自动探测 | 显式指定 Paw CLI，优先级高于 `PAW_BIN` |
| `hookTimeoutMs` | `1500` | 需要回传上下文的 hook 等待上限，单位毫秒，范围 100–10000 |
| `askTimeoutSec` | `45` | Paw 提问卡等待时间，范围 1–600 秒 |
| `source` | `dsh` | `/paw` 状态与独立提问卡的显示来源 |

## 本机验证

```bash
cd integrations/dsh/pawside-dsh
node --check index.js
node test.mjs

cd ../../..
python3 -IB -m unittest discover -s tests -p 'test_package_dsh_plugin.py'
bash tests/paw-dsh-store.sh
bash tests/paw-dsh-setup.sh
```

测试覆盖事件字段、重复步骤去重、上下文注入、Stop 续接、中断、模型与压缩状态、错误状态、子代理归属、单次 SessionEnd、原生审批委派、Paw 提问回退以及 `/paw` 命令。真实 Paw 验证可执行：

```bash
/Applications/爪爪.app/Contents/MacOS/paw ping
printf '%s' '{"hook_event_name":"SessionStart","session_id":"00000000-0000-4000-8000-000000000001","session_source":"codex-desktop"}' \
  | /Applications/爪爪.app/Contents/MacOS/paw hook codex-desktop
```
