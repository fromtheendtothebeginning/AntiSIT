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
    desc: "周视图与日视图随时切换，上完的课自动置灰。支持导入教务课表与考试安排，调休规则和个人日程也能合并查看。"
  },
  {
    icon: "qr",
    group: "daily",
    title: "校园码",
    desc: "动态付款码定时自动刷新，卡内余额同屏显示。亮码期间屏幕保持常亮，食堂和超市排队扫码更省心。"
  },
  {
    icon: "chart",
    group: "daily",
    title: "成绩与学业",
    desc: "支持按学期或全部学期查询成绩、单科分项与平均绩点，并附带绩点计算器和各类别学分修读进度。"
  },
  {
    icon: "list",
    group: "daily",
    title: "第二课堂",
    desc: "活动报名、加分明细与达标要求集中呈现。支持全拼和首字母检索（如输入「ty」即可查找体育类活动），可按类别开启新活动提醒。"
  },
  {
    icon: "bolt",
    group: "daily",
    title: "宿舍电费",
    desc: "查看宿舍电费余额和近 7、30、90 天的余额记录。支持在线充值，网络异常时不自动重试，避免重复扣款。"
  },
  {
    icon: "puzzle",
    group: "extra",
    title: "拓展与插件市场",
    desc: "基于 Cordis 运行时，可按需安装社区拓展或自行编写。市场目录经签名校验，安装前会清晰列出所需权限。"
  },
  {
    icon: "notifications",
    group: "extra",
    title: "流体云课程通知",
    desc: "可在设置中按需开启，课前 15 分钟显示常驻倒计时并在下课前自动收起；在适配机型与 Android 16+ 上支持系统实时通知形态。"
  },
  {
    icon: "widget",
    group: "extra",
    title: "桌面卡片与快捷方式",
    desc: "支持添加「今日课程」和「校园卡余额」主屏小组件；长按应用图标即可直达校园码与课程表。"
  },
  {
    icon: "scan",
    group: "extra",
    title: "扫一扫",
    desc: "支持实时取景、补光灯与相册识图，可自动分流至第二课堂签到、拓展安装码或内置浏览器。"
  },
  {
    icon: "palette",
    group: "extra",
    title: "界面与手势",
    desc: "内置「液态玻璃」「墨白极简」「青竹」三套主题，支持深浅色切换、Android 14+ 可预测式返回与工具卡片拖拽缩放。"
  }
];

export const PLUGIN_GROUPS = [
  {
    name: "核心 · 契约层",
    note: "公共服务与接口契约所在，各插件单向依赖它，它不反向依赖任何插件",
    items: ["campus_core"]
  },
  {
    name: "功能插件",
    note: "按校园场景独立分包，可在「我的 → 插件管理」中按需启停",
    items: ["plugin_timetable", "plugin_ecard", "plugin_grades", "plugin_exams", "plugin_score",
      "plugin_activities", "plugin_electricity", "plugin_evaluate", "plugin_scan", "plugin_ext",
      "plugin_webview", "plugin_camera", "plugin_reminder", "plugin_backup", "plugin_feedback",
      "plugin_academic", "plugin_course_select", "plugin_tools", "plugin_fluid_cloud",
      "plugin_course_cloud", "plugin_home_widget", "plugin_risk"]
  },
  {
    name: "主题与外观",
    note: "三套内置主题，以及用于管理主题和界面偏好的外观设置",
    items: ["plugin_theme_glass", "plugin_theme_ink", "plugin_theme_bamboo", "plugin_appearance"]
  },
  {
    name: "AI 设置与提供商",
    note: "AI 设置管理模型与密钥，提供商按厂商独立分包",
    items: ["plugin_ai", "plugin_ai_deepseek", "plugin_ai_opencode_go", "plugin_ai_kimi", "plugin_ai_glm",
      "plugin_ai_qwen", "plugin_ai_gpt", "plugin_ai_gemini", "plugin_ai_mimo", "plugin_ai_minimax"]
  }
];

export const STATS = [
  { value: "37", label: "个契约层与插件包" },
  { value: "3", label: "套内置主题" },
  { value: "10", label: "个 AI 相关包" },
  { value: "GPL-3.0", label: "开源协议" }
];

export const PRINCIPLES = [
  {
    title: "一个插件对应一个目录",
    desc: "课程表、校园码、成绩单等模块各自独立成包。增删功能只需调整根目录依赖声明，不必牵动其他页面。"
  },
  {
    title: "公共契约层单向依赖",
    desc: "通用服务与组件下沉至 campus_core，所有插件单向依赖它，避免模块增多后出现循环耦合。"
  },
  {
    title: "依赖清单由脚本生成",
    desc: "插件注册表与依赖关系由工具扫描源码自动生成。缺少声明或出现循环依赖时，构建前即会报错拦截。"
  },
  {
    title: "一套接口，两种接入方式",
    desc: "既可通过自建服务器代连校内网，也可由客户端直连学校系统。开放接口规约统一，兼容任意自建后端。"
  }
];

export const DOC_GROUPS = [
  {
    group: "开始",
    items: [
      { id: "what", title: "拓展简介" },
      { id: "first", title: "十分钟上手" },
      { id: "life", title: "生命周期与 ctx.effect" }
    ]
  },
  {
    group: "界面",
    items: [
      { id: "ui", title: "AntiUI 组件库" },
      { id: "theme", title: "主题与深浅色" },
      { id: "nav", title: "页面栈与返回" }
    ]
  },
  {
    group: "能力",
    items: [
      { id: "storage", title: "本地存储与凭据" },
      { id: "net", title: "网络请求：HTTPS 与校内 HTTP" },
      { id: "ai", title: "调用 AI 能力" },
      { id: "notify", title: "本地与定时通知" },
      { id: "misc", title: "剪贴板 · 文件 · 登录 · 保活" }
    ]
  },
  {
    group: "发布",
    items: [
      { id: "perm", title: "权限声明与运行时授权" },
      { id: "pack", title: "打包、自检与安装" },
      { id: "market", title: "发布至市场与第三方源" },
      { id: "migrate", title: "旧版 HTML 拓展迁移" }
    ]
  },
  {
    group: "附录",
    items: [
      { id: "safety", title: "安全边界说明" },
      { id: "appdev", title: "编写 Dart 内置插件" },
      { id: "api", title: "开放接口规约" }
    ]
  }
];
