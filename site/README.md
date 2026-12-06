# antiSIT 官网前端

AntiSIT（校源通）官方网站前端 —— 纯静态 React + Vite：

| 页面 | 路由 | 内容 |
|---|---|---|
| 主页 | `#/` | 首屏 Logo、插件依赖树、十个功能、两种接入方式 |
| 网页演示 | `#/demo` | 可交互的 Flutter 手机演示，从首页 Logo 进入 |
| 介绍 | `#/about` | 是什么 / 不是什么、四条设计原则、包结构、演进脉络、技术栈 |
| 开发文档 | `#/docs` | **写拓展的完整教程**：拓展是什么 → 第一个拓展 → 生命周期 → AntiUI → 主题 → 页面栈 → 存储 / 联网 / AI / 通知 → 权限 → 打包 → 发布 → 迁移（附录放 Dart 插件与接口规约） |
| 开源协议 | `#/license` | GitHub / Gitee 双仓链接、GPL-3.0 英文原文与中文译本、权利与义务摘要 |

## 目录结构（按职责分层，页面之间互不引用）

```
src/
  lib/site.js         站点常量（外链、版本、许可信息）+ hash 路由解析
  lib/data.js         内容数据（功能、插件分组、文档目录）—— 改文案只动这里
  lib/pluginData.js   插件依赖数据（来自 assets/plugin_folders.json 与宿主核心插件）
  lib/useReveal.js    入场动画、指针光晕（卡片 + 全局光斑）、3D 倾斜、主题读写
  styles/tokens.css   设计令牌（配色、光晕、阴影、缓动）—— 换肤只改这里
  styles/base.css     基础层（reset、极光底、指针光斑、焦点态、入场、页面切换）
  styles/components.css 组件层（按钮、光晕卡片、面板、手机、选项卡、代码块、数据流、步骤条）
  styles/pages.css    页面层（外壳、首屏、文档双栏、协议阅读器、响应式）
  components/         无业务状态的通用件（Icon / GlassTabs / Code / Reveal / Phone / PluginMap / Aurora / TopBar / Footer）
  pages/              官网各页面
  sections/DocContent.jsx 文档各章节（纯函数组件，一个章节一个组件）
  content/            GPL-3.0 英文原文与中文译本（以 ?raw 方式导入）
public/img/           图标
```

新增内容：改 `lib/data.js`；新增页：`pages/` 加文件 + `App.jsx` 注册 + `lib/site.js` 的 NAV。
调整视觉：只动 `styles/tokens.css`（深色 = 夜航极光、浅色 = 晨光两套令牌）。

## 网页演示

首页 Logo 链接到 `#/demo`。演示页按需加载，进入后才请求 Flutter Web 资源。手机外壳由 React 绘制，屏幕内嵌 Flutter Web。入口 `../lib/site_demo.dart` 使用 App 当前的导航、主题和插件页面，校园数据由 `campus_core` 的 `DemoData` 在浏览器内提供。

- 课表、校园码、成绩和电费快捷按钮通过同源消息打开对应 Flutter 页面。
- 演示设置保存在独立的浏览器存储前缀下。「连接设置」和「检查更新」分别使用本地模拟结果和示例版本。
- 「AI 设置」使用内置模型列表与模拟测试结果。「备份与恢复」通过浏览器下载和导入本地 JSON。「退出登录」可切换到访客状态，再从「我的」登录示例账号。
- 「拓展」使用 App 的页面和本地示例市场，可体验安装与更新流程。运行拓展和导入 Cordis 压缩包需要原生 App。
- 演示以 390 逻辑像素宽渲染，按手机外壳宽度缩放。
- 网页中文回退字体由 Noto Sans SC 裁剪而来，随演示静态资源提供，许可见 `../web/fonts/OFL.txt`。

## 插件依赖树

「三十多个插件，谁依赖谁」一块是思维导图（`components/PluginMap.jsx`）：

- 数据在 `lib/pluginData.js`，和 App 里「插件管理」用的是同一份依赖关系。
- 宽屏左右分列（核心 / 契约层 / 主题 / AI 提供商 ｜ 底栏页 / 取数与工具卡 / 提醒与桌面 / 能力），窄屏收成单列。
- 点类别收起或展开，点插件高亮硬依赖（实线）与可选依赖（虚线），右侧面板列出依赖与被依赖。
- 拖动平移，按钮或 Ctrl + 滚轮缩放；每个插件的截图位留空（虚线框「截图待补充」），等以后补图。

## 动效与光晕（都在前端，零依赖）

- **极光底**（`Aurora`）：四团径向渐变缓慢漂移，固定合成层，不参与滚动重排。
- **指针光斑 + 卡片光晕**：鼠标经过时卡片边框与底面在指针附近亮起（`--mx` / `--my`），全局光斑带惯性跟随。
- **手机**：演示页手机随鼠标做 3D 倾斜，指针落在手机上时停止倾斜。
- **切页**：View Transitions 整页交叉淡化，顶栏不动、导航滑块滑过去；不支持的浏览器退化为淡入。
- 全部动效遵守 `prefers-reduced-motion`；触摸设备不做指针跟随。

## 开发与构建

需要 Node.js 和 Flutter SDK，`flutter` 与 `dart` 需在 PATH 中。开发和生产构建会先用当前 App 源码生成 `public/app-demo/`，也可以单独运行 `npm run build:demo` 更新已启动的开发预览。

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
