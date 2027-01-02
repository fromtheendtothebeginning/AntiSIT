# 拓展（Cordis 插件）

「拓展」是底栏的一个页面（插件 id `ext`）：**默认开启**、硬依赖 WebView 内核
（`webview`），装好即可用；关掉内核会把「拓展」一起关掉，不需要它也可以在
「插件管理」里关掉。

本版本的拓展运行时已经换成 **[Cordis](https://github.com/cordiverse/cordis)**
（DSH 同款插件框架）：一个拓展就是一段在 WebView 里运行的 Cordis 插件，
通过 `inject` 声明自己要用的服务，通过 `ctx.effect()` 注册可逆副作用。
App 不再执行任意 `index.html`；旧的 html 压缩包会标成「旧版网页拓展（需迁移）」。

App **不再内置任何拓展**：全部靠用户自己加或从插件市场装。官方出的 **「拓展工坊」**
（`anticraft.workshop`）也是官方目录里的一个 Cordis 拓展包，从市场安装后用 Agent
帮你写新的 Cordis 拓展（见下文）；它的 `workshop.*` 特权接口按「是不是官方目录装的」放行
（`ExtensionItem.official`：`fromMarket` 且 `sourceId` 为空），不按是否随包发布。

## 加法

| 方式 | 说明 |
|---|---|
| 填写网址 | 名称 + `http(s)` 网址，作为网页书签打开；不跑 Cordis，也不注入拓展服务 |
| 导入 Cordis 压缩包 | zip 根目录放 `ext.json` + `main.js`（可选 `style.css`），导入后解压到本地 |
| 导入 JSON | 粘贴网页书签（单条或数组）；Cordis 拓展请用压缩包 |
| 扫码添加 | 「拓展」页右上角扫一扫：普通网址 →「添加链接」；规定格式的安装码 →「下载拓展」 |
| 插件市场 | 「拓展 → 市场」里安装官方目录或第三方源的拓展包（含拓展工坊） |
| 拓展工坊 | 从市场装好后在「拓展」页打开，用自然语言让 Agent 写一个 Cordis 拓展 |

拓展卡片默认按添加先后排列；「我的」标题栏的**排序**入口可以拖动自定义顺序，
「恢复默认」回原始顺序。排序结果存在本机，重启 App 不变；新加的拓展排在最后。

在「我的」页**长按卡片**也能整理：按住不放卡片抬起跟手拖动换位（落点处留出占位空位），
松手后停在整理态、并选中这张卡。整理态里**拖右下角弧线**调大小：卡片本体跟着手指连续缩放，
虚线框标出松手后会落到的那一档——尺寸名按**行×列**读：**1×1**（只显示图标的小方格）、
**1×3**（半屏宽横条）、**2×2**（2 行 2 列，1/3 屏宽竖卡）、**2×3**（2 行 3 列，原来的默认大小）。
缩小时邻居按最近的较小档位靠过来、放大时按最近的大档位提前让开；
缩放期间图标与文字贴左上角不动，内容随大小自动换排版（过长文字省略）。
页面下方（导航栏上方）的尺寸条也能直接切四档。尺寸与顺序分开存（`plugin.ext.order` / `plugin.ext.sizes`），
重启后都还在；排序页右上角的「重置大小」把所有卡片恢复成 2×3。整理态点空白处或标题栏「完成」退出。

### 扫码添加

从「拓展」页右上角进入的扫一扫会把结果带回来，按码型给**不同颜色 / 文字**的按钮：

* **普通 http(s) 网址** → 绿色「**添加链接**」：把网址作为 web 拓展加进来，
  名称默认用域名，确认弹窗里仍可改；
* **拓展安装码** → 主题强调色「**下载拓展**」：二维码内容必须是一段 JSON：

```json
{
  "antisit": "ext",
  "url": "https://example.com/sit.my-tool.zip",
  "sha256": "64 位十六进制（小写 / 大写都行）",
  "name": "可选，仅安装前展示",
  "id": "可选；写了就必须与包里的 ext.json 一致"
}
```

安装码只认 **https**，并且必须带 sha256：下载后先核对内容，对不上连解压都不做；
校验通过后把包里的名称 / id / 版本 / 权限列给用户，确认后才解压入列。
已存在同 id 会拒绝（先卸载或让作者换 id）。
生成二维码时把上面这段 JSON 直接编码即可，不需要 App 专用 scheme。

* **第三方插件源安装码** → 主题强调色「**添加第三方源**」：二维码内容是一段 JSON：

```json
{
  "antisit": "source",
  "repo": "所有者/仓库（或完整 https 目录地址）",
  "fingerprint": "XXXX-XXXX-XXXX（可选；写了就必须与源公钥一致）",
  "branch": "可选，仅展示",
  "name": "可选，仅展示"
}
```

扫到后 App 会先拉一次 `market.json`、验签，再核对指纹；一致才弹出添加确认框。
入口有两个：**拓展页右上角扫一扫**，或**拓展 → 插件市场 → 插件源 → 扫一扫添加源**。
`repo` 支持 `所有者/仓库`（自动走 jsDelivr）和完整 https 目录地址。

App 内也能生成这张码：**插件市场 → 插件源**里每条第三方源右侧的二维码按钮，内容与上面的
JSON 同形（带当前固定的公钥指纹），复制出来的就是二维码原文；开发者照同一格式自造即可。

### Cordis 压缩包的约定

* 打包方式随意：`zip -r myapp.zip myapp/` 这种「所有文件都在同一个顶层目录里」的，
  解压时会自动去掉那一层；
* **入口**：根目录必须有 `ext.json`，其中 `main` 指向入口 `.js`；
* **安全**：绝对路径、`..`、盘符这类条目整条丢弃，绝不写到解压目录外面（zip-slip）；
  最多 200 个文件 / 解压后 8 MB；
* 解压位置：`<应用文档目录>/ext/<拓展 id>/`；删除这条拓展时会连同目录一起清掉。

`ext.json`：

```json
{
  "id": "sit.my-tool",
  "name": "我的工具",
  "desc": "一句话简介",
  "version": "1.0.0",
  "main": "main.js",
  "style": "style.css",
  "permissions": ["storage"],
  "minAppVersion": "1.25.0"
}
```

* `id`：小写字母 / 数字 / `. _ -`，3–64 位；安装目录与存储隔离都按它；
* `name` ≤ 20 字，`desc` ≤ 60 字；
* `version` 改动内容后必须升，市场靠它判断更新；
* `permissions` 见下文「权限」；
* `minAppVersion` 低于它的 App 会显示「需要升级 App」；
* 市场目录条目还能写 `role` / `requires` / `api`，见下一节「依赖插件与应用插件」。

## 依赖插件与应用插件

拓展在市场目录里用 `role` 区分两种声明角色（不写 = 应用插件）：

| role | 当前实现里的作用 | 在「拓展」页 |
|---|---|---|
| `application`（应用插件） | 普通拓展；可用 `requires` 声明要先装好的依赖插件 | 占卡片 |
| `dependency`（依赖插件） | 可声明 `api` 并参与安装依赖规划 | 目前仍按普通拓展卡片展示；角色只体现在安装依赖树的「依赖」标签里，尚未按角色过滤卡片 |

市场目录条目字段：

```json
{
  "id": "sit.my-app",
  "name": "我的应用",
  "type": "bundle", "zip": "pkg/sit.my-app.zip", "sha256": "…", "runtime": "cordis",
  "role": "application",
  "requires": [{ "id": "sit.core-lib", "version": "1.2.0" }],
  "api": ["myapp.export"]
}
```

* `requires`：装这个应用插件之前要先装好的依赖插件（元素可写成 `"id"` 或
  `{ "id": …, "version": … }`）；**版本不够**的已装依赖会跟着更新；
* 安装时 App 会把「应用插件 + 它依赖的一切」按**拓扑排序**排好（被依赖的先装），
  在一个**树状下载界面**里逐项显示状态（待安装 / 下载中 / 已安装 / 跳过 / 失败）；
* 目录里找不到的依赖会直接拒绝安装并列出缺哪些 id；如果依赖在目录里但下载或安装失败，
  当前安装流程只记录失败并继续尝试后面的节点（包括应用插件自己），不会自动回滚已装依赖；
* 版本门：`requires` 里写了 `version` 时，已装依赖低于它 = 不满足，会跟着更新；
  已装但读不到版本按不满足处理——宁可让用户更新，也不让应用插件跑在未知版本的接口上。
* **接口调用目前只是预留，尚未接入运行时**：
  * `api` 字段在目录条目和包内 `ext.json` 中都会被解析；市场安装 / 更新时，宿主把包内
    `ext.json` 的 `api` 登记到当前进程的内存表
    `packages/plugin_ext/lib/api_registry.dart`（`ExtApiRegistry`），卸载时撤销；
  * App 启动不会从已装拓展重建注册表；ZIP 导入不会登记到这里；
  * 宿主还没有按 `ext.<提供方 id>.<接口名>` 分发调用的入口，拓展无法在运行时通过接口名调用提供方；
  * 目前没有生产代码调用 `byName` / `apisOf` / `missingApisFor`，也没有「缺少依赖插件」的界面提示或降级；
    已装依赖插件卸载后只会清掉内存登记表中的记录。

## 写一个 Cordis 拓展

### 接收转发文件

Android 分享单个附件给 AntiSIT 后，用户在「接收文件」页选择操作。已安装的 Cordis 拓展可在 `ext.json` 中声明多个入口。包和安装权限都需包含 `files`，市场发布时也要在目录条目中声明。示例为一个本地文本预览器。

```json
{
  "id": "demo.text",
  "name": "文本工具",
  "main": "main.js",
  "permissions": ["files"],
  "fileHandlers": [
    {
      "id": "preview",
      "title": "预览文本",
      "subtitle": "UTF-8",
      "icon": "document",
      "accept": ["text/*", ".md", ".txt"]
    }
  ]
}
```

`main.js` 根据本次选中的操作分派。文件名和内容均来自外部，按不可信输入处理。

```js
export default {
  name: 'demo-text',
  inject: ['ui', 'files'],
  async apply(ctx) {
    const file = await ctx.files.received();
    if (file?.handler !== 'preview') {
      ctx.ui.root.textContent = '尚未接收文件';
      return;
    }
    const preview = document.createElement('pre');
    preview.textContent = new TextDecoder().decode(await file.bytes());
    ctx.ui.root.replaceChildren(preview);
  }
};
```

- 每个拓展最多读前 8 个入口。`id` 在包内唯一，限 1–48 个英文字母、数字、点、下划线或连字符。`title` 必填，最多 32 字符，`subtitle` 可选，最多 64 字符。图标可选 `document`、`image`、`table`、`calendar`，默认拓展图标。
- `accept` 前 32 项中任意一项匹配即显示，忽略大小写。支持后缀、完整 MIME、`image/*` 等类型通配和 `*/*`。匹配仅用于筛选，解析前仍需验证内容。
- `received()` 返回 `{handler, name, mime, size, bytes}`，大小以字节计。`await file.bytes()` 按需读取为 `Uint8Array`。仅本次被选中的前台页面可读，后台不可用。退出接收页后宿主清理临时副本。XLSX 上限 10 MB，其他附件 20 MB。

### Cordis 入口

`main.js` 必须 `export default` 一个 Cordis 插件（函数，或带 `apply` 的对象）：

```js
export default {
  name: 'my-tool',
  inject: ['ui', 'storage'],
  async apply(ctx) {
    const count = (await ctx.storage.get('count')) ?? 0;

    ctx.ui.root.innerHTML = `
      <main style="padding:20px;font-family:system-ui">
        <h1>记一笔</h1>
        <p>已经记了 <b id="n">${count}</b> 次</p>
        <button id="add">记一笔</button>
      </main>`;

    const button = ctx.ui.root.querySelector('#add');
    const onClick = async () => {
      const next = ((await ctx.storage.get('count')) ?? 0) + 1;
      await ctx.storage.set('count', next);
      ctx.ui.root.querySelector('#n').textContent = String(next);
      ctx.ui.toast('已记 ' + next);
    };
    button.addEventListener('click', onClick);

    // 可逆副作用：页面关闭 / 插件 reload 时自动执行
    ctx.effect(() => () => button.removeEventListener('click', onClick));
  },
};
```

* `inject` 里的服务没就绪时，插件会等待；服务被卸载时插件也会跟着停；
* 所有注册（事件、DOM、定时器）都应放进 `ctx.effect(() => disposer)`，
  这样页面关闭时不会留下泄漏；
* 插件是单文件 `main.js`，不支持 `import` 其他本地文件；需要多文件时在打包前自己合并；
* 页面根节点是 `ctx.ui.root`，直接往里画；`style.css` 会被自动加载。

### 宿主服务

| 服务 | 方法 / 字段 | 说明 |
|---|---|---|
| `ctx.ui` | `root` | 页面根元素（一个 `div`） |
| | `toast(text)` | 弹一条 App 风格提示 |
| | `close()` | 关闭当前拓展页 |
| | `push({onPop})` | 叠一层子页面，返回 `{root, close}`；往 `root` 里画这层的内容，`close()` = 退回上一层 |
| | `pop()` / `depth` / `canGoBack` | 退回上一层 / 当前栈深 / 栈里有没有页面 |
| | `kit` / `confirm(opts)` / `sheet(opts)` | 统一组件（同全局 `AntiUI`）/ 确认框 / 底部弹层 |
| | `theme` | 当前配色的完整令牌：`isDark` / `themeId` / `bg` / `card` / `menuBg` / `inputFill` / `overlay` / `gold` / `radiusCard` / `wells` …（见「主题与夜间模式」） |
| | `onThemeChange(fn)` | 订阅主题 / 夜间模式切换（返回取消订阅函数）；AntiUI 自己会跟 CSS 变量走，不用手动重画 |
| | `qr(text, {margin?})` | 按文本生成内联 SVG 二维码，返回 `{svg, modules, dataUrl}`；不需要额外权限 |
| `ctx.storage` | `get(key)` / `set(key, value)` / `remove(key)` | 按拓展 id 隔离的本地存储，返回 Promise |
| `ctx.secrets` | `get(key)` / `set(key, value)` / `remove(key)` | 加密凭据（Keystore / Keychain），按拓展隔离；需 `secrets` 权限 |
| `ctx.net` | `request({method?, url, headers?, body?, bodyBase64?})` | 原生 HTTPS 代理，不受 CORS 限制、可带 Cookie；需 `network` 权限 |
| | `campus({method?, url, headers?, body?})` | 校内**明文 http** 通道：只允许 http、目标可以是内网（仍拒本机 / 回环 / CGNAT）；服务器模式下 App 自动用已连上的校园隧道代理，设备不必在校园网；不跟随重定向；需 `campus_net` 权限 |
| `ctx.clipboard` | `read()` / `write(text)` | 读写剪贴板；`read` 需 `clipboard` 权限并会弹窗确认 |
| `ctx.files` | `received()` | 获取本次转发的文件，普通打开返回 `null`，详见下文「接收转发文件」 |
| `ctx.files` | `pick({accept?, multiple?, encoding?})` / `save({name, text?, base64?, mime?})` | 读写用户通过系统文件选择器明确选中的文件；需 `files` 权限，单文件 ≤ 8 MB |
| `ctx.login` | `open({url, cookieUrls, title?, successUrlPrefix?, successCookie?, userAgent?})` | 打开可见登录页；返回 `{cookies, cookieHeader}`；给了 `successUrlPrefix` 时必须真的跳进该前缀才自动完成（只看 Cookie 会被残留登录态误判） |需 `login` 权限并会弹窗确认 |
| | `clear({cookieUrls})` | 退出登录：逐域征求同意，只清同意站点的 Cookie（含 `Domain=` 父域与常见子路径）和对应 origin 的 WebStorage；返回 `{ok, scoped, skipped?, needsFullClear?}`。按域清不干净时 App 会明确弹窗询问是否清空本机全部 WebView 数据：确认才全局清（`scoped=false`）；拒绝保留域内部分结果（`ok=false, scoped=true, needsFullClear=true`）；需 `login` 权限 |
| `ctx.background` | `keepAlive({enabled, title?, text?})` | 开启 / 关闭后台保活（前台服务 + 常驻通知）；需 `background` 权限并会弹窗确认 |
| `ctx.card` | `setName(text)` / `setDesc(text)` / `setIcon(text)` | 改拓展列表卡片上的显示值 |
| `ctx.ai` | `chat(prompt, {system, maxTokens})` | 走用户在「AI 设置」里配置的模型；Key 不出 App |
| | `chatTools({messages, tools, maxTokens})` | 多轮 + OpenAI 兼容 function calling（拓展工坊用） |
| | `chatToolsStream({streamId, messages, tools, maxTokens})` | 流式版；增量通过 `antiSIT.on('ai.stream')` 推下来，返回值仍是完整回复 |
| `ctx.notify` | `show({title, body?, key?, popup?})` | 立即发一条本地通知；同 `key` 覆盖上一条；首次调用会申请系统通知权限 |
| | `popup({title, body?, key?})` | 高优先级弹窗通知（屏幕横幅）；首次使用会弹一次运行时确认 |
| | `schedule({key, title, body?, at, popup?})` | 定时通知，`at` 是 ISO 8601 时间或毫秒时间戳（必须是未来）；App 没开也能到点弹出；`popup: true` 到点弹横幅 |
| | `cancel(key)` / `cancelAll()` | 撤销一条 / 撤销这条拓展排过的全部通知（不影响上课提醒） |
| `ctx.permissions` | `request({name, host?})` / `status({name, host?})` | 显式申请 / 查询运行时授权（`notification.popup` / `clipboard.read` / `background.keepalive` / `net.host` / `login.open`）；返回 `{name, granted}` |
| `ctx.app` | `id` / `name` / `version` / `permissions` / `close()` | 当前拓展信息 |
| | `openExternal(url)` | 交给系统打开链接 / Deep Link（外部应用）；需 `open` 权限 |
| | `openMiniProgram({scheme})` / `openMiniProgram({appid, path, query?, envVersion?, urlLink?})` | 打开微信小程序；需 `open` 权限 |
| `ctx.scan` | `open()` | 打开原生扫一扫页（相机取景 + 相册识码），识到第一枚码就关页返回 `{text}`；用户取消返回 `null`；需 `camera` 权限 |
| `ctx.camera` | `capture({maxSide?, quality?})` | 拉起系统相机拍一张，返回 `{base64, mime, width, height, size}`（默认最长边 2000px、JPEG 质量 85）；用户取消返回 `null`；需 `camera` 权限，仅 Android |
| | `scan({maxSide?, quality?, guide?, stream?})` | 原生**实时取景**拍照页（镜头跟手机方向转、点按对焦）：取景框四角可拖动/框内平移、双击复位 A4；返回字段同上，另加 `quad: [[x,y]×4]`（TL/TR/BR/BL，归一化 0..1，四角先验）与 `frame: {x, y, w, h}`（四角外接矩形，旧版兼容）；`stream: true` 或 `{maxSide?, intervalMs?}` 时取景期间经 `antiSIT.on('camera.frame', fn)` 推送**摆正后的灰度 JPEG 预览帧** `{width, height, mime, base64, seq}`（默认最长边 320、约 180ms 一帧），供拓展自己实时检测并调 `camera.setGuide` 把切边框画回预览（自动模式下即当前取景框；拖动四角转手动并保留绿线参考，双击恢复自动）；不传 `stream` 则只返回照片，不建 YUV 串流；相机内核用不起来时回落系统相机（两者都没有） |
| | `setGuide({quad})` | 把拓展检测到的四边形（`[[x,y]×4]`，屏幕/照片摆正方向归一化，TL/TR/BR/BL）实时画到当前打开的取景页；`quad: null` 清空检测框；没有打开的取景页返回 `false` |
| | `available()` | 这台设备有没有可用的相机入口（没有就隐藏「拍照」按钮） |
| `ctx.timetable` | `get({semester?, date?})` | 本机课表快照或指定日期的实际课次与日程，需 `timetable` |
| `ctx.ecard` | `bills({month?, page?})` | 按月分页读取消费与充值记录，需 `ecard_bills` 和运行时授权 |
| `ctx.campus` | `list()` / `call(name, args?)` | 列出和调用当前拓展可用的[校园查询](#校园查询)，按查询类型授权 |
| `ctx.couple` | `status()` / `invite()` / `join(code)` / `sync(data?)` / `leave()` | 情侣课表配对：同一 Wi-Fi / 热点下设备直连，只传课表快照；需 `couple` 权限 |
| `ctx.workshop` | `list` / `create` / `deleteDraft` / `files` / `read` / `write` / `remove` / `validate` / `install` / `preview` / `publish` | **只给官方「拓展工坊」**（官方目录装的 `anticraft.workshop`），其他拓展——包括第三方源 / 扫码顶着同一 id 的包——调用会被拒。`read` 返回 `{content, version}`；`write` / `remove` 要带 `expectedVersion`（读后写）；`publish` 打开原生发布页 |
| | `listConversations` / `createConversation` / `deleteConversation` / `loadSession` / `saveSession` | 一个草稿多段对话；`saveSession` 带 `conversationId` |
| | `listSkills` / `readSkill` / `installSkill` / `deleteSkill` | Agent 技能库（可复用指令文档，全局共享） |
| | `setFullAccess(enabled)` | 完全访问：写入 / 删除 / 安装不再逐次弹原生确认 |

底层仍然有 `window.antiSIT.call(method, args)` 原始通道；上面的服务只是它的
Cordis 包装。`theme` / `toast` / `close` / `card` 是基础接口，不声明权限也放行。
流式事件用 `antiSIT.on(事件名, 回调)` 订阅（返回取消订阅函数），例如：

```js
antiSIT.on('ai.stream', (e) => {
  if (e.streamId !== myStreamId) return;
  if (e.kind === 'reasoning') showThinking(e.delta);
  else showText(e.delta);
});
```

**页面栈**：`ctx.ui.push()` 叠上去的子页面会全屏盖住当前页；系统返回键 / 左上角返回箭头
先退一层，栈空了才关闭整个拓展。`onPop` 在那层页面退出后回调，适合收尾定时器或写回数据。
根页面先画好再 push；push 之后不要再整块改 `ctx.ui.root.innerHTML`，否则会把栈容器一起冲掉。

### 界面组件（AntiUI）

每个拓展页都会自动注入一套 **AntiUI** 组件（CSS + 全局 `AntiUI` 对象），颜色、圆角、
按压和弹层动效都跟 App 一致，不用自己写一套样式。`ctx.ui.kit` 也指向它。

```js
export default {
  name: 'my-tool',
  inject: ['ui', 'files'],
  apply(ctx) {
    const list = AntiUI.el('div', { class: 'au-stack' });
    const page = AntiUI.page({
      title: '我的文件',
      subtitle: '只读取你在系统选择器里选中的文件',
      children: [
        AntiUI.button('选择文件', { variant: 'primary', block: true, onClick: pick }),
        list,
      ],
    });
    ctx.ui.root.appendChild(page);

    async function pick() {
      const { files } = await ctx.files.pick({ accept: ['text/plain', '.md'], multiple: true });
      if (!files.length) return;
      list.replaceChildren(AntiUI.list(files.map((f) => ({
        title: f.name,
        desc: `${AntiUI.formatBytes(f.size)} · ${f.text.length} 字`,
        icon: 'file',
        chevron: true,
        onClick: () => ctx.ui.toast(f.name),
      }))));
      page.querySelector('.au-subtitle').textContent = `共 ${files.length} 个文件`;
    }
  },
};
```

常用构造器：

| 构造器 | 说明 |
|---|---|
| `AntiUI.page({title, subtitle, topbar?, children})` | 整页容器：安全区内边距 + 纵向间距 |
| `AntiUI.topbar({title, subtitle, onBack, actions})` | 吸顶栏：返回键 + 标题 + 右侧动作 |
| `AntiUI.card({title, desc, children, actions, onClick})` | 卡片（和 App 的 `AppCard` 同款高光 / 描边 / 阴影） |
| `AntiUI.button(label, {variant, icon, block, onClick})` | `variant`：`primary` / `soft` / `danger` / `ghost`；`icon` 见下表 |
| `AntiUI.iconButton(name, {label, onClick})` | 圆形图标按钮 |
| `AntiUI.list([row...])` / `AntiUI.row({title, desc, icon, side, chevron, onClick})` | 列表 / 行 |
| `AntiUI.switchRow({title, desc, checked, onChange})` | 带开关的行 |
| `AntiUI.field({label, hint, control})` / `input(...)` / `textarea(...)` | 表单 |
| `AntiUI.segmented({items, index, onChange})` | 分段选择（滑块跟手动画） |
| `AntiUI.chips(items, {value, onChange})` | 胶囊筛选 |
| `AntiUI.empty({icon, title, desc, action})` | 空态 |
| `AntiUI.spinner()` / `loading(text)` / `progress(value)` | 加载与进度 |
| `AntiUI.sheet({title, desc, content, actions})` | 底部弹层，返回 `{root, close}` |
| `AntiUI.confirm({title, text, confirmText, danger})` | 确认框，返回 `Promise<boolean>` |
| `AntiUI.actions({title, items})` | 动作面板，返回 `Promise<value|null>` |
| `AntiUI.toast(text)` / `copy(text)` / `formatBytes(n)` | 提示 / 复制 / 体积格式化 |

图标：`back` / `chevron` / `close` / `check` / `plus` / `search` / `file` / `folder` /
`download` / `upload` / `trash` / `info` / `refresh` / `copy` / `send` / `sparkles` /
`link` / `clock` / `more`。底层是 `AntiUI.icon(name, size)`，返回一个内联 SVG。

也可以只用 class 写 HTML：`.au-page` / `.au-card` / `.au-btn`（配 `.au-btn--primary`）/
`.au-list` / `.au-row` / `.au-field` / `.au-input` / `.au-seg` / `.au-chip` / `.au-empty` / `.au-spinner`。
颜色变量是 `--antisit-accent` / `--antisit-bg` / `--antisit-card` / `--antisit-border` /
`--antisit-text-muted` / `--antisit-danger`，深浅色切换由宿主负责。

### 主题与夜间模式

拓展页和原生界面**共用同一套色板**，不是近似色：宿主色板的每个令牌都会以 `--antisit-*`
注入页面，AntiUI 直接消费它们。夜间模式切换时宿主会同时改 `html.dark`、`color-scheme`
和全部变量，AntiUI 组件即时换色，不需要重画。

常用变量：

| CSS 变量 | 对应原生令牌 | 用途 |
|---|---|---|
| `--antisit-bg` | `SemColors.bg` | 页面底色 |
| `--antisit-card` / `--antisit-card-solid` | `card` / 合成实底 | 玻璃卡面 / 需要实底的卡内控件 |
| `--antisit-card-elevated` | `cardElevated` | 分栏、分段控件轨道 |
| `--antisit-menu-bg` | `menuBg` | 弹窗 / 底栏 / SnackBar 近实底 |
| `--antisit-border` / `--antisit-border-strong` | `border` / `borderStrong` | 描边 |
| `--antisit-input-fill` | `inputFill` | 输入框填充 |
| `--antisit-fg` / `--antisit-text-secondary` / `--antisit-text-muted` | 文字三级 | 文字 |
| `--antisit-accent` / `--antisit-accent-soft` / `--antisit-accent-strong` | 强调色 | 主按钮 / 选中态 |
| `--antisit-gold` / `--antisit-gold-soft` | 香槟金 | 主 CTA、警告、输入聚焦 |
| `--antisit-success` / `--antisit-danger` | 语义色 | 成功 / 危险 |
| `--antisit-on-accent` | `isDark ? bg : white` | 强调色上的文字 / 图标 |
| `--antisit-overlay` | `overlay` | 弹层遮罩 |
| `--antisit-shadow` | `shadow` | 卡片 / 弹层投影色 |
| `--antisit-thumb` | `thumb` | 分段滑块的滑块面 |
| `--antisit-radius-card` / `control` / `button` / `dialog` / `sheet` / `pill` | 16 / 12 / 16 / 24 / 24 / 999 | 圆角 |
| `--antisit-wells` | 主题光斑 | 玻璃主题的场景光斑（CSS 渐变） |
| `--antisit-theme-id` | 主题 id | 需要按主题做特调时用（如 `theme.glass`） |

需要 JS 里读主题（比如画 canvas、生成图表）时用 `ctx.ui.theme` / `ctx.ui.onThemeChange`：

```js
function render(theme) {
  // theme.isDark / theme.bg / theme.card / theme.menuBg / theme.wells …
}
render(ctx.ui.theme);
const off = ctx.ui.onThemeChange(render);
ctx.effect(() => off); // 页面关闭时取消订阅
```

`theme.wells` 是场景光斑数组（`{x, y, radius, color}`，`x/y` 为 -1..1 的对齐坐标）；
非玻璃主题（墨白 / 竹青）返回空数组，页面就是纯色底。宿主已经把光斑画在页面背景上，
只有在 canvas / 全屏图层里自己画背景时才需要用它。

### AI 调用

`ctx.ai` 已经可用，三种写法按需要选：

```js
// 一问一答：最省事，适合总结 / 改写 / 分类
const text = await ctx.ai.chat('把下面这段课表说明压缩成三行：\n' + raw, {
  system: '你是一个简洁的助手',
  maxTokens: 512,
});

// 多轮 + function calling：自己实现 Agent 循环时用
const reply = await ctx.ai.chatTools({
  messages: [{ role: 'user', content: '帮我看下这两门课冲突吗' }],
  tools: [{
    name: 'course_info',
    description: '按课程名查时间地点',
    parameters: { type: 'object', properties: { name: { type: 'string' } } },
  }],
});
// reply = { text, reasoning, toolCalls, usedTools, finishReason }

// 流式：增量从 antiSIT.on('ai.stream') 推下来，返回值仍是完整回复
const streamId = 's' + Date.now();
antiSIT.on('ai.stream', (e) => {
  if (e.streamId !== streamId) return;
  if (e.kind === 'text') appendText(e.delta);
});
const full = await ctx.ai.chatToolsStream({
  streamId,
  messages: [{ role: 'user', content: '写一句校园卡余额提醒' }],
});
```

需要 `ai` 权限（市场拓展），Key / 模型都在 App 侧，网页拿不到；没配好 AI 或没声明权限
会直接 reject，不会静默返回空串。

**通知**：`ctx.notify` 走 App 自己的本地通知渠道（`ext_notify`），不依赖「上课提醒」插件；
`cancelAll()` 只撤当前拓展排过的通知，不会动课表提醒。没授权「精确闹钟」的机型上定时通知
可能晚几分钟，但不会被丢掉。

`ctx.notify.popup(...)` / `ctx.notify.show({popup: true})` / `ctx.notify.schedule({..., popup: true})`
走单独的 `ext_popup` 高优先级渠道，会在屏幕上弹横幅（部分机型还要用户允许「悬浮通知」）。
首次使用会弹一次运行时确认；插件也可以先用 `ctx.permissions.request({name: 'notification.popup'})`
显式申请。需要 `notification` 权限。

**前台 / 后台是两条路**，插件不用自己判断：

* **App 在前台**：Android 会压掉应用自己发的横幅通知（只进通知栏、屏幕上不弹），
  所以这时改为在 App 内顶部弹一条横幅（同一条 `key` 覆盖，最多同时 3 条，6 秒自动收起，
  点一下也能收）。系统通知照旧发一条**静音的**留在通知栏，用户回头还能翻到。
* **退到后台 / App 没开**：只有系统通知。`ctx.notify.schedule` 排的定时提醒由系统闹钟
  在进程外拉起，本来就不依赖页面活着；如果那一刻 App 恰好开着，前台巡检会在几秒内
  把这条通知补成页内横幅，所以「开着 App 到点却什么都没看到」不会再出现。

这条兜底由内核负责，插件只要照常 `ctx.notify.show / schedule` 就行，不需要额外做什么。

### 权限管理

拓展菜单 →「权限」：上半部分是 `ext.json` 里**安装时声明**的权限（只读），
下半部分是**运行时授权**，逐项开关：

* 关闭后，插件下次用到这项能力会重新询问或直接拒绝；
* 弹窗通知关闭后立即不再弹横幅；
* 「全部重置」会清掉记录，下次使用重新询问；
* `notification.popup` / `clipboard.read` / `background.keepalive` 会在插件声明了对应静态权限时预先列出来，即使还没申请过。

> **问不到用户 ≠ 用户拒绝**：授权框只在 App 在前台、且有可用的页面时才弹。
> 后台定时器触发、页面刚好关掉这些时刻是**问不到**的，此时内核只拒绝这一次调用，
> **不记录**成「已拒绝」，下次真正能问的时候还会再问一次。
> 升级到这一版时，旧版因同样原因留下的「已拒绝」记录会被自动清掉——如果你之前
> 明明没点过拒绝却显示「已拒绝」，升级后重启 App 就会恢复成「未申请」。

`ctx.ui.push` / `ctx.notify` 是 **1.34.0** 起的新接口；`ctx.files` 与 AntiUI 是
**1.40.2** 起的新接口（主题 / 夜间模式实时同步是 **1.40.3** 起）。`ctx.scan` /
`ctx.timetable` / `ctx.couple` / `ctx.ui.qr` / `ctx.app.openExternal` /
`openMiniProgram` 是 **1.48.3** 起的新接口；`ctx.camera` 是 **1.48.6** 起的新接口，其中取景页串流 `stream` / `camera.frame` 事件与 `camera.setGuide` 是 **1.48.6-dev.9** 起的新接口。
要发到市场的拓展请把 `ext.json` 的 `minAppVersion` 设为
用到的最高版本，旧版 App 会提示升级而不是运行到一半报「未知接口」。

## 权限

市场装的拓展要在 `ext.json` 里声明敏感接口，安装弹窗会翻成人话列给用户：

| 权限 | 说明 |
|---|---|
| `storage` | 在本机保存数据（记设置、记历史）；不声明就调用 `ctx.storage` → Promise reject |
| `network` | 运行时联网。**市场装的拓展默认禁网**（CSP `connect-src 'none'`），声明后才放开 `https:` |
| `campus_net` | 访问校内**明文 http** 站点（`net.campus`）：实验系统、报告系统这类只有 `http://10.x` / `http://210.x` 的内网地址 |
| `ai` | 调用 AI（`ctx.ai.*`，走用户的模型与 Key，可能产生费用）；不声明就拒 |
| `notification` | 给你发通知（即时 / 定时，App 没开也能收到）；不声明就调用 `ctx.notify.*` → Promise reject |
| `secrets` | 在本机保存 Cookie / Token 这类登录凭据（系统加密存储，按拓展隔离）；不声明就调用 `ctx.secrets.*` → Promise reject |
| `clipboard` | 读写剪贴板；读取时会在首次 / 未记住时再弹一次确认 |
| `files` | 通过系统文件选择器读写文件，或接收用户点选交给此拓展的文件；不提供路径 |
| `login` | 打开可见登录页并读取拓展声明域名的 Cookie；打开前会再弹一次确认 |
| `background` | 在后台保持运行（前台服务 + 常驻通知）；开启前会再弹一次确认 |
| `voice` | 语音输入（`ctx.voice.*`）：用户点麦克风时申请录音权限，识别结果只回填输入框，录音不落盘 |
| `camera` | 调用摄像头：扫码（`ctx.scan.open`，识到的码值交给拓展）或拍照（`ctx.camera.capture`，压缩后的照片交给拓展） |
| `timetable` | 本机课表与日程（含地点、教师和备注） |
| `ecard_bills` | 校园卡消费和充值明细，首次使用另行确认 |
| `campus_electricity`、`campus_activities`、`campus_score`、`campus_exams`、`campus_grades`、`campus_academic`、`campus_courses`、`campus_evaluation` | 各自独立声明、独立授权，详见[查询清单](phone-mcp.md#查询清单) |
| `couple` | 情侣课表配对（`ctx.couple.*`）：在同一 Wi-Fi / 热点下把你的课表直接传给对方，不经过服务器 |
| `open` | 跳转到外部应用 / 微信小程序 / 浏览器（`ctx.app.openExternal` / `openMiniProgram`） |

市场包和受权限门管理的导入包按清单校验。手动添加的网址保留原有接口规则。
新增的账单及工具查询对所有来源均要求声明权限并经原生授权。课表权限不含成绩，
成绩需要单独声明 `campus_grades`。查询不提供学号字段、校园凭据或支付码。

没声明的调用不会「少一半功能」而是**整次 reject**：网页侧收到的是
`Invalid argument(s): 这条拓展没有声明「在后台保持运行…」权限（background），接口已拒`，
插件要自己 `catch` 掉并提示，否则用户只会看到一句看不懂的英文。打包前用
`dart run tool/market_tool.dart check` 自检能提前撞上这一类；拓展工坊里保存草稿时
「自检」也会查同一张表（`ctx.storage / secrets / notify / clipboard / login / background / ai / scan / timetable / couple`，以及 `ctx.app.openExternal` / `openMiniProgram` 的 `open` 权限）。

### 凭据与原生 HTTPS 代理

学校系统的接口通常要带登录态，而网页直接 `fetch` 既受 CORS 限制、也不能设置 `Cookie` 头。
所以给拓展两个通用接口，App 本身**不认识任何学校**：

| 方法 | 参数 | 返回 |
|---|---|---|
| `secrets.get` | `{key}` | 本拓展的加密凭据字符串；没有则 null |
| `secrets.set` | `{key, value}` | true；值走 Android Keystore / iOS Keychain |
| `secrets.remove` | `{key}` | true |
| `net.request` | `{method?, url, headers?, body?, bodyBase64?}` | `{status, url, headers, setCookies, text, truncated, bytes}` |

`net.request` 的约束：

* 只允许 **https**，拒绝 `localhost` / `内网 / 链路本地 / 保留地址`（每次重定向都会重新校验）；
* `Host` / `Content-Length` / `Connection` 这类头由底层接管，传了会被忽略；
* 响应最多 2 MB、超时 30 秒；
* `setCookies` 是这一路重定向里所有 `Set-Cookie` 原文的数组，方便拓展自己维护 Cookie 罐子；
* **逐域授权**：每个新域名（含重定向）第一次访问会弹窗，文案由 App 生成；
  允许 / 拒绝会按「拓展 + 域名」记住，可在拓展菜单「运行时授权」里全部撤销；
* 需要 `network` 权限；`secrets.*` 需要 `secrets` 权限；`clipboard.*` 需要 `clipboard` 权限。

### 语音输入

`ctx.voice` 把系统的语音识别接到拓展页，适合「按一下说话、填进输入框」这类场景
（如拓展工坊的输入框）。**不接任何云转写**：录音与识别都在系统的
`SpeechRecognizer` 里完成，App 不保存音频、也不上传。

| 方法 | 说明 |
|---|---|
| `available()` | 设备上有没有可用的识别服务（桌面 / 模拟器上通常是 false，页面据此隐藏麦克风） |
| `start()` | 开始一轮；返回 true 表示已开始。**结果不是返回值**，走 `antiSIT.on('voice.result', ({text, isFinal}) => …)` |
| `stop()` | 结束这一轮（系统会把已识别的内容按 final 回传） |
| `cancel()` | 放弃这一轮，丢掉已识别的内容 |

要点：

* 结果**分段回来**：`isFinal: false` 是实时增量，`isFinal: true` 是这一轮的定稿；
  页面应该用增量做实时预览、用 final 定稿，别把每段增量都追加一遍。
* 同一时刻只有一个页面在录音（麦克风是独占的）。别处点了麦克风会先取消前一个。
* 录音权限 `RECORD_AUDIO` 在第一次 `start()` 时向系统申请；用户拒绝会收到
  `antiSIT.on('voice.error')`，需要自己提示去设置里打开。
* 系统识别器通常限制单轮 1 分钟左右，不适合长段口述——长内容请用文件 / 粘贴。

`net.campus` 是给**校内明文站点**单开的通道（需求来自大物实验报告系统这类只有
`http://210.35.x.x:8003` 且没有证书的系统）：

```js
const res = await ctx.net.campus({
  method: 'POST',
  url: 'http://210.35.98.35:8003/Login/RemoteUserLogin',
  headers: { 'Content-Type': 'application/x-www-form-urlencoded;charset=utf-8' },
  body: 'userId=...&userPass=...',
});
```

* 只允许 `http`（校内站点没有证书），目标可以是内网地址，但**本机 / 回环 / 链路本地 /
  CGNAT 仍然拒绝**，避免把手机当跳板；
* 不跟随重定向：一次请求一次响应，302 交给拓展自己判断（登录态失效常见于 302 到登录页）；
* 头过滤、2 MB 上限、30 秒超时与 `net.request` 相同；代理只由 App 按自己管理的校园隧道注入，拓展传 `proxy` 参数会被拒绝；
* 和 `net.request` 一样逐域授权：每个新域名第一次访问会弹窗。

### 剪贴板

`ctx.clipboard.read()` 读文本，`ctx.clipboard.write(text)` 写文本。读取属于敏感动作：
第一次（或用户还没记住选择时）会弹「读取剪贴板」确认框，拒绝后本次调用 reject。

### 文件读写

拓展不能按任意路径读写本机文件；要碰文件，只能通过系统选择器让用户明确选：

```js
// 选文件：accept 支持扩展名（'.csv' / 'csv'）和 MIME（'text/csv' / 'image/*'）
const { files } = await ctx.files.pick({
  accept: ['text/csv', '.json'],
  multiple: false,
  encoding: 'text',        // 缺省 text；图片 / 压缩包这类用 'base64'
});
// files = [{ name, size, mime, text }] 或 [{ name, size, mime, base64 }]
// 用户取消时 files 为空数组

// 存文件：系统「保存到」里选位置，取消返回 false
await ctx.files.save({
  name: '成绩导出.csv',
  mime: 'text/csv',
  text: csv,
});

// 二进制
await ctx.files.save({ name: '图表.png', base64: pngBase64, mime: 'image/png' });
```

约束：

* 需要 `files` 权限（市场拓展）；用户自己加的拓展不受静态权限门限制；
* 单文件 ≤ 8 MB，一次最多 10 个、合计 ≤ 16 MB，超了直接报错，不截断；
* 只返回文件内容，不返回路径；保存也只能写用户选中的那一个位置；
* Android 走 `ACTION_CREATE_DOCUMENT` / 系统文件选择器，不需要存储权限；
* 拓展页里的 `<a download href="blob:...">` / `data:...` 会自动转成
  `files.save`（需声明 `files` 权限）；http(s) 下载由 App 的 DownloadManager 接管（见下）。

### 网页里的上传与下载

「拓展」里打开的**网址型**页面也会做浏览器该做的事：

* `<input type="file">` 点开时弹出系统文件选择器，选完把文件交给网页（Android）；
* 点击下载链接（`Content-Disposition: attachment`、直链文件等）交给系统
  DownloadManager：通知栏有进度，下载完可以直接点开；会带上 WebView 的 Cookie
  和 User-Agent，登录后才能下载的链接也能用；
* `blob:` / `data:` 生成的下载在网址型页面里暂时不接管，需要这类能力的拓展
  请用 Cordis 形态并调用 `ctx.files.save`。

网页上传 / 下载接管目前只在 **Android** 生效（iOS 的 WebView 没有开放文件选择回调）；
`ctx.files` 这两条接口本身在 Android / iOS 都能用，保存文件在 iOS 上暂不支持。

### 通用登录页

`ctx.login.open({url, cookieUrls})` 打开一个**可见的** WebView 登录页（只允许 https），
完成后返回拓展声明的那些域名的 Cookie：

```js
const { cookieHeader } = await ctx.login.open({
  url: 'https://passport2.example.com/login',
  cookieUrls: [
    'https://example.com',
    'https://passport2.example.com',
    'https://api.example.com',
  ],
  successCookie: '_uid',            // 可选：检测到这个 Cookie 就自动完成
  successUrlPrefix: 'https://example.com/', // 可选：离开登录页后自动完成
});
```

* `cookieUrls` 必须与登录地址**同站**（最后两段域名一致），否则直接拒绝；
* 进入登录页前会弹一次授权框，页面底部始终显示当前域名；
* App 只读用户声明的域名的 Cookie，不保存账号密码；
* 没有命中成功条件时，用户点右上角「完成」手动结束。

### 后台保活

`ctx.background.keepAlive({enabled: true, title, text})` 会启动一个**前台服务**并显示
常驻通知，让插件页在退到后台后继续跑自己的定时器；`enabled: false` 停止。

* 它**不执行隐藏页面**：插件页本身仍在 WebView 里，刷新频率由插件自己的定时器决定；
* 只有用户「退到后台」且没有关掉拓展页时继续；关掉拓展页 / 点通知回 App 后可停止；
* 开启前会弹一次授权框，可在拓展菜单「运行时授权」里撤销；
* 仅 Android。
* 这是**前台**能力：页面打开时才能发请求。App 不提供"插件在后台自己跑"的轮询；
  到点提醒请用 `ctx.notify.schedule`（本地通知，App 没开也能弹）。

### 无页面自动刷新（autoRefresh）

`ext.json` 声明 `"autoRefresh": true`，并且声明了 `background` 与 `notification` 权限的 Cordis
拓展，宿主会在**打开 App、回到前台**时用隐藏 WebView 静默执行一次 `apply()`（前台常驻期间
每 30 分钟补一轮；同一拓展最小间隔 10 分钟；可见拓展页开着时跳过）。

* 隐藏页里 `ctx.ui.headless === true`：toast / `ctx.ui.push` 不显示，运行时授权框不弹且不写入
  拒绝记录（只认已授权限，未授权调用直接拒绝）；`ctx.background.keepAlive` 不启动前台服务；
  需要界面的外部动作（登录页、扫码、拍照、剪贴板、打开外部应用等）一律拒绝；
* 每轮 `apply()` 完成后（`autoRefresh.ready`）宿主销毁隐藏页；失败时保留原通知排期；
* 首次登录、域名授权、开启「弹窗通知」仍需用户打开拓展页完成；App 进程未启动 / 被杀时
  不会联网轮询，到点提醒仍由 `ctx.notify.schedule` 排好的系统闹钟负责。

### 拍照

`ctx.camera.capture()` 给「把纸上的东西变成扫描件」这类需求一个原生快门：拉起系统相机
拍一张，**在原生侧就降采样压成 JPEG** 再交给拓展，所以拿到的直接是能画进 canvas 的尺寸：

```js
const shot = await ctx.camera.capture({ maxSide: 2000, quality: 85 });
if (!shot) return;                       // 用户取消，不是错误
const img = new Image();
img.src = 'data:' + shot.mime + ';base64,' + shot.base64;
await img.decode();
// img.naturalWidth / naturalHeight ≈ shot.width / shot.height
```

* 只有 **Android** 有原生快门（iOS 请走 `ctx.files.pick({accept: ['image/*'], encoding: 'base64'})` 从相册取图）；
* 照片**不落盘、不进相册**：临时文件在应用缓存目录，回传后立即删除；
* 清单里声明了 CAMERA 的机器上，Android 要求调用相机前自己持有该权限，所以第一次会弹系统授权；
  拒绝后调用会 reject（文案已经是「没有相机权限：请在系统设置里允许 AntiSIT 使用相机」）；
* 参数容错：`maxSide` 夹在 640–4096、`quality` 夹在 40–100，给字符串也不算错；
* 一次只能拍一张（相机是独占的），同时调第二次会 reject `busy`。

要「取景时就看见取景框」，用 `ctx.camera.scan()`：App 自己画一路 Camera2 预览（跟手机方向转、
点按对焦），叠一个**四角可自由拖动**的框（框内拖动整体平移、双击复位成 A4），拍完把框的
位置一起带回来：

```js
const shot = await ctx.camera.scan({ maxSide: 2000, quality: 92 });
if (!shot) return;
// shot.quad = [[x,y]×4]，TL/TR/BR/BL，归一化 0..1（新宿主才有）
// shot.frame = { x, y, w, h }：quad 的外接矩形（旧宿主只有它）
const prior = Array.isArray(shot.quad) && shot.quad.length === 4
  ? shot.quad
  : shot.frame ? rectToQuad(shot.frame) : null;   // 只当先验：后面再用边缘检测精修
```

* 相机内核（Camera2）用不起来时会自动回落到系统相机，这时只有 `capture()` 那套字段、`quad` 与
  `frame` 都没有——调用方要能接受「这次没有先验」；
* 预览与照片同比例（4:3 一档），`quad` / `frame` 的归一化坐标在两者之间一一对应；
* 初始形状默认 A4（`guide` 只影响初值）；框拖成什么四边形就回传什么四边形，所以「用取景框」
  这类操作把 `quad` 原样当先验再传一遍即可。

市场拓展 **「扫描件」**（`sit.doc-scan`）就是这套接口的完整示例：拍照 / 相册取图 →
自动识别纸张四角并做透视校正 → 去阴影 / 去彩色笔迹 / 去彩色水印 → 多页导出为 JPG 或 PDF
（源码在 `AntiSIT-market/ext/sit.doc-scan/`，纯 JS，不联网）。

## 跳转外部应用与微信小程序

拓展页不是浏览器，普通 `<a href="https://…">` 或 `location.href` 不会离开 App。要跳出去，
用这两个接口（都需要 `open` 权限）：

```js
// 系统浏览器 / 已安装应用（https、http 或应用自己的 scheme）
await ctx.app.openExternal('https://example.com/path');
await ctx.app.openExternal('alipays://platformapi/startapp?appId=xxx');
await ctx.app.openExternal('weixin://');

// 微信小程序：直接给完整 URL Scheme（服务端生成的加密 scheme 也可以）
await ctx.app.openMiniProgram({ scheme: 'weixin://dl/business/?t=xxxx' });

// 或者：本地拼「明文 URL Scheme」
await ctx.app.openMiniProgram({
  appid: 'wx1234567890abcdef',
  path: 'pages/index/index',
  query: 'from=antisit',
  envVersion: 'release', // release / trial / develop，缺省 release
  urlLink: 'https://wxaurl.cn/xxxx', // 可选兜底
});
```

* `openExternal` 只放行 `http` / `https` 与应用 scheme；`file:` / `content:` /
  `javascript:` / `data:` / `blob:` / `about:` / `chrome:` / `intent:` / `ws:` /
  `wss:` / `ftp:` 一律拒绝（`intent:` 能带 extras 启动任意组件，等于绕开「只跳链接」）。
* `openMiniProgram` 只接受 `weixin://dl/business/…`。用 `appid + path` 拼明文 scheme 时，
  需要小程序管理员在「MP 平台 → 账号设置 → 基本设置 → 隐私与安全 → 明文 Scheme 拉起此小程序」
  里打开开关；`appid` 是 `wx` 开头 + 16 位字母数字，`path` 不要前导 `/`，`query` ≤ 512 字符。
* 微信官方说明：**iOS 可以直接识别 URL Scheme，Android 不一定**。scheme 拉不起来时，
  如果传了 `urlLink`（`https://wxaurl.cn/…`），会改用系统浏览器打开它，由微信落地页完成跳转；
  两者都失败会 reject，拓展要自己提示「确认已安装微信」。
* 跳出去之后由系统 / 微信接管；App 不再知道用户点了什么，也拿不到返回结果。
* 市场拓展请把 `minAppVersion` 设为 `1.48.3` 或更高。
* **网址型页面里网页自己发起的应用 scheme 也会交给系统**：付费网站收银台点「支付宝支付 /
  微信支付」时，`alipays://` / `weixin://wap/pay` 会拉起对应 App（同一个页面里每种支付 scheme
  第一次跳转弹一次确认，避免网页静默把支付页顶到前台）。Android 侧走原生 `antisit/app_launch`：
  `ACTION_VIEW + CATEGORY_BROWSABLE`（知道包名就指定），`intent://…#Intent;scheme=alipays;end`
  用 `Intent.parseUri` 解析，失败再退 `S.browser_fallback_url`。收银台的几种写法都兜住：主框架
  跳转、`window.open(…)`、隐藏 iframe 赋 `src`，以及 iframe 里跳失败后从
  `ERR_UNKNOWN_URL_SCHEME` 捡回来的那一跳。`file:` / `content:` / `chrome:` 与 `ws:` / `wss:` /
  `ftp:` 仍拦下不打开。内联 html 拓展页不受影响——那里的应用 scheme 一律拦下，要跳请显式调
  `ctx.app.openExternal`。

## 校园查询

拓展和手机端 MCP 使用同一套[工具名、参数与返回字段](phone-mcp.md#查询清单)。拓展在 App 内直接调用，无需开启电脑连接。例子所需的清单片段为 `"permissions": ["timetable", "ecard_bills", "campus_exams"]`。

```js
const tools = await ctx.campus.list()
// 每项包含 name、description、permission 和 inputSchema。这里只列出已声明且插件启用的查询。
if (tools.some(t => t.name === 'get_exams')) {
  const { exams } = await ctx.campus.call('get_exams')
}
const { effectiveCourses, events } = await ctx.timetable.get({ date: '2026-09-07' })
const { entries, expenseTotal, hasMore } = await ctx.ecard.bills({ page: 1 })
// 同一权限和结果
const bills = await ctx.campus.call('get_ecard_bills', { page: 1 })
```

原生桥接对应 `campus.list`、`campus.call({name, arguments})`、`ecard.bills` 和 `timetable.get`。
工具名不会映射到任意宿主方法。课表沿用原有授权规则，其余范围在首次读取时弹出原生确认框，
决定按拓展和范围保存，可在拓展菜单的「权限」里调整。后台自动刷新不能读取新增范围。
停用对应插件、拒绝授权、参数无效或取数失败会 reject。工坊自检能识别直接写在
`ctx.campus.call` 中的字面量工具名，动态工具名在运行时校验。

## 课表接口与情侣课表

声明 `timetable` 权限后，`ctx.timetable.get()` 返回当前学期的一份**只读快照**（不含成绩、
学籍与校园凭据）：

```js
const tt = await ctx.timetable.get();
// {
//   semester: { key, name, startDate, weekCount, week },   // week 从 1 起，0 = 不在学期内
//   semesters: [{ key, name, startDate, weekCount }],
//   slots: { starts: ['08:20', …], ends: ['09:05', …] },   // 11 节
//   courses: [{ name, place, teachers, day, slotStart, slotEnd,
//               weekType, weekStart, weekEnd }],            // day 0 = 周一
//   effectiveCourses: [{ name, date, startMin, endMin, adjusted, ... }],
//   events: [{ name, date, day, start, end, place, repeat, … }],
//   today: 'YYYY-MM-DD',
//   updatedAt: 1700000000000,
// }
```

课程已经按单双周展开成 `weekStart` / `weekEnd` 段（与课表页、桌面卡片同一算法），拓展不用
理解教务原始周数据。`slotStart` / `slotEnd` 是 11 节里的下标（0 起，含两端）。
传 `date` 时省去全学期的 `courses`，仅返回当天实际课次和日程。起止分钟数从本地零点算起。

情侣课表的配对接口（`couple` 权限，**同一 Wi-Fi / 热点下设备直连**）：

```js
const me = await ctx.couple.invite();
// { code: 'K7M2QP', expires_at, expires_in: 600,
//   deep_link: 'antisit-couple://pair?code=K7M2QP&hosts=192.168.1.5%3A45678' }

// 把 deep_link 画成二维码给 TA 扫
const { svg } = await ctx.ui.qr(me.deep_link);
box.innerHTML = svg;

// TA 那边：扫码（原生相机，直接带主机地址）或手输 6 位码（UDP 广播找主机）
const scanned = await ctx.scan.open();
const status = await ctx.couple.join(scanned.text); // 也接受纯 6 位码

// 配对后：上传自己的课表快照，再读对方上传的那份
await ctx.couple.sync();
const st = await ctx.couple.status();
// { paired, partner: { nickname }, pairedAt, invite,
//   partner_timetable: { updated_at, data: <与 timetable.get 同结构> },
//   transport: 'lan' }

await ctx.couple.leave(); // 解除配对，并尽力通知对方清掉共享快照
```

* **完全设备直连，不经过服务器**：发起方在局域网里开一个临时 HTTP 服务 + UDP 发现口，
  另一方扫码 / 手输配对码后直接 POST 课表快照。没有账号要求，直连模式也能用。
* 两台手机必须**连同一个 Wi-Fi / 热点**；如果路由器开了「设备隔离 / AP 隔离」，设备之间
  连不通，只能用二维码（二维码里带候选 IP，仍然需要网络互通）。移动数据下不可用。
* 配对码在本地生成，6 位大写字母 / 数字（去掉 0/O/1/I），10 分钟有效；
  重复点「生成」返回同一个码。手输码时 App 会向局域网广播查找；扫码则直接用码里的
  候选地址，不依赖广播。
* 只传**课表快照**（课程名 / 时间 / 地点 / 老师），不碰成绩、学籍、校园凭据。配对记录和
  对方课表只存在本机；解除配对会清本机记录，并尽力通知对方。
* 生命周期：局域网服务只在拓展页打开时运行；关页后已配对的数据仍在，但不会再实时互推。
* `ctx.scan.open()` 打开的是 App 原生扫一扫页（相机取景 + 相册识码），识到第一枚码就关页返回
  原文；用户取消返回 `null`。需要 `camera` 权限。
* 市场拓展 **「情侣课表」**（`sit.couple-timetable`）就是这套接口的完整示例：配对页、
  二维码 / 6 位码两种配对、周切换、我 / TA / 合并三视图与共同空闲时间。

## 插件市场

「拓展」页顶部两个标签：**我的** 与 **市场**。市场目录由维护者签名，App 验签通过才显示；
每个 zip 还带 sha256，对不上就不解压。

**本版本起，市场里的 `type: "bundle"` 条目必须带 `"runtime": "cordis"`**，
并且 zip 里必须是 `ext.json` + `main.js`。旧目录（没有 `runtime`）的 bundle 条目
会提示「还是旧版网页格式，请等作者升级后再装」，不会再执行旧 html。
`type: "web"` 的网址型条目不受影响，仍然只是打开一个网址。

**`type: "theme"`** 与拓展同源（同一份签名目录、同一套第三方源与镜像）：条目带
`theme: "themes/<id>/<version>.json"`、`sha256`、`size`，不带 `zip` / `runtime` /
`permissions`。安装时下载主题 JSON、校验哈希与 id、解析配色后加入注册表并立即应用；
市场卡片支持安装 / 更新 / 应用 / 卸载，装好的主题也出现在「外观」里、可长按删除。
分类固定「主题」。旧版 App 会跳过不认识的 `theme` 条目，不影响目录验签与其它条目。

作者发布主题：先到「我的 → 外观 → 导入主题」粘贴一份自定义主题 JSON，再到「插件市场」
点「发布主题」，填名称 / id / 版本 / 简介 / 作者（可空，默认仓库所有者）/ 图标，走与
发布拓展相同的 GitHub / Gitee 仓库 + 本机 Ed25519 密钥流程；产物是
`themes/<id>/<version>.json`，目录里写入 `type: "theme"` 条目并重签。别人扫源二维码
（或填源地址）添加源后，就能在市场里看到并安装；以后改配色重新发布（升版本）会在
市场里提示更新。官方目录收录仍需向 `AntiSIT-market` 提 PR（工具 build / check 已支持
`themes/<id>/<version>.json`）。主题仍是纯配色 JSON（light / dark 七色，可带可选
`desc` / `author`），不含代码、背景图或场景光斑 `wells`。

### 只有校内网能打开的网页（融合门户这类）

手机上在外网是打不开 `portal.sit.edu.cn` 的（它解析到 172.24.x 的内网地址）。这种网址型
条目在**服务器模式**下会被自动挂到账号的校园隧道代理上再加载，出口与「SIT大物实验提醒」
同一个（`ApiClient.serverWebProxy()` → 容器里的 http 代理），直连模式则不挂代理。

判定方式是两条任一命中：清单里的 `permissions` 声明了 `campus_net`，或该网址的域名解析到
RFC1918 内网地址（10/8、172.16/12、192.168/16）。后者是为了让已经装着的旧条目也能生效
（市场清单是装的时候固化的，作者改清单需要用户先升级条目）。

隧道是按需建立的，所以打开前会先探测一次代理、探不到就顺手推一个轻量隧道请求，再按 2 秒一轮
最多等 6 秒；一直拿不到就按直连打开，并提示「只有校内网能打开，请先到我的 → 校园服务连接校园网」
（`lib/ext_open.dart`）。代理是进程级的，网页关掉时必须清掉——`WebViewPage.dispose` 会发
`setProxy(null)`，否则其它 WebView 也会继续走校园隧道。

投稿流程、目录格式与签名工具在独立仓库 `AntiSIT-market`；打包前用
`dart run tool/market_tool.dart check` 自检（会拦下 `localStorage` / `document.cookie`
与未声明 `network` 却引外链资源这类写法）。

## 拓展工坊（Agent）

「拓展工坊」是官方出的 Cordis 拓展（id `anticraft.workshop`），源码在本仓库
`extensions/anticraft.workshop/`，经官方目录签名后从市场安装（不在 App 包里），
清单里的 `minAppVersion` 是 `1.49.5-dev.7`：旧版 App 不认官方目录来源、会拒绝非内置包的
`workshop.*`，所以旧版会在市场看到「需更新 App」并被拦住下载。
旧版内置时的 id 是 `builtin.workshop`，升级后键值数据 / 授权 / 卡片排序与尺寸一次性搬到新 id。
内部是一个轻量版的
**DSH Agent 架构**：会话是 append-only 事件日志，模型请求从日志派生，而不是维护一份
随时可能和界面不同步的 `messages` 数组。

### 一次运行

1. `send` 把你说的话放进 inbox；空闲时开一个新 turn，运行中则排到下一步（steering）。
2. 每个 step 先拼 system prompt 和 runtime context（草稿 id / 权限 / 文件树 / 技能清单），
   再按日志派生消息，带工具 schema 请求模型。模型输出走**流式**：正文和推理过程
   边收边显示，思考过程默认折叠，点开可看全文。
3. 模型返回的 assistant message（含 reasoning）和每个 `tool/call` / `tool/result`
   都写进日志；连续的只读工具（`list_files` / `read_file` / `validate_extension`）可以并发，
   写入 / 删除 / 安装 / 预览形成独占屏障。工具卡片运行中自动展开，结束后收起，
   随时可以点开回看参数与结果。
4. 模型不再调工具就结束 turn；期间插的话会在下一步被 claim，不会丢。
5. 对话日志落在 `<草稿>/.workshop/sessions/<对话 id>.json`（旧版 `session.json` 仍可读，
   显示为默认对话）。**一个草稿可以有多段对话**，用切换面板切换、「⋯」里新建 / 删除；
   重新打开会恢复上次那段。上次崩溃留下的未闭合 turn、没有结果的 tool call 会自动补一条
   错误结果，保持请求历史合法。

### 模式

* **计划模式**：只读分析，不写文件、不安装。Agent 只拿到只读工具，最后给出一份
  可执行计划；关掉后可以直接让它按计划执行。
* **完全访问**：写入 / 删除 / 安装 / 安装技能不再逐次弹原生确认（开启时仍会确认一次）。
* 两者**互不冲突**：可以同时开启。计划模式下仍然没有写操作；完全访问只影响确认框，
  不影响计划模式的只读工具集。

### 界面

按 DSH Go 那套移动端 Agent 的排版：顶栏是「返回 / 标题（对话名 + 拓展）/ 发布 / 更多」，
下面两个下划线页签 **对话 / 文件**；消息区是扁平的 markdown 流（标题 / 列表 / 行内代码，
围栏代码块带语言标签与「复制」）；连续的几次工具调用收成一行「已执行 N 个操作」，
点开逐条看参数与结果；思考过程折叠成一行「深度思考」。底部是卡片式输入框，
里面放「计划 / 完全访问」开关与发送键，下面一行小字显示对话数、文件数或运行状态。

* 点左上角返回或标题：打开**切换面板**，上面是拓展、下面是当前拓展的对话，点一下切过去。
* 顶栏「发布」：连接 GitHub / Gitee 发布当前草稿。
* 右上角「⋯」：技能 / 预览拓展 / 安装拓展 / **连接 GitHub / Gitee 发布** / 新建对话 / 新建拓展 /
  重命名当前对话 / 重命名当前拓展 / 删除当前对话 / 删除当前拓展。
* 「文件」页签列出拓展里的文件，点开预览全文。

### 拓展与技能

* 「⋯」→「重命名当前拓展」只改 `ext.json` 的 name（已安装的卡片一起改名）；
  「重命名当前对话」只改会话文件里的标题，不影响聊天记录。
* 「⋯」→「删除当前拓展」可以删除**未安装**的拓展（已安装的会提示先去「拓展」页卸载）；
  删除会连同该拓展的全部对话记录一起清掉，删前弹原生确认。
* **技能**（skill）是可复用的指令文档，不是可执行代码：Agent 用 `install_skill` 把
  一段方法论存进全局技能库，之后用 `list_skills` / `read_skill` 按需读取；「⋯」→
  「技能」抽屉可以查看和删除已安装技能，也能**导入自己的 SKILL.md**：选文件或直接粘贴，
  名字 / 说明从 front matter 的 `name` / `description` 取（没有就退回 `# 标题` 与首段正文）。

### 模型、思考深度与语音

* 输入框上方那排胶囊里，「模型」显示当前模型的尾巴，「思考」显示思考档位
  （默认 / 不思考 / 浅 / 中 / 深）。两个都是**全局 AI 配置**的入口：换模型只改
  `model`，提供商与 Key 不动；档位按各家写法翻译（DeepSeek 走 `thinking.budget_tokens`，
  OpenAI 系走 `reasoning_effort`，认不出档位的提供商不下发字段）。
* 输入框右边的麦克风走系统语音识别（`ctx.voice`），结果直接接在输入框已有内容后面；
  录音中按钮变实心呼吸，再点一下停。设备没有可用识别服务时不显示这个按钮。

### 「/」调用工具与技能

输入框里打 `/` 会弹出候选面板：上面是**当前可用的工具**（受计划模式影响，只读模式下
只列只读工具），下面是**技能库**，两条都带一行说明；继续打字按名字 / 说明模糊过滤，
上下键移动、回车补进输入框、Esc 收起，点一下也能选。

* 选工具：补成「工具名 + 空格」，接着写参数再发送。工具名必须是当前可用的那个——
  计划模式下写工具不会出现在候选里。
* 选技能：补成一句「用 read_skill 读「技能名」并按它的说明做：」，后面接具体任务。
  技能是**指令文档**不是可执行命令，Agent 读到之后按里面的步骤做。

### 目标与计划

Agent 用 `set_goal` / `update_plan` 把「这条对话要做什么」「走到第几步」写进会话事件流，
聊天里渲染成**目标卡**（左侧强调线）与**计划卡**（勾选列表、进行中高亮、完成划线）。
两者都是会话级状态：刷新 / 重开对话时从事件流重建，不进上下文历史（每次提示词只带当前那一条）。

### MCP 服务器

[手机与电脑连接指南](phone-mcp.md)包含 USB、无线调试和电脑服务反向转发的配置步骤。

「⋯」→「MCP 服务器」里可以填地址（可选带 `Authorization` 头的值）、**粘贴配置**
（常见的 `mcpServers` JSON，stdio / command 那类自动跳过）、删掉即断开。只支持远程
**Streamable HTTP**（JSON-RPC 2.0）——stdio 在手机上等于把任意命令交给拓展，不做。
连上后列出每台服务器的工具与 schema，Agent 用 `mcp_list_tools` / `mcp_call` 使用；
请求头这类凭据只留在 App 侧，拓展页拿到的只有工具与结果。

### 工具

| 工具 | 说明 |
|---|---|
| `list_files` | 看草稿文件树 |
| `read_file` | 读文本文件，支持 `offset` / `limit`；返回内容和版本号 |
| `write_file` | 创建或整文件覆盖；已有文件必须先读过，写入带版本校验 |
| `edit_file` | 按字面量替换（默认要求唯一匹配），比整文件覆盖更安全 |
| `delete_file` | 删除文件；必须先读过 |
| `validate_extension` | 自检清单、入口、`localStorage`、未声明 `network` 却 `fetch` 等 |
| `preview_extension` | 用当前草稿打开 App 内预览 |
| `install_extension` | 复制到正式拓展目录；只有你明确要求时才调用 |
| `list_skills` / `read_skill` | 列出 / 读取技能库；read 支持按 id 或名称 |
| `install_skill` | 安装或更新一条技能（同名覆盖）；弹原生确认，完全访问时跳过 |
| `delete_skill` | 删除一条技能 |
| `set_goal` | 记下这条对话要达成的目标（空串清空）；用户能看到目标卡 |
| `update_plan` | 贴出有序步骤（pending / in_progress / completed，最多 12 步，每次传全量） |
| `mcp_list_tools` | 列出用户配的 MCP 服务器上有哪些工具 |
| `mcp_call` | 调一台 MCP 服务器上的工具（弹原生确认，完全访问时跳过） |

写入、删除、安装都会弹**原生确认**。读后写由 Dart 层按内容 sha256 校验：没读过、
或读完之后文件被别处改过，都会拒绝写入，Agent 必须重新读。草稿位置与文件限制不变：
`<应用文档目录>/ext-workshop/<id>/`，只能读写 `js/json/css/html/md/txt`，单文件 ≤ 256 KB。
`.workshop/` 是隐藏目录，不会出现在文件树、也不会被安装。

工坊自己也是一个 Cordis 拓展：它的 `workshop.*` 接口只对官方目录装的 `anticraft.workshop`
开放（`ExtensionItem.official`），别的拓展——包括第三方源 / 扫码顶着同一 id 的包——
即使知道方法名也会被拒；Agent 写的草稿也不能顶着已装官方拓展的 id 安装。

模型调用走用户在「AI 设置」里的提供商，优先用原生 function calling；提供商不支持 tools 时
自动退回「每次输出一个 JSON 工具调用」的文本协议，不需要用户改配置。

### 发布到 GitHub / Gitee

工坊顶栏「发布」或「⋯」→「连接 GitHub / Gitee 发布…」把当前草稿发成别人能装的拓展。

* 平台：GitHub / Gitee，填 Personal Access Token（只存系统加密存储）。
  GitHub 需要 `public_repo`（私有 / 更新用 `repo`）权限；Gitee 需要仓库 / projects 权限。
* 仓库：填 `所有者/仓库`，也可以粘贴仓库网址。仓库必须**公开**；不存在时 App
  会问你是否新建（GitHub 支持个人 / 组织，Gitee 只支持当前账号）。
* 分支可空（默认分支）。发布物：`ext/<id>/`（源码，方便别人查看或继续用 CLI）、
  `dist/<id>/<版本>.zip`、`market.json` 与 `market.json.sig`。
* 签名：App 首次发布时在本机生成 Ed25519 密钥，私钥只进 Keystore；目录里内嵌公钥，
  别人添加源时核对指纹。**清除 App 数据 / 换机会换密钥**，别人需要重新添加源。
* 同一仓库可以放多条拓展：发布时读取已有目录（先验签）并合并，不会覆盖别的条目。
* 结果页显示：
  * **直装二维码**：别人用「拓展 → 扫一扫」扫一下，点「下载拓展」即可安装；
  * **源二维码**：别人在「拓展 → 插件市场 → 插件源 → 扫一扫添加源」扫一下，App 拉目录、
    核对公钥指纹后添加源，可接收后续更新；
  * **源地址 + 公钥指纹**：也可以手动在「插件市场 → 插件源 → 添加第三方源」里填。

### 与 DSH 的差异

这套实现借用了 DSH 的 session / turn / step / inbox / tool registry / runtime context
结构，并补上了流式输出、思考折叠、多对话、技能库与计划 / 完全访问模式；仍然没有搬
subagent、compaction 和 provider 中间件。单轮最多 40 step，日志超过约 400 条事件会按
完整 turn 丢弃最旧的一段。「停止」会在当前模型请求返回后生效（WebView ↔ App 的 AI
通道没有取消令牌），不是 DSH 那种立刻 abort 网络请求。移动端 WebView 里这些取舍是为了
可控的包体和可解释的行为。

## 旧拓展迁移

* 旧 html 压缩包（`index.html` 三件套）不再执行，列表里标「旧版网页拓展（需迁移）」；
* 迁移方式：把页面逻辑改成 `main.js` 里的 Cordis 插件，`ext.json` 填好 id / 权限，
  重新打成 zip 导入；或者直接在拓展工坊里让 Agent 重写；
* 旧拓展的键值数据（`plugin.ext.data.<id>.*`）仍按 id 保留；迁移后 id 不变就能接着读。

## 安全边界

* 内联页是 opaque origin：`localStorage` / `sessionStorage` / `document.cookie` 会抛错，
  请用 `ctx.storage`；
* 市场包默认禁网；声明 `network` 才允许 `https:` 的 fetch / 图片 / 字体；
* 文件访问只经过系统选择器：拓展拿不到路径、不能扫描目录，也拿不到用户没选的文件；
* 不引外部脚本：审核过的代码就是手机上跑的那份；
* 拓展工坊的写文件 / 删除 / 安装全部经过 App 原生确认，模型不能静默改你的拓展；
  写已有文件必须先读，Dart 层再用 sha256 版本校验拦截「拿旧内容覆盖」；
* 工坊会话日志在草稿的隐藏目录 `.workshop/`，模型不能访问，也不会被安装进正式拓展；
* 课表是**只读**接口（`timetable`）：不能改课表，也拿不到成绩、学籍、校园凭据；
  配对（`couple`）只在本机与同一局域网内的对方之间直传课表快照，不经过服务器；解除配对会清本机快照；
* 跳转外部应用只传 URI 给系统，拓展拿不到包名 / 组件名，也不能用 `intent:` 带 extras 启动组件；
* 网页本身仍跑在 WebView 里，权限门防的是误用，不是完整沙箱。
