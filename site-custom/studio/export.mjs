// 把设计工作台里的修改，编译成可直接覆盖到服务器上的成品目录。
// 产物 = site/dist 的完整拷贝 + custom.css + custom.js + 补丁后的 index.html
import fs from "node:fs/promises";
import path from "node:path";

const UPLOAD_PREFIX = "/studio/uploads/";

function escAttr(s) {
  return String(s).replace(/&/g, "&amp;").replace(/"/g, "&quot;");
}

function themeSelector(theme) {
  if (theme === "dark") return ':root[data-theme="dark"]';
  if (theme === "light") return ':root[data-theme="light"]';
  return ":root[data-theme]";
}

function validSelector(sel) {
  if (typeof sel !== "string") return false;
  if (!/^#root\s*>/.test(sel)) return false;
  // 防止把 CSS 结构写坏
  return !/[{};\n\r]/.test(sel);
}

function themeAttr(theme) {
  if (theme === "dark") return '[data-theme="dark"]';
  if (theme === "light") return '[data-theme="light"]';
  return "";
}

function pageAttr(page) {
  return ["home", "about", "docs", "license"].includes(page) ? `[data-page="${page}"]` : "";
}

// 文档页一次只渲染一章，各章 DOM 路径相同；样式/隐藏必须再叠一层章节作用域。
function docAttr(docId) {
  if (!docId || !/^[\w-]+$/.test(docId)) return "";
  return `[data-doc-id="${docId}"]`;
}

function safeName(name) {
  return String(name).replace(/[^\w.\-]+/g, "_").replace(/^_+/, "") || "image";
}

/**
 * @param {object} opts
 * @param {object} opts.state   工作台状态
 * @param {string} opts.distDir 构建产物目录（site/dist）
 * @param {string} opts.outDir  成品输出目录（deliver/antiSIT）
 * @param {string} opts.uploadsDir 上传图片目录
 */
export async function buildDeliver({ state, distDir, outDir, uploadsDir }) {
  const edits = Array.isArray(state.edits) ? state.edits : [];
  const tokens = Array.isArray(state.tokens) ? state.tokens : [];

  await fs.rm(outDir, { recursive: true, force: true });
  await fs.mkdir(path.dirname(outDir), { recursive: true });
  await fs.cp(distDir, outDir, { recursive: true });

  // 1) 收集用到的上传图片，复制进成品
  const uploadsUsed = new Map(); // 原 src -> 新相对路径
  for (const e of edits) {
    if (e.kind !== "attr" || e.attr !== "src") continue;
    if (typeof e.value === "string" && e.value.startsWith(UPLOAD_PREFIX)) {
      const file = e.value.slice(UPLOAD_PREFIX.length);
      if (uploadsUsed.has(e.value)) continue;
      const target = path.join(outDir, "img", "custom", file);
      await fs.mkdir(path.dirname(target), { recursive: true });
      await fs.copyFile(path.join(uploadsDir, file), target);
      uploadsUsed.set(e.value, "./img/custom/" + file);
    }
  }

  // 2) 生成 custom.css：设计令牌 + 元素样式 + 隐藏
  const tokenLines = [];
  for (const t of tokens) {
    if (!t || !t.prop || t.value == null) continue;
    tokenLines.push(`${themeSelector(t.theme)} { ${t.prop}: ${t.value}; }`);
  }

  const styleGroups = new Map(); // key -> {theme, page, sel, decls:Map}
  for (const e of edits) {
    if (!e || !validSelector(e.sel)) continue;
    if (e.kind === "style") {
      const key = `${e.theme || "all"}|${e.page || ""}|${e.docId || ""}|${e.sel}`;
      if (!styleGroups.has(key)) {
        styleGroups.set(key, { theme: e.theme || "all", page: e.page || "", docId: e.docId || "", sel: e.sel, decls: new Map() });
      }
      styleGroups.get(key).decls.set(e.prop, e.value);
    } else if (e.kind === "hide") {
      const key = `hide|${e.page || ""}|${e.docId || ""}|${e.sel}`;
      if (!styleGroups.has(key)) {
        styleGroups.set(key, { theme: "all", page: e.page || "", docId: e.docId || "", sel: e.sel, decls: new Map() });
      }
      styleGroups.get(key).decls.set("display", "none");
    }
  }

  const styleLines = [];
  for (const g of styleGroups.values()) {
    const decls = [...g.decls].map(([k, v]) => `${k}: ${v} !important;`).join(" ");
    // 主题、页面、文档章节都挂在同一个 html 元素上，不能写成两级后代选择器
    const root = "html" + themeAttr(g.theme) + pageAttr(g.page) + docAttr(g.docId);
    styleLines.push(`${root} ${g.sel} { ${decls} }`);
  }

  const stamp = new Date().toLocaleString("zh-CN", { hour12: false });
  const css = [
    "/* ============================================================",
    "   AntiSIT · 设计工作台导出的视觉覆盖层",
    `   生成时间：${stamp}`,
    "   修改内容：设计令牌 / 元素样式 / 隐藏元素",
    "   想撤销：删除本文件，并去掉 index.html 里的 custom.css 引用",
    "   ============================================================ */",
    ...tokenLines,
    ...styleLines,
    ""
  ].join("\n");

  // 3) 生成 custom.js：文字 / 链接 / 图片 / 提示语
  const pageData = {};
  for (const e of edits) {
    if (!e || !e.page || !validSelector(e.sel)) continue;
    if (e.kind === "text") {
      (pageData[e.page] ||= { text: [], attr: [] }).text.push([e.sel, e.value, Number.isInteger(e.nodeIndex) ? e.nodeIndex : 0, e.docId || ""]);
    } else if (e.kind === "attr") {
      let v = e.value;
      if (e.attr === "src" && uploadsUsed.has(v)) v = uploadsUsed.get(v);
      (pageData[e.page] ||= { text: [], attr: [] }).attr.push([e.sel, e.attr, v, e.docId || ""]);
    }
  }

  const js = `/* AntiSIT · 设计工作台导出的内容补丁（生成于 ${stamp}） */
(function () {
  "use strict";
  var DATA = ${JSON.stringify(pageData, null, 2)};

  function pageId() {
    var h = (location.hash || "").replace(/^#\\/?/, "");
    var p = h.split("/")[0];
    return ["about", "docs", "license"].indexOf(p) >= 0 ? p : "home";
  }

  function docId() {
    if (pageId() !== "docs") return "";
    var h = (location.hash || "").replace(/^#\\/?/, "");
    var m = h.match(/^docs\\/([\\w-]+)/);
    return m ? m[1] : "what";
  }

  function markPage() {
    var p = pageId();
    if (document.documentElement.getAttribute("data-page") !== p) {
      document.documentElement.setAttribute("data-page", p);
    }
    var d = docId();
    if (document.documentElement.getAttribute("data-doc-id") !== d) {
      document.documentElement.setAttribute("data-doc-id", d);
    }
  }

  function apply() {
    markPage();
    var cfg = DATA[pageId()];
    if (!cfg) return;
    var d = docId();
    cfg.text.forEach(function (item) {
      if (item[3] && item[3] !== d) return;
      var el = document.querySelector(item[0]);
      if (!el) return;
      var node = el.childNodes[item.length > 2 ? item[2] : 0];
      if (node && node.nodeType === 3) {
        if (node.nodeValue !== item[1]) node.nodeValue = item[1];
      } else if (item[2] === 0 && !el.children.length && el.textContent !== item[1]) {
        el.textContent = item[1];
      }
    });
    cfg.attr.forEach(function (item) {
      if (item[3] && item[3] !== d) return;
      var el = document.querySelector(item[0]);
      if (!el) return;
      if (el.getAttribute(item[1]) !== String(item[2])) el.setAttribute(item[1], item[2]);
    });
  }

  var timer = 0;
  function schedule() {
    clearTimeout(timer);
    timer = setTimeout(apply, 60);
  }

  function boot() {
    markPage();
    apply();
    requestAnimationFrame(apply);
    setTimeout(apply, 120);
    setTimeout(apply, 600);
    if (!window.__antisitObserver) {
      window.__antisitObserver = new MutationObserver(schedule);
      window.__antisitObserver.observe(document.documentElement, {
        childList: true,
        subtree: true
      });
    }
    window.addEventListener("hashchange", function () {
      markPage();
      schedule();
    });
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", boot);
  } else {
    boot();
  }
})();
`;

  await fs.writeFile(path.join(outDir, "custom.css"), css, "utf8");
  await fs.writeFile(path.join(outDir, "custom.js"), js, "utf8");

  // 4) 给 index.html 挂上覆盖层（data-page 必须在校验 CSS 之前生效）
  const pageScript =
    '<script>/* antisit:page */try{var h=(location.hash||"").replace(/^#\\/?/,"");' +
    'var p=h.split("/")[0];var d=p==="docs"?((h.match(/^docs\\/([\\w-]+)/)||[])[1]||"what"):"";' +
    'var e=document.documentElement;e.setAttribute("data-page",' +
    '["about","docs","license"].indexOf(p)>=0?p:"home");e.setAttribute("data-doc-id",d)}catch(e){}</script>';
  const indexPath = path.join(outDir, "index.html");
  let html = await fs.readFile(indexPath, "utf8");
  if (!html.includes("antisit:page")) {
    html = html.replace(
      "</head>",
      "    " + pageScript + '\n    <link rel="stylesheet" href="./custom.css" />\n  </head>'
    );
  } else if (!html.includes("custom.css")) {
    html = html.replace("</head>", '    <link rel="stylesheet" href="./custom.css" />\n  </head>');
  }
  if (!html.includes("custom.js")) {
    html = html.replace("</body>", '    <script src="./custom.js" defer></script>\n  </body>');
  }
  await fs.writeFile(indexPath, html, "utf8");

  return {
    outDir,
    counts: {
      tokens: tokenLines.length,
      styles: styleLines.length,
      text: edits.filter((e) => e.kind === "text").length,
      attrs: edits.filter((e) => e.kind === "attr").length,
      hidden: edits.filter((e) => e.kind === "hide").length,
      images: uploadsUsed.size
    },
    stamp
  };
}
