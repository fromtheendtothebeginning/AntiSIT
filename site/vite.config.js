import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";
import { fileURLToPath } from "node:url";
import { SHARED_HEAD } from "./scripts/head.js";

const html = (p) => fileURLToPath(new URL(p, import.meta.url));

// 开发服务器没有预渲染：文档章节的深层地址（/antiSIT/docs/what/）按 docs/index.html 出，刷新不会掉回首页
function docsDeepLinks() {
  return {
    name: "antisit:docs-deep-links",
    configureServer(server) {
      server.middlewares.use((req, _res, next) => {
        const url = req.url || "";
        if (/^\/antiSIT\/docs\/[\w-]+\/?$/.test(url)) req.url = "/antiSIT/docs/index.html";
        next();
      });
    }
  };
}

// 四个页面共用一段 <head> 内联脚本（主题 + 旧 hash 链接跳转）
function sharedHead() {
  return {
    name: "antisit:shared-head",
    transformIndexHtml: {
      order: "pre",
      handler: (source) => source.replace("<!--shared-head-->", SHARED_HEAD)
    }
  };
}

// 站点固定挂在 https://anticraft.top/antiSIT/ 下。
// base 用绝对路径：预渲染出的二级页面（about/、docs/<章节>/）也要能正确找到 assets。
// 四个页面各一个入口 —— 首页不必再下载开发文档与两份 GPL 全文。
export default defineConfig({
  base: "/antiSIT/",
  plugins: [react(), sharedHead(), docsDeepLinks()],
  build: {
    outDir: "dist",
    assetsDir: "assets",
    rollupOptions: {
      input: {
        home: html("./index.html"),
        about: html("./about/index.html"),
        docs: html("./docs/index.html"),
        license: html("./license/index.html")
      }
    }
  }
});
