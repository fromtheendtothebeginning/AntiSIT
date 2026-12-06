import { useEffect, useLayoutEffect, useRef } from "react";
import { NAV, SITE } from "../lib/site.js";
import Icon from "./Icon.jsx";

export default function TopBar({ page, theme, onToggleTheme, onNavigate, drawerOpen, setDrawerOpen, scrolled }) {
  const navRef = useRef(null);
  const pillRef = useRef(null);

  // 导航滑块：量出当前页那一项的位置，滑过去
  useLayoutEffect(() => {
    const nav = navRef.current;
    const pill = pillRef.current;
    if (!nav || !pill) return;
    const move = () => {
      const el = nav.querySelector(".nav-link.active");
      if (!el || el.offsetWidth === 0) {
        pill.classList.remove("ready");
        return;
      }
      pill.style.width = el.offsetWidth + "px";
      pill.style.transform = `translateX(${el.offsetLeft}px)`;
      pill.classList.add("ready");
    };
    move();
    window.addEventListener("resize", move);
    if (document.fonts && document.fonts.ready) document.fonts.ready.then(move).catch(() => {});
    return () => window.removeEventListener("resize", move);
  }, [page]);

  // 抽屉打开时锁住页面滚动、Esc 关闭；窗口回到桌面宽度也关掉
  useEffect(() => {
    if (!drawerOpen) return;
    const prev = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    const onKey = (e) => {
      if (e.key === "Escape") setDrawerOpen(false);
    };
    const mq = window.matchMedia("(min-width: 769px)");
    const onWide = (e) => {
      if (e.matches) setDrawerOpen(false);
    };
    window.addEventListener("keydown", onKey);
    mq.addEventListener("change", onWide);
    return () => {
      document.body.style.overflow = prev;
      window.removeEventListener("keydown", onKey);
      mq.removeEventListener("change", onWide);
    };
  }, [drawerOpen, setDrawerOpen]);

  const links = NAV.map((n) => (
    <button
      key={n.id}
      type="button"
      className={"nav-link" + (page === n.id ? " active" : "")}
      aria-current={page === n.id ? "page" : undefined}
      onClick={() => {
        setDrawerOpen(false);
        onNavigate(n.id);
      }}
    >
      {n.label}
    </button>
  ));

  return (
    <>
      <header className={"topbar" + (scrolled ? " scrolled" : "")}>
        <button type="button" className="brand" onClick={() => onNavigate("home")}>
          <img className="brand-logo" src="./img/sit-mark-512.png" alt="" width="34" height="34" />
          <span className="brand-text">
            <span className="brand-title">{SITE.name}</span>
            <span className="brand-sub">{SITE.cnName} · 校园服务</span>
          </span>
        </button>

        <nav className="nav" ref={navRef} aria-label="主导航">
          <span className="nav-pill" ref={pillRef} aria-hidden="true" />
          {links}
        </nav>

        <div className="topbar-actions">
          <button
            type="button"
            className="icon-btn"
            onClick={onToggleTheme}
            aria-label={theme === "dark" ? "切换为浅色主题" : "切换为深色主题"}
            title={theme === "dark" ? "切换浅色主题" : "切换深色主题"}
          >
            <span key={theme} className="ico-swap">
              <Icon name={theme === "dark" ? "sun" : "moon"} size={17} />
            </span>
          </button>
          <a className="icon-btn" href={SITE.repos.github.url} target="_blank" rel="noreferrer" aria-label="GitHub 仓库" title="GitHub 仓库">
            <Icon name="github" size={17} />
          </a>
          <button
            type="button"
            className="icon-btn menu-btn"
            onClick={() => setDrawerOpen(!drawerOpen)}
            aria-expanded={drawerOpen}
            aria-controls="nav-drawer"
            aria-label={drawerOpen ? "关闭导航菜单" : "打开导航菜单"}
          >
            <Icon name={drawerOpen ? "close" : "menu"} size={18} />
          </button>
        </div>

        <span className="progress" aria-hidden="true" />
      </header>

      <div id="nav-drawer" className={"drawer" + (drawerOpen ? " open" : "")}>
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
