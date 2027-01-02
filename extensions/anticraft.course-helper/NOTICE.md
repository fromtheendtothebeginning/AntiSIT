# NOTICE

本拓展（`anticraft.course-helper`，学习通签到）是独立实现的 AntiSIT Cordis 拓展，
通过 App 提供的通用宿主接口（`net.request` / `login.open|clear` / `scan.open` /
`secrets` / `storage` / `clipboard` / `ui`）访问学习通网页接口；App 宿主本身不包含
任何学习通专用逻辑。

协议与交互参考了以下公开项目（仅参考接口字段与流程，未复制其源码）：

- **AneryCoft/course_helper**（GPL-3.0）  
  https://github.com/AneryCoft/course_helper  
  多账号 Cookie、五种签到类型、二维码解析（`widget/sign/e` → `stuSignajax`）、
  定位提交字段与腾讯逆地理编码。
- **aquamarine5/ChaoxingSignFaker**（AGPL-3.0）  
  https://github.com/aquamarine5/ChaoxingSignFaker  
  微信签到页 `mobilewx.chaoxing.com/widget/weixin/sign/stuSignController/preSign`
  读取手势码、`getPPTActiveInfo` 的 `ifrefreshewm` / 位置字段、
  `locationResult` 与 `mockData` 形式。
- **HEDBS/chaoxing-sign**（学习用途项目）  
  https://github.com/HEDBS/chaoxing-sign  
  `stuSignajax` 各类型参数与 `accountManage` 姓名解析。
- **cxOrz/chaoxing-signin**  
  https://github.com/cxOrz/chaoxing-signin  
  位置签到参数与二维码 `enc` 解析流程。

许可：GPL-3.0-only（见同目录 `LICENSE`）。
