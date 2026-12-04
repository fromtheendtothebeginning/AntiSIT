import { useEffect, useState } from "react";
import { DOC_GROUPS } from "../lib/data.js";
import { SITE, absoluteUrl, docIdFromPath, href } from "../lib/site.js";
import { setPageMeta } from "../lib/meta.js";
import Icon from "../components/Icon.jsx";
import DocContent from "../sections/DocContent.jsx";

const ALL_IDS = DOC_GROUPS.flatMap((g) => g.items.map((i) => i.id));

function findItem(id) {
  for (const g of DOC_GROUPS) {
    const item = g.items.find((i) => i.id === id);
    if (item) return { group: g.group, item };
  }
  return null;
}

// 文档首页（/docs/）：章节目录。章节页各自是独立地址，首页不再和第一章重复
function DocOverview({ onNavClick }) {
  return (
    <section className="doc-section">
      <div className="doc-card">
        <div className="doc-card-head">
          <span className="repo-icon" style={{ width: 32, height: 32, borderRadius: 11 }}>
            <Icon name="book" size={16} />
          </span>
          <div>
            <div className="doc-kicker">从这里开始</div>
            <h2>共 {ALL_IDS.length} 章，按顺序读</h2>
          </div>
        </div>
        <div className="doc-prose">
          <p>先跑起来，再画界面，然后用能力，最后发出去。每一章都能单独打开，链接可以直接发给别人。</p>
          {DOC_GROUPS.map((g) => (
            <div key={g.group}>
              <h3>{g.group}</h3>
              <ul className="doc-toc">
                {g.items.map((it) => (
                  <li key={it.id}>
                    <a href={href("docs/" + it.id + "/")} onClick={onNavClick(it.id)}>{it.title}</a>
                    <span>{it.desc}</span>
                  </li>
                ))}
              </ul>
            </div>
          ))}
        </div>
      </div>
    </section>
  );
}

// sub：当前章节 id，空串表示目录页。预渲染时由脚本传入；浏览器里从地址栏读
export default function DocsPage({ sub = "" }) {
  const [active, setActive] = useState(() => (ALL_IDS.includes(sub) ? sub : ""));

  // 浏览器前进 / 后退
  useEffect(() => {
    const onPop = () => setActive(ALL_IDS.includes(docIdFromPath(window.location.pathname)) ? docIdFromPath(window.location.pathname) : "");
    window.addEventListener("popstate", onPop);
    return () => window.removeEventListener("popstate", onPop);
  }, []);

  // 手机端目录是一条可横滑的胶囊条：切换章节后把当前项滑进可视区，否则选中项可能在屏幕外
  useEffect(() => {
    const rail = document.querySelector(".doc-nav");
    const cur = rail && rail.querySelector('a[aria-current="page"]');
    if (!rail || !cur) return;
    if (rail.scrollWidth <= rail.clientWidth + 1) return;
    const left = cur.offsetLeft - rail.clientWidth / 2 + cur.offsetWidth / 2;
    rail.scrollTo({ left: Math.max(0, left), behavior: "smooth" });
  }, [active]);

  const go = (id) => {
    const found = findItem(id);
    if (!found) return;
    setActive(id);
    const path = "docs/" + id + "/";
    if (window.location.pathname !== href(path)) window.history.pushState(null, "", href(path));
    setPageMeta({
      title: found.item.title + " · " + SITE.name + " 开发文档",
      description: found.item.desc,
      url: absoluteUrl(path)
    });
    const el = document.getElementById("doc-top");
    if (el) el.scrollIntoView({ behavior: "smooth", block: "start" });
  };

  const onNavClick = (id) => (e) => {
    // 新标签页 / 新窗口打开的照常走浏览器
    if (e.metaKey || e.ctrlKey || e.shiftKey || e.altKey || e.button !== 0) return;
    e.preventDefault();
    go(id);
  };

  const current = findItem(active);

  return (
    <main className="main" id="main">
      <header className="page-hero">
        <p className="page-kicker">拓展开发教程 · Cordis 运行时</p>
        <h1>开发文档 · 写一个拓展</h1>
        <p className="lead">
          想给 App 加个自己的小功能？不用改 App 本体——写个拓展就行。
          一个拓展只有两个文件：一份说明（<span className="mono">ext.json</span>）和一份代码
          （<span className="mono">main.js</span>）。装进去就能直接用，改内容也不用重新发版
        </p>
        <p className="lead lead-gap">
          下面按「先跑起来 → 画界面 → 用能力 → 发出去」的顺序讲。完整版在仓库的{" "}
          <a className="mono" href={SITE.repos.github.url + "/blob/main/docs/extensions.md"} target="_blank" rel="noreferrer">docs/extensions.md</a>。
        </p>
      </header>

      <div className="doc-shell" id="doc-top">
        <aside className="doc-nav">
          {DOC_GROUPS.map((g) => (
            <div key={g.group} className="doc-nav-group-wrap">
              <div className="doc-nav-group">{g.group}</div>
              {g.items.map((it) => (
                <a
                  key={it.id}
                  href={href("docs/" + it.id + "/")}
                  className={active === it.id ? "active" : ""}
                  aria-current={active === it.id ? "page" : undefined}
                  onClick={onNavClick(it.id)}
                >
                  {it.title}
                </a>
              ))}
            </div>
          ))}
        </aside>

        <div className="doc-body">
          {current && (
            <div className="doc-crumb">
              <span>{current.group}</span>
              <Icon name="chevron" size={13} />
              <strong>{current.item.title}</strong>
            </div>
          )}
          {active ? <DocContent id={active} /> : <DocOverview onNavClick={onNavClick} />}
        </div>
      </div>
    </main>
  );
}
