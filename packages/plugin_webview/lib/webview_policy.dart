/// 内核里纯逻辑的三件事：主框架导航怎么判、支付类 scheme 要不要确认、桥垫片怎么进页面。
/// 单独放一个文件是为了能单测——「什么链接该拦、拦了之后干什么」是纯字符串判断。
library;

/// 一次主框架导航的处理方式。
enum NavAction {
  /// 放行：页面自己走（同文档锚点、`http(s):` / `data:` / `blob:` / `about:`、iframe 子框架）。
  allow,

  /// 拦下，交给系统打开：浏览器（http(s) 外链）或已安装的应用（`alipays:` / `weixin:` …）。
  openExternal,

  /// 拦下且不打开（`file:` / `intent:` 这类网页里不该出现的方案）。
  block,
}

/// 合法 scheme：RFC 3986 的 letter *( letter / digit / "+" / "-" / "." )，最长 32 个字符。
final RegExp _schemePattern = RegExp(r'^[a-z][a-z0-9+.-]{1,31}$');

/// 网页自己走的方案：WebView 认识它们，不需要 App 插手。
const Set<String> _webSchemes = {
  '',
  'http',
  'https',
  'about',
  'data',
  'blob',
  'javascript',
};

/// 网页里不该出现的方案：拦下且不打开。
/// `intent:` 能带 extras 启动任意组件（口径同 `ExtAppLaunch._blockedSchemes`）；
/// `file:` / `content:` 是本机文件，`chrome:` 是浏览器私有页；
/// `ws:` / `ftp:` 作为主文档导航没有意义。
const Set<String> _blockedSchemes = {
  'file',
  'content',
  'intent',
  'chrome',
  'ws',
  'wss',
  'ftp',
  'ftps',
};

/// 要用户点一次确认才跳出去的应用 scheme。
/// 网页可以静默把支付宝 / 微信顶到前台，一次确认把「静默拉起支付页」变成看得见的动作；
/// 其余应用 scheme（`tel:` / `mailto:` / `mqq:` …）与系统浏览器一致，直接交系统。
const Set<String> _paymentSchemes = {
  'alipays',
  'alipay',
  'weixin',
  'wechat',
  'unionpay',
  'upwallet',
};

/// 取 URL 的 scheme（小写）；解析不了按空串算。
String _schemeOf(String url) =>
    (Uri.tryParse(url.trim())?.scheme ?? '').toLowerCase();

/// 是不是支付类应用 scheme：页面用它决定跳转前要不要弹确认。
bool isPaymentScheme(String url) => isPaymentSchemeOf(_schemeOf(url));

/// 是不是支付类 scheme（按 scheme 判断：`intent://` 还原后再确认时用得上）。
bool isPaymentSchemeOf(String scheme) =>
    _paymentSchemes.contains(scheme.trim().toLowerCase());

/// 这个 scheme 是不是「网页里可以交给系统」的应用方案：非 web、非危险、写法合法。
/// `intent://` 还原之后只看还原出来的 scheme，用它是顺手的那个入口。
bool isAppSchemeOf(String scheme) {
  final s = scheme.trim().toLowerCase();
  if (s.isEmpty) return false;
  if (_webSchemes.contains(s) || _blockedSchemes.contains(s)) return false;
  return _schemePattern.hasMatch(s);
}

/// 是不是「网页里可以交给系统」的应用 scheme URL。
/// 子框架里的 scheme 跳转只能从加载错误里捡回来，用它判断值不值得捡。
bool isAppSchemeUrl(String url) => isAppSchemeOf(_schemeOf(url));

/// 这一次应用 scheme 跳转要不要先弹确认。
///
/// 网页能静默把支付宝 / 微信顶到前台，默认口径是确认一次；App 自己发起的收银台页
/// （[cashier]）不确认——那一页是自家下单接口拿回来的支付表单，不是别人的网页。
bool shouldConfirmPaymentApp({required String scheme, required bool cashier}) =>
    !cashier && isPaymentSchemeOf(scheme);

/// 收银台「拉起支付 App → 回到本 App 就关掉这一页」的状态机。
///
/// 只在**先离开过后台**再回前台时才认这一次返回：某些 ROM 拉起别的 App 时会先抖一次
/// 假 resume，光看 resumed 会把收银台页直接关掉。每次 [arm] 只报一次关页。
class PaymentReturnGate {
  bool _armed = false;
  bool _leftApp = false;

  /// 是否正在等「离开 → 回来」。
  bool get armed => _armed;

  /// 拉起支付 App 成功后调用。
  void arm() {
    _armed = true;
    _leftApp = false;
  }

  /// 生命周期变化：[background] 为真表示 App 去了后台（hidden / paused）。
  /// 返回 true = 这一次回到前台该关掉收银台页（并自动复位，下次拉起重新 arm）。
  bool note({required bool background}) {
    if (!_armed) return false;
    if (background) {
      _leftApp = true;
      return false;
    }
    if (!_leftApp) return false;
    _armed = false;
    _leftApp = false;
    return true;
  }
}

/// 把 Android 的 `intent://` 链接还原成可以直接交给系统的 scheme URL。
///
/// 收银台爱用这种写法（WebView 不认识方案时仍能让系统的 intent 解析器试一次）：
/// `intent://platformapi/startapp?appId=1#Intent;scheme=alipays;package=com.eg.android.AlipayGphone;end`
/// → `alipays://platformapi/startapp?appId=1`。
/// 解析不出可用的 scheme（没有 scheme 参数、指向文件 / 内联方案）就返回 null，调用方按「拦下」处理。
///
/// 内联 html 拓展页不参与还原（[fromInlineHtml]）：那里的应用 scheme 一律拦下，
/// 拓展要跳外部应用请显式调 `ctx.app.openExternal`（受 `open` 权限门约束）。
String? schemeUrlFromIntent(String url, {bool fromInlineHtml = false}) {
  if (fromInlineHtml) return null;
  final uri = Uri.tryParse(url.trim());
  if (uri == null || uri.scheme.toLowerCase() != 'intent') return null;
  final params = <String, String>{};
  for (final part in uri.fragment.split(';')) {
    final eq = part.indexOf('=');
    if (eq > 0) {
      params[part.substring(0, eq).trim()] = part.substring(eq + 1).trim();
    }
  }
  final scheme = (params['scheme'] ?? '').toLowerCase();
  if (!_schemePattern.hasMatch(scheme)) return null;
  if (_webSchemes.contains(scheme) || _blockedSchemes.contains(scheme)) {
    return null;
  }
  if (uri.host.isEmpty && uri.path.isEmpty) return null;
  final authority = uri.host.isEmpty ? '' : '//${uri.host}';
  final query = uri.hasQuery ? '?${uri.query}' : '';
  return '$scheme:$authority${uri.path}$query';
}

/// 主框架导航判定：子框架一律放行。
///
/// **内联 html**（压缩包拓展）是拓展自己的页面，只许留在本地方案里：http(s) 外链交系统浏览器，
/// 应用 scheme 一律拦——拓展要跳外部应用请显式调 `ctx.app.openExternal`（受 `open` 权限门
/// 约束，动作可审计），否则内核每次 onPageFinished 重注入的垫片会连带交给外部站点。
///
/// **网址形态**是别人家的站点：点到应用 scheme（`alipays:` / `weixin:` …）交给系统拉起，
/// 否则 WebView 只会报 `net::ERR_UNKNOWN_URL_SCHEME`——付费网站的收银台点「支付宝支付」
/// 永远停在原页。
NavAction decideMainFrameNavigation(
  String url, {
  required bool isMainFrame,
  required bool fromInlineHtml,
}) {
  if (!isMainFrame) return NavAction.allow;

  // 解析不了的地址（非法 scheme、控制字符…）：WebView 只会把它当加载失败，
  // 交给系统解析也一样，直接拦下。
  final parsed = Uri.tryParse(url.trim());
  if (parsed == null) return NavAction.block;

  final scheme = parsed.scheme.toLowerCase();
  if (fromInlineHtml) {
    return switch (scheme) {
      '' || 'about' || 'data' || 'blob' || 'javascript' => NavAction.allow,
      'http' || 'https' => NavAction.openExternal,
      _ => NavAction.block,
    };
  }

  if (_blockedSchemes.contains(scheme)) return NavAction.block;
  if (_webSchemes.contains(scheme)) return NavAction.allow;
  if (!_schemePattern.hasMatch(scheme)) return NavAction.block;
  return NavAction.openExternal;
}

/// 返回**系统返回键 / 侧滑**时要做什么。
///
/// 这里刻意**不看浏览历史**：融合门户的登录页一退回就自动重新登录并压栈，历史里
/// 永远有「上一页」，按 canGoBack 拦下来的话返回键就永远退不出去（用户反馈的
/// 「登录状态下无法退出」）。所以返回键只认网页自己的页面栈（拓展 ctx.ui.push），
/// 栈空就关整页；站内前后翻页交给工具栏的「后退 / 前进」按钮。
enum BackAction {
  /// 交给网页的 `window.__antiSITBack()`（拓展叠的子页面）。
  webStack,

  /// 回退 WebView 的浏览历史（只有工具栏的「后退」会这么判）。
  webHistory,

  /// 关掉这个页面。
  closeRoute,
}

BackAction decideBackAction({required bool hasWebStackPage}) {
  return hasWebStackPage ? BackAction.webStack : BackAction.closeRoute;
}

/// 页内工具栏「后退」按钮：有浏览历史就退一层。
BackAction decideHistoryBack({required bool canGoBackHistory}) =>
    canGoBackHistory ? BackAction.webHistory : BackAction.closeRoute;

/// 当前页面是否还能使用桥接能力：内联 html 允许；网址形态只允许与初始页同源。
/// JS 通道不随导航消失，不同源时必须在这里拒绝，否则外部页面能直接调 `antiSITBridge`。
bool bridgeAllowedOnPage({
  required String? currentUrl,
  required String initialUrl,
  required bool fromInlineHtml,
}) {
  if (fromInlineHtml) return true;
  final current = Uri.tryParse(currentUrl?.trim() ?? '');
  final initial = Uri.tryParse(initialUrl.trim());
  if (current == null || initial == null) return false;
  // Uri.origin 只对 http/https 有效，对 about:/data: 会直接抛错。
  String? originOf(Uri u) =>
      (u.scheme == 'http' || u.scheme == 'https') ? u.origin : null;
  final a = originOf(current);
  final b = originOf(initial);
  if (a == null || b == null) return false;
  return a == b;
}

/// 把桥垫片写进 html 本身，让页面的第一个同步脚本就能用 antiSIT。
/// 插在 `<head>` 之后（没有则 `<!doctype>` 之后，都没有才放最前——放在 doctype 前会退回怪异模式）。
String injectBridgeShim(String html, String shim) {
  if (shim.trim().isEmpty) return html;
  final script = '<script>$shim</script>';
  final head = RegExp(r'<head[^>]*>', caseSensitive: false).firstMatch(html);
  if (head != null) return html.replaceRange(head.end, head.end, script);
  final doctype = RegExp(
    r'<!doctype[^>]*>',
    caseSensitive: false,
  ).firstMatch(html);
  if (doctype != null) {
    return html.replaceRange(doctype.end, doctype.end, script);
  }
  return '$script$html';
}
