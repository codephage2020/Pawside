[爪爪首页](../../README_ZH.md) · [English](README.md)

# 把爪爪宠物带到网站和应用

## 让 Agent 直接接入

新版 Mac 爪爪开启「AI 互联」并连接支持 MCP 的编程助手后，打开项目，说「把 66 放到这个网站右下角，点它时挥爪，以后跟着爪爪更新」。助手在工作区里找到静态资源目录。你在爪爪核对宠物、项目位置和同步范围，确认后助手就能修改项目、运行并验证。也可以指定已有动作，比如「付款成功时，让 66 击掌」。

助手用 `paw_connect_pet` 请求连接，通过 `paw_connection_result` 查询进度。使用终端的助手可直接运行下列命令，等待爪爪内的确认。`public` 表示项目里已有的静态目录。

```sh
paw connect --pet 66 --project ./public --target "个人网站"
```

成功结果含 `url`、`script` 和 `webView`。本地路径按静态目录挂载在站点根路径计算。子目录部署时，请按项目的资源前缀调整路径。应用可以将整个生成目录作为资源打包，或用 WebView 打开托管的 `pet.html`。

## 本地连接和自动同步

在「毛孩子 → 宠物档案 → 嵌入」点「连接网页或目录…」。

- 选普通 UTF-8 HTML 文件，爪爪在 `</body>` 前插入一行脚本。打开原网页就能看到宠物。带 `<base>` 的网页和前端框架项目建议让编程助手处理。
- 选目录，爪爪生成一个固定的 `paw-…/` 子目录。每只宠物、每个位置独立，改名后沿用原路径。请把里面的四个文件作为原样静态资源一起部署。`index.html` 和 `pet.html` 是透明页面，`paw.js` 包含播放器和图像，`version.json` 标识最新版本。
- 爪爪运行时，改名、换日常穿搭或保存动作后会自动更新。新画帧沿用生成的造型。桌面助手的专属穿搭、声音、参考照片、生成提示、工作区与凭据留在本机。离线期间的修改会在爪爪重开时检查。
- 本地目录的变化随你的项目重新部署或应用更新而生效。通过 HTTP 打开的网页在前台自动检查版本，回到前台或网络恢复时立即检查。`file:` 和离线包通过重载读取最新文件。保留稳定的文件名，允许读取同目录下的 `version.json` 和 `paw.js`。跨域托管需支持 CORS。
- 「暂停同步」保留最后一版。断开前请核对宠物名和目标目录或网址。「断开并停止展示」提交空白版本，已部署的本地项目需再次部署。单独保存的文件和历史副本仍会保留。
- GitHub Pages 连接在核对空白版本的构建记录和公开网页后移除。确认期间同步暂停，重启后会继续核对。若显示「停止展示待确认」，网页可能仍在展示宠物。请查看部署记录，再点「重试停止展示」，重试只会提交空白版本。

```html
<script defer src="/paw-示例/paw.js" data-click="greet" data-size="144"></script>
```

用实际 `script` 中的地址替换示例路径。`data-click` 可填动作 ID 或自定义动作名，默认是摸摸头。页面可调用 `await PawPet.sync()` 主动检查，返回 `true` 表示刚刚换上新版本。更新时 `window` 会收到 `pawpet:sync` 事件。`PawPet.revision` 是当前版本，保存在页面里的 `PawPet` 引用可继续使用。遇到错误时播放器保留已解码的宠物并稍后重试。

## 固定公网链接

安装 [GitHub CLI](https://cli.github.com/)，用 `gh auth login` 登录 GitHub.com。在「嵌入」点「创建公网链接…」，或明确请助手用 `paw connect --pet 66 --github` 公开托管。在爪爪确认账号和公开范围后，应用会创建专用的公开仓库、提交文件并开启 [GitHub Pages](https://docs.github.com/en/rest/pages/pages)。每个账号和每只宠物复用同一个仓库。保留该仓库、发布分支和托管设置即可沿用地址。可以把这个地址放入网站支持的嵌入框，或用 `script` 接入可编程的宠物。

任何人都能下载公开的名字、穿搭效果和动作图。保存更改后，同步也会公开后续版本。断开连接后 Git 历史、已下载文件和缓存仍会保留。「已提交」表示 GitHub 已接收文件。爪爪核对 [Pages 构建记录](https://docs.github.com/en/rest/pages/pages#get-latest-pages-build) 与这次提交一致且成功后显示「已部署」。连续修改会合并，自动部署至少间隔约 6 分钟，以适应 [GitHub Pages 使用限制](https://docs.github.com/en/pages/getting-started-with-github-pages/github-pages-limits)。自有域名和生产应用建议选择本地项目目录，沿用项目的静态托管流程。

## 导出离线副本

在 Mac 版「毛孩子」打开一只伙伴的档案，点「嵌入 → 导出嵌入包…」。选择保存位置后，打开新文件夹里的 `index.html`。试播动作，填写气泡，复制网站代码或 AI 提示词。重复导出会另建文件夹。

嵌入包包含宠物名、48 或 60 帧基础原画、每组 AI 新画的 12 张透明图和可用的自定义动作。参考照片、叫声、换装、任务记录和连接凭据留在本机。网站访客可以保存发布的图像、名字和动作。

## 编一个「击掌」

在 Mac 版的「动作 → 自定义动作」或本页配套的 `index.html` 里打开「自定义动作」。首次打开会看到「击掌」示例。选中下方抬得最高的那一帧，把停留时间调到 450 毫秒。点「左右翻转」换一只爪，点「循环试播」看效果。也可以点「新建」，依次选择坐好、抬爪、挥爪、抬爪、坐好。

- **Mac**　点「保存动作」。在「我的动作」里选择已保存的动作进行修改或删除。每只伙伴的动作分别保存在这台 Mac。「播放」菜单可以试播，出场的伙伴也能在桌面播放。已连接的项目自动更新，离线副本可重新导出。
- **浏览器**　点「应用到本页」，再点「下载新版 paw.js」。把下载的文件命名为 `paw.js`，替换网站、应用或预览页旁的同名文件。网页改动在刷新时清空，关闭前请下载。浏览器和 Mac 的动作库各自保存。
## 用一句话画新动作

在 Mac 点「动作 → AI 画动作」，写下「抬起双爪，抱住一颗红色的毛绒爱心，轻轻递给我」。选择具备生图工具的本机助手或生图 API，点「生成动作」，看完自动试播后点「保存动作」。模型会用四张原画作外观参考，生成一组 12 张新画。你能在「新画」里选帧，和原有姿势一起编排。

也可以在「AI 互联 → 互动与隐私」开启「允许助手画新动作」，直接请已连接的 MCP 助手为出场的伙伴画新动作。使用爪爪的生图 API 需要在 Mac 上确认，每次请求可能消耗额度。

同步或重新导出后，网站或 WebView 可以直接按名字播放，例如 `PawPet.act("送你红心")`。导出时会按包内原画顺序重新编号。每组新画都带有名称，编辑已有动作会选中该动作使用的第一组新画。JSON 只包含顺序、时长和帧号，跨包使用时请核对原画。Mac 版的「我的动作 → 交换原画编排」可以交换只用原有姿势的动作。

## 自定义动作格式

每只伙伴最多保存 24 个动作。名字用文字开头，限 16 个字。每个动作可用 1–60 帧，总时长 0.4–10 秒。`frame` 是原画编号，从 1 开始，`ms` 是停留毫秒数，取 50–3000 的整数。`mirror` 可选，设为 `true` 表示翻转当前帧。在 Mac 编辑器中，第 49–60 帧是可选扩帧，第 61–72 帧是当前动作的新画。网页编辑器会把所有新画按组排在基础原画之后。

```json
{"name":"击掌","beats":[{"frame":1,"ms":150},{"frame":3,"ms":150},{"frame":4,"ms":450},{"frame":3,"ms":150},{"frame":1,"ms":200}]}
```

保存后，网站和 WebView 可以直接调用 `PawPet.act("击掌", "做到了！")`。在 AI 控制里使用 `{"steps":[{"action":"击掌"}]}`。覆盖 `duration` 会按比例缩放各帧的停留时间。

## 网站

把导出的 `paw.js` 和网页放在同一目录，在 HTML 中加入一行。宠物默认出现在右下角，点击它可以摸头。网页独立运行，访客无需安装爪爪。也可以点「复制给编程助手」，把提示词和 paw.js 一起交给你的网站开发助手。

```html
<script src="./paw.js" defer></script>
```

要把宠物放进指定位置，可使用下面的写法。每页加载一次脚本。为上方的气泡预留空间。开启内容安全策略的网站需要允许加载自己的脚本和 data: 图片。

```html
<div id="buddy"></div>
<script src="./paw.js" data-target="buddy" data-size="160"></script>
<button id="done">完成</button>
<script>
  document.querySelector("#done").onclick = () => PawPet.act("jump", "做到了！");
</script>
```

| 接口 | 用法 |
| --- | --- |
| `PawPet.ready` | 等待素材解码和页面挂载的 Promise |
| `PawPet.act("greet", "你好！")` | 做一个动作，文字可选 |
| `PawPet.say("欢迎回来！")` | 展示文字气泡 |
| `PawPet.play({steps: [...]})` | 依次播放动作，也接受 JSON 字符串 |
| `PawPet.moveTo("left")` | 走到左侧，位置可选 left、center、right |
| `PawPet.pointAt(button)` | 让宠物伸爪指向当前页面中的元素 |
| `PawPet.pointAt({x:120,y:80}, "paw")` | 在指定的网页坐标显示爪爪指针 |
| `PawPet.clearPointer()` | 立即收起指针，继续播放当前动作 |
| `PawPet.stop()` | 停止当前动作，清除气泡，回到待机 |
| `PawPet.destroy()` | 断开浏览器 AI 并移除宠物 |
| `PawPet.labels` | 查看动作名称和中文含义 |
| `PawPet.customActions` | 查看这只宠物的自定义动作名 |

`data-size` 单位为 CSS 像素，范围 48–320，默认 128。每段可编排 1–12 步。每步必填 `action`，可选 `text`（最多 80 字）和 `duration`（400–10000 毫秒的整数）。散步和奔跑可用 `to` 指定目的地，默认走到另一边。`act`、`say` 和 `play` 返回 Promise，播放结束为 true，被新动作或停止打断为 false。传入非法参数时同步抛错，当前动作继续播放。

```js
await PawPet.ready;
await PawPet.play({ steps: [
  { action: "greet", text: "欢迎回来！" },
  { action: "run", to: "center" },
  { action: "type", text: "正在整理…", duration: 2200 },
  { action: "jump", text: "完成啦！" }
] });
```

## 让宠物替助手指路

在预览页的「AI 控制 → 宠物鼠标」点「宠物」或「爪爪指针」试播。支持 [WebMCP](https://developer.chrome.com/docs/ai/webmcp/imperative-api) 的浏览器可以点「连接浏览器 AI」，再告诉助手「让小白指一下 AI 控制按钮」。指针默认关闭，切换样式后请重新连接。

网站或 WebView 已知道助手要操作的元素时，直接调用 `PawPet.pointAt`。它会画出一层可穿透的动画，实际点击由原应用执行。移动到新位置时，旧标记立即消失。约 1.5 秒后，或滚动、调整窗口尺寸、切换页面、断开助手连接时自动收起。

```js
const done = document.querySelector("#done");
await PawPet.pointAt(done);
```

也可调用 `await PawPet.pointAt({x: 120, y: 80}, "paw")`，坐标使用相对于网页可视区左上角的 CSS 像素。

网站主动连接助手时，可把允许指向的按钮名称和元素传入 `targets`。只向助手提供这些名称，元素留在本页。下面的设置会注册动作工具 `play_pet` 和指针工具 `point_pet`。助手可传 `{"target":"完成"}` 或 `{"x":120,"y":80}`，页面只展示落点。网站自己有助手时，使用 `PawPet.pointerTool` 提供坐标工具定义，把坐标参数传给 `PawPet.pointAt`。

```js
// 在用户选择连接后调用。把 pet 改成 paw 即可使用爪爪指针。
await PawPet.connectAI({pointer: "pet", targets: {"完成": document.querySelector("#done")}});
```

默认的 `PawPet.connectAI()` 只注册动作工具。调用 `PawPet.disconnectAI()` 收回连接。网页指针作用于当前页面，Mac 的 Codex 插件独立设置。

## 应用与 WebView

将 `pet.html` 和 `paw.js` 放进同一个应用资源目录。在背景透明、支持 JavaScript 的 WebView 中加载本地 `pet.html`，页面加载完成后调用上面的接口。建议为气泡保留足够高度。预览页专用的 `meadow.png` 可留在本机。

在 WKWebView 中可将动作作为参数传入。将本地文件读取范围限定到这两个资源所在的目录。

```swift
let steps = [["action": "greet", "text": "欢迎回来！"], ["action": "jump"]]
let completed = try await webView.callAsyncJavaScript(
    "return await window.PawPet.play({steps})",
    arguments: ["steps": steps], in: nil, contentWorld: .page
)
```

## AI 控制

- **手动试播**　在「AI 控制 → 应用接入与手动试播」里可以向聊天助手发送动作描述，再试播它给出的 JSON。
- **应用自己的 AI**　用 `PawPet.tool` 获取工具的 `name`、`description` 和 `inputSchema`。把这三项传给应用的工具调用层。仅把 `play_pet` 的参数交给 `PawPet.play(args)`。密钥保留在服务端，模型输出仅作为 JSON 数据处理。
- **浏览器助手**　支持 [WebMCP](https://developer.chrome.com/docs/ai/webmcp) 的环境下，点预览页的「连接浏览器 AI」。网站可在用户选择连接时调用 `await PawPet.connectAI()`，返回 true 表示注册了 `play_pet`。还可按需[开启宠物鼠标](#让宠物替助手指路)。用 `PawPet.disconnectAI()` 断开。
- **Mac 桌宠**　在爪爪「AI 互联」连接 MCP 助手，让宠物出场。直接说「让小白击掌」。助手通过 `paw_get_state` 找到伙伴的 `id` 和 `customActions`，再调用 `paw_act`，参数如 `{"action":"custom","pet":"bai","value":"击掌"}`。本机应用也可用 `paw act custom --pet bai --value 击掌`。网站与桌面各自运行，网页只操作自己页面里的宠物。
