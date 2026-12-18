# 正方教务 9.0 抢课接口（SIT）与待实测清单

> 状态日期：2026-12-18。上应大选课系统已开放，但本机仍连不上教务，也**没有取得登录后的 SIT 选课请求/响应样本**，还没有做过真实选课提交。本文把能从官方手册、已有实测和参考实现确定的协议固定下来，其余明确列为待实测，不把推测写成已确认。

## 1. 证据等级

| 等级 | 内容 | 来源 |
|---|---|---|
| 已确认（学校侧） | 正方教务基址、登录地址、选课入口、统一认证从教务登录页跳转 | 学校公开页面 / 操作手册 / 历史真机验证 |
| 已确认（参考实现） | 六个选课接口路径、`gnmkdm=N253512`、表单字段白名单、控制值语义、响应成功标记 | 开源参考实现 `zhengfang-apk`（`https://github.com/znjhahaha/zhengfang-apk`）的 9.0 协议实现 |
| 已确认（历史真机） | 2026 级部分账号的正方教务密码与统一认证密码不同，必须经统一认证回跳 `/sso/jziotlogin` 才能进教务 | 本项目此前真机排查与记录 |
| 未确认（本轮） | SIT 线上选课页是否使用 `jk` 教学班路径；真实提交的成功/满员/冲突/轮次关闭响应体 | 选课页未开放，无法登录抓包 |

本轮只读探测结论：教务域名可达；未登录访问已知选课路径和不存在的 `/jwglxt/xsxk/` 路径都会被 302 到登录页，因此 **302 不能当接口存在的证据**。

## 2. 选课接口

基址：`https://jwxt.sit.edu.cn`，教务根 `/jwglxt`，Query 固定 `gnmkdm=N253512`。

| 方法 | 相对教务根的路径 | 用途 | 参数来源 |
|---|---|---|---|
| GET | `/xsxk/zzxkyzb_cxZzxkYzbIndex.html?gnmkdm=N253512&layout=default` | 选课首页：隐藏域 + `queryCourse(...)` 类别 | `Referer: /jwglxt/xtgl/index_initMenu.html` |
| POST | `/xsxk/zzxkyzb_cxZzxkYzbDisplay.html` | 类别展示页：取该类别最新控制值 | 首页 + 当前类别合并后按展示页白名单取字段 |
| POST | `/xsxk/zzxkyzb_cxZzxkYzbPartDisplay.html` | 可选课程列表（分页/搜索） | 首页/展示页隐藏域 + 当前类别 + 搜索词 |
| POST | `/xsxk/zzxkyzb_cxZzxkYzbChoosedDisplay.html` | 已选课程（用于抢课结果确认） | 首页隐藏域 + 当前类别 |
| POST | `/xsxk/zzxkyzbjk_cxJxbWithKchZzxkYzb.html` | 某门课的教学班列表 | 课程列表返回的课程行 + 当前类别 |
| POST | `/xsxk/zzxkyzbjk_xkBcZyZzxkYzb.html` | 提交选课（写操作） | 课程行 + 教学班行 + 当前类别 |

POST 头：`Referer` 为选课首页完整 URL，`X-Requested-With: XMLHttpRequest`，`Origin` 为教务根域。

## 3. 参数规则（已锁定）

- 隐藏域只取 `<input type="hidden">`；控件值来自 `firstXkkzId` / `firstXkkzXh` 等首页字段和类别展示页回传。
- `xkkz_id` 与 `xkkz_xh` 是**两个独立控制值**，只在能确认属于同一控制对时互相补缺：
  - 两边都有值且冲突 → 保留原值，不覆盖；
  - 一方为空且另一边有同 id 或同 xh → 只补空位；
  - 两边都没有可匹配项（如只有 A 的 `xkkz_id`、只有 B 的 `xkkz_xh`）→ 不拼，展示页对不上的控制值也不透传。
- `do_jxb_id` 是随教学班列表刷新的提交令牌；提交优先使用它，缺失才回退 `jxb_id`。
- 展开教学班响应返回的 `xkkz_id` / `xkkz_xh` 也是最新控制值：行级优先，行级与根级冲突时只取行级，不把两边拼成一对；响应没给控制值时才回退课程/轮次上的值。这是按公开 9.0 协议补的，SIT 真机仍待确认。
- 每个请求的字段都按参考实现白名单裁剪；不把无关隐藏域或整页字段原样回传。精确字段集合见：
  - App：`packages/campus_core/lib/direct/course_select.dart`
  - 服务端：`backend/campus/course_select.py`
  - 自动化断言：`test/direct/course_select_protocol_test.dart`
- 不新增未经证实的接口：当前不调用 `zzxkyzb_cxXkTitleMsg` 预检，不预先兼容无 `jk` 的旧版教学班路径，不实现退课/换课。

## 4. 提交响应判定（已锁定）

HTTP 状态先分级：401/403 → 会话失效；429 → 可重试网络错；5xx → 结果未知。登录页/登录失效/验证码/冲突/学分上限/轮次关闭/已选/名额满按已知业务文案归类。

只有在 HTTP 2xx 时才可能判提交成功，且成功只认：

1. 响应正文 `trim()` 后（去掉首尾引号）为 `1`；
2. JSON 的 `flag == "1"`；
3. JSON 的 `success == true`（存在 `success` 字段时以它为准）；
4. JSON 的 `code == "0"`。

**不再把 `code=200` 或正文含「成功」当作成功**；`success=false` 即使 `flag=1` 也不是成功；非 2xx 即使带成功标记也不判成功。名额满的纯格式响应（如 `{"flag":"-1","msg":"60,TOKEN,0,"}`）仅作名额满处理，不判成功。

无法归类的响应统一返回 `unknown`：抢课页面立即停止自动重试，并提示用户到「已选课程」核实。

## 5. 写一次与重试

- **直连**：`CampusDirect.selectCourse` 不再套登录重试 wrapper。提交只 POST 一次；响应是登录页/会话失效时清掉本地 Cookie 和登录态，返回 `sessionExpired`，不自动重登重发。
- **服务器**：App 的提交请求传 `once: true`，202/401 不重放；服务端 `select` 只使用已建立的教务会话（`ensure_login=False`），没有会话就直接失败，不在写接口里登录或弹验证码，也不做会话重试。
- **重试刷新**：抢课每轮尝试（包括满员后的重试）在提交前都会重新拉取一次教学班，使用当次返回的最新 `do_jxb_id`。刷新失败或结果未知立即停止。

## 6. 服务器模式与直连的关系

服务器模式只承担「凭据登录态 + 校园网隧道 + HTTP 转发」：

- 选课接口的路径、Query、字段白名单、控制值合并和响应解析全部由 App 的同一套代码构造/判定；服务端 `/api/campus-open/course-select/*` 不构造业务参数。
- 读接口（首页/展示/列表/教学班/已选）在服务器侧先走统一认证 CAS（`mode=xg`，验证码由现有 `/api/campus-open/captcha` 处理），再用 `/sso/jziotlogin` 接管教务会话；不再拿统一身份认证密码去提交教务账号密码表单。
- 请求携带的学号/密码变化时，服务器会丢弃旧的 CAS/教务会话和验证码 pending；验证码补全阶段沿用同一组请求凭据。
- 写接口 `select` 不执行登录，因此不存在「提交后收到登录挑战 → 重放提交」的路径。

## 7. 选课页开放后的验收清单

1. 在已登录的真实选课首页保存一份脱敏 HTML：确认 `queryCourse(...)` 的类别/控制值、隐藏域字段与当前解析一致。
2. 按页面真实操作抓一轮列表、教学班、提交（先只点**已满**的教学班，避免误选）：
   - 核对教学班路径是否带 `jk`，以及成功、名额满、冲突、轮次关闭的真实正文；
   - 核对 `do_jxb_id` 是否每次教学班查询后变化，提交是否必须用最新值；
   - 核对展开教学班是否返回 `xkkz_id` / `xkkz_xh`，提交是否必须用最新控制值；
   - 核对 `Referer` 是否必须为选课首页。
3. 直连模式在真机各提交一次「名额满」并确认只发出 1 次提交 POST；服务器模式重复同样检查。
4. 服务器模式用 2026 级账号验证统一认证 → `/sso/jziotlogin` → 教务会话链路；观察验证码提示是否为统一身份认证。
5. 若实测发现 SIT 使用旧路径或需要预检接口，先补脱敏样本和回归用例，再修改代码；不要先加猜测性 fallback。

## 8. 本轮自动化覆盖

- `test/direct/course_select_parse_test.dart`：教学班根级/行级控制值解析与提交控制值优先级。
- `test/direct/course_select_protocol_test.dart`：控制参数配对、五类请求精确字段集合、响应成功/失败判定。
- `test/direct/mock_campus_server_test.dart`：直连提交会话失效时返回 `sessionExpired`、只发一次选课 POST，读请求才重登。
- `test/course_select_server_test.dart`：服务器模式参数、202/401 不重放、写接口调用参数。
- `test/course_select_grab_refresh_test.dart`：满员重试前重新拉教学班并使用新 `do_jxb_id` 与 `xkkz_id`。
- 后端 `tests/test_course_select_proxy.py`：CAS 接管教务、写接口不登录、凭据切换清理、请求凭据在验证码阶段复用。

以上测试不替代上节的真实选课验收；在选课页开放前，任何「真实提交成功」的说法都不成立。
