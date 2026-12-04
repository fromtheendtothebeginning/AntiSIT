import { renderToString } from "react-dom/server";
import Layout from "./components/Layout.jsx";
import HomePage from "./pages/HomePage.jsx";
import AboutPage from "./pages/AboutPage.jsx";
import DocsPage from "./pages/DocsPage.jsx";
import LicensePage from "./pages/LicensePage.jsx";

const PAGES = { home: HomePage, about: AboutPage, docs: DocsPage, license: LicensePage };

// 构建期预渲染（scripts/prerender.mjs 调用）：把每个路由渲染成完整 HTML 片段，
// 搜索引擎和无脚本环境都能直接读到内容；浏览器里再 hydrate 接管。
export function renderPage(page, sub = "") {
  const Page = PAGES[page] || HomePage;
  return renderToString(
    <Layout page={PAGES[page] ? page : "home"}>
      <Page sub={sub} />
    </Layout>
  );
}
