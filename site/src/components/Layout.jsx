import { useEffect, useRef, useState } from "react";
import TopBar from "./TopBar.jsx";
import Footer from "./Footer.jsx";
import { ThemeContext, useThemeState } from "../lib/theme.js";

// 四个页面共用的外壳：跳转链接、背景网格、顶栏、页脚
export default function Layout({ page, children }) {
  const { theme, toggle } = useThemeState();
  const [drawerOpen, setDrawerOpen] = useState(false);
  const bodyRef = useRef(null);
  const skipRef = useRef(null);

  // 抽屉打开时把页面主体设为 inert：Tab 不会跑到遮罩后面的内容上
  useEffect(() => {
    if (bodyRef.current) bodyRef.current.inert = drawerOpen;
    if (skipRef.current) skipRef.current.inert = drawerOpen;
  }, [drawerOpen]);

  return (
    <ThemeContext.Provider value={{ theme, toggle }}>
      <a className="skip-link" href="#main" ref={skipRef}>跳到主要内容</a>
      <div className="bg-grid" aria-hidden="true" />
      <div className="shell">
        <TopBar
          page={page}
          theme={theme}
          onToggleTheme={toggle}
          drawerOpen={drawerOpen}
          setDrawerOpen={setDrawerOpen}
        />
        <div className="shell-body" ref={bodyRef}>
          {children}
          <Footer />
        </div>
      </div>
    </ThemeContext.Provider>
  );
}
