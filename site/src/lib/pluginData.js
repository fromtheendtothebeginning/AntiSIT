// 插件清单与依赖关系 —— 数据来源：assets/plugin_folders.json（tool/gen_plugins.dart 扫描源码生成）
// + 各插件的显示名。宿主自带的两个核心插件（network / profile）不在那个文件里，单列在 CORE。
// 依赖写的是「部件 id」，这里按「部件 → 文件夹」换成文件夹之间的连线。
// App 里「插件管理 → 依赖关系」用的是同一份数据（lib/widgets/plugin_graph.dart）。

export const CORE = [
  { id: "network", name: "数据来源与登录态", deps: [], optional: [] },
  { id: "profile", name: "我的", deps: ["network"], optional: [] }
];

// group：思维导图上的分组。parts：[部件 id, 部件类型]
export const FOLDERS = [
  // ---- 底栏页 ----
  { package: "plugin_timetable", name: "课程表", group: "nav", parts: [["timetable", "feature"]], deps: ["network"], optional: ["ai", "reminder"] },
  { package: "plugin_ecard", name: "校园码", group: "nav", parts: [["ecard", "feature"]], deps: ["network"], optional: ["risk", "home_widget"] },
  { package: "plugin_tools", name: "工具中心", group: "nav", parts: [["tools", "feature"]], deps: [], optional: ["scan"] },
  { package: "plugin_ext", name: "拓展", group: "nav", parts: [["ext", "feature"]], deps: ["webview"], optional: ["ai", "scan"] },
  // ---- 取数与工具卡 ----
  { package: "plugin_grades", name: "成绩单", group: "data", parts: [["grades", "feature"], ["gpa_calculator", "feature"]], deps: ["network", "tools"], optional: [] },
  { package: "plugin_exams", name: "考试安排", group: "data", parts: [["exams", "feature"]], deps: ["network", "tools"], optional: [] },
  { package: "plugin_score", name: "二课分数", group: "data", parts: [["score", "feature"]], deps: ["network", "tools"], optional: [] },
  { package: "plugin_activities", name: "二课活动", group: "data", parts: [["activities", "feature"]], deps: ["network", "tools"], optional: ["scan"] },
  { package: "plugin_electricity", name: "宿舍电费", group: "data", parts: [["electricity", "feature"]], deps: ["network", "tools"], optional: ["risk"] },
  { package: "plugin_academic", name: "学业情况", group: "data", parts: [["academic", "feature"]], deps: ["network", "tools"], optional: [] },
  { package: "plugin_course_select", name: "抢课", group: "data", parts: [["course_select", "feature"]], deps: ["network", "tools"], optional: [] },
  { package: "plugin_evaluate", name: "学生评教", group: "data", parts: [["evaluate", "feature"]], deps: [], optional: [] },
  { package: "plugin_feedback", name: "提交反馈", group: "data", parts: [["feedback", "feature"]], deps: [], optional: [] },
  { package: "plugin_backup", name: "备份与恢复", group: "data", parts: [["backup", "feature"]], deps: [], optional: [] },
  { package: "plugin_appearance", name: "外观设置", group: "data", parts: [["appearance", "feature"]], deps: [], optional: [] },
  { package: "plugin_home_widget", name: "桌面卡片", group: "data", parts: [["home_widget", "feature"]], deps: [], optional: [] },
  // ---- 提醒与桌面 ----
  { package: "plugin_reminder", name: "上课提醒", group: "notify", parts: [["reminder", "feature"]], deps: ["timetable"], optional: [] },
  { package: "plugin_fluid_cloud", name: "流体云", group: "notify", parts: [["fluid_cloud", "feature"]], deps: [], optional: [] },
  { package: "plugin_course_cloud", name: "流体云课程通知", group: "notify", parts: [["course_cloud", "feature"]], deps: ["timetable", "fluid_cloud"], optional: ["reminder"] },
  // ---- 能力 ----
  { package: "plugin_camera", name: "摄像头", group: "ability", parts: [["camera", "feature"]], deps: [], optional: [] },
  { package: "plugin_scan", name: "扫一扫", group: "ability", parts: [["scan", "feature"]], deps: ["camera"], optional: ["webview", "activities"] },
  { package: "plugin_webview", name: "WebView 内核", group: "ability", parts: [["webview", "feature"]], deps: [], optional: [] },
  { package: "plugin_ai", name: "AI 设置", group: "ability", parts: [["ai", "feature"], ["custom", "provider"]], deps: ["network"], optional: [] },
  { package: "plugin_risk", name: "风险提醒", group: "ability", parts: [["risk", "feature"]], deps: [], optional: [] },
  // ---- 主题 ----
  { package: "plugin_theme_glass", name: "液态玻璃", group: "theme", parts: [["theme.glass", "theme"]], deps: [], optional: [] },
  { package: "plugin_theme_ink", name: "墨白极简", group: "theme", parts: [["theme.ink", "theme"]], deps: [], optional: [] },
  { package: "plugin_theme_bamboo", name: "青竹", group: "theme", parts: [["theme.bamboo", "theme"]], deps: [], optional: [] },
  // ---- AI 提供商 ----
  { package: "plugin_ai_deepseek", name: "DeepSeek", group: "ai", parts: [["deepseek", "provider"]], deps: [], optional: [] },
  { package: "plugin_ai_opencode_go", name: "OpenCode Go", group: "ai", parts: [["opencode-go", "provider"]], deps: [], optional: [] },
  { package: "plugin_ai_kimi", name: "Kimi", group: "ai", parts: [["kimi", "provider"]], deps: [], optional: [] },
  { package: "plugin_ai_glm", name: "GLM", group: "ai", parts: [["glm", "provider"]], deps: [], optional: [] },
  { package: "plugin_ai_qwen", name: "Qwen", group: "ai", parts: [["qwen", "provider"]], deps: [], optional: [] },
  { package: "plugin_ai_gpt", name: "GPT", group: "ai", parts: [["gpt", "provider"]], deps: [], optional: [] },
  { package: "plugin_ai_gemini", name: "Gemini", group: "ai", parts: [["gemini", "provider"]], deps: [], optional: [] },
  { package: "plugin_ai_mimo", name: "MiMo", group: "ai", parts: [["mimo", "provider"], ["mimotokenplan", "provider"]], deps: [], optional: [] },
  { package: "plugin_ai_minimax", name: "MiniMax", group: "ai", parts: [["minimax", "provider"], ["minimaxtokenplan", "provider"]], deps: [], optional: [] }
];

export const GROUPS = {
  core: { label: "核心", hint: "宿主内置模块，不可停用", side: "left" },
  contract: { label: "契约层", hint: "公共接口层，插件单向依赖", side: "left" },
  theme: { label: "主题插件", hint: "切换视觉主题，不影响功能", side: "left" },
  ai: { label: "AI 提供商", hint: "各厂商独立分包，按需启停", side: "left" },
  nav: { label: "底栏页", hint: "底部导航栏主要页面", side: "right" },
  data: { label: "取数与工具卡", hint: "成绩、二课、电费等校园服务", side: "right" },
  notify: { label: "提醒与通知", hint: "上课提醒与流体云通知", side: "right" },
  ability: { label: "底层能力", hint: "扫码、WebView、AI 等基础能力", side: "right" }
};

export const KIND_LABEL = { feature: "功能", theme: "主题", provider: "AI 提供商" };

// 全部节点：两个核心插件 + 契约层 + 36 个插件文件夹。deps / optional 已经换算成节点 id。
export const NODES = [
  ...CORE.map((c) => ({ id: c.id, name: c.name, group: "core", package: "宿主", parts: [[c.id, "feature"]], deps: c.deps, optional: c.optional, core: true })),
  { id: "campus_core", name: "campus_core", group: "contract", package: "packages/campus_core", parts: [], deps: [], optional: [], contract: true },
  ...FOLDERS.map((f) => ({ id: f.package, name: f.name, group: f.group, package: f.package, parts: f.parts, deps: f.deps, optional: f.optional }))
];

const partOwner = new Map();
NODES.forEach((n) => n.parts.forEach(([part]) => partOwner.set(part, n.id)));

// 部件 id → 节点 id（核心插件的部件 id 就是它自己）
export function ownerOf(part) {
  return partOwner.get(part) || part;
}

// 节点 id → 节点；依赖写的是部件 id，这里换成节点 id（指向核心插件时保留部件 id 本身）
function withTargets(n) {
  return {
    ...n,
    deps: n.deps.map(ownerOf),
    optional: n.optional.map(ownerOf)
  };
}

export const GRAPH_NODES = NODES.map(withTargets);

// 谁硬依赖我 / 谁可选依赖我
export const DEPENDENTS = new Map();
GRAPH_NODES.forEach((n) => {
  n.deps.forEach((d) => {
    if (!DEPENDENTS.has(d)) DEPENDENTS.set(d, { hard: [], soft: [] });
    DEPENDENTS.get(d).hard.push(n.id);
  });
  n.optional.forEach((d) => {
    if (!DEPENDENTS.has(d)) DEPENDENTS.set(d, { hard: [], soft: [] });
    DEPENDENTS.get(d).soft.push(n.id);
  });
});

export const NODE_BY_ID = new Map(GRAPH_NODES.map((n) => [n.id, n]));
