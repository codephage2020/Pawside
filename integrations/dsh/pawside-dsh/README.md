# Pawside dsh 插件

`pawside-dsh` 为 DeepSeek Harness 提供与 Codex 桌面端一致的爪爪联动：会话进度、工具阶段、模型状态、补充指令、原生提问、权限提醒、压缩、中断、会话结束和子代理协作。插件同时注册 `pawside` MCP 服务与 `/paw` 命令。

## 推荐安装：爪爪 App

macOS 版爪爪内置了 `pawside-dsh`。打开 **设置 → AI 互联 → 连接其他应用 → dsh**：

1. 需要时点 **更改…** 选择 `dsh` 命令行工具，爪爪会记住这个位置。
2. 在 `web`、`acp` 或其他自建 profile 旁点 **安装**。爪爪会执行 `dsh plugin --profile <profile> add link:<内置插件目录>`，再读取 `package.json` 核对依赖和 bundle 登记都已生效。
3. 已启用但指向旧仓库或旧 App 的 profile 会显示 **更新链接**。它会先移除再从当前爪爪重新安装，并把链接指向当前 App 内置的插件。
4. **修复** 用于补齐缺失的依赖或 bundle 登记、修复失效链接。缺少依赖时直接补回依赖；需要重装时先移除再安装。每次操作都会重新读取 profile 核对最终状态。
5. **移除** 会删除这个 profile 中的 `pawside-dsh` 依赖和 bundle 登记，其他插件与设置会保留。

`desktop` profile 由 DSH Desktop 管理。点该行的 **复制插件目录**，再到 DSH Desktop 的插件页选择本地插件目录并粘贴这个路径。爪爪会直接读取并显示 DSH Desktop 写入的安装状态。

安装、更新或移除后，新开一轮 dsh 会话或重启宿主后生效。升级爪爪后，指向 App 内置目录的 profile 会直接使用新版本资源；从旧仓库链接迁移时使用 **更新链接**。

## 命令行安装

也可以把 App 内置或当前仓库中的插件直接链接进目标 profile：

```bash
DSH_PLUGIN="/Applications/爪爪.app/Contents/Resources/Integrations/dsh/pawside-dsh"
dsh plugin --profile web add "link:$DSH_PLUGIN"
dsh plugin --profile acp add "link:$DSH_PLUGIN"
dsh --profile web --dump-config | grep -E 'pawside-dsh|pawside-mcp'
```

源码开发时把 `DSH_PLUGIN` 指向当前仓库的 `integrations/dsh/pawside-dsh` 即可。`dsh plugin` 会识别包内的 `dsh.bundle` 并自动启用 bundle。已有会话需新开一轮或重启宿主后加载插件。

正式安装包默认放在 `/Applications/爪爪.app`，bundle 的 MCP command 使用 `/Applications/爪爪.app/Contents/MacOS/paw`。App 内的 hooks、`/paw` 命令和提问会优先使用同包 `Contents/MacOS/paw`；从源码链接时优先使用仓库工作区的 App。其他安装位置可在 profile 的 patch 中覆盖插件配置和 MCP command。dsh 的 patch 会整体替换条目的 `config`，覆盖 `pawside-mcp` 时需要保留全部字段：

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
```

测试覆盖事件字段、重复步骤去重、上下文注入、Stop 续接、中断、模型与压缩状态、错误状态、子代理归属、单次 SessionEnd、原生审批委派、Paw 提问回退以及 `/paw` 命令。真实 Paw 验证可执行：

```bash
/Applications/爪爪.app/Contents/MacOS/paw ping
printf '%s' '{"hook_event_name":"SessionStart","session_id":"00000000-0000-4000-8000-000000000001","session_source":"codex-desktop"}' \
  | /Applications/爪爪.app/Contents/MacOS/paw hook codex-desktop
```
