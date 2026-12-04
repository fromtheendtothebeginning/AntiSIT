import { createContext, useContext, useEffect, useState } from "react";

const KEY = "stic-theme"; // 沿用旧键名，已存偏好不丢

// ?theme=light / dark 强制某一套（截图与分享链接用，不写进用户偏好）
function forcedTheme() {
  try {
    const q = new URLSearchParams(window.location.search).get("theme");
    return q === "light" || q === "dark" ? q : null;
  } catch (e) {
    return null;
  }
}

export function readTheme() {
  const forced = forcedTheme();
  if (forced) return forced;
  try {
    const saved = localStorage.getItem(KEY);
    if (saved === "light" || saved === "dark") return saved;
  } catch (e) {}
  return "dark";
}

export function applyTheme(theme, persist = true) {
  document.documentElement.setAttribute("data-theme", theme);
  if (!persist) return;
  try { localStorage.setItem(KEY, theme); } catch (e) {}
}

// 首帧固定用 dark：预渲染出来的 HTML 就是按 dark 渲染的，
// 挂载后再读回用户偏好换成 light（<html data-theme> 已由内联脚本在首屏前设好，不会闪）。
export function useThemeState() {
  const [theme, setTheme] = useState("dark");

  useEffect(() => { setTheme(readTheme()); }, []);

  // 用户没手动切过时才跟随系统（切了就以用户为准）
  useEffect(() => {
    if (!window.matchMedia || forcedTheme()) return;
    const mq = window.matchMedia("(prefers-color-scheme: light)");
    const onChange = (e) => {
      let saved = null;
      try { saved = localStorage.getItem(KEY); } catch (err) {}
      if (saved) return;
      const next = e.matches ? "light" : "dark";
      applyTheme(next, false);
      setTheme(next);
    };
    mq.addEventListener("change", onChange);
    return () => mq.removeEventListener("change", onChange);
  }, []);

  const toggle = () => setTheme((t) => {
    const next = t === "dark" ? "light" : "dark";
    applyTheme(next, !forcedTheme());
    return next;
  });

  return { theme, toggle };
}

export const ThemeContext = createContext({ theme: "dark", toggle: () => {} });
export const useTheme = () => useContext(ThemeContext);
