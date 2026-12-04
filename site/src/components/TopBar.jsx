import { useEffect, useRef } from "react";
import { NAV, SITE, asset, href } from "../lib/site.js";
import Icon from "./Icon.jsx";

export default function TopBar({ page, theme, onToggleTheme, drawerOpen, setDrawerOpen }) {
  const menuRef = useRef(null);
  const drawerRef = useRef(null);
  const wasOpen = useRef(false);

  // 打开时焦点进抽屉，关闭时回到菜单按钮
  useEffect(() => {
    if (drawerOpen) {
      const first = drawerRef.current && drawerRef.current.querySelector("a");
      if (first) first.focus();
    } else if (wasOpen.current && menuRef.current) {
      menuRef.current.focus();
    }
    wasOpen.current = drawerOpen;
  }, [drawerOpen]);

  // 抽屉打开时锁住页面滚动、Esc 关闭；窗口回到桌面宽度也关掉
  useEffect(() => {
    if (!drawerOpen) return;
    const prev = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    const onKey = (e) => { if (e.key === "Escape") setDrawerOpen(false); };
    const mq = window.matchMedia("(min-width: 769px)");
    const onWide = (e) => { if (e.matches) setDrawerOpen(false); };
    window.addEventListener("keydown", onKey);
    mq.addEventListener("change", onWide);
    return () => {
      document.body.style.overflow = prev;
      window.removeEventListener("keydown", onKey);
      mq.removeEventListener("change", onWide);
    };
  }, [drawerOpen, setDrawerOpen]);

  const links = NAV.map((n) => (
    <a
      key={n.id}
      className={"nav-link" + (page === n.id ? " active" : "")}
      href={href(n.path)}
      aria-current={page === n.id ? "page" : undefined}
      onClick={() => setDrawerOpen(false)}
    >
      {n.label}
    </a>
  ));

  return (
    <>
      <header className="topbar">
        <a className="brand" href={href()}>
          <img className="brand-logo" src={asset("img/sit-mark-96.png")} alt="" width="32" height="32" />
          <span className="brand-text">
            <span className="brand-title">{SITE.name}</span>
            <span className="brand-sub">Campus Service · {SITE.tagline}</span>
          </span>
        </a>

        <nav className="nav" aria-label="主导航">{links}</nav>

        <div className="topbar-actions">
          <button
            type="button"
            className="icon-btn"
            onClick={onToggleTheme}
            aria-label={theme === "dark" ? "切换到浅色" : "切换到深色"}
            title={theme === "dark" ? "晨光玻璃（浅色）" : "夜航玻璃（深色）"}
          >
            <Icon name={theme === "dark" ? "sun" : "moon"} size={17} />
          </button>
          <a className="icon-btn" href={SITE.repos.github.url} target="_blank" rel="noreferrer"
             aria-label="GitHub 仓库" title="GitHub 仓库">
            <Icon name="github" size={17} />
          </a>
          <button
            ref={menuRef}
            type="button"
            className="icon-btn menu-btn"
            onClick={() => setDrawerOpen(!drawerOpen)}
            aria-expanded={drawerOpen}
            aria-controls="nav-drawer"
            aria-label={drawerOpen ? "关闭菜单" : "打开菜单"}
          >
            <Icon name={drawerOpen ? "close" : "menu"} size={18} />
          </button>
        </div>
      </header>

      <div id="nav-drawer" ref={drawerRef} className={"drawer" + (drawerOpen ? " open" : "")}
           role="dialog" aria-modal="true" aria-label="导航菜单">
        <nav aria-label="移动端导航">{links}</nav>
        <div className="drawer-links">
          <a className="btn ghost small" href={SITE.repos.github.url} target="_blank" rel="noreferrer">
            <Icon name="github" size={14} /> GitHub
          </a>
          <a className="btn ghost small" href={SITE.repos.gitee.url} target="_blank" rel="noreferrer">
            <Icon name="gitee" size={14} /> Gitee
          </a>
        </div>
      </div>
    </>
  );
}
