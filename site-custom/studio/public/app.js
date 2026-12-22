/* AntiSIT 设计工作台 · 前端逻辑
   预览 iframe 与编辑器同源，直接操作站点 DOM；所有修改存为「补丁」，
   不改源码，最后编译成 custom.css + custom.js 覆盖层。 */

const API = { state: "/api/state", export: "/api/export", upload: "/api/upload", reveal: "/api/reveal" };

const PAGES = [
  { id: "home", label: "首页", hash: "#/" },
  { id: "about", label: "介绍", hash: "#/about" },
  { id: "docs", label: "文档", hash: "#/docs" },
  { id: "license", label: "协议", hash: "#/license" }
];

const TOKEN_GROUPS = [
  { name: "背景", items: [["--bg-primary", "页面底色"], ["--bg-solid", "实体面板"], ["--bg-card", "玻璃卡片"], ["--bg-elevated", "浮起面板"]] },
  { name: "文字", items: [["--text-primary", "主文字"], ["--text-secondary", "次文字"], ["--text-muted", "弱文字"]] },
  { name: "强调色", items: [["--accent-1", "月光钢蓝"], ["--accent-1-light", "钢蓝浅色"], ["--accent-2", "香槟金"], ["--accent-2-hover", "香槟金悬停"], ["--brand-green", "品牌绿"]] },
  { name: "边框与按钮", items: [["--border-color", "描边"], ["--border-strong", "强描边"], ["--cta-text", "CTA 文字"]] }
];
const ALL_TOKEN_PROPS = TOKEN_GROUPS.flatMap((g) => g.items.map((i) => i[0]));

const STYLE_CONTROLS = [
  { prop: "font-size", label: "字号", type: "number", min: 10, max: 120, step: 1, unit: "px" },
  { prop: "font-weight", label: "字重", type: "select", options: [["", "默认"], ["300", "细"], ["400", "常规"], ["500", "中"], ["600", "半粗"], ["700", "粗"], ["800", "特粗"]] },
  { prop: "color", label: "文字颜色", type: "color" },
  { prop: "background-color", label: "背景颜色", type: "color" },
  { prop: "line-height", label: "行高", type: "text", placeholder: "如 1.6 或 28px" },
  { prop: "letter-spacing", label: "字间距", type: "text", placeholder: "如 0.5px" },
  { prop: "padding", label: "内边距", type: "text", placeholder: "如 12px 20px" },
  { prop: "margin", label: "外边距", type: "text", placeholder: "如 0 0 18px" },
  { prop: "border-radius", label: "圆角", type: "text", placeholder: "如 14px" },
  { prop: "border", label: "边框", type: "text", placeholder: "如 1px solid rgba(255,255,255,.2)" },
  {
    prop: "box-shadow", label: "阴影", type: "select",
    options: [["", "默认"], ["none", "无"], ["0 2px 8px rgba(0,0,0,.25)", "轻"], ["0 8px 24px rgba(0,0,0,.35)", "中"], ["0 16px 48px rgba(0,0,0,.45)", "重"], ["0 0 0 3px rgba(228,184,99,.25)", "金色描边"]]
  },
  { prop: "opacity", label: "不透明度", type: "range", min: 0, max: 1, step: 0.01 },
  { prop: "max-width", label: "最大宽度", type: "text", placeholder: "如 720px" },
  { prop: "text-align", label: "对齐", type: "seg", options: [["", "默认"], ["left", "左"], ["center", "中"], ["right", "右"]] },
  { prop: "transform", label: "变换", type: "text", placeholder: "如 rotate(-2deg)" }
];

const state = { v: 1, edits: [], tokens: [] };
let page = "home";
let theme = "dark";
let styleScope = "dark";
let tab = "content";
let selected = null; // {el, sel, docId}
let lastDocId = "";
let undoStack = [];
let redoStack = [];
let lastPush = { key: "", at: 0 };
let iframe, doc, win, ready = false;
let inlineEditing = false;
let interactMode = false;
let saving = false;
let saveTimer = 0;
let dirty = false;
let changeSeq = 0;
let saveQueued = false;
let retryDelay = 0;
let draftTimer = 0;
let applyTimer = 0;
const DRAFT_KEY = "stic-studio-draft-v1";
let tokenOriginals = { dark: {}, light: {} };
let tokenApplied = false;
let settingTheme = false;
const touchedStyles = new Map(); // Element -> 原始 style 属性
const touchedTexts = new Map(); // TextNode -> 原始文本
const touchedAttrs = new Map(); // Element -> {attr: 原值|null}

const $ = (s) => document.querySelector(s);
const esc = (s) => String(s).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
const uid = () => "e" + Date.now().toString(36) + Math.random().toString(36).slice(2, 6);
const clone = (o) => JSON.parse(JSON.stringify(o));

/* ------------------------------------------------------------------ */
/* 启动                                                                */
/* ------------------------------------------------------------------ */
init();

async function init() {
  bindStatic();
  try {
    const st = await fetch(API.state).then((r) => r.json());
    if (st && Array.isArray(st.edits)) {
      state.edits = st.edits;
      state.tokens = Array.isArray(st.tokens) ? st.tokens : [];
      state.updatedAt = Number(st.updatedAt) || 0;
    }
  } catch (e) {
    console.warn("读取状态失败", e);
  }
  // 浏览器里可能留着一份比磁盘更新的草稿（自动保存失败/直接关页面时）
  try {
    const raw = localStorage.getItem(DRAFT_KEY);
    if (raw) {
      const d = JSON.parse(raw);
      const n = d && d.state && Array.isArray(d.state.edits) ? d.state.edits.length + (Array.isArray(d.state.tokens) ? d.state.tokens.length : 0) : 0;
      if (n > 0 && Number(d.at) > (state.updatedAt || 0) + 500) {
        const when = new Date(Number(d.at)).toLocaleString("zh-CN", { hour12: false });
        if (confirm(`发现一份没有保存到磁盘的草稿：${n} 处修改（${when}）。\n\n点“确定”恢复这份草稿；点“取消”丢弃它。`)) {
          state.edits = d.state.edits;
          state.tokens = Array.isArray(d.state.tokens) ? d.state.tokens : [];
          dirty = true;
          changeSeq++;
          markDirty();
        } else {
          localStorage.removeItem(DRAFT_KEY);
        }
      } else if (raw) {
        localStorage.removeItem(DRAFT_KEY);
      }
    }
  } catch (e) {
    console.warn("读取本地草稿失败", e);
  }
  theme = "dark";
  styleScope = "dark";
  renderTopbar();
  updateStatus();
  renderPanel();
  bindFrame();
}

function bindStatic() {
  $("#pages").innerHTML = PAGES.map((p) => `<button data-page="${p.id}">${p.label}</button>`).join("");
  $("#pages").addEventListener("click", (e) => {
    const b = e.target.closest("button[data-page]");
    if (b) setPage(b.dataset.page);
  });

  $("#devices").addEventListener("click", (e) => {
    const b = e.target.closest("button[data-device]");
    if (!b) return;
    $("#devices").querySelectorAll("button").forEach((x) => x.classList.toggle("on", x === b));
    $("#frameWrap").dataset.device = b.dataset.device;
  });

  $("#themeSeg").addEventListener("click", (e) => {
    const b = e.target.closest("button[data-theme]");
    if (b) setTheme(b.dataset.theme);
  });

  $("#undo").addEventListener("click", undo);
  $("#redo").addEventListener("click", redo);
  $("#exportBtn").addEventListener("click", doExport);

  $("#interact").addEventListener("change", (e) => {
    interactMode = e.target.checked;
    if (doc) doc.documentElement.classList.toggle("__studio-interact", interactMode);
    if (interactMode) clearSelection();
  });

  $("#tabs").addEventListener("click", (e) => {
    const b = e.target.closest("button[data-tab]");
    if (!b) return;
    tab = b.dataset.tab;
    $("#tabs").querySelectorAll("button").forEach((x) => x.classList.toggle("on", x === b));
    renderPanel();
  });

  document.addEventListener("keydown", (e) => {
    const t = e.target;
    if (t && (t.tagName === "INPUT" || t.tagName === "TEXTAREA" || t.isContentEditable)) return;
    const meta = e.ctrlKey || e.metaKey;
    if (meta && e.key.toLowerCase() === "z") {
      e.preventDefault();
      e.shiftKey ? redo() : undo();
    } else if (meta && e.key.toLowerCase() === "y") {
      e.preventDefault();
      redo();
    } else if (e.key === "Escape") {
      clearSelection();
    }
  });

  window.addEventListener("beforeunload", (e) => {
    if (!dirty) return;
    // keepalive 请求尽量在关闭前送达；同时让浏览器弹出“尚未保存”确认
    saveNow();
    e.preventDefault();
    e.returnValue = "";
  });
}

/* ------------------------------------------------------------------ */
/* iframe                                                              */
/* ------------------------------------------------------------------ */
function bindFrame() {
  iframe = $("#preview");
  iframe.addEventListener("load", setupFrame);
  if (iframe.contentDocument && iframe.contentDocument.readyState === "complete") setupFrame();
}

function setupFrame() {
  try {
    doc = iframe.contentDocument;
    win = iframe.contentWindow;
  } catch (e) {
    return;
  }
  if (!doc || !win) return;
  if (doc.getElementById("__studio_style")) return; // 防止 load 与 readyState 双触发

  const style = doc.createElement("style");
  style.id = "__studio_style";
  style.textContent = `
    .__studio-hover { outline: 2px solid #6fa8ff !important; outline-offset: 2px !important; cursor: crosshair !important; }
    .__studio-selected { outline: 2px solid #e4b863 !important; outline-offset: 2px !important; }
    html.__studio-editing .reveal { opacity: 1 !important; transform: none !important; transition: none !important; }
    html.__studio-editing *, html.__studio-editing *::before, html.__studio-editing *::after { animation-duration: .001s !important; }
    html.__studio-editing { scroll-behavior: auto !important; }
    html.__studio-interact .__studio-hover, html.__studio-interact .__studio-selected { outline: none !important; }
  `;
  doc.head.appendChild(style);
  doc.documentElement.classList.add("__studio-editing");

  win.addEventListener("hashchange", onHashChange);
  // 文档页切章节用的是 history.replaceState（不会触发 hashchange），补一次通知
  if (!win.__studioHistoryPatched) {
    win.__studioHistoryPatched = true;
    for (const name of ["replaceState", "pushState"]) {
      const orig = win.history[name].bind(win.history);
      win.history[name] = function (...args) {
        orig(...args);
        setTimeout(onHashChange, 0);
      };
    }
  }
  doc.addEventListener("click", onDocClick, true);
  doc.addEventListener("dblclick", onDocDblClick, true);
  doc.addEventListener("mouseover", onDocOver, true);
  doc.addEventListener("mouseout", onDocOut, true);
  doc.addEventListener("keydown", onDocKey, true);

  try {
    win.localStorage.setItem("stic-theme", theme);
  } catch (e) {}

  waitForRoot(() => {
    ready = true;
    lastDocId = currentDocId();
    applyThemeAttr();
    applyAll();
    observeSite();
  });
}

function waitForRoot(cb) {
  let tries = 0;
  const tick = () => {
    if (doc && doc.querySelector("#root > *")) return cb();
    if (++tries > 80) return cb();
    setTimeout(tick, 80);
  };
  tick();
}

function observeSite() {
  if (!doc) return;
  // 站内切换主题时同步编辑器
  new MutationObserver(() => {
    if (settingTheme) return;
    const t = doc.documentElement.getAttribute("data-theme");
    if ((t === "dark" || t === "light") && t !== theme) {
      theme = t;
      if (styleScope !== "all") styleScope = t;
      renderTopbar();
      captureOriginals();
      applyTokens();
      applyAll();
      if (tab === "global") renderPanel();
    }
  }).observe(doc.documentElement, { attributes: true, attributeFilter: ["data-theme"] });

  // 站点重渲染（切标签、切路由）后，把文字补丁再贴一次
  new MutationObserver(() => {
    if (inlineEditing) return;
    clearTimeout(applyTimer);
    applyTimer = setTimeout(reapplyTexts, 120);
  }).observe(doc.body, { childList: true, subtree: true, characterData: true });
}

function onHashChange() {
  const next = currentPage();
  const nextDoc = currentDocId();
  if (next !== page) {
    page = next;
    clearSelection();
    renderTopbar();
    updateStatus();
  } else if (nextDoc !== lastDocId) {
    lastDocId = nextDoc;
    clearSelection();
  }
  [0, 80, 240, 700].forEach((d) => setTimeout(applyAll, d));
}

/* ------------------------------------------------------------------ */
/* 选择                                                                */
/* ------------------------------------------------------------------ */
function resolveTarget(t) {
  let el = t;
  while (el && el.nodeType !== 1) el = el.parentElement;
  while (el && el.namespaceURI && el.namespaceURI !== "http://www.w3.org/1999/xhtml") el = el.parentElement;
  if (!el || el.id === "root" || el === doc.body || el === doc.documentElement) return null;
  return el;
}

function onDocKey(e) {
  if (inlineEditing) return;
  if (e.key === "Escape") {
    e.preventDefault();
    clearSelection();
    return;
  }
  if ((e.key === "Delete" || e.key === "Backspace") && selected) {
    const t = e.target;
    if (t === doc.body || t === doc.documentElement || t === win) {
      e.preventDefault();
      setHide(selected.sel, true);
    }
  }
}

function onDocClick(e) {
  if (interactMode || inlineEditing) return;
  // 站内 #/ 链接放行，让文档目录、站内路由真的切换；
  // 按住 Ctrl / ⌘ 时只选中、不跳转，方便改链接文字。
  const link = e.target && e.target.closest ? e.target.closest("a[href]") : null;
  const href = link ? link.getAttribute("href") || "" : "";
  const routeLink = href.startsWith("#/") && !e.ctrlKey && !e.metaKey;
  if (!routeLink) {
    e.preventDefault();
    e.stopPropagation();
  }
  let el = resolveTarget(e.target);
  if (!el) return;
  if (e.altKey && el.parentElement && el.parentElement.id !== "root") el = el.parentElement;
  selectElement(el);
}

function onDocDblClick(e) {
  if (interactMode || inlineEditing) return;
  const el = resolveTarget(e.target);
  if (!el) return;
  e.preventDefault();
  e.stopPropagation();
  selectElement(el);
  const slots = textSlots(el);
  if (slots.length === 1 && el.children.length === 0) startInlineEdit(el, slots[0]);
}

let hoverEl = null;
function onDocOver(e) {
  if (interactMode || inlineEditing) return;
  const el = resolveTarget(e.target);
  if (!el || el === hoverEl) return;
  if (hoverEl) hoverEl.classList.remove("__studio-hover");
  hoverEl = el;
  if (el !== selected?.el) el.classList.add("__studio-hover");
}
function onDocOut() {
  if (hoverEl) hoverEl.classList.remove("__studio-hover");
  hoverEl = null;
}

function selectElement(el) {
  if (!el || !doc.contains(el)) return;
  if (selected?.el) selected.el.classList.remove("__studio-selected");
  el.classList.add("__studio-selected");
  selected = { el, sel: cssPath(el), docId: docsScopeFor(el) };
  renderSelectionHead();
  renderBreadcrumb();
  renderPanel();
}

function clearSelection() {
  if (selected?.el) selected.el.classList.remove("__studio-selected");
  selected = null;
  renderSelectionHead();
  renderBreadcrumb();
  renderPanel();
}

function cssPath(el) {
  const parts = [];
  let n = el;
  const root = doc.getElementById("root");
  while (n && n !== root && n.nodeType === 1) {
    let i = 1;
    let s = n;
    while ((s = s.previousElementSibling)) if (s.tagName === n.tagName) i++;
    parts.unshift(n.tagName.toLowerCase() + ":nth-of-type(" + i + ")");
    n = n.parentElement;
  }
  return "#root > " + parts.join(" > ");
}

function textSlots(el) {
  const out = [];
  for (let i = 0; i < el.childNodes.length; i++) {
    const n = el.childNodes[i];
    if (n.nodeType === 3 && n.nodeValue.trim()) out.push({ node: n, index: i, text: n.nodeValue.trim() });
  }
  return out;
}

function shortLabel(el) {
  if (!el) return "元素";
  const tag = el.tagName.toLowerCase();
  const cls = el.classList.length ? "." + el.classList[0] : "";
  const txt = (el.textContent || "").replace(/\s+/g, " ").trim().slice(0, 18);
  return `<${tag}${cls}>` + (txt ? " " + txt : "");
}

function renderSelectionHead() {
  const title = $("#selTitle");
  const path = $("#selPath");
  if (!selected) {
    title.innerHTML = '<span class="empty">未选中元素</span>';
    path.textContent = "在左侧页面里点一下要改的地方";
    return;
  }
  const el = selected.el;
  title.innerHTML = `<span class="tag">&lt;${esc(el.tagName.toLowerCase())}&gt;</span><span class="name">${esc((el.textContent || "").replace(/\s+/g, " ").trim().slice(0, 42) || "（无文字）")}</span>`;
  path.textContent = selected.sel;
}

function renderBreadcrumb() {
  const box = $("#crumbs");
  if (!selected) {
    box.innerHTML = '<span style="color:#4a5b73">点页面上的任意元素开始修改</span>';
    return;
  }
  const chain = [];
  let n = selected.el;
  const root = doc.getElementById("root");
  while (n && n !== root) {
    chain.unshift(n);
    n = n.parentElement;
  }
  chain.unshift(root);
  box.innerHTML = chain.map((el, i) => {
    const label = el.id ? "#" + el.id : el.tagName.toLowerCase() + (el.classList.length ? "." + el.classList[0] : "");
    return `<button class="crumb ${i === chain.length - 1 ? "last" : ""}" data-idx="${i}">${esc(label)}</button>`;
  }).join('<span class="sep">›</span>');
  box.querySelectorAll(".crumb").forEach((b) => {
    b.onclick = () => {
      const el = chain[Number(b.dataset.idx)];
      if (el && el !== root) selectElement(el);
    };
  });
}

/* ------------------------------------------------------------------ */
/* 文字内联编辑                                                        */
/* ------------------------------------------------------------------ */
function startInlineEdit(el, slot) {
  inlineEditing = true;
  const original = slot.node.nodeValue;
  el.setAttribute("contenteditable", "true");
  el.classList.add("__studio-selected");
  el.focus();
  const range = doc.createRange();
  range.selectNodeContents(el);
  const sel = win.getSelection();
  sel.removeAllRanges();
  sel.addRange(range);

  const finish = (commit) => {
    el.removeEventListener("keydown", onKey);
    el.removeEventListener("blur", onBlur);
    el.removeAttribute("contenteditable");
    inlineEditing = false;
    const text = (el.textContent || "").replace(/\s+/g, " ").trim();
    if (commit && text && text !== original.trim()) {
      el.textContent = text;
      setTextEdit(selected.sel, 0, text);
    } else {
      el.textContent = original;
    }
    if (doc.querySelector(".__studio-selected") !== el) el.classList.remove("__studio-selected");
    renderPanel();
  };
  const onKey = (e) => {
    if (e.key === "Escape") {
      e.preventDefault();
      e.stopPropagation();
      finish(false);
    } else if (e.key === "Enter") {
      e.preventDefault();
      e.stopPropagation();
      finish(true);
    }
  };
  const onBlur = () => finish(true);
  el.addEventListener("keydown", onKey, true);
  el.addEventListener("blur", onBlur, true);
}

/* ------------------------------------------------------------------ */
/* 补丁模型                                                            */
/* ------------------------------------------------------------------ */
function currentPage() {
  const h = (win && win.location.hash) || location.hash || "";
  const p = h.replace(/^#\/?/, "").split("/")[0];
  return ["about", "docs", "license"].includes(p) ? p : "home";
}

// 文档页是「一次只渲染一章」，各章 DOM 路径完全相同；必须把章节 id 也当成作用域，
// 否则在 A 章做的文字修改会被贴到 B 章（2026-11-27 的串页事故）。
function currentDocId() {
  const h = (win && win.location.hash) || location.hash || "";
  if (currentPage() !== "docs") return "";
  const m = h.match(/^#?\/?docs\/([\w-]+)/);
  return m ? m[1] : "what";
}

function docsScopeFor(el) {
  if (currentPage() !== "docs" || !el || !el.closest) return "";
  return el.closest(".doc-body") ? currentDocId() : "";
}

function editKey(e) {
  return [e.page, e.sel, e.kind, e.prop || "", e.nodeIndex ?? "", e.theme || "", e.attr || "", e.docId || ""].join("|");
}

function editApplies(e) {
  if (e.page !== currentPage()) return false;
  if (e.page === "docs" && e.docId && e.docId !== currentDocId()) return false;
  return themeMatch(e.theme);
}

function findEdit(e) {
  const k = editKey(e);
  return state.edits.find((x) => editKey(x) === k);
}

function upsert(e) {
  const cur = findEdit(e);
  if (cur) {
    cur.value = e.value;
    return cur;
  }
  const edit = { id: uid(), ...e };
  state.edits.push(edit);
  return edit;
}

function removeEdit(id) {
  const i = state.edits.findIndex((e) => e.id === id);
  if (i >= 0) state.edits.splice(i, 1);
  markDirty();
  applyAll();
  renderPanel();
  updateStatus();
}

function setTextEdit(sel, nodeIndex, value) {
  pushUndo("text:" + sel + nodeIndex);
  const el = doc.querySelector(sel);
  const docId = docsScopeFor(el);
  upsert({ page: currentPage(), docId, sel, kind: "text", nodeIndex, value, theme: "all", label: shortLabel(el).replace(/<[^>]+>/g, "").trim() });
  const node = el && el.childNodes[nodeIndex];
  if (node && node.nodeType === 3) {
    touchedTexts.set(node, touchedTexts.get(node) ?? node.nodeValue);
    node.nodeValue = value;
  }
  markDirty();
  updateStatus();
}

function setStyleEdit(prop, value) {
  if (!selected) return;
  pushUndo("style:" + selected.sel + prop);
  const themeScope = styleScope;
  const docId = selected.docId || "";
  if (value === "" || value == null) {
    const cur = findEdit({ page: currentPage(), docId, sel: selected.sel, kind: "style", prop, theme: themeScope });
    if (cur) removeEdit(cur.id);
    else applyAll();
    return;
  }
  upsert({
    page: currentPage(), docId, sel: selected.sel, kind: "style", prop, value: String(value), theme: themeScope,
    label: shortLabel(selected.el).replace(/<[^>]+>/g, "").trim()
  });
  applyStyle(selected.el, prop, String(value));
  markDirty();
  updateStatus();
}

function setHide(sel, hidden) {
  pushUndo("hide:" + sel);
  const el = doc.querySelector(sel);
  const docId = docsScopeFor(el);
  const cur = findEdit({ page: currentPage(), docId, sel, kind: "hide", theme: "all" });
  if (hidden && !cur) {
    upsert({ page: currentPage(), docId, sel, kind: "hide", theme: "all", value: "1", label: "隐藏元素" });
  } else if (!hidden && cur) {
    const i = state.edits.indexOf(cur);
    state.edits.splice(i, 1);
  }
  if (el) {
    if (hidden) {
      touchedStyles.set(el, touchedStyles.get(el) ?? el.getAttribute("style") ?? "");
      el.style.setProperty("display", "none", "important");
    } else {
      el.style.removeProperty("display");
    }
  }
  markDirty();
  updateStatus();
  renderPanel();
}

function setAttrEdit(sel, attr, value) {
  pushUndo("attr:" + sel + attr);
  const el = doc.querySelector(sel);
  const docId = docsScopeFor(el);
  if (!value) {
    const cur = state.edits.find((e) => e.page === currentPage() && (e.docId || "") === docId && e.sel === sel && e.kind === "attr" && e.attr === attr);
    if (cur) {
      state.edits.splice(state.edits.indexOf(cur), 1);
      if (el) restoreAttr(el, attr);
    }
  } else {
    upsert({ page: currentPage(), docId, sel, kind: "attr", attr, value, theme: "all", label: attr });
    if (el) {
      touchedAttrs.set(el, touchedAttrs.get(el) || {});
      if (!(attr in touchedAttrs.get(el))) touchedAttrs.get(el)[attr] = el.getAttribute(attr);
      el.setAttribute(attr, value);
    }
  }
  markDirty();
  updateStatus();
}

function restoreAttr(el, attr) {
  const rec = touchedAttrs.get(el);
  if (rec && attr in rec) {
    if (rec[attr] == null) el.removeAttribute(attr);
    else el.setAttribute(attr, rec[attr]);
    delete rec[attr];
  }
}

/* ------------------------------------------------------------------ */
/* 应用补丁                                                            */
/* ------------------------------------------------------------------ */
function themeMatch(t) {
  return !t || t === "all" || t === theme;
}

function applyAll() {
  if (!doc) return;
  restoreTouched();
  applyTokens();
  for (const e of state.edits) {
    if (!editApplies(e)) continue;
    applyEdit(e);
  }
  updateStatus();
}

function applyEdit(e) {
  let el;
  try {
    el = doc.querySelector(e.sel);
  } catch {
    return;
  }
  if (!el) return;
  if (e.kind === "style") {
    applyStyle(el, e.prop, e.value);
  } else if (e.kind === "hide") {
    touchedStyles.set(el, touchedStyles.get(el) ?? el.getAttribute("style") ?? "");
    el.style.setProperty("display", "none", "important");
  } else if (e.kind === "text") {
    const node = el.childNodes[e.nodeIndex];
    if (node && node.nodeType === 3 && node.nodeValue !== e.value) {
      touchedTexts.set(node, touchedTexts.get(node) ?? node.nodeValue);
      node.nodeValue = e.value;
    }
  } else if (e.kind === "attr") {
    let v = e.value;
    if (el.getAttribute(e.attr) !== v) {
      touchedAttrs.set(el, touchedAttrs.get(el) || {});
      const rec = touchedAttrs.get(el);
      if (!(e.attr in rec)) rec[e.attr] = el.getAttribute(e.attr);
      el.setAttribute(e.attr, v);
    }
  }
}

function applyStyle(el, prop, value) {
  touchedStyles.set(el, touchedStyles.get(el) ?? el.getAttribute("style") ?? "");
  el.style.setProperty(prop, value, "important");
}

function reapplyTexts() {
  if (!doc || inlineEditing) return;
  for (const e of state.edits) {
    if (!editApplies(e)) continue;
    if (e.kind !== "text" && e.kind !== "attr") continue;
    try {
      applyEdit(e);
    } catch (err) {}
  }
}

function restoreTouched() {
  for (const [el, orig] of touchedStyles) {
    if (orig === "") el.removeAttribute("style");
    else el.setAttribute("style", orig);
  }
  touchedStyles.clear();
  for (const [node, orig] of touchedTexts) {
    if (node && node.nodeValue !== orig) node.nodeValue = orig;
  }
  touchedTexts.clear();
  for (const [el, rec] of touchedAttrs) {
    for (const [attr, val] of Object.entries(rec)) {
      if (val == null) el.removeAttribute(attr);
      else el.setAttribute(attr, val);
    }
  }
  touchedAttrs.clear();
}

/* ------------------------------------------------------------------ */
/* 主题令牌                                                            */
/* ------------------------------------------------------------------ */
function applyThemeAttr() {
  if (!doc) return;
  settingTheme = true;
  doc.documentElement.setAttribute("data-theme", theme);
  settingTheme = false;
}

function captureOriginals() {
  if (!doc) return;
  for (const p of ALL_TOKEN_PROPS) {
    if (tokenOriginals[theme][p] == null) {
      tokenOriginals[theme][p] = win.getComputedStyle(doc.documentElement).getPropertyValue(p).trim();
    }
  }
}

function applyTokens() {
  if (!doc) return;
  for (const p of ALL_TOKEN_PROPS) doc.documentElement.style.removeProperty(p);
  captureOriginals();
  for (const t of state.tokens) {
    if (t.theme === theme) doc.documentElement.style.setProperty(t.prop, t.value);
  }
}

function tokenValue(prop) {
  const edit = state.tokens.find((t) => t.theme === theme && t.prop === prop);
  if (edit) return edit.value;
  return tokenOriginals[theme][prop] ?? (win ? win.getComputedStyle(doc.documentElement).getPropertyValue(prop).trim() : "");
}

function setToken(prop, value) {
  pushUndo("token:" + prop);
  const i = state.tokens.findIndex((t) => t.theme === theme && t.prop === prop);
  if (!value || value === tokenOriginals[theme][prop]) {
    if (i >= 0) state.tokens.splice(i, 1);
    doc.documentElement.style.removeProperty(prop);
  } else {
    if (i >= 0) state.tokens[i].value = value;
    else state.tokens.push({ id: uid(), theme, prop, value });
    doc.documentElement.style.setProperty(prop, value);
  }
  markDirty();
  if (tab === "global") renderPanel();
}

/* ------------------------------------------------------------------ */
/* 顶栏 / 状态                                                         */
/* ------------------------------------------------------------------ */
function renderTopbar() {
  $("#pages").querySelectorAll("button").forEach((b) => b.classList.toggle("on", b.dataset.page === currentPage()));
  $("#themeSeg").querySelectorAll("button").forEach((b) => b.classList.toggle("on", b.dataset.theme === theme));
  $("#pageHint").textContent = PAGES.find((p) => p.id === currentPage())?.label || "首页";
  $("#undo").disabled = undoStack.length === 0;
  $("#redo").disabled = redoStack.length === 0;
}

function updateStatus() {
  $("#editCount").textContent = state.edits.length + state.tokens.length + " 处修改";
  $("#undo").disabled = undoStack.length === 0;
  $("#redo").disabled = redoStack.length === 0;
}

function saveDraft() {
  clearTimeout(draftTimer);
  draftTimer = setTimeout(() => {
    try {
      localStorage.setItem(DRAFT_KEY, JSON.stringify({
        at: Date.now(),
        state: { v: 1, edits: state.edits, tokens: state.tokens }
      }));
    } catch {}
  }, 250);
}

function setSaveStatus(text, isDirty) {
  const el = $("#saveState");
  if (!el) return;
  el.textContent = text;
  el.classList.toggle("dirty", !!isDirty);
}

function markDirty() {
  dirty = true;
  changeSeq++;
  setSaveStatus("未保存", true);
  saveDraft();
  clearTimeout(saveTimer);
  saveTimer = setTimeout(saveNow, 500);
}

async function saveNow() {
  if (saving) {
    saveQueued = true;
    return false;
  }
  if (!dirty) return true;
  saving = true;
  const seq = changeSeq;
  // 先序列化，避免请求途中又被改掉
  const payload = JSON.stringify(state);
  try {
    const r = await fetch(API.state, {
      method: "PUT",
      headers: { "Content-Type": "application/json" },
      body: payload,
      keepalive: true
    });
    if (!r.ok) throw new Error("HTTP " + r.status);
    await r.json().catch(() => null);
    retryDelay = 0;
    if (seq === changeSeq) {
      dirty = false;
      const t = new Date().toLocaleTimeString("zh-CN", { hour12: false, hour: "2-digit", minute: "2-digit" });
      setSaveStatus("已保存 " + t, false);
      try { localStorage.removeItem(DRAFT_KEY); } catch {}
    } else {
      // 保存期间又有新修改：不把它误标成已保存
      dirty = true;
      saveQueued = true;
      setSaveStatus("有新修改…", true);
    }
    return true;
  } catch (e) {
    dirty = true;
    setSaveStatus("保存失败，重试中…", true);
    retryDelay = Math.min(30000, retryDelay ? retryDelay * 2 : 1500);
    clearTimeout(saveTimer);
    saveTimer = setTimeout(saveNow, retryDelay);
    return false;
  } finally {
    saving = false;
    if (saveQueued && !retryDelay && dirty) {
      saveQueued = false;
      clearTimeout(saveTimer);
      saveTimer = setTimeout(saveNow, 80);
    } else {
      saveQueued = false;
    }
  }
}

// 导出前尽量把当前状态写进磁盘；即使失败，导出也会带上内存状态
async function flushSave(ms = 6000) {
  const t0 = Date.now();
  while (Date.now() - t0 < ms) {
    if (!dirty && !saving) return true;
    await saveNow();
    if (!dirty && !saving) return true;
    await new Promise((r) => setTimeout(r, 400));
  }
  return !dirty;
}

/* ------------------------------------------------------------------ */
/* 撤销重做                                                            */
/* ------------------------------------------------------------------ */
function snapshot() {
  return JSON.stringify({ edits: state.edits, tokens: state.tokens });
}

function pushUndo(key) {
  const now = Date.now();
  if (key && lastPush.key === key && now - lastPush.at < 900) {
    lastPush.at = now;
    return;
  }
  lastPush = { key: key || String(now), at: now };
  undoStack.push(snapshot());
  if (undoStack.length > 60) undoStack.shift();
  redoStack = [];
  updateStatus();
}

function restoreSnapshot(s) {
  const o = JSON.parse(s);
  state.edits = o.edits;
  state.tokens = o.tokens;
  applyAll();
  renderPanel();
  markDirty();
  updateStatus();
}

function undo() {
  if (!undoStack.length) return;
  redoStack.push(snapshot());
  restoreSnapshot(undoStack.pop());
}

function redo() {
  if (!redoStack.length) return;
  undoStack.push(snapshot());
  restoreSnapshot(redoStack.pop());
}

/* ------------------------------------------------------------------ */
/* 页面切换                                                            */
/* ------------------------------------------------------------------ */
function setPage(id) {
  const target = PAGES.find((p) => p.id === id);
  if (!target || !win) return;
  if (currentPage() === id) {
    win.scrollTo({ top: 0 });
    return;
  }
  win.location.hash = target.hash;
}

function setTheme(t) {
  theme = t;
  if (styleScope !== "all") styleScope = t;
  try {
    win.localStorage.setItem("stic-theme", t);
  } catch (e) {}
  applyThemeAttr();
  renderTopbar();
  applyAll();
  if (tab === "global") renderPanel();
}

/* ------------------------------------------------------------------ */
/* 面板                                                                */
/* ------------------------------------------------------------------ */
function renderPanel() {
  const body = $("#tabBody");
  if (tab === "global") {
    body.innerHTML = globalHTML();
    bindGlobal();
    return;
  }
  if (tab === "history") {
    body.innerHTML = historyHTML();
    bindHistory();
    return;
  }
  if (!selected) {
    body.innerHTML = emptyHTML();
    return;
  }
  if (tab === "content") {
    body.innerHTML = contentHTML();
    bindContent();
  } else {
    body.innerHTML = styleHTML();
    bindStyle();
  }
}

function emptyHTML() {
  return `<div class="empty-state">
    <span class="big">◎</span>
    在左侧页面里点选任意元素<br />
    然后在这里改文字、颜色、间距
    <div class="hint">
      <kbd>双击</kbd> 直接改文字 · <kbd>Alt</kbd>+单击 选父级<br />
      改完点右上角「生成成品」，整个文件夹覆盖上传即可
    </div>
  </div>`;
}

/* ---------------- 内容 ---------------- */
function contentHTML() {
  const el = selected.el;
  const tag = el.tagName.toLowerCase();
  const slots = textSlots(el);
  let html = "";

  if (tag === "img") {
    const src = el.getAttribute("src") || "";
    html += `<div class="section-title">图片</div>
      <div style="border:1px solid var(--line);border-radius:8px;padding:8px;margin-bottom:10px;background:#0a111c;text-align:center">
        <img src="${esc(src)}" style="max-width:100%;max-height:150px;border-radius:4px" />
      </div>
      <div class="field"><label>图片地址</label>${textField("imgSrc", src)}</div>
      <button class="btn block" id="uploadImg">上传本地图片替换</button>
      <input type="file" id="imgFile" accept="image/*" hidden />
      <div class="field" style="margin-top:12px"><label>描述文字（alt）</label>${textField("imgAlt", el.getAttribute("alt") || "")}</div>`;
  } else if (slots.length) {
    html += `<div class="section-title">文字</div>`;
    if (slots.length === 1) {
      html += `<div class="field"><label>内容</label>
        <textarea id="text0" rows="3" placeholder="输入新的文字">${esc(slots[0].text)}</textarea></div>
        <div class="hint">默认只改这一处，页面其余内容不动。</div>`;
    } else {
      slots.forEach((s, i) => {
        html += `<div class="field"><label>第 ${i + 1} 段</label>
          <textarea id="text${i}" rows="2">${esc(s.text)}</textarea></div>`;
      });
    }
  } else if (el.children.length) {
    const kids = Array.from(el.children).filter((c) => textSlots(c).length || c.tagName === "IMG").slice(0, 6);
    html += `<div class="section-title">内容</div>
      <div class="hint" style="margin:0 0 10px">这个元素内部还有图标/子元素，不能整段替换。点下面的小元素单独改：</div>`;
    html += kids.map((k, i) => `<button class="btn block" style="margin-bottom:6px;text-align:left" data-child="${i}">
      &lt;${esc(k.tagName.toLowerCase())}&gt; ${esc((k.textContent || "").replace(/\s+/g, " ").trim().slice(0, 30) || "图片")}
    </button>`).join("");
  } else {
    html += `<div class="hint">这个元素没有可编辑的文字。</div>`;
  }

  if (tag === "a") {
    const href = el.getAttribute("href") || "";
    html += `<div class="section-title">链接</div>
      <div class="field"><label>跳转地址</label>${textField("linkHref", href)}</div>`;
    if (href.startsWith("#/")) {
      html += `<div class="hint">点这个链接会直接切换页面/章节；只想选中不跳转时，按住 <kbd>Ctrl</kbd> 再点。</div>`;
    }
  }

  html += `<div class="section-title">显示</div>
    <label class="toggle"><span>隐藏这个元素</span><input type="checkbox" id="hideToggle" ${isHidden(selected.sel) ? "checked" : ""} /></label>
    <div class="hint">隐藏只在成品中生效，编辑时仍可在「修改」列表里找回。</div>`;

  return html;
}

function textField(id, value) {
  return `<input type="text" id="${id}" value="${esc(value)}" spellcheck="false" />`;
}

function bindContent() {
  const el = selected.el;
  const slots = textSlots(el);

  slots.forEach((s, i) => {
    const ta = $("#text" + i);
    if (!ta) return;
    ta.addEventListener("input", () => {
      setTextEdit(selected.sel, s.index, ta.value);
    });
  });

  const kids = document.querySelectorAll("[data-child]");
  kids.forEach((b) => {
    b.onclick = () => {
      const k = el.children[Number(b.dataset.child)];
      if (k) selectElement(k);
    };
  });

  const imgSrc = $("#imgSrc");
  if (imgSrc) {
    imgSrc.addEventListener("input", () => setAttrEdit(selected.sel, "src", imgSrc.value.trim()));
    $("#imgAlt")?.addEventListener("input", (e) => setAttrEdit(selected.sel, "alt", e.target.value));
    $("#uploadImg").onclick = () => $("#imgFile").click();
    $("#imgFile").onchange = async (e) => {
      const f = e.target.files[0];
      if (!f) return;
      const buf = await f.arrayBuffer();
      const r = await fetch(API.upload + "?name=" + encodeURIComponent(f.name), { method: "POST", body: buf });
      const j = await r.json();
      if (j.url) {
        setAttrEdit(selected.sel, "src", j.url);
        renderPanel();
        toast("图片已替换（生成成品时会一起打包）");
      } else {
        toast(j.error || "上传失败");
      }
    };
  }

  $("#linkHref")?.addEventListener("input", (e) => setAttrEdit(selected.sel, "href", e.target.value.trim()));
  $("#hideToggle")?.addEventListener("change", (e) => setHide(selected.sel, e.target.checked));
}

function isHidden(sel) {
  return state.edits.some((e) => e.page === currentPage() && e.sel === sel && e.kind === "hide" && (!e.docId || e.docId === currentDocId()));
}

/* ---------------- 样式 ---------------- */
function styleHTML() {
  const el = selected.el;
  const scopeLabel = { dark: "深色", light: "浅色", all: "两套" }[styleScope];
  let html = `<div class="field"><label>作用范围 <span class="unit">${scopeLabel === "两套" ? "深色 + 浅色" : "仅" + scopeLabel + "主题"}</span></label>
    <div class="segbtns" id="scopeSeg">
      <button data-scope="dark" class="${styleScope === "dark" ? "on" : ""}">深色</button>
      <button data-scope="light" class="${styleScope === "light" ? "on" : ""}">浅色</button>
      <button data-scope="all" class="${styleScope === "all" ? "on" : ""}">两套</button>
    </div>
    <div class="hint">只改当前主题更安全；想让两套都变就选「两套」。</div>
  </div>`;

  html += `<div class="section-title">排版与颜色</div>`;
  for (const c of STYLE_CONTROLS) {
    html += styleRow(c, el);
  }

  html += `<div class="section-title">操作</div>
    <button class="btn block" id="clearStyles">清除这个元素的所有样式修改</button>`;
  return html;
}

function styleRow(c, el) {
  const edit = state.edits.find((e) => e.page === currentPage() && (e.docId || "") === (selected.docId || "") && e.sel === selected.sel && e.kind === "style" && e.prop === c.prop && (e.theme || "all") === styleScope);
  const computed = win.getComputedStyle(el).getPropertyValue(c.prop).trim();
  const cur = edit ? edit.value : computed;
  const has = !!edit;

  let control = "";
  if (c.type === "number") {
    const v = parseFloat(cur) || "";
    control = `<div class="inputrow"><input type="number" data-prop="${c.prop}" value="${esc(v)}" min="${c.min}" max="${c.max}" step="${c.step}" /><span class="unit" style="align-self:center">${c.unit}</span></div>`;
  } else if (c.type === "select") {
    control = `<select data-prop="${c.prop}">${c.options.map(([v, l]) => `<option value="${v}" ${String(cur) === v ? "selected" : ""}>${l}</option>`).join("")}</select>`;
  } else if (c.type === "range") {
    control = `<div class="inputrow"><input type="range" data-prop="${c.prop}" min="${c.min}" max="${c.max}" step="${c.step}" value="${esc(parseFloat(cur) || 1)}" /><span class="unit" style="align-self:center;min-width:30px">${esc(parseFloat(cur) || 1)}</span></div>`;
  } else if (c.type === "seg") {
    control = `<div class="segbtns">${c.options.map(([v, l]) => `<button type="button" data-prop="${c.prop}" data-val="${v}" class="${normalizeAlign(cur) === v ? "on" : ""}">${l}</button>`).join("")}</div>`;
  } else if (c.type === "color") {
    const hex = toHex(cur);
    control = `<div class="color-row">
      <input type="color" data-color="${c.prop}" value="${hex || "#000000"}" />
      <input type="text" data-prop="${c.prop}" value="${esc(cur)}" spellcheck="false" />
    </div>`;
  } else {
    control = `<input type="text" data-prop="${c.prop}" value="${esc(cur)}" placeholder="${c.placeholder || ""}" spellcheck="false" />`;
  }

  return `<div class="field" data-field="${c.prop}">
    <label>${c.label} ${has ? `<button class="clear" data-clear="${c.prop}" title="恢复默认">↺</button>` : ""}</label>
    ${control}
  </div>`;
}

function normalizeAlign(v) {
  if (v === "start") return "left";
  if (v === "end") return "right";
  return v;
}

function bindStyle() {
  $("#scopeSeg").addEventListener("click", (e) => {
    const b = e.target.closest("button[data-scope]");
    if (!b) return;
    styleScope = b.dataset.scope;
    renderPanel();
  });

  $("#tabBody").querySelectorAll("[data-prop]").forEach((inp) => {
    if (inp.tagName === "BUTTON") {
      inp.addEventListener("click", () => {
        setStyleEdit(inp.dataset.prop, inp.dataset.val);
        renderPanel();
      });
      return;
    }
    const prop = inp.dataset.prop;
    const handler = () => {
      let v = inp.value;
      if (inp.type === "number" || inp.type === "range") {
        v = v === "" ? "" : String(v) + (prop === "opacity" ? "" : "px");
        if (prop === "opacity") v = inp.value;
      }
      setStyleEdit(prop, v);
      const field = inp.closest(".field");
      if (field && inp.type !== "range") field.querySelector("label")?.classList.add("changed");
    };
    inp.addEventListener("input", handler);
    inp.addEventListener("change", handler);
  });

  $("#tabBody").querySelectorAll("[data-color]").forEach((ci) => {
    ci.addEventListener("input", () => {
      const prop = ci.dataset.color;
      setStyleEdit(prop, ci.value);
      const txt = $(`[data-prop="${prop}"]`);
      if (txt) txt.value = ci.value;
      renderPanelThrottled();
    });
  });

  $("#tabBody").querySelectorAll("[data-clear]").forEach((b) => {
    b.onclick = () => {
      const prop = b.dataset.clear;
      const cur = state.edits.find((e) => e.page === currentPage() && (e.docId || "") === (selected.docId || "") && e.sel === selected.sel && e.kind === "style" && e.prop === prop && (e.theme || "all") === styleScope);
      if (cur) removeEdit(cur.id);
      renderPanel();
    };
  });

  $("#clearStyles").onclick = () => {
    const before = state.edits.length;
    state.edits = state.edits.filter((e) => !(e.page === currentPage() && (e.docId || "") === (selected.docId || "") && e.sel === selected.sel && e.kind === "style"));
    if (state.edits.length !== before) {
      pushUndo("clearStyles:" + selected.sel);
      markDirty();
      applyAll();
      renderPanel();
      toast("已清除该元素的样式修改");
    }
  };
}

let panelThrottle = 0;
function renderPanelThrottled() {
  clearTimeout(panelThrottle);
  panelThrottle = setTimeout(() => {
    if (tab === "style") renderPanel();
  }, 350);
}

/* ---------------- 全局 ---------------- */
function globalHTML() {
  let html = `<div class="section-title">正在编辑：${theme === "dark" ? "深色" : "浅色"}主题</div>
    <div class="hint" style="margin-top:-4px">切顶栏的「深/浅」可以改另一套。改的是整站设计令牌，影响所有页面。</div>`;
  for (const g of TOKEN_GROUPS) {
    html += `<div class="token-group"><h4>${g.name}</h4>`;
    for (const [prop, label] of g.items) {
      const val = tokenValue(prop);
      const hex = toHex(val);
      html += `<div class="token">
        <span class="sw" style="background:${esc(val)}"></span>
        <label title="${prop}">${label}<code>${prop}</code></label>
        <input type="text" value="${esc(val)}" data-token-text="${prop}" spellcheck="false" />
        <button class="reset" data-token-reset="${prop}" title="恢复默认">↺</button>
        <input type="color" value="${hex || "#000000"}" data-token-color="${prop}" style="display:none" />
      </div>`;
    }
    html += `</div>`;
  }
  html += `<button class="btn block ghost" id="resetTokens">恢复全部令牌默认值</button>`;
  return html;
}

function bindGlobal() {
  $("#tabBody").querySelectorAll("[data-token-text]").forEach((inp) => {
    inp.addEventListener("change", () => {
      setToken(inp.dataset.tokenText, inp.value.trim());
    });
  });
  $("#tabBody").querySelectorAll(".sw").forEach((sw) => {
    sw.style.cursor = "pointer";
    sw.onclick = () => {
      const row = sw.closest(".token");
      row.querySelector("[data-token-color]").click();
    };
  });
  $("#tabBody").querySelectorAll("[data-token-color]").forEach((ci) => {
    ci.addEventListener("input", () => setToken(ci.dataset.tokenColor, ci.value));
  });
  $("#tabBody").querySelectorAll("[data-token-reset]").forEach((b) => {
    b.onclick = () => setToken(b.dataset.tokenReset, "");
  });
  $("#resetTokens").onclick = () => {
    if (!state.tokens.length) return;
    pushUndo("resetTokens");
    state.tokens = [];
    applyTokens();
    markDirty();
    renderPanel();
    toast("已恢复默认配色");
  };
}

/* ---------------- 修改记录 ---------------- */
function historyHTML() {
  const versions = `<div class="section-title" style="margin-top:18px">历史版本</div>
    <button class="btn block" id="openVersions">查看 / 恢复历史版本</button>
    <div class="hint">每次保存都会留一份快照（最近 400 份）。自动保存失败也能从这里找回。</div>`;
  if (!state.edits.length) {
    return `<div class="empty-state"><span class="big">◇</span>还没有任何修改<br /><span class="hint">选个元素，改改看</span></div>` + versions;
  }
  const order = [...state.edits].reverse();
  return order.map((e) => {
    const p = PAGES.find((x) => x.id === e.page)?.label || e.page;
    const what = e.kind === "text" ? "文字" : e.kind === "hide" ? "隐藏" : e.kind === "attr" ? (e.attr === "src" ? "图片" : e.attr === "href" ? "链接" : e.attr) : propLabel(e.prop);
    const preview = e.kind === "text" ? String(e.value).slice(0, 26) : e.kind === "style" ? `${e.prop}: ${String(e.value).slice(0, 20)}` : "";
    const themeBadge = e.theme === "dark" ? "深" : e.theme === "light" ? "浅" : "";
    return `<div class="edit-item ${e.theme === "light" ? "theme-light" : ""}" data-id="${e.id}">
      <span class="dot"></span>
      <div class="txt"><b>${esc(p)} · ${esc(e.label || "元素")} · ${esc(what)}${themeBadge ? `<span class="badge-theme">${themeBadge}</span>` : ""}</b><small>${esc(preview)}</small></div>
      <button class="del" data-del="${e.id}" title="删除">✕</button>
    </div>`;
  }).join("") + `<button class="btn block danger" id="clearAll" style="margin-top:14px">清空全部修改</button>` + versions;
}

function propLabel(prop) {
  const map = {
    "font-size": "字号", "font-weight": "字重", color: "文字颜色", "background-color": "背景颜色",
    "line-height": "行高", "letter-spacing": "字间距", padding: "内边距", margin: "外边距",
    "border-radius": "圆角", border: "边框", "box-shadow": "阴影", opacity: "不透明度",
    "max-width": "最大宽度", "text-align": "对齐", transform: "变换", display: "显示"
  };
  return map[prop] || prop;
}

function bindHistory() {
  $("#tabBody").querySelectorAll(".edit-item").forEach((item) => {
    item.onclick = (ev) => {
      if (ev.target.closest("[data-del]")) return;
      const e = state.edits.find((x) => x.id === item.dataset.id);
      if (e) jumpTo(e);
    };
  });
  $("#tabBody").querySelectorAll("[data-del]").forEach((b) => {
    b.onclick = (ev) => {
      ev.stopPropagation();
      removeEdit(b.dataset.del);
    };
  });
  const clearAll = $("#clearAll");
  if (clearAll) clearAll.onclick = () => {
    if (!state.edits.length) return;
    if (!confirm("确定清空全部修改？此操作可以用 Ctrl+Z 撤销。")) return;
    pushUndo("clearAll");
    state.edits = [];
    applyAll();
    markDirty();
    renderPanel();
    toast("已清空全部修改");
  };
  const open = $("#openVersions");
  if (open) open.onclick = showVersions;
}

async function showVersions() {
  let items = [];
  try {
    const j = await fetch("/api/history").then((r) => r.json());
    items = Array.isArray(j.items) ? j.items : [];
  } catch (e) {
    toast("读取历史版本失败");
    return;
  }
  const rows = items.map((it) => {
    const t = it.updatedAt ? new Date(it.updatedAt).toLocaleString("zh-CN", { hour12: false }) : "未知时间";
    return `<div class="edit-item">
      <div class="txt"><b>${esc(t)}</b><small>${it.edits} 处文字/样式 · ${it.tokens} 个令牌</small></div>
      <button class="btn" data-restore="${esc(it.file)}">恢复</button>
    </div>`;
  }).join("");
  $("#modalCard").innerHTML = `<h3>历史版本</h3>
    <p>选一个时间点恢复。恢复会覆盖当前修改；如果现在这一版还要，先用「生成成品」导出一份。</p>
    <div style="max-height:340px;overflow:auto;border:1px solid var(--line);border-radius:8px;padding:4px 8px">${rows || '<p class="hint">还没有历史版本。改点东西并保存后就会开始记录。</p>'}</div>
    <div class="actions"><button class="primary" id="mClose">关闭</button></div>`;
  $("#modal").classList.add("show");
  $("#mClose").onclick = () => $("#modal").classList.remove("show");
  $("#modal").onclick = (e) => { if (e.target.id === "modal") $("#modal").classList.remove("show"); };
  $("#modalCard").querySelectorAll("[data-restore]").forEach((b) => {
    b.onclick = () => restoreVersion(b.dataset.restore);
  });
}

async function restoreVersion(file) {
  if (!confirm("恢复这个历史版本？当前修改会被覆盖。")) return;
  try {
    const r = await fetch("/api/restore", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ file })
    });
    const j = await r.json();
    if (!j.ok) throw new Error(j.error || "恢复失败");
    state.edits = j.state.edits || [];
    state.tokens = j.state.tokens || [];
    state.updatedAt = j.state.updatedAt || Date.now();
    dirty = false;
    changeSeq++;
    try { localStorage.removeItem(DRAFT_KEY); } catch {}
    applyAll();
    renderPanel();
    renderTopbar();
    updateStatus();
    setSaveStatus("已恢复历史版本", false);
    $("#modal").classList.remove("show");
    toast("已恢复，建议先预览再上传");
  } catch (e) {
    toast("恢复失败：" + e.message);
  }
}

async function jumpTo(e) {
  if (e.page !== currentPage()) {
    setPage(e.page);
    await new Promise((r) => setTimeout(r, 500));
  }
  if (e.page === "docs" && e.docId) {
    const want = "#/docs/" + e.docId;
    if (win.location.hash !== want) {
      win.location.hash = want;
      lastDocId = e.docId;
      await new Promise((r) => setTimeout(r, 400));
    }
  }
  if (e.theme && e.theme !== "all" && e.theme !== theme) setTheme(e.theme);
  await new Promise((r) => setTimeout(r, 200));
  let el = null;
  try {
    el = doc.querySelector(e.sel);
  } catch {}
  if (el) {
    selectElement(el);
    tab = "content";
    $("#tabs").querySelectorAll("button").forEach((x) => x.classList.toggle("on", x.dataset.tab === "content"));
    renderPanel();
  } else {
    toast("这个元素在页面里找不到了，可能站点结构变了");
  }
}

/* ------------------------------------------------------------------ */
/* 工具                                                                */
/* ------------------------------------------------------------------ */
function toHex(v) {
  if (!v) return null;
  if (/^#[0-9a-f]{6}$/i.test(v)) return v;
  const m = String(v).match(/rgba?\(([^)]+)\)/i);
  if (!m) return null;
  const p = m[1].split(",").map((x) => parseFloat(x));
  if (p.length > 3 && p[3] < 1) return null;
  return "#" + p.slice(0, 3).map((x) => Math.max(0, Math.min(255, Math.round(x))).toString(16).padStart(2, "0")).join("");
}

let toastTimer = 0;
function toast(msg) {
  const t = $("#toast");
  t.textContent = msg;
  t.classList.add("show");
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => t.classList.remove("show"), 2200);
}

/* ------------------------------------------------------------------ */
/* 生成成品                                                            */
/* ------------------------------------------------------------------ */
async function doExport() {
  const saved = await flushSave(6000);
  const btn = $("#exportBtn");
  btn.disabled = true;
  btn.textContent = "生成中…";
  try {
    // 关键：把内存里的当前状态一并送过去，不能再让服务端读旧文件
    const r = await fetch(API.export, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ state })
    });
    const j = await r.json();
    if (!j.ok) throw new Error(j.error || "导出失败");
    if (!saved) {
      try { toast("本地保存没成功，但已用当前界面的修改生成成品"); } catch {}
    }
    showExportModal(j);
  } catch (e) {
    toast("生成失败：" + e.message);
  } finally {
    btn.disabled = false;
    btn.textContent = "生成成品";
  }
}

function showExportModal(j) {
  const c = j.counts;
  $("#modalCard").innerHTML = `<h3>成品已生成</h3>
    <p>把下面这个文件夹里的<b>全部文件</b>覆盖到服务器站点目录，强制刷新（Ctrl+F5）即可看到新设计。原来的文件建议先备份一份。</p>
    <div class="path">${esc(j.outDir)}</div>
    <div class="stats">
      <span>文字 <b>${c.text}</b></span>
      <span>样式 <b>${c.styles}</b></span>
      <span>令牌 <b>${c.tokens}</b></span>
      <span>图片 <b>${c.images}</b></span>
      <span>隐藏 <b>${c.hidden}</b></span>
    </div>
    <p style="font-size:11.5px;margin-top:-4px">服务器目标目录：<code>/var/www/anticraft/dist/antiSIT/</code><br />上传命令示例：<code>scp -r 成品文件夹/* root@服务器:/var/www/anticraft/dist/antiSIT/</code></p>
    <div class="actions">
      <button class="btn" id="mReveal">打开文件夹</button>
      <button class="btn" id="mPreview">预览成品</button>
      <button class="primary" id="mClose">好了</button>
    </div>`;
  $("#modal").classList.add("show");
  $("#mClose").onclick = () => $("#modal").classList.remove("show");
  $("#mReveal").onclick = () => fetch(API.reveal, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ path: j.outDir }) });
  $("#mPreview").onclick = () => window.open("/preview/", "_blank");
  $("#modal").onclick = (e) => {
    if (e.target.id === "modal") $("#modal").classList.remove("show");
  };
}
