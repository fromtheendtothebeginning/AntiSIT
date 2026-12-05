import { useEffect, useRef, useState } from "react";
import { flushSync } from "react-dom";
import Aurora from "./components/Aurora.jsx";
import TopBar from "./components/TopBar.jsx";
import Footer from "./components/Footer.jsx";
import HomePage from "./pages/HomePage.jsx";
import AboutPage from "./pages/AboutPage.jsx";
import DocsPage from "./pages/DocsPage.jsx";
import LicensePage from "./pages/LicensePage.jsx";
import { NAV, parseRoute } from "./lib/site.js";
import { applyTheme, readTheme, usePointerGlow, useReveal } from "./lib/useReveal.js";

const calm = () => window.matchMedia("(prefers-reduced-motion: reduce)").matches;

const TITLES = {
  home: "AntiSIT · 应小站 —— 校园里要查的，打开就有",
  about: "关于 AntiSIT · 应小站",
  docs: "开发文档 · 写一个拓展 | AntiSIT",
  license: "开源协议 · GPL-3.0 | AntiSIT"
};

export default function App() {
  const [route, setRoute] = useState(parseRoute(window.location.hash));
  const [theme, setTheme] = useState(readTheme);
  const [drawerOpen, setDrawerOpen] = useState(false);
  const [scrolled, setScrolled] = useState(false);
  const pendingTop = useRef(false);

  // 主题：首屏前的内联脚本已经设好 <html data-theme>，这里只做同步；手动切换才写进偏好
  useEffect(() => { applyTheme(theme, false); }, [theme]);

  // 系统偏好变了、用户又没手动切过：跟着切
  useEffect(() => {
    if (!("matchMedia" in window)) return;
    const mq = window.matchMedia("(prefers-color-scheme: light)");
    const onChange = (e) => {
      let saved = null;
      try { saved = localStorage.getItem("stic-theme"); } catch (err) {}
      if (saved) return;
      const next = e.matches ? "light" : "dark";
      applyTheme(next, false);
      setTheme(next);
    };
    mq.addEventListener("change", onChange);
    return () => mq.removeEventListener("change", onChange);
  }, []);

  // hash 路由：切页时用 View Transitions 做整页交叉淡化（不支持就直接换）
  useEffect(() => {
    const onHash = () => {
      const next = parseRoute(window.location.hash);
      const apply = () => flushSync(() => {
        setRoute(next);
        setDrawerOpen(false);
      });
      if (document.startViewTransition && !calm()) document.startViewTransition(apply);
      else apply();
      // 点导航进来的要回到顶部；浏览器前进 / 后退的保留它自己恢复的位置
      if (pendingTop.current) {
        window.scrollTo({ top: 0, behavior: "instant" });
        pendingTop.current = false;
      }
    };
    window.addEventListener("hashchange", onHash);
    return () => window.removeEventListener("hashchange", onHash);
  }, []);

  // 顶栏底色 + 阅读进度（每帧最多算一次）
  useEffect(() => {
    let raf = 0;
    const update = () => {
      raf = 0;
      const y = window.scrollY;
      const max = document.documentElement.scrollHeight - window.innerHeight;
      setScrolled(y > 12);
      document.documentElement.style.setProperty("--p", max > 0 ? Math.min(1, y / max).toFixed(4) : "0");
    };
    const onScroll = () => {
      if (!raf) raf = requestAnimationFrame(update);
    };
    update();
    window.addEventListener("scroll", onScroll, { passive: true });
    window.addEventListener("resize", onScroll);
    return () => {
      window.removeEventListener("scroll", onScroll);
      window.removeEventListener("resize", onScroll);
      cancelAnimationFrame(raf);
    };
  }, [route.page, route.sub]);

  useEffect(() => {
    document.title = TITLES[route.page] || TITLES.home;
  }, [route.page]);

  useReveal();
  usePointerGlow();

  const navigate = (page, sub) => {
    const target = "#/" + [page === "home" ? "" : page, sub || ""].filter(Boolean).join("/");
    if (window.location.hash === target) {
      setRoute(parseRoute(target));
      return;
    }
    pendingTop.current = true;
    window.location.hash = target;
  };

  const toggleTheme = () => {
    const next = theme === "dark" ? "light" : "dark";
    applyTheme(next, true);
    setTheme(next);
  };

  const isKnown = NAV.some((n) => n.id === route.page);
  const current = isKnown ? route.page : "home";

  return (
    <>
      <Aurora />
      <button type="button" className="skip-link" onClick={() => document.getElementById("main")?.focus()}>
        跳到主要内容
      </button>
      <div className="shell">
        <TopBar
          page={current}
          theme={theme}
          onToggleTheme={toggleTheme}
          onNavigate={navigate}
          drawerOpen={drawerOpen}
          setDrawerOpen={setDrawerOpen}
          scrolled={scrolled}
        />
        <div className="page" key={current}>
          {route.page === "docs" ? (
            <DocsPage sub={route.sub} onNavigate={navigate} />
          ) : route.page === "about" ? (
            <AboutPage onNavigate={navigate} />
          ) : route.page === "license" ? (
            <LicensePage onNavigate={navigate} />
          ) : (
            <HomePage onNavigate={navigate} theme={theme} />
          )}
        </div>
        <Footer onNavigate={navigate} />
      </div>
    </>
  );
}
