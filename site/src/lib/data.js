// 内容数据层：功能、插件、展示图、文档目录 —— 页面只负责渲染，改文案不用碰组件。
// 事实来源：仓库 README.md / AGENTS.md / docs/plugins.md / docs/extensions.md / docs/campus-api.md（2026-11）。
//
// 写文案的几条约定（踩过「像接口文档不像给人看」的坑之后定的）：
// * 先说「对你有什么用」，再补一句怎么做到；不在营销页堆实现细节（sha256 / pubspec / 目录格式属于文档页）
// * 一句话只讲一件事，能用短句就不用长句；括号里不放补充说明
// * 技术名词只在开发文档页出现；首页与介绍页说人话
// * 短说明句末不加句号（2026-11-28 线上文案统一过一遍，别改回去）

export const FEATURES = [
  {
    icon: "calendar",
    title: "课程表",
    desc: "这学期上课的课程、今天上到第几节、下周换成什么，打开就看。课表能从教务导入，调休和日程也自动同步到表中。上过的课会自己变灰"
  },
  {
    icon: "qr",
    title: "校园码",
    desc: "付款码会自己刷新，余额就在码下面。亮码的时候屏幕不会暗下去，食堂和一卡通都能刷"
  },
  {
    icon: "chart",
    title: "成绩与学业",
    desc: "成绩、绩点、学分一次可以看全。还能查学业情况：哪些课选过了，各类学分距离毕业还差多少"
  },
  {
    icon: "list",
    title: "第二课堂",
    desc: "活动报名、加分明细、达标分数都在一块。想找活动直接搜"
  },
  {
    icon: "bolt",
    title: "宿舍电费",
    desc: "还剩多少电费、什么时候该充，看一眼就知道。充值有防重复保护，余额变化还有折线图形式更直观呈现"
  },
  {
    icon: "puzzle",
    title: "拓展与插件市场",
    desc: "想要的功能用户可以自己加。市场里的拓展插件都验过签名，用户装插件之前会把要用哪些权限讲清楚，保障安全"
  },
  {
    icon: "notifications",
    title: "流体云课程通知",
    desc: "上课前 15 分钟，手机顶部会亮起倒计时，下课了自动收起"
  },
  {
    icon: "widget",
    title: "桌面卡片与快捷方式",
    desc: "桌面小组件直接显示今天前几节课和校园卡余额，不用打开 App。长按图标还有校园码和课表的快捷方式"
  },
  {
    icon: "scan",
    title: "扫一扫",
    desc: "扫二维码、开手电筒、从相册识图都行。扫描二课的签到码，会直接跳到签到面板，操作方便"
  },
  {
    icon: "palette",
    title: "外观与手感",
    desc: "界面是玻璃质感，工具卡片可以长按拖动、调大小，自己 DIY"
  }
];

export const PLUGIN_GROUPS = [
  {
    name: "核心 · 契约层",
    note: "公共代码都放在这里，插件都依赖它、它不依赖任何插件",
    items: ["campus_core"]
  },
  {
    name: "功能插件",
    note: "每个功能一个包，可以在「插件管理」里单独开关",
    items: ["plugin_timetable", "plugin_ecard", "plugin_grades", "plugin_exams", "plugin_score",
      "plugin_activities", "plugin_electricity", "plugin_evaluate", "plugin_scan", "plugin_ext",
      "plugin_webview", "plugin_camera", "plugin_reminder", "plugin_backup", "plugin_feedback",
      "plugin_academic", "plugin_course_select"]
  },
  {
    name: "主题插件",
    note: "自由切换配色",
    items: ["plugin_theme_glass", "plugin_theme_ink", "plugin_theme_bamboo", "plugin_appearance"]
  },
  {
    name: "AI 提供商",
    note: "不同模型代表不同的包",
    items: ["plugin_ai", "plugin_ai_deepseek", "plugin_ai_opencode_go", "plugin_ai_kimi", "plugin_ai_glm",
      "plugin_ai_qwen", "plugin_ai_gpt", "plugin_ai_gemini", "plugin_ai_mimo", "plugin_ai_minimax"]
  }
];

export const STATS = [
  { value: "37", label: "个 Dart 包" },
  { value: "3", label: "套主题色板（玻璃 / 墨 / 竹）" },
  { value: "10", label: "家 AI 提供商，可自己输 API 调用" },
  { value: "GPL-3.0", label: "开源协议，可自建服务器" }
];

// 首页展示区：截图来自当前源码（test/site_shots_test.dart 生成），每页两套配色。
// 文件名规则见 lib/shots.js —— 站点按访客主题自动选 dark / light，不用手工换图。
export const SHOWCASE = [
  {
    id: "timetable",
    label: "课程表",
    title: "课表随时随地查看",
    desc: "周视图按节次分布，一门课一个颜色。滑动翻到下周，点「今天」随时跳回来。上过的课会自动变灰，调休和日程自动插进课表中",
    bullets: ["滑动翻周，一键回今天", "上过的课自动变灰", "调休与日程同表显示"]
  },
  {
    id: "ecard",
    label: "校园码",
    title: "付款码会自己换",
    desc: "动态码每隔一会就自动刷新，余额就在码下面。亮码时屏幕保持常亮，不用担心扫到一半变暗。",
    bullets: ["自动刷新，也能手动换", "余额随码显示", "校付宝公网可达"]
  },
  {
    id: "grades",
    label: "成绩",
    title: "成绩、绩点、学分，一次看全",
    desc: "上面是平均绩点和门数，下面一门门列着成绩、学分和绩点。按学年学期筛选，随手就能切。",
    bullets: ["按学期筛选", "平均绩点汇总", "课程类别标签"]
  },
  {
    id: "activities",
    label: "第二课堂",
    title: "想报名的活动，搜得到",
    desc: "活动看板能搜能筛，全拼和首字母都认。每条活动写着主办、名额和报名时间，能不能报一眼看清。",
    bullets: ["搜索支持拼音", "类别筛选", "报名状态分色"]
  },
  {
    id: "tools",
    label: "工具",
    title: "工具卡片，摆成你顺手的样子",
    desc: "成绩、考试、二课、学业情况、评教……常用工具都在这一屏。长按卡片可以拖动换位、调大小，排好之后一直留着。",
    bullets: ["长按拖动换位", "四种尺寸可调", "顺序自动保存"]
  },
  {
    id: "update",
    label: "检查更新",
    title: "稳定版与内测版，各看各的",
    desc: "稳定版只跟正式发布，内测版能更早拿到新功能。两个渠道各显示自己有没有更新，随时切换，也能关掉自动弹窗。",
    bullets: ["双渠道各自提示", "一键切换", "更新弹窗可关"]
  }
];

export const PRINCIPLES = [
  {
    title: "一个插件 = 一个文件夹",
    desc: "课程表、校园码、成绩各自在不同的包。想加功能就加一行依赖，想删就删那一行，不用改别的地方"
  },
  {
    title: "公共代码不依赖插件",
    desc: "课表，学分等基础功能放在 campus_core，插件都依赖它、它不依赖任何插件"
  },
  {
    title: "清单由脚本生成",
    desc: "插件清单和依赖关系是脚本扫源码生成的。可随时提醒报错"
  },
  {
    title: "同一套接口，两种走法",
    desc: "用户可以让服务器代连校园网，也可以让 App 自己直连学校系统。接口形式一致，用户自己搭的服务器同样能用"
  }
];

// desc 是给搜索引擎和分享卡片看的摘要（预渲染时写进 <meta name="description">）
export const DOC_GROUPS = [
  {
    group: "开始",
    items: [
      { id: "what", title: "拓展是什么", desc: "拓展是装进 AntiSIT 里的一段小程序：两个文件、界面现成、用之前先声明权限。" },
      { id: "first", title: "第一个拓展（10 分钟）", desc: "从 ext.json 到 main.js，写一个点一下加一的「记一笔」，打包导入 AntiSIT。" },
      { id: "life", title: "生命周期与 ctx.effect", desc: "打开页面跑 apply，关闭页面自动收尾：定时器、事件监听、订阅都写进 ctx.effect。" }
    ]
  },
  {
    group: "界面",
    items: [
      { id: "ui", title: "AntiUI 组件", desc: "AntiSIT 提供的页面、卡片、按钮、列表、弹层等组件清单与用法，深浅色自动跟随。" },
      { id: "theme", title: "主题与夜间模式", desc: "读取 AntiSIT 的 CSS 变量配色，监听 onThemeChange，用户切到夜间模式页面立刻跟着变。" },
      { id: "nav", title: "页面栈与返回", desc: "用 ctx.ui.push 叠子页，系统返回键先退一层，栈空了才关闭整个拓展。" }
    ]
  },
  {
    group: "能力",
    items: [
      { id: "storage", title: "存储与凭据", desc: "ctx.storage 存明文键值，ctx.secrets 走系统加密保存 Cookie、Token 这类凭据。" },
      { id: "net", title: "联网：https 与校内 http", desc: "ctx.net.request 走公网 https，ctx.net.campus 走校内明文 http，两条原生通道的用法与限制。" },
      { id: "ai", title: "调用 AI", desc: "用用户在「AI 设置」里配好的模型：ctx.ai.chat 一问一答，chatTools 让 AI 自己调工具。" },
      { id: "notify", title: "通知（即时 / 定时 / 横幅）", desc: "ctx.notify 的 show、popup、schedule、cancel，App 没打开也会准时弹。" },
      { id: "misc", title: "剪贴板 · 文件 · 登录 · 保活", desc: "读写剪贴板、读用户选中的文件、弹登录页拿 Cookie、后台保活等其它能力。" }
    ]
  },
  {
    group: "发布",
    items: [
      { id: "perm", title: "权限声明与授权", desc: "在 ext.json 里声明 storage、network、ai、notification 等权限，安装时翻成人话给用户看。" },
      { id: "pack", title: "打包、自检、安装", desc: "把 ext.json 和 main.js 打成 zip，自检一遍，再通过导入、扫码或拓展工坊装进 AntiSIT。" },
      { id: "market", title: "发布到市场 / 第三方源", desc: "投稿到官方市场，或者自己签名打包发到第三方源，别人填仓库名核对指纹就能装。" },
      { id: "migrate", title: "旧 html 拓展迁移", desc: "老式 html 拓展不再运行：把逻辑改写进 main.js，id 不变就能继续读原来的数据。" }
    ]
  },
  {
    group: "附录",
    items: [
      { id: "safety", title: "安全边界", desc: "拓展不能做什么：没有 localStorage 和 document.cookie，默认不能联网，文件只能读用户选中的。" },
      { id: "appdev", title: "写 Dart 功能插件", desc: "要加底栏页、新配色或接新的 AI 厂商时，改 AntiSIT 本体：一个插件就是一个 Dart 包。" },
      { id: "api", title: "开放接口规约", desc: "自己搭服务器对接 AntiSIT：登录、令牌、返回格式、限流与探活接口的约定。" }
    ]
  }
];
