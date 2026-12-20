# 正方教务（SIT）成绩与分项权重接口

> 本文由真实环境实测得出（2026-11-29）：经校内可达通道登录教务后，逐一验证了登录、
> 成绩列表、分项模板、学分统计、**成绩详情（平时/期中/期末权重）** 五个接口。
> 示例中的学号、姓名、分数、Cookie、验证码一律换成占位值。
>
> 结论一句话：**App 里「期末/平时成绩 + 加分权重」的来源是正方的成绩详情页
> `cjcx_cxCjxqGjh.html`**，页面 HTML 里直接给出每个分项的名称、权重百分比与得分；
> 成绩列表只给总评，不含分项。

服务基址：`https://jwxt.sit.edu.cn`
统一认证基址：`https://authserver.sit.edu.cn`

---

## 1. 登录

上海应用技术大学（SIT）的 App 与服务器都只用**统一身份认证密码**，先完成 CAS 登录，再经
`/sso/jziotlogin` 的票据换教务会话；不拿这份密码去提交正方教务的原生登录表单。下面的
「教务直登」只作为无统一认证配置的兼容路径和协议参考。

### 1.1 教务直登（RSA + 图形验证码）

| # | 方法 | 路径 | 说明 |
|---|---|---|---|
| 1 | GET | `/jwglxt/xtgl/login_slogin.html` | 拿会话 Cookie（`JSESSIONID`、`route`）与 `csrftoken` |
| 2 | GET | `/jwglxt/xtgl/login_getPublicKey.html?time=<ms>` | 返回 `{modulus, exponent}`（base64 大数） |
| 3 | GET | `/jwglxt/kaptcha?time=<ms>` | 返回 JPEG 验证码（200×50） |
| 4 | POST | `/jwglxt/xtgl/login_slogin.html?time=<ms>` | 表单登录，成功 302 → `/jwglxt/xtgl/index_initMenu.html` |

第 1 步从登录页正则取：

```
name="csrftoken" ... value="<uuid>,<uuid 去横线>"
```

第 4 步表单（`application/x-www-form-urlencoded`）：

| 字段 | 值 |
|---|---|
| `yhm` | 学号 |
| `mm` | 密码经 **RSA/PKCS#1 v1.5** 加密后的 base64（公钥来自第 2 步，模数 129 字节 → 2048 bit） |
| `yzm` | 验证码文本 |
| `csrftoken` | 第 1 步的**第一个** uuid（逗号前那段） |
| `language` | `zh_CN` |

失败时仍 200，返回登录页且 `<p id="tips">` 内是「验证码错误」之类文案；成功 302 到登录页自身。

### 1.2 统一认证 CAS（金智 authserver，SIT 实际使用）

| # | 方法 | 路径 | 说明 |
|---|---|---|---|
| 1 | GET | `/authserver/login?service=https%3A%2F%2Fjwxt.sit.edu.cn%2Fsso%2Fjziotlogin` | 登录页；取隐藏域与 `pwdDefaultEncryptSalt` |
| 2 | GET | `/authserver/captcha.html` | 92×34 JPEG 验证码 |
| 3 | POST | `/authserver/login?service=<同上>` | 成功 **302** → `https://jwxt.sit.edu.cn/sso/jziotlogin?ticket=ST-...` |
| 4 | GET | `https://jwxt.sit.edu.cn/sso/jziotlogin?ticket=ST-...` | 换教务会话，落到 `/jwglxt/xtgl/index_initMenu.html` |

第 1 步隐藏域：`lt`、`dllt`（= `userNamePasswordLogin`）、`execution`、`_eventId`（= `submit`）、`rmShown`；
salt 写在页面脚本里：`var pwdDefaultEncryptSalt = "<16 字符>";`（不是 input，别用 input 正则找）。

第 3 步表单：上述隐藏域原样回传，再加
`username`、`password`、`captchaResponse`。

密码加密（AES-128-CBC/PKCS7，key = salt 前 16 字节，iv = 随机 16 字符）：

```
plain = 随机 64 字符前缀 + 密码原文
key   = salt[:16]
cipher = base64(AES-CBC-PKCS7(key, iv, plain))
```

随机字符集（与前端 encrypt.js 一致）：
`ABCDEFGHJKMNPQRSTWXYZabcdefhijkmnprstwxyz2345678`

失败时 200 返回登录页，错误串在：
`<span id="errorMsg" style="display:none;">无效的验证码</span>`（`display:none` 是骨架，文本才是结果）。
注意 **CAS 的验证码一次性**：错了必须重新 GET 登录页 + 换一张码，不能拿旧码重提。

---

## 2. 成绩列表（总评 + 学分绩点）

### 2.1 打开列表页（取查询令牌与可选学年学期）

`GET /jwglxt/cjcx/cjcx_cxDgXscj.html?gnmkdm=N305005&layout=default`

页面里三样东西要抠出来：

- `<input id="csrftoken" value="...">`（部分接口要带）
- 学年下拉 `#xnm`：`<option value="2025">2025-2026</option>`……
- 学期下拉 `#xqm`：**`3` = 第一学期，`12` = 第二学期**（空 = 全部）
- 隐藏 `#sxxdm=10259`、`#jsxx=xs`

### 2.2 查询数据

`POST /jwglxt/cjcx/cjcx_cxXsgrcj.html?doType=query&gnmkdm=N305005`

Headers：`X-Requested-With: XMLHttpRequest`、`Referer` 指回 2.1 的地址。

Body（`application/x-www-form-urlencoded`）：

```
xnm=2025&xqm=3&sfzgcj=&kcbj=&pkey=&_search=false&nd=<ms>
&queryModel.showCount=100&queryModel.currentPage=1
&queryModel.sortName=&queryModel.sortOrder=asc&time=0
```

- `xnm`/`xqm` 都留空 = 全部学期（实测该校 25 条一次取全）
- 默认页大小 15，**必须显式放大 `showCount`**，否则分页丢课
- 响应 `totalResult` 有值就按总数收手，否则按短页判结束

响应（节选，值已替换）：

```json
{
  "items": [
    {
      "kcmc": "高等数学（上）1",
      "kcywmc": "Advanced Mathematics ...",
      "kch": "B1221031",
      "kch_id": "B1221031",
      "jxb_id": "36009FFA8E442BECE065E2219BB20201",
      "jxbmc": "2501387",
      "key": "36009FFA8E442BECE065E2219BB20201-<学号>",
      "xh": "<学号>",
      "xh_id": "<64 位十六进制串>",
      "xnm": "2025", "xnmmc": "2025-2026",
      "xqm": "3",   "xqmmc": "1",
      "cj": "99", "bfzcj": "99", "jd": "4.90",
      "xf": "6.0", "xfjd": "29.40", "zxs": "96", "rwzxs": "96",
      "kclbmc": "公共基础课", "kcxzdm": "01", "kcxzmc": "必修",
      "khfsmc": "考试", "ksxz": "正常考试", "ksxzdm": "01",
      "jsxm": "张三;李四", "kkbmmc": "数学学院", "jgmc": "…培训中心",
      "cjsfzf": "否", "sfkj": "1", "sfdkbcx": "是", "sfzx": "是",
      "sfxwkc": "否", "sfpk": "6", "kcbj": "主修",
      "njdm_id": "2025", "njmc": "2025", "zymc": "…", "xz": "4"
    }
  ],
  "totalResult": "25", "totalCount": 25, "totalPage": 2
}
```

字段速查（客户端常取的）：

| 字段 | 含义 |
|---|---|
| kcmc / kch | 课程名 / 课程代码 |
| jxb_id / jxbmc | 教学班内部 ID（**详情页要它**） / 教学班名 |
| xh_id | 学生内部 ID（详情页也要） |
| xnm / xqm | 学年 / 学期码（详情页要原样回传） |
| cj | 总评成绩；bfzcj = 补分/折算前总评 |
| jd / xfjd / xf | 绩点 / 学分绩 / 学分 |
| kclbmc / kcxzmc | 课程类别 / 课程性质 |
| khfsmc / ksxz | 考核方式 / 考试性质 |
| `key` | 列表行主键，形如 `<jxb_id>-<学号>` |
| `jsxm` / `kkbmmc` | 任课教师（可能以 `;` 分隔多位） / 开课学院 |

> 成绩行会保留 `jsxm`、`kch`、`jxbmc`、`kkbmmc` 供“成绩详情”弹层展示：教师、课程号、
> 班级号（教学班名）、开课学院。它们只用于展示，不参与详情页请求参数；空值不展示。

### 2.3 分项模板（这门学期有哪些成绩构成）

`GET /jwglxt/cjcx/cjcx_cxXmblbzlist.html?xnm=2026&xqm=3`

返回该学期用到的「成绩分项模板」字符串数组（这是**模板**，不是某门课的实际权重）：

```json
["平时:30,期中:10,期末:60","平时:30,期中:20,期末:50","平时:30,期末:70",
 "平时:40,期末:60","平时:50,期末:50","平时:60,期末:40","期末:100"]
```

### 2.4 历年学分统计

`GET /jwglxt/cjcx/cjcx_cxXsxftj.html` → 按课程性质（`kcxzmc`）给
`tgxf`（通过学分）/ `wtgxf`（未通过）/ `fxxf`（已修学分）。

---

## 3. 成绩详情：平时/期中/期末 **权重 + 得分**（核心）

`GET /jwglxt/cjcx/cjcx_cxCjxqGjh.html?gnmkdm=N305005&layout=default&jxb_id=…&xnm=…&xqm=…&xh_id=…&kcmc=…`

参数可直接取自 2.2 的列表项（`jxb_id` / `xnm` / `xqm` / `xh_id` / `kcmc`）。
**`gnmkdm=N305005&layout=default` 不能省**，省了会返回 911 + 一段登录态 JSON（`totalResult:"0"`），拿不到页面。
POST 与 GET 等效（把同样字段放进表单即可）。

返回 HTML，核心是 `<table id="subtab">`：三列「成绩分项 / 成绩分项比例 / 成绩」。

```html
<h5><span class="red2">高等数学（上）1</span></h5>   <!-- 课程名 -->
<table id="subtab">
  <thead><tr><td>成绩分项</td><td>成绩分项比例</td><td>成绩</td></tr></thead>
  <tbody>
    <tr><td>平时</td><td>30%</td><td>100</td></tr>
    <tr><td>期中</td><td>20%</td><td>100</td></tr>
    <tr><td>期末</td><td>50%</td><td>98</td></tr>
    <tr><td>总评</td><td></td><td>99</td></tr>
  </tbody>
</table>
<span class="bigger-120">本课程期末强制打分为 否</span>
```

解析要点：

1. 分项名与权重都在 `#subtab` 的 `<tr>` 里，**权重列形如 `30%`**，可能为空（总评行、等级制课程）。
2. 分项名不固定：`平时 / 期中 / 期末`，也可能出现 `实验 / 过程 / 加分 / 总评` 等；按「行文本」归类，
   不要用固定列序假设。
3. `总评` 行权重为空，得分 = `cj`（与 2.2 一致）。校方关闭分项展示时，该表可能只剩总评一行。
4. 某些学校要走另一条路径（`cjcx_cxCjxqView.html` / `cjcx_cxCjjfxq.html`），SIT(10259) 用的是
   `cjcx_cxCjxqGjh.html`——前端 JS `ckCjxqLink()` 里按 `sxxdm` 分派，见
   `/jwglxt/js/comp/jwglxt/cjgl/cjcx/cxDgXscj.js` 第 1384 行起。

### 3.1 另一种拿权重的路子（导出，可选）

`POST /jwglxt/cjcx/cjcx_dcXsKccjList.html`，表单含
`gnmkdmKey=N305005`、`xnm`、`xqm`、`dcclbh=JW_N305005_GLY`、
`exportModel.selectCol=xmcj@成绩`、`exportModel.selectCol=xmblmc@成绩分项`、
`exportModel.exportWjgs=xls`，回 xls（分项列形如 `平时(50%)`）。
> 该导出接口很多院校已关权限；SIT 以详情页为准，导出仅作兜底。

---

## 4. 会话判定与失败形态

| 现象 | 含义 | 处理 |
|---|---|---|
| 响应体含 `login_slogin` / `login_getPublicKey` | 会话失效 | 重新登录 |
| 200 + `<title>错误提示</title>`、正文「无功能权限」 | 该 `gnmkdm` 模块未授权 / 未登录 | 用带 `gnmkdm` 的路径重试；仍不过则确认账号权限 |
| 911 + `{"totalResult":"0","userModel":{"usable":false}}` | 点错路由（少了 `gnmkdm`/`layout`）或未登录 | 补齐 query |
| CAS 200 + `errorMsg` 文本 | 验证码/密码错 | 重新开登录页 + 换码 |

> Cookie 必须在同一会话里累积（`JSESSIONID`、`route`、`rememberMe`）。跨主机（jwxt ↔ authserver）
> **各自独立会话**；CAS 用 ticket 在 jwxt 侧另起会话即可，不用搬 Cookie。

---

## 5. 实测样例（占位化）

```
# 1) 直登教务
GET  /jwglxt/xtgl/login_slogin.html                    -> csrftoken=<uuid>,<uuid>
GET  /jwglxt/xtgl/login_getPublicKey.html?time=…        -> {modulus, exponent}
GET  /jwglxt/kaptcha?time=…                             -> image/jpeg
POST /jwglxt/xtgl/login_slogin.html?time=…
     yhm=<学号>&mm=<RSA(密码)>&yzm=<码>&csrftoken=<uuid>&language=zh_CN
                                                        -> 302

# 2) 成绩列表（全部学期）
POST /jwglxt/cjcx/cjcx_cxXsgrcj.html?doType=query&gnmkdm=N305005
     xnm=&xqm=&sfzgcj=&kcbj=&pkey=&_search=false&nd=…&queryModel.showCount=100
     &queryModel.currentPage=1&queryModel.sortName=&queryModel.sortOrder=asc&time=0
                                                        -> 200 JSON，items(N) totalResult=N

# 3) 分项模板
GET  /jwglxt/cjcx/cjcx_cxXmblbzlist.html?xnm=2026&xqm=3 -> 200 JSON 字符串数组

# 4) 详情（权重+得分）
GET  /jwglxt/cjcx/cjcx_cxCjxqGjh.html?gnmkdm=N305005&layout=default
     &jxb_id=<教学班>&xnm=<学年>&xqm=<学期>&xh_id=<学生>&kcmc=<课程名>
                                                        -> 200 HTML，#subtab 表
```

---

## 6. 与本仓库实现的关系

- 现有直连实现在 `packages/campus_core/lib/direct/jwxt.dart`：`grades()` 只调 2.2（列表），
  `parseJwxtGradeRows` 只认总评/学分/绩点。
- 「平时/期中/期末权重」需要新增一个详情接口（本文第 3 节），建议：
  `JwxtClient.gradeDetail({jxb_id, xnm, xqm, xh_id, kcmc})` → 解析 `#subtab` → 
  `[{name, ratio, score}] + total`，并在模型层挂到每门课。
- 服务器模式（`/d/anticraft/index` 的 `backend/campus/dekt.py` + `campus_open.py`）要同步加一条同名接口，
  否则会出现「直连有分项、服务器模式没有」。
