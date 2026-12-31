[爪爪首页](../README.md) · [插件市场](README.md) · [系统设计](DESIGN.md)

# 开发与发布爪爪插件

在 macOS 或 Linux 上用 Python 3.9 及以上版本运行 [pawkit.py](pawkit.py)。创建、校验和打包只依赖 Python 标准库。以下涉及安装、预览和本机联动的步骤需要支持插件的客户端。

## 用输入法插件走一遍

在 [Pawside](https://github.com/codephage2020/Pawside) 的 `plugin/` 目录下执行。也可以使用客户端「开发与发布」里的 `pawkit.py`。命令会在临时目录里创建一份独立的测试市场，保留当前仓库里的示例。

```sh
stage="$(mktemp -d)"
python3 pawkit.py init demo.language --template ime \
  --name '语言小助手' --author '示例作者' --output "$stage/source"
src="$stage/source/demo.language"

python3 pawkit.py check "$src"
python3 pawkit.py pack "$src" --output "$stage/dist"
python3 pawkit.py publish "$src" --registry "$stage"
python3 pawkit.py verify --registry "$stage" --sources
python3 pawkit.py serve --registry "$stage" --port 0
```

1. 复制终端输出的 `http://127.0.0.1:端口`。保留这个终端窗口。
2. 在爪爪打开 **设置 → 插件 → 发现 → 市场来源**，填入地址，选 **保存并刷新**。
3. 打开「语言小助手」，核对来源、署名和规则。点播放图标预览，再选择 **安装并启用**。若有其他插件占用了同一种语言，先在 **已安装** 暂停冲突规则。
4. 试着把英文动作改成跳一下，打开「附上输入法名称」，调整「停留时间」并保存。通过 macOS 输入菜单在两种已启用的输入法之间切换，检查桌宠的动作和标记。切回原来的输入法。
5. 测试结束后移除测试插件，恢复之前的规则和市场来源。终端按 Control-C 停止服务。用 `echo "$stage"` 查看临时目录，确认后可清理。

`pack` 可以把多个插件、同一插件的多个版本放进同一个 `dist`。同名文件会保留原样，重新打包时请选择另一个输出目录或提高版本号。工具会跳过访达生成的 `.DS_Store` 文件。

`serve` 只在本机提供 `/index.json` 和当前索引里的插件包，支持 GET 和 HEAD。服务运行期间再次发布，刷新客户端即可看到新的目录。只想试本地文件时，可单独导入 `dist` 中的包。同一标识的市场版和本地版共享一个安装位置，测试切换来源前先移除旧版。

## 写规则

参考 [输入法搭子的源文件](source/studio.input/plugin.pawplugin) 与 [市场资料](source/studio.input/metadata.json)。每份插件源目录名与 `id` 相同，恰好包含这两个文件。

| 文件 | 内容 |
| --- | --- |
| `plugin.pawplugin` | 用户下载的 UTF-8 JSON，最多 32 KiB，包含 `schema`、`id`、`name`、`version`、`summary` 和 `rules` |
| `metadata.json` | 公开署名 `author`，最多 40 字。分类 `category` 可选输入法、效率、开发、创作、生活、其他 |

插件标识以字母或数字开头，使用小写字母、数字、点、横线或下划线，至少包含一个点，最多 64 位。保留前缀为 `paw.`。插件名最多 28 字，简介最多 96 字，公开版本采用 `1.0.0` 这样的三段数字，每段最多六位。事件名最多 48 位，每个插件有 1 至 16 条规则，事件名保持唯一且稳定。升级时客户端会按事件名保留兼容的用户设置。

### 输入源切换

使用 `schema: 2`，每个语言代码写一条规则，省略 `bundleID`。

```json
{"event": "chinese", "trigger": "inputSource", "language": "zh", "action": "greet"}
```

`language` 填两至三位小写主语言代码，或用 `*` 接住其他语言。客户端优先匹配具体语言，未单独设置的 `cmn`、`yue` 可沿用 `zh`。静音一条语言规则时，同一插件的兜底规则也会跳过该语言。

输入源切换由 Mac 客户端本机识别，插件只描述动作。仅使用输入源规则时可关闭「本机连接」和「打字陪伴」。语言标记、输入法名称、停留时长和动作偏好保存在客户端。处于专注静音状态或者正在展示输入建议时，提示会让出位置。

### 应用和外部事件

`schema: 1` 和 `schema: 2` 都支持以下用法。

- 切到应用或在应用里打字时，用 `bundleID` 指向 Mac 应用，`trigger` 分别填 `activate` 或 `typing`。每种自动动作最多一条。输入源切换和指定应用的自动动作分别打包。跟打需要用户开启打字陪伴。
- 由应用主动上报事件时，省略该规则的 `trigger`。可用 `label` 提供最多 18 字的显示名。外部事件可与两类自动规则中的任意一类共用一份插件。
- 自动规则可用的动作有 `type`、`greet`、`jump`、`stretch`、`lick`、`belly`、`snack`、`petting`、`nap`、`chase`、`think`。
- 外部事件还支持 `clear` 收起任务，以及带 `text` 的 `say`、`thinking`、`working`、`waiting`、`success`、`error`、`ask`。文字最多 100 字。`ask` 另需 `choices`，提供 2 至 4 个不同选项，每项最多 32 字。

用 `--template events` 可以创建一份带进度、完成和收起事件的插件。例如创建并安装标识为 `demo.export` 的插件后，在客户端开启「本机连接」。以下 `paw` 指客户端插件详情里复制出的工具路径。

```sh
paw plugin list
paw plugin emit demo.export progress --session export --progress 0.4 --text '正在导出'
paw plugin emit demo.export done --session export
paw plugin emit demo.export clear --session export
```

Agent 可通过 `paw_plugins` 查询外部事件，用 `paw_emit` 上报。选择题还需「提问和传话」。回答凭私有回执领取，回执只留在发起应用中。授权、付费等敏感操作继续交给原应用确认。

### Codex 联动的保留规则

第三方应用选用 `schema: 1` 或 `schema: 2`。开发自己的 Agent 搭档时，从 `--template events` 开始，使用自己的插件标识和事件名，通过上面的 CLI 或 MCP 接口上报。名称「Codex」及其历史名称（忽略英文大小写）、标识 `studio.codex`、`schema: 3` 和触发器 `codex` 由官方插件保留。

[Codex](source/studio.codex/plugin.pawplugin) 仅列出客户端支持的 14 项事件，每条含 `event`、`trigger`、`action` 和 `label`。客户端负责接收事件和显示提示。用户可以静音模型请求、上下文整理和子任务的六条进度提醒。事件映射固定，通用 `plugin emit` 和 `paw_emit` 只用于外部事件。插件包只提供声明，MCP、会话指引和 Hooks 的配置由用户在客户端分别确认。

客户端将 `studio.codex` 显示为「Codex」。已发布的 1.0.0 包和索引保留原始名称。PawKit 对照审核记录校验官方包的原始 SHA-256、版本和发布资料，改动空格或换行也会改变校验值。客户端另行核对官方来源，只接受默认市场或随客户端分发的审核包。通过本地校验或将文件复制到自建市场都无法授予 Codex 联动权限。

## 发布或更新

在 `plugin/` 下按[创建示例](README.md#开发一个插件)准备好 `my-market/source/demo.language`。发布自己的插件时换成你的标识和公开署名。编辑器可关联 [schema.json](schema.json) 检查字段。更新时先提高版本号，市场资料的变更也需要新版本。

```sh
python3 pawkit.py check my-market/source/demo.language
python3 pawkit.py publish my-market/source/demo.language --registry my-market
python3 pawkit.py verify --registry my-market --sources
```

`publish` 写入指定本地目录。它先生成 `packages/<id>/<version>.pawplugin`，再原子替换 `index.json`。包保持源文件原始字节，包含空格和换行。版本与署名在首次发布后固定，更新需要沿用署名并提高版本号。重新发布同一份内容是安全的。索引最多 200 个插件、256 KiB。

独立发布时，将版本包和索引放到[自己的市场](README.md#发布与分发)。推荐给默认市场时，请在 [Issues](https://github.com/codephage2020/Pawside/issues/new?template=02-idea.yml) 附上公开源文件和版本链接，说明用途、所需权限和测试结果。只有仓库协作者可以创建 Pull Request。

## 维护默认市场

协作者在 `plugin/` 下使用受信任的工具审核源文件、历史包、版本和署名。SHA-256 可验证包与索引一致。作者身份和发布权限由维护者结合仓库记录核实。仅接受公开的规则和资料，密钥、用户输入、私人路径以及个人配置请留在原应用。

```sh
python3 pawkit.py verify --registry . --sources
python3 -B -m unittest discover -s tests -v
```

对比待审目录和已发布版本时，使用 `python3 pawkit.py verify --registry 待审目录 --sources --against 已发布目录`。
