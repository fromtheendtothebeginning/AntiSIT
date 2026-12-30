# 教务换教学班 MCP（stdio）

要让电脑 Agent 查询手机上的实际课表、校园码消费明细或工具数据，请使用 [手机端只读 MCP](phone-mcp.md)。两套服务独立运行，手机端只需要手机上的登录状态和当次授权。

纯 Dart 包 [campus_mcp](../packages/campus_mcp/pubspec.yaml) 提供一个 **stdio MCP server**：让支持 MCP 的宿主读取当前教务课程、真实教学班与官方名额，并在用户明确确认后尝试把同一门课的已选教学班换到另一个可选教学班。

它不提供人类 CLI、HTTP 服务、App 内 AI 接入或 App 发版改动。后端只调用已有 AntiSIT 服务器模式的校园开放接口；本方不实现教务 CAS、验证码识别或代理隧道。

## 运行

先在工作区根目录安装依赖（仅首次或依赖变化后）：

```bash
flutter pub get
```

宿主配置示例（占位符不是真实凭据；不要把真实值提交进仓库）：

```json
{
  "mcpServers": {
    "antisit-campus": {
      "command": "dart",
      "args": ["run", "packages/campus_mcp/bin/antisit_campus_mcp.dart"],
      "env": {
        "ANTISIT_MCP_BASE_URL": "https://your-antisit-server.example",
        "ANTISIT_MCP_ACCESS_TOKEN": "<AntiSIT 账号令牌或由账号登录换取>",
        "ANTISIT_MCP_STUDENT_ID": "<教务学号>",
        "ANTISIT_MCP_CAMPUS_PASSWORD": "<教务密码>",
        "ANTISIT_MCP_ENABLE_WRITES": "1"
      }
    }
  }
}
```

- 宿主的工作目录应为工作区根目录；若宿主找不到 `dart`，把 `command` 改成该 Dart SDK 的 `dart.exe`/`dart` 绝对路径。
- `ENABLE_WRITES` 是字符串，只有精确为 `"1"` 才开启预览与执行工具；不设、设为 `"true"` 或其他值都是只读模式。
- stdio 的 stdout 只输出 MCP 协议帧，启动诊断写 stderr，不回显配置或上游响应。
- 启动前需要 `flutter pub get`。若宿主不会传工作目录，可在配置中显式设置宿主支持的 `cwd` 字段。

### 配置项

所有配置只从进程环境变量读取，不接受工具参数；错误只报告缺少的变量名，不报告值。

| 环境变量 | 必填 | 含义 |
| --- | --- | --- |
| `ANTISIT_MCP_BASE_URL` | 是 | 已有 AntiSIT 服务的 HTTPS 根地址（本地测试可以是 `http://127.0.0.1:端口`） |
| `ANTISIT_MCP_ACCESS_TOKEN` | 二选一 | AntiSIT 登录令牌；读取用 Bearer 鉴权，写请求也只用该会话，不在写失败后重新登录 |
| `ANTISIT_MCP_USERNAME` + `ANTISIT_MCP_PASSWORD` | 二选一 | 未提供访问令牌时，由 MCP 进程向 AntiSIT 的 `/api/login` 换取访问令牌并缓存于内存；仅读请求可有限重登一次，写请求不自动重新登录 |
| `ANTISIT_MCP_STUDENT_ID` | 是 | 交给 AntiSIT 服务转发给教务的学号 |
| `ANTISIT_MCP_CAMPUS_PASSWORD` | 是 | 交给 AntiSIT 服务转发给教务的密码 |
| `ANTISIT_MCP_ENABLE_WRITES` | 否 | 精确字符串 `"1"` 时注册真实写工具；否则只注册只读工具 |

令牌、密码、退课令牌、选课令牌不会进入工具参数、工具结果、错误消息或文档。它们只存在于 MCP 子进程内存和发往已配置 AntiSIT 服务的请求中。

## 工具

### `get_course_details`（始终注册，只读）

参数均可省略，但不能同时使用多个入口：

| 参数 | 类型 | 说明 |
| --- | --- | --- |
| 空参数 | — | 返回当前每个选课轮次的已选真实教学班、公开课程代码、教师、时间、名额基础信息与引用 |
| `query` | string，1–80 字符 | 去空白、忽略大小写匹配课程名、公开课程代码、教师或教学班号；返回 `selectedMatches` 与可选目录 `courses`，每页最多 10 门 |
| `includeSections` | boolean | 仅与 `query` 搭配；为 `true` 时第一页每门课返回同课程教学班摘要，默认 `false` |
| `courseRef` | string | 展开这门课全部真实教学班，每页 20 个；含当前是否已选、名额、时间、父子教学班 `subClassGroups[groupRef, optionRef]` |
| `sectionRef` | string | 聚焦一个已选或候选班；返回该课程详情，`focusFound` 表示引用仍能在当前目录找到 |
| `page` | string | 只使用上次结果 `nextPage.page` 的不透明翻页引用；不能用于已选概览 |

返回中的 `courseRef`、`selectedRef`/`sectionRef`、`groupRef`、`optionRef` 都是 **本进程内存中的随机短期引用**，不是官方 ID。它们重启即失效，不能跨进程、跨账号复用。候选班用了 `sectionRef`，已选行同时给 `selectedRef` 与同值的 `sectionRef`，确认预览的 `fromSectionRef` 使用已选行的 `selectedRef`。

只读查询从当前官方响应聚合，不返回原始 JSON、内部稳定 ID 或临时写令牌。读失败不会生成预检计划。

### `preview_teaching_section_change`（仅写入模式，只读预检）

| 参数 | 必填 | 说明 |
| --- | --- | --- |
| `courseRef` | 是 | 同一门课的引用 |
| `fromSectionRef` | 是 | 当前已选旧教学班的 `selectedRef` |
| `toSectionRef` | 是 | 同课程、同选课范围的目标班引用 |
| `subClassChoices` | 目标有父子班时是 | `[{"groupRef":"…","optionRef":"…"}]`；每个类别恰好一个，目标无父子班时省略 |

该工具 **绝不发送退课或选课**。它读取最新官方状态并逐项检查：

- 课程、旧班、新班来自同一课程身份与同一当前轮次；轮次或引用失效即拒绝。
- 旧班在当前已选中恰好一行、状态为已选上（accepted）、有退课令牌；同课程其他班中目标不能已被选上。
- 目标教学班有可核实的容量与已选人数，且至少剩余 1 个名额；容量未知或已满都拒绝。
- 父子教学班：按最新官方组别逐类选恰好一个存在的选项；缺项、多项、重复、组别/选项引用不匹配都拒绝。旧班或其他已选课有父子班时，其子班令牌/时间也必须能现取，否则不能判断可退性或冲突。
- 用教务真实周次、星期、节次解析旧班、目标（含所选子班）及 **所有其余已选课程**（不区分已选/待筛选，一律保守参与）。目标或任何其余课程缺可判定的周次/节次、解析出的是推断周次（例如没有明确周次），都拒绝预检，绝不猜「不冲突」。
- 存在任何实际周次重叠冲突就拒绝，并给出冲突的其他课程名和时段。

通过后返回：

```json
{
  "status": "confirmation_required",
  "planId": "plan_…",
  "planDigest": "…",
  "expiresAt": "2026-12-20T10:02:00.000Z",
  "change": {
    "course": {},
    "oldSection": {},
    "newSection": {},
    "targetSeat": {},
    "checks": {}
  },
  "safety": {
    "atomic": false,
    "autoRetry": false,
    "autoRollback": false,
    "risk": "…先退旧再选新，不保证选回…"
  },
  "nextStep": "…"
}
```

计划仅存本进程内存，绑定当前进程与官方快照，**TTL 120 秒，一次性消费**。摘要是稳定事实（课程、旧班/新班身份、时间、名额、子班选择及所有其余已选课时间等）的 SHA-256，不包含会轮换的临时令牌。名额、时间、已选或子班选择变化会使摘要变化或预检失败；宿主必须重新读取、重新预览并再次取得用户确认。

未通过时返回 `status: "precondition_failed"` 与 `reasons` 数组，零写入。常见原因包括 `same_section`、`target_full`、`target_capacity_unknown`、`target_schedule_unknown`、`other_schedule_unknown`、`time_conflict`、`target_already_selected`、`subclass_choices_incomplete_or_unexpected`、`subclass_option_gone`、`old_section_not_droppable`。

### `apply_teaching_section_change`（仅写入模式，真实破坏性写操作）

参数只有：

| 参数 | 必填 | 说明 |
| --- | --- | --- |
| `planId` | 是 | 上一工具返回的一次性计划 ID |
| `planDigest` | 是 | 同一预览返回的摘要，原样传递，不得修改 |

MCP 注解为 `readOnlyHint=false`、`destructiveHint=true`、`idempotentHint=false`、`openWorldHint=true`（真实开放世界）。**宿主调用前必须向用户展示预览的课程、旧班、新班、教师、时间、地点、子班选项、名额与风险，并取得明确批准。** 工具不会代替宿主确认；宿主也不应在展示预览后自动链式调用它。

执行顺序固定：

1. 校验参数、计划存在/未过期/未消费、摘要匹配以及当前进程无其他未完成写。
2. 重新读取官方课程/已选/名额/子班，全量重算预检与摘要；任何变化返回 `plan_stale`，**仍未写入**。网络读异常也不会开始写。
3. 通过后立即同步消费计划并使旧计划全部失效，然后最多只发一次退旧班；使用刚刷新的父/子退课令牌。
4. 若退课有成功标记，重新读取轮次与已选，确认旧班真的不在。若只是响应成功但旧班仍在、或读取失败，立即停止，不选新班。
5. 旧班确认不在后，重新读取目标教学班、名额与子班令牌，并重新计算冲突。若已满/消失/冲突/子班组别缺失、或目标实际时间/所选子班安排相对已批准快照发生变化，返回 `target_unavailable_after_drop`，不发送选课，不选回旧班。
6. 条件仍满足才最多发一次选新班，使用刚刷新的课程控制值、父班令牌及所选各子班令牌。
7. 无论写响应如何，最后再次读取官方已选。只有旧班不在且目标班为 accepted 才返回 `swapped`；读失败或最终状态不一致返回 `writes_unconfirmed`。

**不是原子换班。** 退旧班与选新班是两个独立教务写请求。旧班退掉后，新班仍可能被抢占、被筛、违反学分限制、响应不确定或实际执行失败；旧班位置可能已被别人选走，绝不保证能选回。任何阶段都不自动重试、不自动回滚、不自动重新登录后重写、不发送第三次写请求。

## 结果与错误

写结果不要只看 HTTP 状态。`swapped` 只来自最终官方已选的 accepted 验证。

| `status` | 含义 | 写请求/旧班/新班事实 |
| --- | --- | --- |
| `swapped` | 已核实换班成功 | 旧班已在最新已选消失，目标班 accepted；`writes` 标明是否实际发了退/选；`targetAlreadyPresent=true` 表示退后已发现别人或先前操作已选上目标，本次未额外发选课 |
| `drop_rejected` | 退旧被明确拒绝，或确定未发出 | 只可能尝试退一次，未发选课；旧班是否仍在以只读核实为准 |
| `drop_outcome_uncertain` | 退旧响应/传输不确定 | 只可能尝试退一次，未发选课，不重试 |
| `drop_not_reflected` | 退旧收到成功标记但最新已选仍列旧班 | 未发选课，只读核实 |
| `state_unconfirmed_after_drop` | 退旧收到成功标记，但随后无法核实当前已选/轮次 | 无法确定旧班实际状态，未发选课，只读核实 |
| `target_unavailable_after_drop` | 旧班已退并确认不在，但目标不再满足条件 | 未发选课；不自动选回旧班 |
| `select_rejected` | 旧班已退，选新被明确拒绝或未发送 | 最多尝试选一次，不重试、不回滚 |
| `select_outcome_uncertain` | 旧班已退，选新响应/传输不确定 | 最多尝试选一次，不重试、不回滚；立即只读核实 |
| `writes_unconfirmed` | 写响应曾显示成功，但最终核实读取失败或状态不一致 | 不能当成功；不自动重发或回滚，只读核实 |
| `precondition_failed` | 仅预览，预检未通过 | 零写入，无计划 |
| `plan_stale` | 计划尚在则重读条件/摘要已变化，或已被另一写尝试作废 | 此调用零写入；需重新预览并再次确认 |
| `plan_invalid` / `plan_expired` | 计划不存在、已消费、摘要错配或超过 120 秒 | 零写入；重新预览 |
| `write_in_progress` | 本进程已有另一项真实换班执行中 | 本次未写入；等它完成并核实，不并发操作同一账号 |
| `writes_disabled` | 服务未启用写入 | 零写入 |
| `invalid_arguments` | 参数名/类型/组合不符合工具 schema | 零写入 |

业务或传输异常以结构化错误返回：`{"status":"error","error":true,"code":"…","message":"…","uncertain":false/true}`，MCP `isError=true`。可能 `code` 包括 `not_configured`、`invalid_ref`、`auth_required`、`account_login_failed`、`tunnel_unavailable`、`rate_limited`、`upstream_unavailable`、`upstream_rejected`、`write_outcome_uncertain`、`write_request_rejected`、`subclasses_unavailable`。错误不包含秘钥、请求体或上游原文。

只读 HTTP 边界允许有限恢复：读请求遇 401 时，仅在配置为账号密码登录（非静态访问令牌）且未重登过的情况下重登一次并重发；遇 202（校园隧道准备）最多 9 次请求/累计等待不超过 46 秒；429 最多 3 次请求且累计限流等待不超过 10 秒。写请求不走这些恢复：网络中断/超时、202、429、5xx、畸形 2xx 均为 `uncertain=true`；401/403/其余 4xx 为确定未成功；每个写接口物理上只 POST 一次。

## 边界与已知限制

- **只支持经典父子教学班**：目标无子班时不得传选项；目标有子班时须逐类选一个。只支持官方已返回且当前可选的目标，不支持跨课程、跨轮次、改选课范围或退课后重新抢其他课。
- **不处理验证码交互**：MCP 无用户交互登录入口。会话失效、需要验证码、隧道不可用等会如实报错。需要用户在官方客户端/已有 AntiSIT 机制完成登录或验证；本工具不自动代填、不绕过，也不在写失败后重新登录重写。
- **只读不等于可持久化引用**：所有引用、翻页游标与确认计划都在内存。宿主重启/断连后须重新调用 `get_course_details` 和预览，重新取得用户批准。
- **单进程互斥，不跨进程加锁**：同一账号不要同时运行多个 MCP 进程或另一个真实写客户端。另一进程/官方选课页面造成的并发变化由写前后重读发现，但不能阻止，且旧班退掉后不保证目标仍可选中。
- **不自动回滚**：退旧成功而目标不可用/选课失败是明确可能的中间失败；结果给用户与模型看，后续是否重新规划另一目标或处理旧班由用户决定并发起新一轮确认，不能隐式做。
- **不直接支持只连 App 直连模式的独立部署**：需要已有 AntiSIT 服务器的开放课程接口。App 的本地缓存课表不会由本进程修改，成功换班后 App 可能需刷新才显示。

## 测试与真实验收

相关测试全在宿主仓库的 [test/campus_mcp_test.dart](../test/campus_mcp_test.dart) 与 [test/campus_mcp_transport_test.dart](../test/campus_mcp_transport_test.dart)：

```bash
flutter test --no-pub test/campus_mcp_test.dart test/campus_mcp_transport_test.dart
```

- 服务测试注入有状态的确定性假 `CourseApi`，覆盖只读目录/查询/翻页/脱敏、确认摘要和 TTL、预览矩阵、父子班齐全令牌、仅一次退课/一次选课、退课/选课确定拒绝或不确定、旧班仍在、目标变满、目标时间/子班类别变化、写后核实失败/不一致、计划重放/作废、并发拒绝。假后端会记录每次尝试，断言没有重试或回滚。
- HTTP 边界测试用 `MockClient` 验证鉴权头、读取有限恢复、写入恰好一次、不确定分类、错误不泄配置。
- 真实子进程测试用官方 `mcp_dart` `StdioClientTransport` 启动本包入口，核验协议握手、工具列表/注解/输入 schema、默认只读、错误为 MCP `isError` 且 stdout 无杂讯。它只连接本机拒绝端口验证失败路径，不代表真实教务验收。

**本次实现没有做真实教务写验收。** mock/协议测试不等于真实换班。真实环境至少需要：合法测试账号、可访问的 AntiSIT 服务器与当前开放选课轮次、适合测试的同一门课旧班与可选新班。任何真实退课/选课都必须使用测试账号并经用户对具体预览逐次明确确认；不得提交或复述账号、密码、cookie、临时令牌或真实响应正文。真实验收还须考虑 App 缓存与实际教务最终状态，不能用 HTTP 200 或单元测试替代。
