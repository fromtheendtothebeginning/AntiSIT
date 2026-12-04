# antiSIT 官网前端

AntiSIT（应小站）官方网站前端 —— 纯静态 React + Vite，四个页面：

| 页面 | 路由 | 内容 |
|---|---|---|
| 主页 | `#/` | 首屏展示、真实截图轮播、十个功能、两种接入方式 |
| 介绍 | `#/about` | 是什么 / 不是什么、四条设计原则、包结构、演进脉络、技术栈 |
| 开发文档 | `#/docs` | **写拓展的完整教程**：拓展是什么 → 第一个拓展 → 生命周期 → AntiUI → 主题 → 页面栈 → 存储 / 联网 / AI / 通知 → 权限 → 打包 → 发布 → 迁移（附录放 Dart 插件与接口规约） |
| 开源协议 | `#/license` | GitHub / Gitee 双仓链接、GPL-3.0 英文原文与中文译本、权利与义务摘要 |

## 目录结构（按职责分层，页面之间互不引用）

```
src/
  lib/site.js         站点常量（外链、版本、许可信息）+ hash 路由解析
  lib/data.js         内容数据（功能、插件分组、截图、文档目录）
  lib/useReveal.js    入场动画 IntersectionObserver + 主题读写
  styles/tokens.css   设计令牌（配色、模糊、阴影、缓动）—— 换肤只改这里
  styles/base.css     基础层（reset、夜航场景、动效）
  styles/components.css 组件层（面板、按钮、选项卡、徽章、代码块、卡片）
  styles/pages.css    页面层（外壳、Hero、文档双栏、协议阅读器）
  components/         无业务状态的通用件（Icon / GlassTabs / Code / Reveal / TopBar / Footer）
  pages/              四个页面，只组合 components + lib/data
  sections/DocContent.jsx 文档各章节（纯函数组件，一个章节一个组件）
  content/            GPL-3.0 英文原文与中文译本（以 ?raw 方式导入）
public/img/           图标与截图
```

新增内容：改 `lib/data.js`；新增页：`pages/` 加文件 + `App.jsx` 注册 + `lib/site.js` 的 NAV。
调整视觉：只动 `styles/tokens.css`（深色 = 夜航玻璃、浅色 = 晨光玻璃两套令牌）。

## 展示图（截图跟着源码与配色走）

首页展示图**不是存档图片**，也不是离线渲染，由在线设备截图现场生成，保证「最新界面 + 与网站一致的配色」：

```bash
flutter emulators --launch Pixel_9   # 或插真机
tool/site_shots.sh                   # 构建 → 安装 → 逐页截图 → 导出 jpg
```

- 入口：`tool/site_shots/harness.dart` —— 跑在真机/模拟器上，用**设备真实的字体与 GPU 渲染**，
  逐页按 390×844 @3x 抓 PNG。之前用 `flutter test` 离线渲染，测试字体缺字、没有真机光栅化，出来的图像是糊的。
- 编排：`tool/site_shots.sh`（debug APK → 安装启动 → 等日志 `SITE_SHOTS_DONE` → `adb pull` 回 `build/site_shots/`）
- 分镜补拍：`SET=extra tool/site_shots.sh`（插件管理 / 市场 / 安装确认 / 外观 / 三套主题 / AI / 电费 / 工坊），
  `ONLY=<关键词>` 只跑其中几张。工坊是 WebView 平台视图，`toImage` 抓不到，脚本临时把屏幕设成
  1170×2532 / 480dpi 并隐藏系统栏，改用 `adb screencap`。
- 工坊对话截图要真模型出字：`AI_KEY=sk-… AI_MODEL=deepseek-flash SET=extra ONLY=workshop-streaming tool/site_shots.sh`。
  Key 只走环境变量与 `--dart-define`，不落仓库。
- 配色：深色 = `GlassPalette.dark`（夜航玻璃），浅色 = `GlassPalette.light`（晨光玻璃）
- 导出：`tool/site_shots.py`（900 宽 → JPEG 82）
- 站点按访客主题二选一（`src/lib/shots.js`），所以切到浅色时截图也是浅色的

## 开发与构建

```bash
npm install
npm run dev        # http://localhost:5173
npm run build      # 产物在 dist/，用相对 base，可整目录搬迁
npm run preview
```

调试参数（不改用户偏好）：

- `?theme=light` / `?theme=dark` 强制主题
- `#/license?lang=en` 直接打开英文原文

## 部署

站点挂在 `https://anticraft.top/antiSIT/`（服务器 `/var/www/anticraft/dist/antiSIT/`）。
因为 base 是相对的、路由都在 hash 里，**整目录 rsync 上去即可**，不需要额外的 nginx 改写：

```bash
npm run build
scp -r dist/* root@47.100.125.150:/var/www/anticraft/dist/antiSIT/
```

## 许可

本站源码随 AntiSIT 项目以 GPL-3.0 发布。