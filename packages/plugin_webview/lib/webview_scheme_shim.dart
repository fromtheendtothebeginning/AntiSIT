/// 网址型页面里的「拉起 App」兜底垫片。
///
/// 收银台拉起支付宝 / 微信时，常见三种写法都不走主框架导航，内核的导航守卫根本收不到：
/// `window.open('alipays://…')`、隐藏 iframe 的 `src`、`target=_blank` 之外的自建窗口。
/// 垫片把它们统一改成 `location.href = <原地址>`，交回导航守卫按同一条规则处理
/// （支付类先确认、危险方案拦下、其余交系统）。只碰应用 scheme，不碰网页自己的 http(s) 链接。
///
/// 内联 html 拓展不注入：那是拓展自己的页面，跳外部应用要走 `ctx.app.openExternal`。
const String kWebViewSchemeShim = r'''
(function () {
  if (window.__antiSITScheme) return;
  window.__antiSITScheme = true;

  var APP_SCHEME = /^(alipays?|alipayqr|weixin|wechat|unionpay|upwallet|mqq|mqqapi|taobao|tmall|bilibili|dingtalk|tel|mailto|sms|intent)$/i;

  function schemeOf(u) {
    var m = /^([a-z][a-z0-9+.-]*):/i.exec(typeof u === 'string' ? u.trim() : '');
    return m ? m[1].toLowerCase() : '';
  }

  function isApp(u) {
    return !!u && APP_SCHEME.test(schemeOf(u));
  }

  // 主框架导航 → 内核的导航守卫（确认 / 拉起 / 拦下都在那边做）
  function launch(u) {
    try { window.location.href = u; } catch (e) {}
  }

  try {
    var open = window.open;
    window.open = function (u) {
      if (isApp(u)) { launch(u); return null; }
      return open ? open.apply(window, arguments) : null;
    };
  } catch (e) {}

  try {
    document.addEventListener('click', function (e) {
      var el = e.target;
      while (el && el.tagName !== 'A') el = el.parentElement;
      if (!el) return;
      var href = el.getAttribute('href') || '';
      if (!isApp(href)) return;
      e.preventDefault();
      launch(href);
    }, true);
  } catch (e) {}

  // 隐藏 iframe 触发 scheme：在赋 src 时就截住，别让它白加载一次。
  try {
    if (window.HTMLIFrameElement) {
      var d = Object.getOwnPropertyDescriptor(HTMLIFrameElement.prototype, 'src');
      if (d && d.get && d.set) {
        Object.defineProperty(HTMLIFrameElement.prototype, 'src', {
          configurable: true,
          enumerable: d.enumerable,
          get: d.get,
          set: function (v) {
            if (isApp(v)) { launch(v); return; }
            d.set.call(this, v);
          }
        });
      }
    }
  } catch (e) {}

  try {
    var append = Node.prototype.appendChild;
    Node.prototype.appendChild = function (n) {
      try {
        if (n && n.tagName === 'IFRAME' && isApp(n.src)) { launch(n.src); return n; }
      } catch (e) {}
      return append.call(this, n);
    };
  } catch (e) {}
})();
''';
