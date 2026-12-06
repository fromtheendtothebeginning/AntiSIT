import Code from "../components/Code.jsx";
import Icon from "../components/Icon.jsx";
import { SITE } from "../lib/site.js";

// 每章一个纯组件：只渲染文本 + Code；增删章节改这里与 lib/data.js。
export default function DocContent({ id }) {
  const map = {
    what: <What />,
    first: <First />,
    life: <Life />,
    ui: <UiKit />,
    theme: <ThemeKit />,
    nav: <Nav />,
    storage: <Storage />,
    net: <Net />,
    ai: <Ai />,
    notify: <Notify />,
    misc: <Misc />,
    perm: <Perm />,
    pack: <Pack />,
    market: <Market />,
    migrate: <Migrate />,
    safety: <Safety />,
    appdev: <AppDev />,
    api: <ApiSpec />
  };
  return map[id] || map.what;
}
/* ------------------------------------------------------------------ 复用件 */

const NL = "\n";
const lines = (arr) => arr.join(NL);

// 章节卡**不做入场动画**：切章节时内容必须立刻可见（历史 bug：切章后整块停在 opacity:0）。
function Chapter({ title, icon, kicker, children }) {
  return (
    <section className="doc-section">
      <div className="doc-card">
        <div className="doc-card-head">
          <span className="repo-icon" style={{ width: 32, height: 32, borderRadius: 11 }}>
            <Icon name={icon} size={16} />
          </span>
          <div>
            {kicker && <div className="doc-kicker">{kicker}</div>}
            <h2>{title}</h2>
          </div>
        </div>
        <div className="doc-prose">{children}</div>
      </div>
    </section>
  );
}

function Note({ kind = "tip", title, children }) {
  return (
    <div className={"doc-note " + kind}>
      <strong>{title}</strong>
      <div>{children}</div>
    </div>
  );
}

function KV({ k, children }) {
  return (
    <div className="kv">
      <div className="kv-k">{k}</div>
      <div className="kv-v">{children}</div>
    </div>
  );
}

/* ------------------------------------------------------------------ 代码样例 */

const CODE = {
  EXT_JSON: lines([
    "{",
    "  \"id\": \"sit.counter\",",
    "  \"name\": \"记一笔\",",
    "  \"desc\": \"演示用的最小拓展\",",
    "  \"version\": \"1.0.0\",",
    "  \"main\": \"main.js\",",
    "  \"permissions\": [\"storage\"]",
    "}",
  ]),
  EXT_JS: lines([
    "export default {",
    "  name: 'sit.counter',",
    "  inject: ['ui', 'storage'],",
    "",
    "  async apply(ctx) {",
    "    const count = (await ctx.storage.get('count')) ?? 0;",
    "",
    "    const page = AntiUI.page({",
    "      title: '记一笔',",
    "      subtitle: '每点一下加一，关掉再打开还在',",
    "      children: [",
    "        AntiUI.card({",
    "          title: '已经记了 ' + count + ' 次',",
    "          children: [AntiUI.button('记一笔', { variant: 'primary', block: true, onClick: bump })],",
    "        }),",
    "      ],",
    "    });",
    "    ctx.ui.root.appendChild(page);",
    "",
    "    async function bump() {",
    "      const next = ((await ctx.storage.get('count')) ?? 0) + 1;",
    "      await ctx.storage.set('count', next);",
    "      page.querySelector('.au-card-title').textContent = '已经记了 ' + next + ' 次';",
    "      ctx.ui.toast('已记 ' + next);",
    "    }",
    "  },",
    "};",
  ]),
  EFFECT: lines([
    "ctx.effect(() => {",
    "  const timer = setInterval(poll, 30000);      // 注册",
    "  return () => clearInterval(timer);            // 页面关闭 / 插件 reload 时自动执行",
    "});",
    "",
    "// 事件监听同理：addEventListener 之后一定要在 disposer 里 removeEventListener",
    "ctx.effect(() => {",
    "  const onClick = () => ctx.ui.toast('点击');",
    "  document.addEventListener('click', onClick);",
    "  return () => document.removeEventListener('click', onClick);",
    "});",
  ]),
  PUSH: lines([
    "// 根页先画好，再叠子页；push 之后不要再整块改 ctx.ui.root.innerHTML",
    "const detail = ctx.ui.push({",
    "  onPop: () => { /* 子页退出后收尾：停定时器、写回数据 */ }",
    "});",
    "detail.root.appendChild(AntiUI.page({ title: '详情', topbar: AntiUI.topbar({ title: '详情', onBack: () => detail.close() }) }));",
  ]),
  UIKIT: lines([
    "const page = AntiUI.page({",
    "  title: '我的文件',",
    "  subtitle: '只读取你在系统选择器里选中的文件',",
    "  children: [",
    "    AntiUI.button('选择文件', { variant: 'primary', block: true, onClick: pick }),",
    "    list,",
    "  ],",
    "});",
    "ctx.ui.root.appendChild(page);",
  ]),
  THEME: lines([
    "function render(theme) {",
    "  // theme.isDark / theme.bg / theme.card / theme.menuBg / theme.wells …",
    "  ctx.ui.root.style.background = theme.bg;",
    "}",
    "render(ctx.ui.theme);",
    "const off = ctx.ui.onThemeChange(render);",
    "ctx.effect(() => off);   // 页面关闭时取消订阅",
  ]),
  STORAGE: lines([
    "await ctx.storage.set('count', 3);",
    "const count = await ctx.storage.get('count');   // 没有则 null",
    "await ctx.storage.remove('count');",
    "",
    "// 凭据（Cookie / Token）走系统加密存储，需 secrets 权限",
    "await ctx.secrets.set('sid', sid);",
    "const sid = await ctx.secrets.get('sid');",
  ]),
  NET: lines([
    "// 普通 https：不受 CORS 限制，可带自定义头；需 network 权限",
    "const res = await ctx.net.request({",
    "  method: 'POST',",
    "  url: 'https://example.com/api/login',",
    "  headers: { 'Content-Type': 'application/json' },",
    "  body: JSON.stringify({ user, pass }),",
    "});",
    "// res = { status, url, headers, setCookies, text, truncated, bytes }",
    "",
    "// 校内明文 http（实验系统这类没有证书的站点）：需 campus_net 权限",
    "const res2 = await ctx.net.campus({",
    "  method: 'POST',",
    "  url: 'http://210.35.98.35:8003/Login/RemoteUserLogin',",
    "  body: 'userId=xxx&userPass=xxx',",
    "  proxy: 'http://anticraft.top:10004',   // 可选：服务器模式的校园隧道",
    "});",
  ]),
  AI: lines([
    "const text = await ctx.ai.chat('把这段课表说明压缩成三行：\\\\n' + raw, {",
    "  system: '你是一个简洁的助手',",
    "  maxTokens: 512,",
    "});",
    "",
    "const reply = await ctx.ai.chatTools({",
    "  messages: [{ role: 'user', content: '这两门课冲突吗' }],",
    "  tools: [{ name: 'course_info', description: '按课名查时间地点',",
    "            parameters: { type: 'object', properties: { name: { type: 'string' } } } }],",
    "});",
    "// reply = { text, reasoning, toolCalls, usedTools, finishReason }",
  ]),
  NOTIFY: lines([
    "ctx.notify.show({ title: '同步完成', body: '课表已更新' });",
    "ctx.notify.popup({ title: '下课提醒', body: '下一节课在二号楼' });   // 屏幕横幅",
    "ctx.notify.schedule({",
    "  key: 'pre-class',",
    "  title: '还有 15 分钟上课',",
    "  at: Date.now() + 15 * 60 * 1000,   // 毫秒时间戳或 ISO 8601，必须是未来",
    "  popup: true,",
    "});",
    "ctx.notify.cancel('pre-class');",
  ]),
  MISC: lines([
    "await ctx.clipboard.write(url);",
    "const text = await ctx.clipboard.read();            // 需 clipboard 权限并弹窗确认",
    "",
    "const { files } = await ctx.files.pick({ accept: ['text/csv', '.json'], multiple: true });",
    "await ctx.files.save({ name: '导出.csv', mime: 'text/csv', text: csv });",
    "",
    "const { cookieHeader } = await ctx.login.open({",
    "  url: 'https://jwxt.sit.edu.cn',",
    "  cookieUrls: ['https://jwxt.sit.edu.cn'],",
    "  successUrlPrefix: 'https://jwxt.sit.edu.cn/framework',",
    "});",
    "",
    "await ctx.background.keepAlive({ enabled: true, title: '同步中', text: '正在拉取课表' });",
  ]),
  PERM: lines([
    "// ext.json 里声明的静态权限（安装时展示给用户）",
    "\"permissions\": [\"storage\", \"network\", \"notification\"]",
    "",
    "// 运行时授权：显式申请 / 查询",
    "await ctx.permissions.request({ name: 'notification.popup' });",
    "const { granted } = await ctx.permissions.status({ name: 'net.host', host: 'example.com' });",
  ]),
  PACK: lines([
    "# 打包：zip 根目录放 ext.json + main.js（可选 style.css）",
    "zip -r sit.counter.zip ext.json main.js",
    "",
    "# 自检（拦下 localStorage / document.cookie / 未声明 network 却引外链等写法）",
    "dart run tool/market_tool.dart check",
  ]),
  APPDEV: lines([
    "// packages/plugin_*/lib/xxx_plugin.dart",
    "class MyPlugin extends FeaturePlugin {",
    "  @override",
    "  String get id => 'my';",
    "  @override",
    "  String get name => '我的功能';",
    "  @override",
    "  List<PluginNavItem> navItems(PluginRegistry registry, ValueListenable<int> tab) => [",
    "    PluginNavItem(icon: Icons.widgets_outlined, label: '我的', order: 40,",
    "                  build: (_) => const MyPage()),",
    "  ];",
    "}",
  ]),
  MARKET: lines([
    "# 发布到市场 / 第三方源（工坊「发布」页生成的就是这些）",
    "ext/<id>/                 # 源码，方便别人查看或继续改",
    "dist/<id>/<版本>.zip        # 安装包，带 sha256",
    "market.json             # 目录",
    "market.json.sig         # Ed25519 签名（公钥内嵌在目录里）",
  ]),
  API: lines([
    "POST /api/login",
    "Content-Type: application/json",
    "",
    "{ \"username\": \"demo\", \"password\": \"***\" }",
    "",
    "200 -> {",
    "  \"access_token\": \"<令牌>\",",
    "  \"token_type\": \"bearer\",",
    "  \"user\": { \"id\": 126, \"username\": \"demo\", \"role\": \"user\" }",
    "}",
  ]),
};

/* ------------------------------------------------------------------ 章节 */

function What() {
  return (
    <Chapter title="拓展简介" icon="puzzle" kicker="基本概念">
      <p>
        拓展是运行在 AntiSIT 内的轻量功能模块，类似于浏览器插件，无需重新编译客户端即可安装使用。
        它基于 Cordis 运行时构建：客户端将本地存储、网络请求、通知等能力封装为 <span className="mono">ctx</span> 服务注入脚本，
        所有敏感能力均受权限声明约束。
      </p>
      <div className="grid cols-3" style={{ marginTop: 14, alignItems: "stretch" }}>
        <div className="card"><h3>结构精简</h3><p>只需一份清单 <span className="mono">ext.json</span> 与入口脚本 <span className="mono">main.js</span>，可选附带样式表。</p></div>
        <div className="card"><h3>内置组件库</h3><p>宿主自动注入 AntiUI 组件与主题变量，界面风格与客户端本体保持一致。</p></div>
        <div className="card"><h3>权限透明</h3><p>存储、联网、通知等敏感能力须在清单中声明，安装前会清晰告知用户。</p></div>
      </div>
      <Note title="拓展与 Dart 内置插件的区别">
        Dart 插件随客户端一同编译，改动后需重新构建发版；拓展在运行期动态加载，适合快速迭代校园小工具。
        若需新增底栏页面、主题或 AI 提供商，请查阅附录「编写 Dart 内置插件」。
      </Note>
    </Chapter>
  );
}

function First() {
  return (
    <Chapter title="十分钟上手" icon="code" kicker="快速开始">
      <p>下面通过一个最小的「记一笔」计数示例，走通清单编写、界面渲染与本地持久化全流程。</p>
      <h3>1. 编写 ext.json</h3>
      <Code title="ext.json" badge="清单" text={CODE.EXT_JSON}>{CODE.EXT_JSON}</Code>
      <KV k="id">拓展唯一标识，仅允许小写字母、数字与 <span className="mono">. _ -</span>，长度 3 至 64 位，用于目录与数据隔离。</KV>
      <KV k="name / desc">显示名称与一句话简介，上限分别为 20 字与 60 字。</KV>
      <KV k="version">版本号；每次发布更新时须递增，插件市场据此检测新版本。</KV>
      <KV k="main">入口脚本文件名，须为 <span className="mono">.js</span> 文件。</KV>
      <KV k="permissions">所需敏感权限列表；未声明的接口调用会被直接拒绝，详见「权限声明与运行时授权」。</KV>
      <h3>2. 编写 main.js</h3>
      <Code title="main.js" badge="Cordis" text={CODE.EXT_JS}>{CODE.EXT_JS}</Code>
      <p>入口脚本需遵循三条基本约定：</p>
      <ul>
        <li>通过 <span className="mono">export default</span> 导出含 <span className="mono">apply(ctx)</span> 方法的对象（或插件函数）。</li>
        <li>在 <span className="mono">inject</span> 中声明依赖服务：服务未就绪时自动等待，服务卸载时插件随之停止。</li>
        <li>将页面节点挂载至 <span className="mono">ctx.ui.root</span>；全局对象 <span className="mono">AntiUI</span> 由宿主自动注入。</li>
      </ul>
      <h3>3. 打包并导入客户端</h3>
      <p>打成 zip 压缩包后，在客户端「拓展」页选择「添加拓展 → 导入压缩包」即可运行；也可直接在内置「拓展工坊」中借助 Agent 生成草稿并预览。</p>
      <Code title="bash" badge="打包">{CODE.PACK}</Code>
      <Note kind="warn" title="常见注意事项">
        <ul>
          <li>拓展运行在隔离源（opaque origin）中，调用 <span className="mono">localStorage</span> 或 <span className="mono">document.cookie</span> 会直接报错，请改用 <span className="mono">ctx.storage</span>。</li>
          <li>单文件限制：不支持使用 <span className="mono">import</span> 引入其他本地脚本，多文件项目请在打包前自行合并。</li>
          <li>市场拓展若漏写权限声明，对应接口调用将直接 reject，请在代码中妥善捕获异常。</li>
        </ul>
      </Note>
    </Chapter>
  );
}

function Life() {
  return (
    <Chapter title="生命周期与 ctx.effect" icon="refresh" kicker="资源清理">
      <p>
        进入拓展页面时宿主执行 <span className="mono">apply</span>，关闭或重载页面时需释放所有副作用。
        将定时器、DOM 事件监听与状态订阅统一登记到 <span className="mono">ctx.effect()</span>，
        即可在页面退出时自动回收，避免内存泄漏。
      </p>
      <Code title="main.js" badge="effect" text={CODE.EFFECT}>{CODE.EFFECT}</Code>
      <KV k="返回值">返回一个无参清理函数；若无清理动作则不必返回。</KV>
      <KV k="执行顺序">按注册顺序的倒序依次清理。</KV>
      <KV k="异步支持">apply 支持 async；即便在 await 期间页面被关闭，已登记的副作用仍会正常回收。</KV>
      <Note title="为何推荐统一使用 ctx.effect">
        移动端拓展会被频繁打开与关闭，遗漏的定时器会持续占用电量与内存。
        将注册与注销逻辑成对写在相邻位置，维护成本最低。
      </Note>
    </Chapter>
  );
}
function UiKit() {
  return (
    <Chapter title="AntiUI 组件库" icon="widget" kicker="原生一致界面">
      <p>
        宿主会自动向拓展页面注入 <strong>AntiUI</strong> 组件库与样式表，圆角、卡片描边与按压反馈均与客户端原生界面保持一致，
        并自动适配当前主题与深浅色模式，无需从零编写 CSS。
      </p>
      <Code title="main.js" badge="page" text={CODE.UIKIT}>{CODE.UIKIT}</Code>
      <div className="kv"><div className="kv-k">AntiUI.page</div><div className="kv-v">{'({title, subtitle, topbar?, children})'} → 整页容器（安全区内边距 + 纵向间距）</div></div>
      <div className="kv"><div className="kv-k">AntiUI.topbar</div><div className="kv-v">{'({title, subtitle, onBack, actions})'} → 吸顶栏：返回键 + 标题 + 右侧动作</div></div>
      <div className="kv"><div className="kv-k">AntiUI.card</div><div className="kv-v">{'({title, desc, children, actions, onClick})'} → 与 App 的 AppCard 同款高光描边</div></div>
      <div className="kv"><div className="kv-k">AntiUI.button</div><div className="kv-v">{'(label, {variant, icon, block, onClick})'}；variant = primary / soft / danger / ghost</div></div>
      <div className="kv"><div className="kv-k">AntiUI.list / row</div><div className="kv-v">列表与行：title / desc / icon / side / chevron / onClick</div></div>
      <div className="kv"><div className="kv-k">AntiUI.switchRow</div><div className="kv-v">{'({title, desc, checked, onChange})'} → 带开关的行</div></div>
      <div className="kv"><div className="kv-k">AntiUI.field / input / textarea</div><div className="kv-v">表单控件（label / hint / control）</div></div>
      <div className="kv"><div className="kv-k">AntiUI.segmented / chips</div><div className="kv-v">分段选择（滑块跟手）/ 胶囊筛选</div></div>
      <div className="kv"><div className="kv-k">AntiUI.sheet / confirm / actions</div><div className="kv-v">底部弹层 / 确认框（返回 Promise&lt;boolean&gt;）/ 动作面板</div></div>
      <div className="kv"><div className="kv-k">AntiUI.empty / spinner / loading / progress</div><div className="kv-v">空态、加载与进度</div></div>
      <div className="kv"><div className="kv-k">AntiUI.toast / copy / formatBytes / icon</div><div className="kv-v">提示 / 复制 / 体积格式化 / 内联 SVG 图标</div></div>
      <KV k="图标名">back · chevron · close · check · plus · search · file · folder · download · upload · trash · info · refresh · copy · send · sparkles · link · clock · more</KV>
      <KV k="样式类名">也可在手写 HTML 中直接使用：.au-page · .au-card · .au-btn（.au-btn--primary）· .au-list · .au-row · .au-field · .au-input · .au-seg · .au-chip · .au-empty · .au-spinner</KV>
    </Chapter>
  );
}

function ThemeKit() {
  return (
    <Chapter title="主题与深浅色" icon="palette" kicker="配色自动同步">
      <p>
        拓展页面与原生界面共用同一套色彩令牌。宿主将当前色板以 CSS 变量注入页面，
        当用户切换主题或深浅色模式时，AntiUI 组件会即时响应，无需手动重绘。
      </p>
      <div className="kv"><div className="kv-k">--antisit-bg</div><div className="kv-v">页面底色（SemColors.bg）</div></div>
      <div className="kv"><div className="kv-k">--antisit-card / -card-elevated / -card-solid</div><div className="kv-v">玻璃卡面 / 次级玻璃面 / 需要实底的控件</div></div>
      <div className="kv"><div className="kv-k">--antisit-border / -border-strong</div><div className="kv-v">描边两档</div></div>
      <div className="kv"><div className="kv-k">--antisit-fg / -text-secondary / -text-muted</div><div className="kv-v">文字三级</div></div>
      <div className="kv"><div className="kv-k">--antisit-accent / -accent-soft / -accent-strong</div><div className="kv-v">月光钢蓝：链接、激活、次要高亮</div></div>
      <div className="kv"><div className="kv-k">--antisit-gold / -gold-soft</div><div className="kv-v">香槟金：主 CTA、关键数字、警告</div></div>
      <div className="kv"><div className="kv-k">--antisit-success / -danger</div><div className="kv-v">语义色</div></div>
      <div className="kv"><div className="kv-k">--antisit-radius-*</div><div className="kv-v">card 16 / control 12 / button 16 / dialog 24 / sheet 24 / pill 999</div></div>
      <div className="kv"><div className="kv-k">--antisit-wells</div><div className="kv-v">「液态玻璃」主题的场景光斑（CSS 渐变）；「墨白极简」与「青竹」返回空数组</div></div>
      <h3>在脚本中读取主题令牌</h3>
      <Code title="main.js" badge="theme" text={CODE.THEME}>{CODE.THEME}</Code>
      <KV k="theme.wells">{'场景光斑数组（{x, y, radius, color}，x/y 为 -1..1 的对齐坐标）；仅在自绘 Canvas 背景时需要使用'}</KV>
      <Note title="及时取消订阅">
        <span className="mono">onThemeChange</span> 会返回取消订阅函数，请将其注册到 <span className="mono">ctx.effect</span> 中，
        避免页面关闭后回调残留。
      </Note>
    </Chapter>
  );
}

function Nav() {
  return (
    <Chapter title="页面栈与返回" icon="arrow" kicker="多页导航">
      <p>
        拓展支持多级子页导航：调用 <span className="mono">ctx.ui.push({'{onPop}'})</span> 可推入全屏子页，并返回
        <span className="mono">{'{root, close}'}</span>。点击系统返回键或左上角返回按钮时优先出栈，栈空后关闭整个拓展。
      </p>
      <Code title="main.js" badge="push" text={CODE.PUSH}>{CODE.PUSH}</Code>
      <KV k="onPop">子页退出时触发的回调，可用于停止定时器或写回数据。</KV>
      <KV k="根页约束">请先完成根页面渲染再推入子页；推入后切勿直接重写 <span className="mono">ctx.ui.root</span>，以免破坏页面栈容器。</KV>
      <KV k="常用属性">pop() 手动返回上一层，depth 读取当前栈深，canGoBack 判断是否可继续返回。</KV>
    </Chapter>
  );
}

function Storage() {
  return (
    <Chapter title="本地存储与凭据" icon="shield" kicker="数据持久化">
      <p>
        普通配置与缓存使用 <span className="mono">ctx.storage</span>，按拓展 id 相互隔离；
        Cookie、Token 等敏感凭据请使用 <span className="mono">ctx.secrets</span>，由系统加密存储托管。
      </p>
      <Code title="main.js" badge="storage" text={CODE.STORAGE}>{CODE.STORAGE}</Code>
      <div className="kv"><div className="kv-k">storage</div><div className="kv-v">本地明文键值存储，适合偏好设置、记录与缓存；需声明 storage 权限</div></div>
      <div className="kv"><div className="kv-k">secrets</div><div className="kv-v">系统级加密存储，按拓展 id 隔离；需声明 secrets 权限</div></div>
      <Note kind="warn" title="请勿使用 localStorage">
        拓展页运行在隔离源下，直接调用 <span className="mono">localStorage</span> 会抛出异常。
        通过 <span className="mono">ctx.login</span> 获取的登录态，建议存入 <span className="mono">ctx.secrets</span>。
      </Note>
    </Chapter>
  );
}

function Net() {
  return (
    <Chapter title="网络请求：HTTPS 与校内 HTTP" icon="link" kicker="原生网络通道">
      <p>
        在 WebView 中直接调用 <span className="mono">fetch</span> 会受 CORS 限制且无法自定义 Cookie。
        宿主因此提供两条原生代理通道，分别用于公网 HTTPS 与校内明文 HTTP 站点。
      </p>
      <Code title="main.js" badge="net" text={CODE.NET}>{CODE.NET}</Code>
      <div className="kv"><div className="kv-k">net.request</div><div className="kv-v">公网 HTTPS 通道，禁止访问本机及内网地址；单次响应上限 2 MB、超时 30 秒，需声明 network 权限</div></div>
      <div className="kv"><div className="kv-k">net.campus</div><div className="kv-v">校内明文 HTTP 通道，面向无 HTTPS 证书的实验系统等内网站点，不自动跟随重定向，需声明 campus_net 权限</div></div>
      <div className="kv"><div className="kv-k">逐域授权</div><div className="kv-v">首次访问新域名时会弹窗征得用户同意，并按「拓展 + 域名」记录；用户可随时在拓展菜单中撤销</div></div>
      <div className="kv"><div className="kv-k">setCookies</div><div className="kv-v">完整返回响应链路中的 Set-Cookie 列表，便于拓展自行维护会话</div></div>
      <KV k="托管请求头">Host、Content-Length 与 Connection 由底层自动接管，手动传入将被忽略</KV>
    </Chapter>
  );
}
function Ai() {
  return (
    <Chapter title="调用 AI 能力" icon="spark" kicker="复用用户模型">
      <p>
        拓展无需内置 API Key。<span className="mono">ctx.ai</span> 直接复用用户在客户端「AI 设置」中配置的模型与提供商，
        密钥始终保存在宿主侧，拓展脚本无法读取。
      </p>
      <p>单轮问答可直接发起；多轮对话与工具调用使用 <span className="mono">chatTools</span>。
        需要逐步显示回复时，可使用流式接口。</p>
      <Code title="main.js" badge="ai" text={CODE.AI}>{CODE.AI}</Code>
      <KV k="流式输出">{'ctx.ai.chatToolsStream({streamId, messages, tools})，增量内容通过 antiSIT.on("ai.stream", cb) 推送，Promise 最终仍返回完整结果'}</KV>
      <KV k="权限与费用">AI 调用可能产生模型费用，须声明 ai 权限。未配置模型或缺少权限时调用会直接 reject，不会静默返回空串。</KV>
    </Chapter>
  );
}

function Notify() {
  return (
    <Chapter title="本地与定时通知" icon="notifications" kicker="消息提醒">
      <p>
        拓展通知使用独立本地通道，不依赖「上课提醒」插件。
        定时通知交由系统闹钟调度，<strong>即使客户端未在前台运行也能到点送达</strong>。
      </p>
      <Code title="main.js" badge="notify" text={CODE.NOTIFY}>{CODE.NOTIFY}</Code>
      <div className="kv"><div className="kv-k">show</div><div className="kv-v">立即发送本地通知，相同 key 会覆盖前一条；首次调用会申请系统通知权限</div></div>
      <div className="kv"><div className="kv-k">popup</div><div className="kv-v">高优先级横幅通知，首次调用会弹出运行时确认</div></div>
      <div className="kv"><div className="kv-k">schedule</div><div className="kv-v">定时通知，at 传入将来的时间戳或 ISO 8601 时间</div></div>
      <div className="kv"><div className="kv-k">cancel / cancelAll</div><div className="kv-v">撤销单条或当前拓展的全部排期通知（不影响课程表提醒）</div></div>
      <Note title="前后台展示自动适配">
        客户端位于前台时，系统可能折叠横幅通知，宿主会自动转为应用内顶部横幅提示；退至后台则走系统通知。
        拓展代码无需区分前后台，按需调用即可。
      </Note>
    </Chapter>
  );
}

function Misc() {
  return (
    <Chapter title="剪贴板 · 文件 · 登录 · 保活" icon="copy" kicker="扩展宿主能力">
      <Code title="main.js" badge="misc" text={CODE.MISC}>{CODE.MISC}</Code>
      <div className="kv"><div className="kv-k">clipboard.read</div><div className="kv-v">读取剪贴板属于敏感操作，首次调用会弹窗确认，用户拒绝则调用失败</div></div>
      <div className="kv"><div className="kv-k">files</div><div className="kv-v">仅读写用户通过系统文件选择器主动选中的文件，不暴露本机路径，单文件上限 8 MB</div></div>
      <div className="kv"><div className="kv-k">login.open</div><div className="kv-v">打开可见 WebView 登录页，完成登录后仅返回所声明同站域名的 Cookie</div></div>
      <div className="kv"><div className="kv-k">login.clear</div><div className="kv-v">清除指定域名在系统 CookieStore 中的登录态</div></div>
      <div className="kv"><div className="kv-k">background.keepAlive</div><div className="kv-v">仅 Android 可用，通过前台服务与常驻通知保持拓展页后台运行；需声明 background 权限并经用户确认</div></div>
      <div className="kv"><div className="kv-k">card</div><div className="kv-v">动态更新拓展卡片在列表中展示的名称、简介与图标</div></div>
    </Chapter>
  );
}

function Perm() {
  return (
    <Chapter title="权限声明与运行时授权" icon="shield" kicker="最小权限原则">
      <p>
        市场分发的拓展若使用敏感能力，须先在 <span className="mono">ext.json</span> 中声明。
        安装弹窗会将权限逐项转为清晰说明展示给用户，确认后方可安装。
      </p>
      <Code title="ext.json" badge="permissions" text={CODE.PERM}>{CODE.PERM}</Code>
      <div className="kv"><div className="kv-k">storage</div><div className="kv-v">在本机保存设置与缓存数据；未声明将拒绝调用 ctx.storage</div></div>
      <div className="kv"><div className="kv-k">network</div><div className="kv-v">访问公网 HTTPS 接口；市场拓展默认禁止联网，声明后才放开</div></div>
      <div className="kv"><div className="kv-k">campus_net</div><div className="kv-v">访问校内明文 HTTP 站点（如大物实验等内网系统）</div></div>
      <div className="kv"><div className="kv-k">ai</div><div className="kv-v">调用用户配置的 AI 模型，可能产生相应费用</div></div>
      <div className="kv"><div className="kv-k">notification</div><div className="kv-v">发送即时通知、横幅通知与定时提醒</div></div>
      <div className="kv"><div className="kv-k">secrets</div><div className="kv-v">通过系统加密存储保存 Cookie、Token 等凭据</div></div>
      <div className="kv"><div className="kv-k">clipboard / files / login / background 等</div><div className="kv-v">分别对应剪贴板、文件选择、登录页与后台保活；新版还支持 voice、camera、timetable、couple、open 权限（详见仓库文档）</div></div>
      <Note kind="warn" title="无法弹窗不等同于用户拒绝">
        运行时授权框仅在客户端位于前台且页面可见时弹出。若在后台触发或页面恰好关闭，
        宿主仅拒绝当次调用，<strong>不会记录为「已拒绝」</strong>，下次条件满足时仍会正常询问。
      </Note>
      <KV k="异常处理">未声明权限的调用会直接 reject 并返回具体缺失权限，请在脚本中捕获异常并给出清晰提示。</KV>
    </Chapter>
  );
}
function Pack() {
  return (
    <Chapter title="打包、自检与安装" icon="download" kicker="本地分发">
      <p>
        将清单与脚本打包为 zip 即可分发。若包内所有文件位于同一顶层目录下，解压时会自动剥离该层；
        根目录必须包含 <span className="mono">ext.json</span>。
      </p>
      <Code title="bash" badge="package" text={CODE.PACK}>{CODE.PACK}</Code>
      <div className="kv"><div className="kv-k">体积上限</div><div className="kv-v">包内最多 200 个文件，解压后总大小不超过 8 MB</div></div>
      <div className="kv"><div className="kv-k">路径校验</div><div className="kv-v">含绝对路径或 <span className="mono">..</span> 的条目会被直接丢弃，防止路径穿越</div></div>
      <div className="kv"><div className="kv-k">安装位置</div><div className="kv-v">存放在应用文档目录下的 ext/&lt;拓展 id&gt;/，卸载时连同目录一并清理</div></div>
      <h3>安装方式</h3>
      <ul>
        <li>客户端「拓展」页 → 添加拓展 → 导入压缩包；</li>
        <li>扫描拓展安装码（JSON 格式，仅支持 HTTPS 链接且须附带 sha256 校验值）；</li>
        <li>在内置「拓展工坊」中直接预览并安装草稿。</li>
      </ul>
      <Note title="发布前执行自检">
        在 AntiSIT-market 仓库根目录运行 <span className="mono">dart run tool/market_tool.dart check</span>，可提前排查误用 <span className="mono">localStorage</span>、
        未声明 <span className="mono">network</span> 却引用外部资源等常见问题。
      </Note>
    </Chapter>
  );
}

function Market() {
  return (
    <Chapter title="发布至市场与第三方源" icon="external" kicker="分享给同学">
      <p>
        完成开发后，既可以投稿至校源通插件市场，也可以在自己的公开仓库中发布。
      </p>
      <p>
        <strong>独立托管同样便捷。</strong>将签好名的目录与压缩包推送至公开仓库后，其他同学在「添加第三方源」中填入仓库名并核对公钥指纹即可订阅安装。
        第三方源条目会标注「未审核」，同一拓展 id 仅归属单一来源管理。
      </p>
      <Code title="bash" badge="market" text={CODE.MARKET}>{CODE.MARKET}</Code>
      <div className="kv"><div className="kv-k">仓库结构</div><div className="kv-v">包含拓展源码、带 sha256 的安装包、市场目录文件及 Ed25519 签名</div></div>
      <div className="kv"><div className="kv-k">签名密钥</div><div className="kv-v">首次发布时在设备本地生成密钥对，私钥存入系统加密存储；清除应用数据或更换设备后需重新生成</div></div>
      <div className="kv"><div className="kv-k">版本升级</div><div className="kv-v">覆盖更新会保留拓展自身的本地存储数据，仅在卸载时一并清除</div></div>
      <Note title="通过拓展工坊一键发布">
        点击「拓展工坊」顶栏的「发布」，填入访问令牌与公开仓库地址即可自动推送，
        并同步生成<b>直装二维码</b>与<b>插件源二维码</b>，方便扫码分享。
      </Note>
    </Chapter>
  );
}

function Migrate() {
  return (
    <Chapter title="旧版 HTML 拓展迁移" icon="refresh" kicker="版本兼容">
      <ul>
        <li>旧版纯 HTML 压缩包已停止执行，在列表中会标记为「旧版网页拓展（需迁移）」；</li>
        <li>迁移步骤：将页面逻辑改写为 Cordis 插件入口 <span className="mono">main.js</span>，在 <span className="mono">ext.json</span> 中补全标识与权限后重新打包；</li>
        <li>快速迁移：可在内置「拓展工坊」中交由 Agent 辅助重构；</li>
        <li>数据保留：只要拓展 id 保持不变，迁移后仍可读取原有的本地存储数据。</li>
      </ul>
      <Note kind="warn" title="插件市场格式要求">
        市场中的安装包条目须标注 Cordis 运行时，且包内须包含 <span className="mono">ext.json</span> 与
        <span className="mono">main.js</span>。尚未升级的旧条目将提示等待作者适配后再安装。
      </Note>
    </Chapter>
  );
}

function Safety() {
  return (
    <Chapter title="安全边界说明" icon="shield" kicker="能力限制">
      <ul>
        <li>隔离源下禁用 <span className="mono">localStorage</span> 与 <span className="mono">document.cookie</span>，直接访问会抛出异常；</li>
        <li>市场安装的拓展默认禁止网络请求，仅在声明 network 权限后放开 HTTPS 通道；</li>
        <li>文件接口仅限用户通过系统选择器主动选中的文件，无法遍历目录或读取本机路径；</li>
        <li>禁止加载外部脚本，确保运行时执行的代码与审核通过的包内代码一致；</li>
        <li>学号、成绩、学籍与校园凭据不向拓展开放；课表快照仅在声明 timetable 权限后以只读方式提供。权限机制旨在防止越权误用，而非完整的系统级沙箱。</li>
      </ul>
    </Chapter>
  );
}

function AppDev() {
  return (
    <Chapter title="附录：编写 Dart 内置插件" icon="code" kicker="客户端源码扩展">
      <p>
        当需求超出拓展能力范围（如新增底栏页面、主题配色或 AI 提供商）时，可在客户端源码中编写 Dart 插件：
        每个插件对应一个独立的 Dart 包，接入工作区并声明贡献点即可。
      </p>
      <Code title="dart" badge="plugin" text={CODE.APPDEV}>{CODE.APPDEV}</Code>
      <KV k="接入流程">新建插件包 → 在根 pubspec.yaml 中添加工作区与依赖项 → 运行生成器 → 执行 flutter analyze</KV>
      <KV k="清单生成器">运行 dart run tool/gen_plugins.dart；若出现未知依赖、自依赖或循环依赖，生成器会直接报错拦截</KV>
      <KV k="依赖约束">插件包不可反向引用宿主页面，如需跳转主壳界面请使用宿主注入的回调</KV>
      <p style={{ marginTop: 12 }}>
        完整架构文档请查阅 <a className="mono" href={SITE.repos.github.url + "/blob/main/docs/plugins.md"} target="_blank" rel="noreferrer">docs/plugins.md</a>。
      </p>
    </Chapter>
  );
}

function ApiSpec() {
  return (
    <Chapter title="附录：开放接口规约" icon="link" kicker="自建后端兼容">
      <p>
        在服务器模式下，客户端可接入任意实现本规约的自建后端，不限定服务端语言或框架。
      </p>
      <Code title="http" badge="login" text={CODE.API}>{CODE.API}</Code>
      <div className="kv"><div className="kv-k">鉴权请求头</div><div className="kv-v">携带 Authorization: Bearer &lt;令牌&gt;</div></div>
      <div className="kv"><div className="kv-k">成功响应</div><div className="kv-v">{'字段由各接口定义，均包含 "ok": true（登录与令牌续期接口除外）'}</div></div>
      <div className="kv"><div className="kv-k">错误响应</div><div className="kv-v">{'统一返回 {"detail":"中文说明"}；422 参数校验失败时 detail 为数组，指明出错字段'}</div></div>
      <div className="kv"><div className="kv-k">频率限制</div><div className="kv-v">按客户端 IP 限流，超限时统一返回 429</div></div>
      <div className="kv"><div className="kv-k">健康检查</div><div className="kv-v">GET /api/health，无需鉴权令牌</div></div>
      <p style={{ marginTop: 12 }}>
        完整接口文档请查阅 <a className="mono" href={SITE.repos.github.url + "/blob/main/docs/campus-api.md"} target="_blank" rel="noreferrer">docs/campus-api.md</a>。
      </p>
    </Chapter>
  );
}
