# AntiSIT 官网定制版 + 可视化工作台

这是 [AntiSIT](https://github.com/fromtheendtothebeginning/AntiSIT) 官网 `site/` 的一套定制版本：

- **可直接部署的成品**：`deliver/antiSIT/`，整目录覆盖到服务器即可上线；
- **可视化工作台**：`studio/`，在浏览器里点页面改文字/图片/样式，不用写 React；
- **95 处文案与隐藏调整**：已写进 `studio/state.json`，工作台打开后能继续改、撤销、看历史。

线上效果：<https://anticraft.top/antiSIT/>

## 快速开始

需要 Node.js LTS（<https://nodejs.org>）。

1. 双击 `启动设计工作台.cmd`；
2. 浏览器打开 <http://127.0.0.1:5178/studio/>；
3. 改完点右上角「生成成品」，会重新生成 `deliver/antiSIT/`；
4. 把 `deliver/antiSIT/` 里的全部文件覆盖到服务器 `/var/www/anticraft/dist/antiSIT/`。

上传前建议先备份服务器上的原目录；上传后按 `Ctrl + F5` 强制刷新。

## 目录

```
site-custom/
  启动设计工作台.cmd
  停止工作台.cmd
  生成成品文件夹.cmd
  使用说明.md          ← 完整操作说明
  studio/              ← 工作台（server.mjs / export.mjs / 编辑器界面 / state.json）
  site/dist/           ← 原版构建产物，仅供工作台预览；成品不依赖它
  deliver/antiSIT/     ← 当前成品（已含 custom.css / custom.js 与 95 处修改）
```

`studio/state.json` 是全部修改的源数据；`studio/history/`、`studio/uploads/` 在运行时自动创建，不纳入仓库。

## 说明

- 本目录是「覆盖层」方案：不改 React 源码，部署时在 `index.html` 里挂 `custom.css` 和 `custom.js`，由它们重放文字/样式补丁；因此原站的交互、路由、动画都不受影响。
- 工作台预览用的是 `site/dist/` 原版；`deliver/antiSIT/` 是叠加修改后的成品。
- 源码级改动（新增板块、改交互）仍需回到原仓库 `site/src/`，构建后把新的 `dist/` 放进 `site/dist/`。

## 来源

Fork 自 `fromtheendtothebeginning/AntiSIT`，站点源码随项目以 GPL-3.0 发布。
