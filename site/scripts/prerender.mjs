// 构建后预渲染：把每个路由渲染成完整 HTML 写进 dist/<路由>/index.html，并生成 sitemap.xml。
// 用法：npm run build（已串好）；单独重跑：node scripts/prerender.mjs
import { mkdir, readFile, writeFile } from "node:fs/promises";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const dist = path.join(root, "dist");
const ORIGIN = "https://anticraft.top";
const BASE = "/antiSIT/";

const { renderPage } = await import(pathToFileURL(path.join(root, ".ssr", "entry-server.js")).href);
const { DOC_GROUPS } = await import(pathToFileURL(path.join(root, "src", "lib", "data.js")).href);

const escAttr = (s) => s.replace(/&/g, "&amp;").replace(/"/g, "&quot;").replace(/</g, "&lt;");
const escXml = (s) => s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");

// 把模板里的 <title> / description / canonical / og 换成这一页的
function withMeta(html, { title, description, url }, ld) {
  const t = escAttr(title);
  const d = escAttr(description);
  const u = escAttr(url);
  const rep = (source, re, tag) => source.replace(re, () => tag);
  let out = html;
  out = rep(out, /<title>[\s\S]*?<\/title>/, `<title>${t}</title>`);
  out = rep(out, /<meta name="description" content="[^"]*"\s*\/>/, `<meta name="description" content="${d}" />`);
  out = rep(out, /<link rel="canonical" href="[^"]*"\s*\/>/, `<link rel="canonical" href="${u}" />`);
  out = rep(out, /<meta property="og:title" content="[^"]*"\s*\/>/, `<meta property="og:title" content="${t}" />`);
  out = rep(out, /<meta property="og:description" content="[^"]*"\s*\/>/, `<meta property="og:description" content="${d}" />`);
  out = rep(out, /<meta property="og:url" content="[^"]*"\s*\/>/, `<meta property="og:url" content="${u}" />`);
  if (ld) {
    const json = JSON.stringify(
      {
        "@context": "https://schema.org",
        "@type": "WebPage",
        url,
        name: ld.name,
        description,
        isPartOf: { "@id": ORIGIN + BASE + "#website" },
        inLanguage: "zh-CN"
      },
      null,
      2
    );
    out = rep(out, /<script type="application\/ld\+json">[\s\S]*?<\/script>/, `<script type="application/ld+json">\n${json}\n    </script>`);
  }
  return out;
}

// 模板要在任何页面写出去之前先读好：docs/index.html 既是模板，本身又要被覆盖成成品
const templates = new Map();
for (const name of ["index.html", "about/index.html", "docs/index.html", "license/index.html"]) {
  templates.set(name, await readFile(path.join(dist, name), "utf8"));
}

async function writePage({ template, out, page, sub = "", meta, ld }) {
  const source = templates.get(template);
  const markup = renderPage(page, sub);
  const html = withMeta(source.replace('<div id="root"></div>', `<div id="root">${markup}</div>`), meta, ld);
  const file = path.join(dist, out);
  await mkdir(path.dirname(file), { recursive: true });
  await writeFile(file, html);
  return meta.url;
}

const pages = [
  {
    template: "index.html",
    out: "index.html",
    page: "home",
    meta: {
      title: "AntiSIT · 应小站 —— 上海应用技术大学校园助手",
      description: "AntiSIT（应小站）是给上海应用技术大学同学做的校园助手：课表、校园码、成绩、第二课堂、宿舍电费，打开 App 就能查。Android / Windows，GPL-3.0 开源。",
      url: ORIGIN + BASE
    }
  },
  {
    template: "about/index.html",
    out: "about/index.html",
    page: "about",
    meta: {
      title: "介绍 · AntiSIT 应小站",
      description: "AntiSIT 是什么、不是什么：四个设计原则、三十多个包的插件结构、项目缘起与技术栈。",
      url: ORIGIN + BASE + "about/"
    }
  },
  {
    template: "docs/index.html",
    out: "docs/index.html",
    page: "docs",
    sub: "",
    meta: {
      title: "开发文档 · 写一个拓展 | AntiSIT",
      description: "给 AntiSIT 写拓展的完整教程：两个文件跑起来 → AntiUI 画界面 → 存储 / 联网 / AI / 通知 → 权限、打包、发布。",
      url: ORIGIN + BASE + "docs/"
    }
  },
  {
    template: "license/index.html",
    out: "license/index.html",
    page: "license",
    meta: {
      title: "开源协议 · GPL-3.0 | AntiSIT",
      description: "AntiSIT 以 GPL-3.0 开源：可以商用、修改、再分发，改完的版本同样开源。附中文译本与英文原文。",
      url: ORIGIN + BASE + "license/"
    }
  }
];

const urls = [];
for (const p of pages) urls.push(await writePage(p));

// 开发文档的每一章一个真实地址：可单独分享、可被搜索引擎索引
for (const group of DOC_GROUPS) {
  for (const item of group.items) {
    urls.push(
      await writePage({
        template: "docs/index.html",
        out: `docs/${item.id}/index.html`,
        page: "docs",
        sub: item.id,
        meta: {
          title: `${item.title} · AntiSIT 开发文档`,
          description: item.desc,
          url: `${ORIGIN}${BASE}docs/${item.id}/`
        },
        ld: { name: `${item.title} · AntiSIT 开发文档` }
      })
    );
  }
}

const today = new Date().toISOString().slice(0, 10);
const sitemap = [
  '<?xml version="1.0" encoding="UTF-8"?>',
  '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">',
  ...urls.map((u) => `  <url><loc>${escXml(u)}</loc><lastmod>${today}</lastmod></url>`),
  "</urlset>",
  ""
].join("\n");
await writeFile(path.join(dist, "sitemap.xml"), sitemap);

console.log(`prerender: ${urls.length} 个页面 + sitemap.xml`);
