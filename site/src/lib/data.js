// 内容数据层：功能、插件、展示图、文档目录 —— 页面只负责渲染，改文案不用碰组件。
// 事实来源：仓库 README.md / AGENTS.md / docs/plugins.md / docs/extensions.md / docs/campus-api.md。
//
// 写文案的几条约定：
// * 说人话：像同学之间讲这个 App 怎么用，不写「赋能」「打造」「一站式」这类词
// * 讲具体的事：哪一节课、哪个入口、点了会怎样；一句话只讲一件事
// * 短句为主，长短交替；不排比，不每段都用「不是…而是…」

export const FEATURES = [
  {
    icon: "calendar",
    group: "daily",
    title: "课程表",
    desc: "这学期上什么、今天上到第几节、下周换成什么，打开就看。课表能从教务导入，调休和日程也画在同一张表里。"
  },
  {
    icon: "qr",
    group: "daily",
    title: "校园码",
    desc: "付款码自己刷新，余额就写在下面，亮着码的时候屏幕不暗。"
  },
  {
    icon: "chart",
    group: "daily",
    title: "成绩与学业",
    desc: "成绩、绩点、学分一次看全，还能查哪些课过了、学分还差多少。"
  },
  {
    icon: "list",
    group: "daily",
    title: "第二课堂",
    desc: "活动报名、加分明细、达标分数都在一块。想找活动直接搜，打「ty」也能搜到「体育」。"
  },
  {
    icon: "bolt",
    group: "daily",
    title: "宿舍电费",
    desc: "还剩多少电、什么时候该充，看一眼就知道。充值有防重复保护，余额变化画成折线图。"
  },
  {
    icon: "puzzle",
    group: "extra",
    title: "拓展与插件市场",
    desc: "想要的功能可以自己加。市场里的拓展都验过签名，装之前会把它要用的权限讲清楚。"
  },
  {
    icon: "notifications",
    group: "extra",
    title: "流体云课程通知",
    desc: "上课前 15 分钟，手机顶部亮起倒计时，下课自动收起。App 没打开也会提醒。"
  },
  {
    icon: "widget",
    group: "extra",
    title: "桌面卡片与快捷方式",
    desc: "桌面小组件直接显示今天前几节课和校园卡余额；长按图标能直达校园码和课表。"
  },
  {
    icon: "scan",
    group: "extra",
    title: "扫一扫",
    desc: "扫码、开手电筒、从相册识图都行，扫到二课签到码会直接跳到签到。"
  },
  {
    icon: "palette",
    group: "extra",
    title: "外观与手感",
    desc: "玻璃质感的界面，返回手势跟手，工具卡片能拖、能调大小。"
  }
];

export const PLUGIN_GROUPS = [
  {
    name: "核心 · 契约层",
    note: "公共代码都在这里，插件都依赖它，它不依赖任何插件",
    items: ["campus_core"]
  },
  {
    name: "功能插件",
    note: "一个功能一个包，可以在「插件管理」里单独开关",
    items: ["plugin_timetable", "plugin_ecard", "plugin_grades", "plugin_exams", "plugin_score",
      "plugin_activities", "plugin_electricity", "plugin_evaluate", "plugin_scan", "plugin_ext",
      "plugin_webview", "plugin_camera", "plugin_reminder", "plugin_backup", "plugin_feedback",
      "plugin_academic", "plugin_course_select"]
  },
  {
    name: "主题插件",
    note: "换配色，不换功能",
    items: ["plugin_theme_glass", "plugin_theme_ink", "plugin_theme_bamboo", "plugin_appearance"]
  },
  {
    name: "AI 提供商",
    note: "一家一个包，关掉就不会出现在 AI 设置里",
    items: ["plugin_ai", "plugin_ai_deepseek", "plugin_ai_opencode_go", "plugin_ai_kimi", "plugin_ai_glm",
      "plugin_ai_qwen", "plugin_ai_gpt", "plugin_ai_gemini", "plugin_ai_mimo", "plugin_ai_minimax"]
  }
];

export const STATS = [
  { value: "37", label: "个包" },
  { value: "3", label: "套主题" },
  { value: "10", label: "家 AI 提供商" },
  { value: "GPL-3.0", label: "开源" }
];

export const PRINCIPLES = [
  {
    title: "一个插件 = 一个文件夹",
    desc: "课表、校园码、成绩各住各的包。想加功能就加一行依赖，想删就删那一行，别的地方不用动。"
  },
  {
    title: "公共代码不依赖插件",
    desc: "大家都要用的东西放在 campus_core，插件都依赖它，它不依赖任何插件。加再多插件也不会互相绕住。"
  },
  {
    title: "清单由脚本生成",
    desc: "插件清单和依赖关系是脚本扫源码生成的。依赖写错了，生成的时候就报错，不用等跑起来才发现。"
  },
  {
    title: "同一套接口，两种走法",
    desc: "可以让服务器代连校园网，也可以让 App 自己直连学校系统。接口形式一样，自己搭的服务器也能用。"
  }
];

export const DOC_GROUPS = [
  {
    group: "开始",
    items: [
      { id: "what", title: "拓展是什么" },
      { id: "first", title: "第一个拓展（10 分钟）" },
      { id: "life", title: "生命周期与 ctx.effect" }
    ]
  },
  {
    group: "界面",
    items: [
      { id: "ui", title: "AntiUI 组件" },
      { id: "theme", title: "主题与夜间模式" },
      { id: "nav", title: "页面栈与返回" }
    ]
  },
  {
    group: "能力",
    items: [
      { id: "storage", title: "存储与凭据" },
      { id: "net", title: "联网：https 与校内 http" },
      { id: "ai", title: "调用 AI" },
      { id: "notify", title: "通知（即时 / 定时 / 横幅）" },
      { id: "misc", title: "剪贴板 · 文件 · 登录 · 保活" }
    ]
  },
  {
    group: "发布",
    items: [
      { id: "perm", title: "权限声明与授权" },
      { id: "pack", title: "打包、自检、安装" },
      { id: "market", title: "发布到市场 / 第三方源" },
      { id: "migrate", title: "旧 html 拓展迁移" }
    ]
  },
  {
    group: "附录",
    items: [
      { id: "safety", title: "安全边界" },
      { id: "appdev", title: "写 Dart 功能插件" },
      { id: "api", title: "开放接口规约" }
    ]
  }
];
