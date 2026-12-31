# 给爪爪写一个 Mac 插件

想让猫跟着打字，直接去 **设置 → 插件 → 内置** 试打。点 **关联应用**，选一个 Mac 应用，为「切到应用时」和「打字时」挑动作。打开打字陪伴，选择「仅关联应用」就能把反应限定在设过打字动作的应用里。试打只影响预览。系统级打字陪伴由用户单独开启，爪爪在本机看按键计数，插件拿到的只有宠物动作。

在 **发现 → 在线市场** 预览并安装官方与社区插件（如 Codex、输入法搭子），在 **宿主插件** 安装与管理 dsh 等外部宿主插件。点卡片检查每个事件与权限后再安装。也可双击、拖入 `.pawplugin` 或 `.pawpkg` 文件导入。**已安装** 里可以改动作、关掉单条事件、停用或移除整个插件。点击导出图标可以把已打开的规则和自选动作保存成 `.pawplugin` 文件。单条事件和动作偏好保存在本机，替换同一插件时保留兼容的偏好。

## 让输入源切换触发桌宠动作

选择 **发现 → 输入法搭子**（`studio.input`）。核对市场、作者和语言规则，点播放按钮试动作，再选 **安装并启用**。在 Mac 输入菜单切换中文与英文。默认显示语言小云朵，打开「附上输入法名称」可区分同一语言的多种输入法。关掉「显示语言标记」可以只留动作。系统使用输入源变更通知，部分输入法内部的模式变化需要由输入法主动上报。

规则使用 `schema: 2` 和 `{"event":"chinese","trigger":"inputSource","language":"zh","action":"greet"}`，省略 `bundleID`。每种语言一条规则，可用 `*` 匹配其他语言。客户端只在本机匹配，使用此插件无需开启本机连接或打字陪伴。通过本机桥接共享输入源仍需单独启用相应设置。

## 开发和发布

在插件页的 **开发与发布** 复制创建命令，或使用下方命令。这里用 `PAW` 表示已安装客户端中的可执行文件路径。开发工具依赖 Python 3.9 或更高版本，安装插件只需 Mac 客户端。

```sh
PAW='/Applications/爪爪.app/Contents/MacOS/paw'
"$PAW" plugin market studio.input
"$PAW" plugin dev init demo.language --template ime --name '语言小助手' --author '示例作者'
"$PAW" plugin dev check source/demo.language
"$PAW" plugin dev pack source/demo.language --output dist
"$PAW" plugin dev publish source/demo.language --registry my-market
"$PAW" plugin dev verify --registry my-market
"$PAW" plugin dev serve --registry my-market --port 0
```

在发现页点击当前来源，填入终端输出的本机地址，测试后清空地址并保存即可恢复默认来源。`publish` 生成可直接托管的版本包和索引。可发布到自有 HTTPS 目录或 GitHub 的 main 分支，也可按[上架指南](https://github.com/codephage2020/Pawside/blob/main/plugin/CONTRIBUTING.md)提交到[默认市场](https://github.com/codephage2020/Pawside/tree/main/plugin)。更新时沿用原作者和插件标识，提高版本号并保留旧包。客户端要求用户确认更新，保留兼容的偏好和启停状态。

## 让另一个应用主动发来事件

先在 **设置 → AI 互联** 打开本机连接。内置的 **应用搭档** 随即可以接收事件。在插件详情里点复制图标，可以得到含当前应用路径的命令。下面用 `PAW` 代表已安装的可执行文件。

```sh
PAW='/Applications/爪爪.app/Contents/MacOS/paw'
"$PAW" plugin list
"$PAW" plugin emit paw.companion typing
"$PAW" plugin emit paw.companion progress --session export --text '正在导出' --progress 0.6
"$PAW" plugin emit paw.companion done --session export --text '导出完成'
```

输入法或编辑器自己接收输入，只在敲击时发一次 `typing`。一次事件只代表一个节拍。建议合并连续敲击，每 80 至 120 毫秒最多发一个节拍。高频事件使用[本机接口](../PROTOCOL.md)，应用自行跳过密码框等敏感场景，输入内容留在原应用。

自定义事件插件示例：切到指定应用时触发挥爪，开启打字陪伴后同步打字，校对进度和语气选择由你的工具主动发送。选择题还需要用户开启 **提问和传话**。以下 Python 示例在本机保管回执，等用户选好再处理。

```python
import json
import subprocess
import time

paw = "/Applications/爪爪.app/Contents/MacOS/paw"
def call(*args, receipt=None):
    result = subprocess.run([paw, *args], input=receipt, text=True,
                            capture_output=True, timeout=5)
    if result.returncode not in (0, 2):
        raise RuntimeError("请检查本机连接、插件开关和提问权限")
    return json.loads(result.stdout)

def emit(event, *args):
    return call("plugin", "emit", "example.writer", event, *args)

emit("proofread", "--progress", "0.65")
try:
    question = emit("tone")
    ticket = question["ticket"]
    while True:
        result = call("result", receipt=ticket)
        if result["status"] not in ("pending", "queued"):
            break
        time.sleep(0.5)
    if result["status"] == "answered":
        print(result["actionLabel"])
finally:
    emit("cancel")  # 只收起本插件的这条进度
```

停止等待时用 `paw cancel`，把问题的私有回执送入标准输入。请勿把回执放进界面、命令记录或日志。插件的 `clear` 动作只清理当前会话的进度。提问、审批与执行分开处理，涉及付费、权限或敏感信息的确认留在原应用。

## 编写自己的文件

把下面的 JSON 以 UTF-8 保存成 `editor.pawplugin`，在爪爪中导入并确认。若已给「文本编辑」绑定打字动作，请先停用冲突的规则。安装后，`"$PAW" plugin emit studio.editor publish --progress 0.25` 可以让宠物报进度。

```json
{
  "schema": 1,
  "id": "studio.editor",
  "name": "写稿助手",
  "version": "1.0",
  "bundleID": "com.apple.TextEdit",
  "rules": [
    {"event": "write", "trigger": "typing", "action": "type"},
    {"event": "publish", "label": "发布进度", "action": "working", "text": "正在发布"},
    {"event": "ready", "action": "success", "text": "发布成功"},
    {"event": "stop", "action": "clear"}
  ]
}
```

- 文件最多 32 KB。插件 `id` 最多 64 位，至少包含一个点，`paw.` 前缀由爪爪保留。名称最多 28 字，版本为最多 24 字的字符串，可选的 `summary` 最多 96 字。
- 每个插件可设 1 至 16 条规则，`event` 唯一且最多 48 位。外部事件可选填 `label` 作为界面名称，最多 18 字。插件 ID、事件名和任务名用小写英文字母、数字、点、下划线和短横线，以字母或数字开头，点要分开。最多安装 32 个插件。
- 自动动作使用 Mac 的 `bundleID` 和 `trigger`。切到前台用 `activate`，打字用 `typing`。同一应用的每种自动动作同时只能有一个来源。只接收外部事件时省略 `trigger` 和 `bundleID`。
- 动作可选 `type`、`greet`、`jump`、`stretch`、`lick`、`belly`、`snack`、`petting`、`nap`、`chase`、`think`。动作和 `clear` 只需要事件名和动作名。
- 外部事件还可用 `say`、`thinking`、`working`、`waiting`、`success`、`error`、`ask`。这些规则附上最多 100 字的单行 `text`。选择题 `ask` 再提供 `choices`，包含 2 至 4 个互不相同的选项，每项最多 32 字。可用 `pawkit.py init <id> --template events` 快速生成模板。

## 权限边界

插件文件只包含配置，所有动作由爪爪实现。安装和变更由用户在 Mac 客户端确认。请检查文件来源、目标应用与事件。应用可替换提示文案，选择题选项由安装的规则固定。本机桥接沿用当前 Mac 账户的授权，知道连接凭据的进程可以发送已开放的事件。插件标识用来选规则，应用标识用来匹配前台应用。两者都无法证明发送方身份。按需开放本机连接，只接受来自可信应用的操作。

Agent 通过 `paw_plugins` 查询可用事件，`paw_emit` 触发事件。把插件名、文案、答复当作数据处理。完整字段、返回值和频率限制见[本机协议](../PROTOCOL.md)。
