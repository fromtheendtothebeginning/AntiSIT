# dsh-antisit-bridge

DSH Go 原生插件：把 AntiSIT 手机端只读 MCP 服务代理成 DSH 工具，让 DSH Go 本机引擎里的 Agent 直接查询课表、校园卡账单、成绩等已授权数据。

 > 当前状态：源码随 AntiSIT 仓库的 `dsh_plugin/` 托管，插件包随 AntiSIT 的 GitHub/Gitee Release 发布；代码、单元/集成测试和插件检查器已通过，**尚未在 Android 真机的 DSH Go 上实际安装验收**。真机清单见文末。

## 它能做什么

插件只做三件事：

- 在 DSH Go 输入框上方增加「连接 AntiSIT」「断开 AntiSIT」两个胶囊动作；
- 点「连接 AntiSIT」时读取剪贴板里的 AntiSIT 临时令牌（或完整配对 JSON），在本机内存里建立 MCP 会话；
- 向 DSH 注册两个工具：
  - `antisit_list_tools`：列出 AntiSIT 当前授权且标注为只读的工具、说明和参数 schema；
  - `antisit_call_tool({ name, arguments })`：把调用转发给 AntiSIT MCP 服务，返回结构化结果或 AntiSIT 的 `isError` 错误。

它不修改 DSH Go 内核，也不依赖 DSH Go 的 MCP 配置页或深链；插件运行在 DSH Go 本机引擎（Node / PRoot）里，直接访问 AntiSIT 的 `http://127.0.0.1:17653/mcp`。

## 前置条件

- Android 手机，DSH Go 使用**本机引擎**（不是电脑/SSH/中转）。DSH Go 远程主机里的 `127.0.0.1` 指向远程主机，不是手机。
 - AntiSIT **1.49.5-dev.5 或更高**（包含「MCP 连接」页面），启用「我的 → 配置 → MCP 连接」中的：
   - 「允许本机其他应用连接（后台运行）」；
   - 至少一个已授权的只读范围（默认只读权限全开，可在「访问权限」二级页面关闭部分范围；可写权限当前全部关闭）；
   - 「开启连接」；Android 13+ 需允许 AntiSIT 的通知权限。
- DSH Go 版本需支持本地导入 `.tgz` 插件与 `composer.actions` / `wants: ["clipboard"]`；已核对 `v2.3.3` 的插件文档包含这些能力与从本地导入说明。插件按 DSH Go 仓库 `main`（2027-01-01）的插件文档和 `@deepseek-ai/dsh-tools` 0.3.0-rc.2 开发，并已在 DSH Go 仓库自带检查器中加载通过。

## 安装

**方式 A（推荐）：让 DSH Go 代装**

1. 在 AntiSIT 的「MCP 连接」页面「DSH Go」卡片点「复制安装提示词」（提示词正文不显示，点击即可复制）。
2. 切到 DSH Go，使用**本机引擎**，把提示词发给输入框里的 Agent。提示词只含公开下载地址和 SHA-256 校验地址，不包含 AntiSIT 临时令牌。
3. Agent 会从 Gitee 或 GitHub 下载 `dsh-antisit-bridge-0.2.0.tgz`，核对 `.sha256`，再按 DSH Go 的插件安装流程安装并启用；需要重启本机引擎时按提示操作。如果之前装过旧版，先升级/替换为 0.2.0。

**方式 B：手动下载后本地导入（Android）**

插件包随 AntiSIT 的测试版 Release 发布，与 App 版本一起更新。下载 `dsh-antisit-bridge-0.2.0.tgz` 及同名的 `.tgz.sha256`：

- GitHub：`https://github.com/fromtheendtothebeginning/AntiSIT/releases/download/dev-1.49.5-dev.5/dsh-antisit-bridge-0.2.0.tgz`
- Gitee：`https://gitee.com/ender123/AntiSIT/releases/download/dev-1.49.5-dev.5/dsh-antisit-bridge-0.2.0.tgz`

先校验 SHA-256，再把 `.tgz` 放到手机存储，然后在 DSH Go → 设置 → 插件 → 从本地导入（仅在连接 Android 本机引擎且允许安装插件时出现），核对包名 `dsh-antisit-bridge`、版本 `0.2.0` 与来源后安装。如果没有出现「连接 AntiSIT」胶囊，重启 DSH Go 本机引擎后再看。

**方式 C：从源码构建（开发时）**

在 `dsh_plugin/` 目录执行：

```sh
npm ci
npm test
npm run build
npm pack --ignore-scripts
```

会生成 `dsh-antisit-bridge-0.2.0.tgz`；`prepack` 会在普通 `npm pack` 时自动构建。

也可以把整个 `dsh_plugin/` 目录放到本机环境，例如 `/root/.dsh/dsh-go/plugins/dsh-antisit-bridge`，然后在 DSH Go 的终端执行：

```sh
dsh plugin --profile web add /root/.dsh/dsh-go/plugins/dsh-antisit-bridge
```

按目录安装是链接到该目录，目录不能删除；修改 `src/` 后要重新 `npm run build`，再重启引擎。

## 使用

1. 在 AntiSIT「MCP 连接」打开后台运行；默认只读权限全开，可在「访问权限」二级页面调整；可在「后台运行时长」选择 15 分钟至 3 小时（默认 60 分钟），再点「开启连接」。
2. AntiSIT 点「复制连接配置」，会复制配对 JSON：

```json
{
  "kind": "antisit-mcp",
  "v": 1,
  "url": "http://127.0.0.1:17653/mcp",
  "token": "<AntiSIT 临时令牌>"
}
```

   插件也接受标准 `mcpServers` JSON，或手动点眼睛图标后复制的裸令牌（自动使用 `http://127.0.0.1:17653/mcp`）。
3. 切到 DSH Go（本机引擎）。在输入框上方点「连接 AntiSIT」。首次点按 DSH Go 会询问是否允许读取剪贴板，选择允许。
4. 等提示「AntiSIT 已连接 · N 个只读工具」。N 取决于 AntiSIT 当前授权的范围。
5. 直接用自然语言提问即可，例如「我这周还有什么课？」「这个月校园卡花了多少？」。插件 0.2.0 内置使用指引，会提示 Agent 先调用 `antisit_list_tools` 查看当前授权工具，再用 `antisit_call_tool` 调用匹配的工具；如果 Agent 仍未主动调用，可明确说「用 AntiSIT 工具查询」。

6. 用完后点「断开 AntiSIT」，或在 AntiSIT 页面/通知里停止连接。只断开 DSH Go 时，AntiSIT 连接仍然有效，可直接再次点「连接 AntiSIT」重连；如果已在 AntiSIT 停止连接，则需重新开启并复制新的连接配置。

## 安全边界

- **只连回环**：只接受 `http://127.0.0.1` 或 `http://localhost` 且路径为 `/mcp` 的地址，并归一化为 IPv4 `127.0.0.1`；拒绝局域网/公网地址、凭据、查询参数、片段和重定向。
- **只读白名单**：只暴露 AntiSIT `tools/list` 中 `annotations.readOnlyHint === true` 且 `destructiveHint !== true` 的工具；没有标注的工具不会出现在清单里，`antisit_call_tool` 在发网络请求前就会拒绝不在白名单里的名字。
- **令牌只在内存**：令牌保存在插件进程内存，不写磁盘、不写插件配置、不写日志、不放进工具结果或错误信息；插件重启或 DSH Go 重启后需要重新连接。
- **剪贴板只在点按时读取**：只由「连接 AntiSIT」动作读取当前点按携带的 `scope.clipboard`，不做后台轮询。
- **失效即清除**：收到 HTTP 401/403/404 或连接被拒绝时，立即清掉内存里的连接并提示重新开启 AntiSIT、复制新令牌；429 与超时不会误清连接。
- **不自动重试**：连接和调用都不做自动重试；AntiSIT 的查询工具本身都是只读的。
- **本地自用**：插件不做任何遥测，不访问 AntiSIT 之外的网络地址。

## 限制

- 必须先让 AntiSIT 以**显式后台模式**运行；普通的 15 分钟前台模式在切到 DSH Go 时会立即停止，插件无法调用。
 - 后台模式单次有效期默认 60 分钟，可在 AntiSIT 开启前设为 15 分钟至 3 小时（最高 3 小时），不自动续期；AntiSIT 每次重新开启都会轮换令牌，到期/重启后需重新复制连接配置并在 DSH Go 再点一次「连接 AntiSIT」。
 - 需要 AntiSIT 的临时令牌。请使用 AntiSIT 页面的「复制连接配置」按钮；插件同时兼容旧版页面手动复制的裸令牌。
- 只支持 DSH Go 本机引擎；远程主机模式不适用。
- 仅暴露 AntiSIT 标注为只读的工具；未来的新查询若没有 `readOnlyHint` 标注，会被安全过滤掉。
 - 本版本没有发布到 DSH Go 插件市场；插件包放在 AntiSIT 的 GitHub/Gitee Release 附件中，由 AntiSIT 页面提示词引导安装。

## 开发与验证

```sh
npm test                      # 18 项：配对、MCP 客户端、插件工具/动作、主动使用指引
npm run build                 # esbuild 打包到 dist/index.js；@deepseek-ai/dsh-tools 由宿主机提供
npm pack                      # prepack 会自动 build
```

使用 DSH Go 仓库自带插件检查器（需要一份 DSH Go 开发源码）：

```sh
node "$DSHGO_DEV_ROOT/sdk/plugin-kit/bin/check.mjs" . --load --json
```

当前检查结果：`package` 无问题；`load.ok = true`；注册工具为 `antisit_list_tools`、`antisit_call_tool`；原生注册 2 项（两个胶囊动作）；`notes` 为空。

测试覆盖：

- 配对 JSON、`mcpServers`、裸令牌、回环白名单、畸形/超长剪贴板输入；
- mock AntiSIT 上的 MCP 初始化、分页 `tools/list`、`tools/call`、只读过滤、业务 `isError`、401/403/404/429/连接拒绝；
- 插件工具未连接提示、配对、重配对、断开、令牌失效清态、错误脱敏、输出 schema 与原生卡片。
 - 模型可见的 guidance 系统提示词段、中文工具描述与校园关键词、零工具提示、未连接指引。

### 真机验收清单（尚未执行）

  1. 在 Android 真机通过 AntiSIT 的安装提示词（或手动导入 `dsh-antisit-bridge-0.2.0.tgz`）安装，确认 DSH Go 插件详情页显示已启用、原生动作 2 项、无清单错误。
 2. AntiSIT 开启后台模式和至少课表范围，点「复制连接配置」；DSH Go 本机引擎点「连接 AntiSIT」，允许剪贴板权限，确认提示工具数量。
3. 不点名工具，直接问「我这周还有什么课？」「这个月校园卡花了多少？」，确认 Agent 主动依次调用 `antisit_list_tools`、`antisit_call_tool` 并核对返回内容与 AntiSIT 页面/手机时间一致；再问一个非校园问题，确认不会调用 AntiSIT 工具。
4. 验证只授权课表时没有账单工具；验证 `write_like_tool` 等非只读/未标注工具不会出现。
 5. 把后台有效期设为 15 分钟（并另验证 3 小时选项），等待到期或手动停止 AntiSIT，再调用工具，确认提示重新配对且 DSH Go 日志/工具结果里没有令牌原文。
6. 验证 AntiSIT 普通模式（未开后台）切到 DSH Go 后连接失败并给出正确提示；未连接时询问校园数据，Agent 应提示先开启连接，而不是编造结果。
7. 验证 DSH Go 使用远程主机时不适用/无法连接本机回环。

真机验收需要 Android 手机与 DSH Go；本仓库开发环境无法替代，完成前不要标记为真机可用。
