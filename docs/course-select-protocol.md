# 正方教务 9.0 抢课接口（SIT）与实测记录

> 状态日期：2026-12-19。2026-12-18 用已登录的 Edge 在 SIT 教务导出脱敏 HAR，确认首页两段式、类别参数、列表/教学班/已选响应形状，以及页面脚本的提交字段；当天又实测选中/退选《形势与政策（4）》并完成 App 参数复核。2026-12-19 在 Edge 中实际打开《JAVA程序设计》的父子教学班弹窗并抓取 display JSON，确认子班选项来源与「父令牌 + 子令牌」的 DOM 顺序（未提交子班选课）。直连真机和服务器 CAS 链路仍未实测。原始抓包含个人身份信息，不入仓库；仓库夹具为脱敏/合成数据。

## 1. 证据等级

| 等级 | 内容 | 来源 |
|---|---|---|
| 已确认（SIT 抓包） | 首页先 GET 壳、再 POST 详情；八个 `queryCourse` 类别与标签；列表/教学班/已选响应形状；`jsxx` 与 `sksj`/`jxdd` 格式；各请求字段集合；含子班课程的弹窗与 display 请求/响应及 `select_do_jxb` DOM 顺序 | 2026-12-18 与 2026-12-19 已登录 Edge 抓包（原始文件不入库；仓库夹具为脱敏结构） |
| 已确认（SIT 页面脚本） | 提交字段、`jxb_ids=do_jxb_id`、`sxbj`、`jcxx_id`；`flag=1/3/6` 的页面判定 | 同一 HAR 中的教务页面 JS |
| 已确认（SIT 真实提交） | 选课成功返回 `{"flag":"1"}`；退课成功返回 `"1"`；提交字段与 App 修复后的字段逐项一致 | 2026-12-18 已登录浏览器实测（不冲突的《形势与政策（4）》，选中后立即退课，已选数 9→10→9） |
| 已确认（历史/参考实现） | 正方教务基址、统一认证回跳、控制值配对语义、写操作不重放 | 历史真机排查、开源参考实现 `zhengfang-apk` |
| 仍未验证 | 满员/冲突/轮次关闭的真实提交响应体；`do_jxb_id` 每次刷新是否变化；`xkkz_id` 有效期；`czdmKey=00` 是否为固定值；页面预检是否为服务端必需；真机直连与服务器 CAS 链路 | 本轮只实测了正常选中的成功响应与退课成功响应 |
| 按页面 JS 实现、尚未实测提交 | 父子教学班（`jxbzls>1`）提交「父 `do_jxb_id` + 子 `do_jxb_id`」后的真实成功/拒绝响应 | 弹窗、display JSON、选项与 DOM 顺序已由 2026-12-19 抓包确认；提交结果仅按页面 JS `checkCourse_25`/`saveDjxbCourseBc` 与 DOM 顺序核对，尚未用修复后 App 提交验证 |

本轮已执行真实选课/退课提交：浏览器正常选中返回 `{"flag":"1"}`，退课返回 `"1"`；随后用修复后的 App 参数再选中、退课一次，结果相同，最终课程未选。`flag=3/6` 仍来自页面脚本，不是实测提交响应。

## 2. 选课接口

基址：`https://jwxt.sit.edu.cn`，教务根 `/jwglxt`，Query 固定 `gnmkdm=N253512`。

| 方法 | 相对教务根的路径 | 用途 | 参数/备注 |
|---|---|---|---|
| GET | `/xsxk/zzxkyzb_cxZzxkYzbIndex.html?doType=details&gnmkdm=N253512&layout=default` | 选课首页壳 | `Referer: /jwglxt/xtgl/index_initMenu.html`；约 20 个隐藏域，无 `queryCourse`、无 `xkxnm` |
| POST | 同一路径 `?doType=details&_t=<毫秒>&gnmkdm=N253512` | 选课详情 | 表单 `offDetails=1&gnmkdm=N253512&czdmKey=00`；返回含 `xkxnm`/`xkxqm`、隐藏域与 8 个 `queryCourse` 的 HTML |
| POST | `/xsxk/zzxkyzb_cxZzxkYzbDisplay.html` | 类别展示页：取该类别最新控制值 | 首页 + 当前类别合并后按展示页白名单取字段 |
| POST | `/xsxk/zzxkyzb_cxZzxkYzbPartDisplay.html` | 可选课程列表（分页/搜索） | 首页/展示页隐藏域 + 当前类别 + 搜索词 |
| POST | `/xsxk/zzxkyzbjk_cxJxbWithKchZzxkYzb.html` | 某门课的教学班列表 | 课程行 + 当前类别 |
| POST | `/xsxk/zzxkyzb_xkZyZzxkYzbZjxb.html?time=<毫秒>&gnmkdm=N253512` | 父子教学班弹窗壳 | 父 `jxb_id`、`do_jxb_id`、`jxbzls` 及控制字段；返回的 HTML 只含隐藏域/容器，不含选项行 |
| POST | `/xsxk/zzxkyzb_xkZyDisplayZzxkYzbZjxb.html?gnmkdm=N253512` | 父子教学班可选子班 | `jxb_id` 传父 `do_jxb_id`；返回顶层 JSON 数组，首行 `rwn1=1` 为主班头，其余行按 `xsdm` 分组 |
| POST | `/xsxk/zzxkyzb_cxZzxkYzbChoosedDisplay.html` | 已选课程（用于抢课结果确认） | 首页隐藏域 + 当前类别 |
| POST | `/xsxk/zzxkyzbjk_xkBcZyZzxkYzb.html` | 提交选课（写操作） | 课程行 + 教学班行 + 当前类别 |
| POST | `/xsxk/zzxkyzb_tuikBcZzxkYzb.html` | 提交退课（写操作） | 当前已选行 + 首页/当前类别 |

POST 头：`Referer` 为选课详情页完整 URL（`...Index.html?doType=details&gnmkdm=N253512&layout=default`），`X-Requested-With: XMLHttpRequest`，`Origin` 为教务根域。抓包中未观察到任何 CSRF 请求头；GET 壳里的 `csrftoken` 未被请求 JS 使用，协议中不要新增。`_t` 是毫秒时间戳。

## 3. 两段式首页、类别与控制值

- GET 首页只返回页面壳；`xkxnm`/`xkxqm`、`firstXkkzId`/`firstXkkzXh`、`firstKklxmc` 及请求相关隐藏域都在 POST 详情片段里。App 和服务器模式都只解析详情 HTML，不合并壳里的 `csrftoken`。
- 类别写在锚点的 `onclick` 中：`queryCourse(this,'01','<xkkz_id>','2025','<zyh_id>','<xkkz_xh>')`，参数依次为类别码、`xkkz_id`、年级、专业、`xkkz_xh`；类别名取承载调用的 `<a>` 文本（去标签、解码实体），不能只靠隐藏域 `kklxmc`。
- 抓包观察到 8 类：主修课程（`01`）；板块课(大学英语Ⅱ)、板块课(体育2)、板块课(大学英语4)、板块课(体育4)、板块课(体育（下）)（均为 `06`，控制值不同）；通识选修课（`10`）；非计划课程（`15`）。
- `xkkz_id` 与 `xkkz_xh` 仍按控制对规则处理：两边都有且冲突时保留原值；一方为空且另一边有同 id 或同 xh 时才补空位；无法确认属于同一控制对时不拼接。
- 展示页只带 `xkkz_id`（7 字段 + 控制值）；列表与教学班请求同时带可用的 `xkkz_id`/`xkkz_xh`。教学班响应本身不带控制值时，提交回退到课程/轮次上的控制值。

## 4. 请求字段与响应形状（与 2026-12-18 SIT 抓包对齐）

- **课程列表（PartDisplay）**：在公共字段中补 `adzxk`、`kxqxsbj`；同时带 `xkkz_id` 与 `xkkz_xh`；`jg_id` 由 `jg_id_1` 回填；`jxbzbkg=1` 时 `jxbzb` 发送（可为空）；不再发送 `njdm_id_xs`、`zyh_id_xs`。返回对象 `{flag:1, tmpList:[...], sfxsjc:0}`；行内有 `kch_id,kcmc,kch,jxb_id,jxbmc,jxbxf,jxbzls,kklxdm,yxzrs,xxkbj,cxbj,fxbj...`，**没有 `jxbrl`、没有 `jsxx`**，因此容量可能为空、教师为空，不应把缺失的容量误判为满员。**`jxbzls` 只在此课程行上**（2026-12-19 实测《JAVA程序设计》`jxbzls=2`、《数据结构》`2`、《数据结构课程设计》`1`），教学班响应行没有该字段，解析教学班时必须从课程行继承。
- **课程类型字段**：通识选修课（`kklxdm=10`）的列表行没有 `kclbmc`/`kcxzmc`，只有 `kzmc`（如 `通识课,企业文化与职业素养`）；教学班行才有 `kclbmc=通识课`、`kcxzmc=选修`。App 用 `kklxdm=10`/`kzmc`/轮次名识别通识课，再从 `kzmc` 取具体类别（如「企业文化与职业素养」）显示；`kzmc` 缺失或只有「通识课」时才回退为「通识课」/「通识课 · 必修/选修」。
- **教学班**：在公共字段中补 `adzxk`、`kxqxsbj`、`dzm`（缺失时发空串）；同时带两个控制值。响应是**顶层数组**，行内有 `do_jxb_id,jxb_id,jsxx,sksj,jxdd,jxbrl,yxzrs,xf,qxh_id,xqumc,bxbj,fxbj...`，**没有 `kch_id`、`jxbmc`、`jxbzls`、`xkkz_id`/`xkkz_xh`**；解析时 `courseId` 取传入课程，控制值回退首页/展示页，`jxbzls` 回退课程行。
- **已选课程**：响应是**顶层数组**，行内有 `do_jxb_id,jxb_id,kch_id,kcmc,jsxx,sksj,jxdd,xf,yxzrs,jxbzls,xkkz_id,qz,rlkz,rlzlkz...`。2026-12-19 实测已选行带 `jxbzls`（如已选的《数据结构》为 `2`），退课前据此识别含子班课程。App 解析名称、教师、时间、地点、课程/教学班 id 与 `jxbzls`。
- **教师与时间清洗**：`jsxx` 为 `工号/姓名/职称`（例如 `3589/孙怀英/讲师`），多个教师用分号分隔；App 解析层只取姓名并用顿号连接，避免 UI 把职称也当成老师。`sksj`/`jxdd` 用 `<br/>` 分段；地点重复段去重。真实时间格式如 `星期二第5-6节{1-10周}<br/>星期四第3-4节{1-3周(单)}`，混合格式如 `星期三第5-6节{3-15周(单),16周}` 必须逐段应用单双周，得到 `3,5,7,9,11,13,15,16`，不能对整段统一过滤。
- 抓包中仍观察到但未接入：`zzxkyzb_cxXsXktsxx.html`（选课提示预检，无提示时返回纯文本 `1`）。

### 子教学班（父子教学班）

- **判定**：`jxbzls` 是课程列表行上的子教学班类别数，缺省为 1；大于 1 视为含子教学班。教学班解析继承课程行 `jxbzls` 后，`hasSubClasses` 才为真。
- **读取弹窗**：`POST /xsxk/zzxkyzb_xkZyZzxkYzbZjxb.html?time=<毫秒>&gnmkdm=N253512`，表单字段：`jxb_id`（父 `jxb_id`）、`do_jxb_id`（父 `do_jxb_id`）、`jxbzls`、`rwlx`、`zcongbj`、`syqz`、`rlkz`、`fxbj`、`cxbj`、`rlzlkz`、`cdrlkz`（`syqz` 实测来自页面 `qzz=100`，缺失时回退 `qzz`；`rwlx=1`、其余默认 `0`）。真实弹窗 HTML 只返回隐藏域（`jxbzls/syqz/...`、`select_jxb_00`、`select_do_jxb_00` 父令牌）与 `<div id="sub-panel-zzxk">` 容器，**不包含子班选项行**。
- **读取子班选项（display JSON）**：弹窗后页面脚本再 `POST /xsxk/zzxkyzb_xkZyDisplayZzxkYzbZjxb.html?gnmkdm=N253512`，`jxb_id` 传**父 `do_jxb_id`**，表单字段为 `xkxnm,xkxqm,xkly,jxb_id,jxbzls,cdrlkz,rlkz,rlzlkz,rwlx,syqz,zyfx_id,bh_id,zyh_id,txbsfrl,njdm_id,sfkknj,gnjkxdnj,sfkkzy,zh,sfznkx,kklxdm,xh_id,bklx_id,xklc,kkbk,kkbkdj,bklbkcj,bhbcyxkjxb,fxbj,cxbj,kzybkxy,zcongbj`（优先用轮次/课程原始字段，缺失用页面实测默认值）。响应为顶层 JSON 数组：`rwn1=1` 的行为主班头（如 `xsdm=01`/`xsmc=理论`），**不生成可选组**；其余行按 `xsdm` 分组、`xsmc` 作组名，按出现顺序生成选项，取 `jxb_id`（子班稳定 id）、`do_jxb_id`（子班提交令牌）、`jsxx`/`sksj`/`jxdd`/`jxbmc`。没有任何有效组时抛错，不返回空组。示例《JAVA程序设计》返回理论主班头 + `xsdm=02`「实验」组（子班 `jxb_id=60B170...`、`do_jxb_id=101aa0...`）。
- **逐类选择与提交**：App 按 `xsdm` 分组逐类单选，全部类别选完后才能确认；抢课确认、计划页批准和每轮提交前都拒绝缺少子班选择的目标。真实页面 DOM 顺序为父班 `select_do_jxb_00` 在前、各子组隐藏域在后，所以提交 `jxb_ids = 父 do_jxb_id + 各子班 do_jxb_id`（按类别顺序，英文逗号拼接，例如 `parent,lab`）；父令牌**必须包含**，缺少任一令牌时在发请求前抛错。每次尝试前重新拉取教学班、弹窗与 display，按保存的稳定 `(xsdm, 子 jxb_id)` 匹配最新选项并取最新 `do_jxb_id`；选项消失、类别变化或读取失败立即停止，不提交写请求。
- **已选子班查询**：`POST /xsxk/zzxkyzb_cxZkcZzxkYzb.html?gnmkdm=N253512`（页面 JS `getZjxbByIds`），表单至少带父 `jxb_ids`（逗号拼接）、可用时的 `xkkz_id`，以及 scope 中存在的 `bklx_id/kklxdm/xklc/rlkz/zyh_id/njdm_id`；响应按数组或 `tmpList/data/items` 取行，行内识别 `fjxb_id/f_jxb_id`（父）、`do_jxb_id`（子）、`xsdm/xsmc/jsxx/sksj/jxdd`。仅保存稳定 id 与展示信息，临时令牌不落盘缓存。
- **含子班退课**：先查询当前已选子班令牌。查询失败或未返回子班行时直接拒绝，且明确标记为写请求尚未发出；成功后 `jxb_ids` 为当前已选行的父 `do_jxb_id` 加全部子 `do_jxb_id`，按 `父,子1,子2...` 逗号拼接，再提交一次退课。子班查询失败不触发「结果未确认」提示。已选列表行携带 `jxbzls`，用于识别父子班退课。

## 5. 提交参数与响应判定

提交字段（来自页面 JS）：`kcmc,kch_id,jxb_ids,rwlx,rlkz,cdrlkz,rlzlkz,sxbj,xxkbj,cxbj,xkkz_id,kklxdm,njdm_id,zyh_id,xklc,xkxnm,xkxqm,qz,jcxx_id`。

- `jxb_ids` 取本次选中的教学班 `do_jxb_id`；普通教学班为单个 `do_jxb_id`。
- 含子教学班时 `jxb_ids` 为「父 `do_jxb_id` + 所选子班 `do_jxb_id`」按类别顺序拼接，详见上一节；普通教学班仍取单个 `do_jxb_id`。
- `sxbj`：`rlkz`、`cdrlkz`、`rlzlkz` 任一为 `1` 时发 `1`，否则发 `0`。
- `qz`：非权重选课时页面脚本固定传 `"0"`（真实成功请求已确认）；此前 App 因列表行没有 `qz` 而漏传，导致教务返回「非法操作」。App 现在透传已有值，缺失时补 `"0"`。
- `kcmc` 取页面左侧课程标题单元格的完整文本：`(课程号)课程名 - 学分数 学分`（真实成功请求示例 `(B1280004)形势与政策（4） - 0.5 学分`）。
- 页面脚本固定提交 `rwlx`（默认 `1`）、`rlkz`/`cdrlkz`/`rlzlkz`、`xxkbj`/`cxbj`（默认 `0`）与 `jcxx_id`；App 现在也补齐这些默认值。`jcxx_id` 当前没有教材选择，发空串；提交只带 `xkkz_id`，不带 `xkkz_xh`；不再发送 `xkly`、`sfkxq`。
- 页面脚本的提交结果判定：`flag == "1"` 或 `"3"` 为成功；`flag == "3"` 可能提示“选课成功，免费学分已达上限”一类文案；`flag == "6"` 为“该教学班已选中”。解析器已在 HTTP 2xx 下优先处理 `flag=3`（避免被文本分类误判成学分上限）和 `flag=6`（`alreadySelected`，保留服务端消息），再走原有业务错误与成功标记判断。
- 以上 `flag=3/6` 结论来自页面脚本，**不是实测提交响应**；非 2xx 即使带成功标记也不判成功。
- 无法归类统一返回 `unknown`：抢课页面停止自动重试，并提示用户到「已选课程」核实。

名额满的纯格式响应（如 `{"flag":"-1","msg":"60,TOKEN,0,"}`）只作名额满处理。HTTP 状态分级：401/403 会话失效，429 可重试网络错，5xx 结果未知；登录页/验证码/冲突/学分上限/轮次关闭/已选/名额满/「有子教学班未选」（`rejected`）按已知业务文案归类；学校拒绝后刷新已选与当前课程教学班，不自动重试写请求。

### 退课提交参数与成功判定

- 退课接口为 `POST /jwglxt/xsxk/zzxkyzb_tuikBcZzxkYzb.html?gnmkdm=N253512`；2026-12-18 SIT 真实提交确认表单字段为 `kch_id`、`jxb_ids`、`xkxnm`、`xkxqm`、`txbsfrl`，成功响应为纯文本 `1`。
- `jxb_ids` 必须取**当前重新拉取的已选行**里的 `do_jxb_id`（App 的 `SelectedCourse.id`），不能复用教学班展开或旧缓存里的 `selectionId`；实测观察到重新加载已选列表后 `do_jxb_id` 可能与提交前不同。
- `kch_id` 取当前已选行 `courseId`（缺失回退 raw 的 `kch_id`）；`xkxnm`/`xkxqm`、`txbsfrl` 优先取当前已选行 raw，缺失回退当前轮次 `scope.params`；`txbsfrl` 仍缺失时固定发 `0`（SIT 页面脚本与开源实现均固定传 `0`，空串会导致退课失败）。`kch_id` 或 `jxb_ids` 为空时 App 直接拒绝提交，不发不完整写请求。
- 退课解析不复用选课专用的 `flag=3/6` 成功标记：仅 HTTP 2xx 且正文为 `1`（含 JSON 字符串/数字形式）判成功；登录页/401/403 判会话失效，429 判网络错误，5xx/未知正文判 `unknown`，其余业务文案按既有分类。结果 `unknown` 时 App 不自动重试，改为强制重读已选列表核对：课程已消失按成功，仍在则保留并提示刷新核实。

## 6. 写一次与重试

- **直连**：`CampusDirect.selectCourse` 不套登录重试 wrapper。提交只 POST 一次；会话失效时清掉本地 Cookie 和登录态并返回 `sessionExpired`，不自动重登重发。
- **服务器**：App 的提交请求传 `once: true`，202/401 不重放；服务端 `select` 只使用已建立的教务会话（`ensure_login=False`），不在写接口里登录或弹验证码，也不做会话重试。
- **退课**：直连 `CampusDirect.dropCourse` 与服务器 `dropCourse` 同样只 POST 一次，不套登录重试 wrapper；服务器 `/drop` 使用 `ensure_login=False`、`retry_session=False`，只转发 App 构造的字段并返回原始 `body`/`status`。结果 `unknown` 时 App 只读重查已选列表，绝不重发退课请求。
- **重试刷新**：抢课每轮尝试（包括满员后的重试）在提交前都会重新拉取一次教学班，使用当次返回的最新 `do_jxb_id` 与可用控制值；刷新失败或结果未知立即停止。

## 7. 服务器模式与直连的关系

服务器模式承担「凭据登录态 + 校园网隧道 + HTTP 转发」，但首页不再是单次透明转发：

- `/api/campus-open/course-select/scopes/index` 在服务端先 GET 首页壳、再 POST 详情，返回详情 HTML；App 继续用同一套 `loadZfCourseScopes` 解析类别。其它选课接口仍只转发 App 构造的字段。
- 读接口在服务器侧先走统一认证 CAS（`mode=xg`，验证码由现有 `/api/campus-open/captcha` 处理），再用 `/sso/jziotlogin` 接管教务会话；不再拿统一身份认证密码去提交教务账号密码表单。
- 请求携带的学号/密码变化时，服务器会丢弃旧的 CAS/教务会话和验证码 pending；验证码补全阶段沿用同一组请求凭据。
- 写接口 `select` 不执行登录，因此不存在「提交后收到登录挑战 → 重放提交」的路径。
- 服务器新增 `POST /api/campus-open/course-select/drop`，与 `select` 一样只使用已建立的教务会话转发 `params`，返回 `{"ok": true, "body": ..., "status": ...}`；App `ApiClient.dropCourse` 按同一套 `parseZfDropResponse` 解析。
- 服务器新增三个读接口：`POST /api/campus-open/course-select/sub-classes` 返回 `{"ok": true, "body": html, "status": status}`（教务子教学班弹窗原文），`POST /api/campus-open/course-select/sub-class-display` 返回 `{"ok": true, "data": 原始 JSON}`（子班选项），`POST /api/campus-open/course-select/selected-sub-classes` 返回 `{"ok": true, "data": 原始 JSON}`（已选子班）；均按读接口规则对会话失效重试一次，上游非 2xx 抛错，不自动重试写请求。App 与服务器需要同步部署这些路由才能支持含子班课程。
- 服务器与 App 必须同步更新：只部署 App 而不更新服务端时，`scopes/index` 拿不到详情类别。部署服务器需用户明确要求。

## 8. 接口错误语义与读缓存

- **直连**：首页 GET/POST 与 display、offers、sections、selected 任一返回非 2xx 都抛错（首页/轮次沿用各自错误文案，列表/教学班/已选使用 `campus.jwxt.courseHttpFailed`），不再把错误页解析成空列表；401/403 先按会话失效清理 Cookie 与登录态，再由读接口 wrapper 重登一次。`selectCourse`/`dropCourse` 保持只提交一次、非 2xx 交给结果分类。
- **App 服务器模式**：`scopes/index` 与 `scopes/display` 响应里的内层 `status` 也按 2xx 校验，非 2xx 抛错；缓存包装不改变错误类型，缺学号/密码的校验先于缓存查询。
- **服务端代理**：`course_display` 和 `_json_response`（offers/sections/selected）对上游非 2xx 抛 `DektError`；`select_course`/`drop_course` 原样返回 `(text, status)`，不自动重试。
- **读缓存**（`CourseSelectCache`，仅进程内存、不落盘）覆盖四类读：轮次 `scopes` 60 秒、课程列表 `offers` 30 秒、教学班 `sections` 15 秒、已选 `selected` 15 秒。key 含模式/学校或服务器地址/账号与选课凭据摘要、轮次 id 与参数摘要；列表再加 keyword/start/pageSize，教学班再加课程 id 与控制参数摘要。
- 缓存只存成功结果、不存异常；`selectCourse`/`dropCourse` 无论成功/满员/未确认/登录失效都在 `finally` 清空；会话失效、注销/清除会话、换账号自动清空；命名空间变化自动清空旧缓存。
- 强制刷新：错误重试、下拉刷新（offers + selected）、查看已选、AI 计划审批前、提交后核实用 `force: true`；抢课每次准备与满员重试都用 `courseSections(force: true)` 取最新令牌；首次进入、搜索、分页、切换轮次与首次展开教学班允许命中短 TTL 缓存。轮次缓存不随页面下拉强制重拉，保持当前轮次选择。

## 9. 仍需在真机/真实提交完成的验收

1. 在校园网/VPN 真机分别用直连和服务器模式完成一次真实选课（先选**已满**教学班，避免误选），记录成功、满员、冲突、轮次关闭的真实正文与状态码。
2. 核对 `do_jxb_id` 是否每次教学班查询后变化，提交是否必须使用最新值（2026-12-18 观察到重新加载后已选列表的 `do_jxb_id` 与提交时不同，退课/验证需用当前列表里的值）；核对 `xkkz_id` 是否随轮次/时间变化，以及 `czdmKey=00` 是否固定。
3. 核对页面脚本的选课组/预检（`cxXsXktsxx`、`cxZkcZzxkYzb`）是否为服务端必需；当前 App 未调用，未做复制。
4. 服务器模式用 2026 级账号验证统一认证 → `/sso/jziotlogin` → 教务会话链路；确认验证码提示来自统一身份认证。
5. 若实测需要使用旧路径、预检接口或多教学班组合，先补脱敏样本和回归用例，再改代码；不要先加猜测性 fallback。
6. 在校园网/VPN 真机分别用直连与服务器模式完成一次真实退课，并在退课后重新拉取已选列表核对 `do_jxb_id`、`txbsfrl` 与接口返回；当前自动化只覆盖 mock 与协议夹具，未声称真机验收。

## 10. 自动化覆盖

- `test/direct/course_select_parse_test.dart`：`queryCourse` 锚点标签提取、教师/时间/地点清洗、控制值解析与提交参数。
- `test/direct/course_select_protocol_test.dart`：控制参数配对、选课/退课请求精确字段集合（退课五字段、`do_jxb_id` 优先与回退）、`sxbj`/`jcxx_id`、`flag=3/6` 与非 2xx 判定、退课成功/失败响应分类。
- `test/direct/course_select_sit_fixture_test.dart` + `test/fixtures/course_select/`：按 2026-12-18 SIT 结构制作的脱敏夹具（不含真实身份信息），覆盖两段式详情、类别名、列表/教学班/已选响应形状与请求字段。
- `test/direct/mock_course_select_test.dart`：直连链路；mock 首页改为 GET 壳 + POST 详情；非 2xx/401 错误与写操作不重试；退课使用当前 `do_jxb_id`、只提交一次、失败保留课程。
- `test/course_select_cache_test.dart`：缓存 TTL、命名空间清理、参数摘要，以及直连 `ApiClient` 缓存命中/force/会话失效清缓存。
- `test/course_select_server_test.dart`：服务器模式参数、缓存命中/force/提交后失效、index/display 内层非 2xx、202/401 不重放、选课/退课写接口调用参数。
- `test/course_ai_test.dart` + `test/course_ai_courses_test.dart`：工具清单不含写接口、`list_all_courses` 全轮次分页/关键词/scopeId/500 上限与工具事件流。
- `test/course_ai_page_test.dart` + `test/course_ai_tools_page_test.dart`：AI 流式 Markdown、思考折叠、工具卡片运行中展开/结束收起/回看与失败态。
- `test/course_selected_page_test.dart`：已选二级页加载/空态/失败重试、退课确认与取消、缺凭证拒绝、成功移除、结果未确认重读核对、明确失败与会话失效。
- `test/demo_course_drop_test.dart`：演示模式已选课程可退课，重复退课明确拒绝。
- `test/course_select_grab_refresh_test.dart`：满员重试前重新拉教学班并使用新 `do_jxb_id` 与 `xkkz_id`。
- 后端 `backend/tests/test_course_select_proxy.py`：首页 GET 壳 + POST 详情、display/offers/sections/selected 非 2xx、详情会话失效、CAS 接管教务、选课/退课写接口不登录且保留原始非 2xx、凭据切换清理；子班弹窗 POST 时间戳/`gnmkdm`/表单/非 2xx/会话失效、子班 display JSON 与已选子班 JSON 错误处理。
- `test/direct/course_select_sub_class_test.dart`：`jxbzls` 继承、display JSON 分组（跳过 `rwn1=1` 主班头）、空响应报错、`syqz` 取 `qzz`、display 参数字段、父+子令牌顺序、退课参数合并、计划时间合并。
- `test/course_sub_class_flow_test.dart`、`test/course_selected_page_test.dart`：逐类选择、确认前禁用、提交前重新取最新父/子令牌并一次提交、含子班退课先查子班且失败零写请求。

以上测试不替代真实选课验收；本轮完成了浏览器与 App 参数的真实选中/退试验证，但未完成真机直连与服务器模式验证。
