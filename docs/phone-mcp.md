# 手机校园 MCP 与电脑 Agent

| 要做的事 | 手机端入口 | 电脑端角色 |
| --- | --- | --- |
| 让电脑 Agent 查手机课表、消费明细和工具数据 | 我的 → 配置 → MCP 连接 | 支持 Streamable HTTP 和自定义鉴权头的 MCP 客户端 |
| 让同一手机的 DSH Go 本机引擎查手机数据 | 我的 → 配置 → MCP 连接 | 在「DSH Go」卡片复制安装提示词，安装桥接插件后再点「连接 AntiSIT」；或手动添加远程 MCP |
| 让手机里的工坊使用电脑工具 | 拓展工坊 → ⋯ → MCP 服务器 | 提供 HTTP MCP 服务的工具或 Agent |
| 在拓展里查校园数据 | [Cordis 校园查询](extensions.md#校园查询) | 不需要电脑，也不用启动 MCP |
| 单独从电脑查看教务教学班或预览换班 | 无需手机 | [独立的 stdio 服务](campus-mcp.md)，使用 AntiSIT 服务端 |

## 电脑读取手机

建议首次用自己的 Android 手机和可信电脑，通过 USB 连接。电脑安装 Android SDK Platform-Tools，在手机上开启 USB 调试并核对电脑授权。先用 `adb devices` 确认设备已连接，再开始手机上的授权。[Android ADB 文档](https://developer.android.com/tools/adb)

1. 在手机 App 里打开「我的 → 配置 → MCP 连接」。开启时默认允许全部可用的只读范围，可写权限全部关闭；只想开放课表时，点「访问权限」进入二级页面取消其他只读范围，再点「开启连接」。
2. 在电脑终端执行下面的命令。手机端仅监听 IPv4 回环地址，电脑端也使用回环地址。多台设备连接时在 `adb` 后加 `-s <设备序列号>`。

```sh
adb forward tcp:17653 tcp:17653
```

3. 在电脑 Agent 中添加 Streamable HTTP MCP 服务。URL 填 `http://127.0.0.1:17653/mcp`，请求头填 `Authorization: Bearer <手机显示的临时令牌>`。点击手机页面的眼睛图标可查看令牌。使用客户端的凭据输入框或会话环境变量，避免把令牌写进项目、聊天记录或命令历史。只支持启动 stdio 子进程的客户端需要单独的 HTTP 转接器。
4. 重新连接后调用 `tools/list`。试问“用 get_timetable 查询指定日期的课，按实际开始时间列出教室”。需要调整读取范围时先停止连接，到「访问权限」修改后重新开启并换新令牌。工具描述和参数以当前授权返回的清单为准。
5. 用完点「停止连接」，在电脑上运行 `adb forward --remove tcp:17653`，清掉客户端的临时凭据。若电脑端端口冲突，可只更换命令中的第一个端口和客户端 URL 端口。

支持无线调试的设备也可在可信 Wi-Fi 下，按 [ADB 无线配对说明](https://developer.android.com/tools/adb#connect-to-a-device-over-wi-fi)完成配对，再运行相同的转发命令。无需将手机服务绑定到局域网或公网。

### 授权与排查

 - 服务默认关闭。开启后默认允许全部可用的只读范围；「访问权限」二级页面可逐项调整或全选/取消全选。写入权限默认全关，按需逐项或全选开启，停止连接后重置。每次开启生成新令牌：Android 上一律以后台模式运行，单次有效期默认 60 分钟，可在开启前选择 15 分钟至 3 小时（最高 3 小时），期间切到其他应用仍可使用，但退出页面、切换会话、停用插件、从最近任务划掉 App 或到期时仍会停止；不支持后台保活的平台只有前台 15 分钟，应用失去前台时停止。停用插件后需重新连接并发现工具。
 - 令牌持有者在有效期内可反复读取已授权范围。模型提供方可能接收结果，包括日程备注、消费地点和成绩。仅向信任的客户端开放必要范围，避免公开端口。校园认证由手机处理，电脑无需校园密码。协议参考 [MCP Streamable HTTP](https://modelcontextprotocol.io/specification/2025-11-25/basic/transports)。
 - 每个 MCP 客户端使用独立会话；客户端断开时可以发送 DELETE 只结束自己的会话，不影响之后重新初始化。同一个 AntiSIT 连接期间，DSH Go 断开后可直接再次点「连接 AntiSIT」，不需要重启服务或重装插件。HTTP 401 时核对当前令牌和 Bearer 前缀。403 表示网页 Origin 或非回环 Host 被拒绝。GET 返回 405 属于预期，客户端应通过 POST 初始化并发起查询。连接被拒绝或返回 404 表示服务未开启、已到期或已停止。未登录、需要验证码或校内网络不可达时，在手机完成连接再手动查询。
- 手机 MCP 不提供付款码、签到、直接选退课、原始接口代理或任意命令执行。独立 stdio 服务的写入配置对手机无效。

## 写入权限

在「我的 → 配置 → MCP 连接 → 访问权限」的「可写权限」逐项勾选或全选，点底部悬浮的「完成」后开启连接。也可以只开写权限。可写区与读取区的全选互不影响。以下工具只在对应插件和权限都启用时出现，普通拓展无法通过校园查询调用它们。

每次写入前在 AntiSIT 核对对象与内容。使用 DSH Go 时切回 AntiSIT 确认，60 秒内未确认会取消。停止连接、账号变更、客户端会话失效或停用插件后，待确认的请求不能提交。已发出的请求无法撤回。客户端应给写入预留足够的等待时间，建议至少 120 秒。禁止自动重试，若收到 `write_outcome_uncertain`、超时或连接中断，先核对手机或学校系统的实际结果。

| 权限 | MCP 工具 | 行为 |
| --- | --- | --- |
| 调整课表 | `adjust_timetable(lessonKey, targetDate, startMin, endMin, semester?, place?)` | 用 `get_timetable` 的原始课次键，日期格式 `YYYY-MM-DD`，时间为从零点算起的分钟数。仅移动一次，冲突或无效日期会被拒绝。可在调休设置按组撤销，沿用课表云同步，不改教务选课。 |
| 充值电费 | `recharge_electricity(amount)` | 从校园卡向手机绑定宿舍充值，单位元，0.01 至 500，最多两位小数。沿用 App 风险提醒拦截，命中时返回 `risk_blocked`。不得向客户端提供支付密码。 |
| 报名活动 | `signup_activity(name, start?)` | 用 `get_activities` 的完整活动名，同名时加原始开始时间。须唯一匹配，并复核详情、窗口、名额和报名状态。 |
| 提交学生评教 | `get_evaluation_form(targetRef?)`、`submit_evaluation(formRef, scores, comment?)` | 第一次不传参数列待评和已保存项，再传教师对应的引用获取题目。按题序填写本人指定的整数分数，提交不可撤销。提交后复查同一教师。若校方要求先读须知，请先在手机评教页完成。 |
| 加入待抢计划 | `search_grab_sections(query)`、`add_to_grab_plan(sectionRef)` | 按课名搜教学班，结果截断时缩小关键词。核对重复与冲突后加入本次登录的内存计划，子教学班可在抢课页补选。返回 `planned` 和 `started: false`，只能由用户在抢课页启动。退出账号或结束 App 进程后计划失效。 |
| 安装拓展 | `search_extensions(query?, source?)`、`inspect_extension(url, sha256)`、`install_extension(method, ...)` | 三种方式：`method=market` 按 `id`（可选 `source`，省略为官方目录，否则为第三方源的 id / 输入或标签）从插件市场安装或更新；`method=url` 安装 https 地址的 Cordis 拓展 zip，传 `inspect_extension` 的 `ref` 免二次下载，或 `url` + `sha256`；`method=bookmark` 只添加网址书签（`name`、`url`），不安装代码。市场条目由签名目录与 sha256 背书；网址 zip 校验 sha256、走权限门，装前先在手机上列出包内清单与权限。不需要校园登录；同 id 已被别的源占用、已有同 id 拓展，或清单里的 `minAppVersion` 高于本机时拒绝。 |

评教、待抢计划与安装拓展权限各自包含对应的只读查找工具。引用只在同一客户端会话内有效，失效后重新查找。课表和活动的常规查询需另开相应读取权限。演示模式不提交电费、报名或评教，演示目录里的市场安装直接落到已装状态。

## 同一手机上的 DSH Go（本机直连）

DSH Go 的手机本机引擎基于 PRoot，与 AntiSIT 共享回环网络，因此不需要 USB 或 adb。这个方式只在 DSH Go 使用**本机引擎**时成立；如果 DSH Go 连接的是电脑或远程主机，MCP 客户端在远程主机上，`127.0.0.1` 指向的是那台电脑，不是手机。

**推荐：通过桥接插件接入**

1. 在 AntiSIT「我的 → 配置 → MCP 连接」按需在「后台运行时长」选择 15 分钟至 3 小时（默认 60 分钟），再点「开启连接」。默认只读权限全开、可写权限全关；需要收紧时点「访问权限」进入二级页面调整并保存。Android 13+ 需要允许通知权限，系统会显示可停止的常驻通知。
2. 在页面顶部的「DSH Go」卡片点「复制安装提示词」（提示词正文不显示，点击即可复制），发给 DSH Go 本机引擎的 Agent，让它从 GitHub 或 Gitee 下载并安装 `dsh-antisit-bridge` 0.3.0 插件；如果之前装过旧版，先升级/替换并重启本机引擎。提示词只含公开下载地址和校验地址，不含 AntiSIT 临时令牌；插件包随 AntiSIT 的 GitHub/Gitee Release 一起发布，源码位于 `dsh_plugin/`。
3. 安装完成后，在 AntiSIT 的「DSH Go」卡片点「复制连接配置」，在 DSH Go 输入框上方点「连接 AntiSIT」并允许读取剪贴板。之后直接用自然语言问「我这周还有什么课？」「这个月校园卡花了多少？」；插件 0.3.0 会引导 Agent 先调用 `antisit_list_tools` 查看当前授权工具，再用 `antisit_call_tool` 调用匹配的工具，不要凭记忆回答。
4. 只断开 DSH Go 时，AntiSIT 连接仍在运行，可直接再次点「连接 AntiSIT」重连；如果已在 AntiSIT 点「停止连接」，则需重新开启并复制新的连接配置。用完后在 DSH Go 点「断开 AntiSIT」，或在 AntiSIT 页面/通知点「停止连接」。

**如果 Agent 仍未主动调用**：先确认 AntiSIT 后台连接有效、当前授权范围包含要查的数据；再在对话里明确说「用 AntiSIT 工具查询我的课表/账单」。仍不调用时，检查 DSH Go 插件详情是否已启用 0.3.0，并重启本机引擎。未连接时 Agent 应提示先开启连接，而不是编造结果。

**不安装插件时的备用方式**

在 DSH Go 的「连接器与 MCP / 自定义 MCP 服务器」添加远程服务：URL 填 `http://127.0.0.1:17653/mcp`，请求头填 `Authorization: Bearer <AntiSIT 页面显示的临时令牌>`。DSH Go 需为支持远程 URL 和自定义请求头的版本，界面名称可能随版本变化。

后台模式单次有效期默认 60 分钟、最高 3 小时，不自动续期；每次重新开启都会换新令牌，需要重新复制连接配置或更新 DSH Go 里保存的请求头。到期、手动停止、从最近任务划掉 AntiSIT、切换账号或停用插件后，服务与令牌立即失效，旧令牌会收到 401、404 或连接失败。令牌只在本次会话有效、不落盘，通知不显示令牌；DSH Go 保存的是临时凭据，不要分享。
## 手机使用电脑工具

电脑上的 Agent 必须提供 MCP 服务端接口。如果它只会调用工具，可单独运行所需的受限 MCP 工具服务。假设电脑服务监听 `127.0.0.1:17654/mcp`，使用另一方向的端口转发。[Android 反向端口转发文档](https://developer.android.com/develop/ui/views/layout/webapps/access-local-server)

```sh
adb reverse tcp:17654 tcp:17654
```

在手机「拓展工坊 → ⋯ → MCP 服务器」填 `http://127.0.0.1:17654/mcp` 和电脑服务要求的鉴权头。先测试只读工具，保持完全访问关闭。用完移除服务器并运行 `adb reverse --remove tcp:17654`。工坊会将连接配置及请求头保存到本机偏好设置，建议使用易撤销的专用短期凭据。普通拓展不能调用工坊的 `mcp.*` 管理接口。

## 查询清单

每一行对应一个独立可选范围。拓展的 `ext.json` 按需声明左列权限。所有参数都可省略。分页从 1 开始，每页 20 条，用 `hasMore` 判断是否继续。学年 `xnm` 和学期 `xqm` 须同时给出，均为字符串，例如 `"2025"` 和 `"3"`（第一学期）或 `"12"`（第二学期）。

| 拓展权限 | 工具与参数 | 返回内容 |
| --- | --- | --- |
| `timetable` | `get_timetable(semester, date)` | 本机课表。按 `YYYY-MM-DD` 查当天的 `effectiveCourses`、`events`，已考虑调课。省略日期读整学期，含基础课程、学期列表、作息与当前周 |
| `ecard_bills` | `get_ecard_bills(month, page)` | 默认当月，`YYYY-MM`。消费与充值流水 `entries`、全月 `expenseTotal` 和 `rechargeTotal`，金额单位为元，合计可能为空，不要跨页累加合计 |
| `campus_electricity` | `get_electricity()`、`get_electricity_history(days)` | 余额、剩余电量和历史 `records`，默认近 90 天，接受 1–365 天，不返回寝室号和校园卡余额 |
| `campus_activities` | `get_activities(page)`、`get_signed_activities(page)` | 活动和我的报名，分页 `items`，不含联系方式和报名参数 |
| `campus_score` | `get_score()`、`get_credit_records(page)` | 二课学分、分类和分页加分明细 `items` |
| `campus_exams` | `get_exams(xnm, xqm)` | 默认当前学期，返回 `exams`，含时间、地点、座位 |
| `campus_grades` | `get_grades(xnm, xqm, page)` | 默认全部学期，返回绩点和分页 `items`，含课程名 `kcmc`、成绩 `cj`、学分 `xf` |
| `campus_academic` | `get_academic_progress()` | `categories` 培养方案分类、已获和缺少学分、课程修读状态，不包含分数 |
| `campus_courses` | `get_selected_courses()` | 按轮次 `scopes` 列出已选课程和状态，不返回内部控制参数或退课令牌 |
| `campus_evaluation` | `get_evaluation_status()` | 待评、已保存、已提交数量。不会确认已读须知或提交评教 |

课表取本机数据，消费明细由手机查询校付宝，其他工具沿用 App 的直连或服务器模式和已有快照策略。MCP 成功结果提供 `structuredContent` 和 JSON 文本。业务错误使用 `isError`，常见错误码有 `invalid_arguments`、`unavailable`、`login_required`、`query_failed`。无权限或插件停用时，工具也可能直接不在清单中。

## 开发与验证

核心契约见 [campus_queries.dart](../packages/campus_core/lib/campus_queries.dart)。功能插件通过 `FeaturePlugin.campusQueries` 贡献只读处理函数，`CampusReadApi` 按启用状态和范围过滤并校验参数。页面共享 [取数层](../packages/campus_core/lib/campus_tool_data.dart)，外部只接收逐层选取的字段。新增查询需同时更新工具描述、权限说明、正反例测试和上表。

```sh
flutter test --no-pub test/phone_mcp_actions_test.dart test/mcp_permissions_page_test.dart test/campus_queries_test.dart test/phone_mcp_test.dart test/extensions/bridge_workshop_test.dart
```

这些测试使用本机回环和演示数据。真机还需验证 USB 转发、后台模式切后台保持与 DSH Go 本机直连、DSH Go 插件安装提示词与连接、插件 0.3.0 下 Agent 是否主动调用 AntiSIT 工具、最长 3 小时有效期、令牌轮换，以及只读查询。
