# antiSIT 官网前端

AntiSIT（应小站）官方网站前端 —— 纯静态 React + Vite。
构建时把每个页面**预渲染**成完整 HTML，浏览器里再 hydrate 接管：搜索引擎、无脚本环境、
首屏都不依赖 JS 跑完。

| 页面 | 地址 | 内容 |
|---|---|---|
| 主页 | `/antiSIT/` | 首屏、真实截图切换、十个功能、两种接入方式 |
| 介绍 | `/antiSIT/about/` | 是什么 / 不是什么、四条设计原则、包结构、项目缘起、技术栈 |
| 开发文档 | `/antiSIT/docs/` | 写拓展的完整教程，18 章，**每章一个地址** `/antiSIT/docs/<章节>/` |
| 开源协议 | `/antiSIT/license/` | GitHub / Gitee 双仓链接、GPL-3.0 英文原文与中文译本 |

## 目录结构（按职责分层，页面之间互不引用）

```
index.html  about/index.html  docs/index.html  license/index.html
                    四个入口页，各自带自己的 title / description / canonical / JSON-LD
src/
  entries/            四个客户端入口（home / about / docs / license），各自只 import 自己的页面
  entry-server.jsx    构建期渲染用（renderToString），不进浏览器包
  lib/site.js         站点常量（外链、版本、许可信息）+ 站内链接 / 章节地址解析
  lib/data.js         内容数据（功能、插件分组、截图、文档目录）—— 改文案只动这里
  lib/theme.js        主题读写（localStorage: stic-theme）+ ?theme= 调试参数
  lib/mount.jsx       预渲染过的页面走 hydrate，开发模式（空 #root）走 createRoot
  lib/meta.js         文档切章节时同步 <title> / description / canonical
  lib/shots.js        展示图地址（按主题选 dark / light，按 DPR 选 600 / 900）
  styles/tokens.css   设计令牌（配色、阴影、缓动）—— 换肤只改这里
  styles/base.css     基础层（reset、夜航场景、焦点态、滚动条）
  styles/components.css 组件层（面板、按钮、选项卡、代码块、卡片、步骤条）
  styles/pages.css    页面层（外壳、首屏、文档双栏、协议阅读器、响应式）
  components/         无业务状态的通用件（Icon / GlassTabs / Code / Shot / Layout / TopBar / Footer）
  pages/              四个页面，只组合 components + lib/data
  sections/DocContent.jsx 文档各章节（纯函数组件，一个章节一个组件）
  content/            GPL-3.0 英文原文与中文译本（以 ?raw 方式导入）
scripts/
  head.js             四个页面共用的 <head> 内联脚本（首屏前定主题 + 旧 hash 链接跳转）
  prerender.mjs       构建后把每个路由渲染成 HTML，并生成 sitemap.xml
public/img/           图标与截图
```

## 路由

- 页面是**真实路径**（目录 + `index.html`），不是 hash：能被搜索引擎抓取、能直接分享。
- `base` 是 `/antiSIT/`（绝对路径），所以二级、三级页面也能正确找到 assets。
- 页面之间是整页跳转；只有文档页内切章节是客户端的（`pushState`，后退 / 前进 / 刷新都对得上）。
- 旧的 `#/about`、`#/docs/what` 链接由内联脚本跳到新地址（`#/license?lang=en` → `/license/?lang=en`）。

新增一个页面：

1. `src/pages/` 加文件；
2. `src/entries/<id>.jsx` 加入口（`mount(<Layout page="<id>"><XxxPage /></Layout>)`）；
3. 根目录建 `<id>/index.html`（照抄一份，改 title / description / canonical）；
4. `vite.config.js` 的 `rollupOptions.input` 加一项；
5. `lib/site.js` 的 `NAV` 加一项；
6. `scripts/prerender.mjs` 的 `pages` 加一项（title / description / 绝对地址）。

## 展示图（截图跟着源码与配色走）

首页展示图**不是存档图片**，由仓库源码现场生成，保证「最新的界面 + 与网站一致的配色」：

```bash
# 1) 生成截图（390×844 @3x，深色 / 浅色各一套，只渲染单页、没有演示横幅）
set SITE_SHOTS=1 && flutter test test/site_shots_test.dart

# 2) 导出成站点用的 600 / 900 宽 WebP（按屏幕 DPR 选图，首屏那张约 21 KB）
python tool/site_shots.py
```

- 生成器：`test/site_shots_test.dart`（默认跳过，CI 不跑；配色取 `GlassPalette.dark` / `light`）
- 导出：`tool/site_shots.py`
- 站点按访客主题二选一（`src/lib/shots.js`），所以切到浅色时截图也是浅色的
- `img/sit-mark-96.png`（顶栏 / 页脚用）由 `sit-mark-512.png` 缩出：
  `python -c "from PIL import Image; Image.open('site/public/img/sit-mark-512.png').resize((96, 96), Image.LANCZOS).save('site/public/img/sit-mark-96.png', optimize=True)"`

## 开发与构建

```bash
npm install
npm run dev        # http://localhost:5173/antiSIT/
npm run build      # 产物在 dist/：vite build → SSR bundle（.ssr/）→ scripts/prerender.mjs
npm run preview    # 本地预览 dist/（http://localhost:4173/antiSIT/）
```

调试参数（不改用户偏好）：

- `?theme=light` / `?theme=dark` 强制主题
- `/license/?lang=en` 直接打开英文原文

## 部署

站点挂在 `https://anticraft.top/antiSIT/`（服务器 `/var/www/anticraft/dist/antiSIT/`）。
路由都在真实目录里，**整目录传上去即可**，nginx 用默认的 `index index.html` 就能出
`about/`、`docs/<章节>/`，不需要 SPA 回退：

```bash
npm run build
scp -r dist/* root@47.100.125.150:/var/www/anticraft/dist/antiSIT/
```

部署时注意：

- 服务器上的 `custom.css` / `custom.js`（2026-11-28 设计工作台导出的文案补丁）**已经收编进源码**，
  新的 `index.html` 不再引用它们，可以删掉。
- `dist/sitemap.xml` 会一起传上去。搜索引擎只认根域名的 `robots.txt`，而
  `https://anticraft.top/robots.txt` 现在返回的是站点首页 HTML —— 要让 sitemap 生效，
  需要在服务器上补一个真正的 `robots.txt`（带 `Sitemap: https://anticraft.top/antiSIT/sitemap.xml`），
  它不属于本目录。

## 许可

本站源码随 AntiSIT 项目以 GPL-3.0 发布。
