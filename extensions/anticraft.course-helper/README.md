# 学习通签到（anticraft.course-helper）

AntiSIT 第三方 Cordis 拓展：多账号切换、一次扫码多账号同时签到、虚拟定位与免扫码手势码/静态二维码。

- 第三方源地址：`https://anticraft.top/api/ext-source/`
- 公钥指纹：`ABDC-9BEA-113D`
- 安装：App「拓展 → 市场 → 插件源 → 添加第三方源」填源地址，或扫 anticraft.top 管理后台「插件源」页的二维码
- 权限：`storage`、`secrets`、`network`、`login`、`camera`、`clipboard`
- 系统能力全部走 App 通用宿主接口（`ctx.net.request` / `ctx.login.open|clear` / `ctx.scan.open` / `ctx.secrets` / `ctx.storage` / `ctx.clipboard`），不含任何写入 App 宿主的学习通专用逻辑

发布方式：在 anticraft.top 管理后台「插件源」上传由本目录打包出的 zip（根目录含 `ext.json` + `main.js` + `style.css`），服务端校验后重建 `market.json` 与 Ed25519 签名。
