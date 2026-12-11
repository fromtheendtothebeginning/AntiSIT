import 'dart:async';
import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import 'package:campus_core/campus_core.dart';

import 'web_app_launch.dart';
import 'webview_policy.dart';
import 'webview_scheme_shim.dart';
import 'webview_text.dart';

/// 内核自带的整页浏览器：加载 [url] 或 [html]，带加载进度与出错提示；供 [WebViewCapabilityImpl.openPage] 推入导航栈。
/// 带 [bridge] 时注入网页 ↔ App 通道（垫片 `antiSIT` + 原始通道 `antiSITBridge` + Promise 回填）。
/// **导航**：内联 html（压缩包拓展）的主框架只许走本地方案，点到 http(s) 外链交系统浏览器；网址形态正常浏览。
class WebViewPage extends StatefulWidget {
  const WebViewPage({
    super.key,
    this.url,
    this.html,
    this.title = '',
    this.bridge,
    this.proxy = '',
    this.treatAsWeb = false,
    this.cashier = false,
  });

  /// 二选一：[url] 优先；都为空就是空白页。
  final String? url;
  final String? html;
  final String title;

  /// 非空时注入 JS 通道（见 [WebBridge]）。
  final WebBridge? bridge;

  /// HTTP 代理（http://host:port）：服务器模式下打开只有校园内网能到的网页时用
  /// （融合门户这类）。空 = 直连。代理是进程级的，离开本页必须清掉。
  final String proxy;

  /// [html] 只是跳转载体（例如支付宝充值表单）：导航仍按「网址型」判——
  /// http(s) 留在 WebView 里、应用 scheme 交系统，而不是把外链甩给系统浏览器。
  final bool treatAsWeb;

  /// 本 App 自己发起的收银台页：拉起支付类应用不二次确认，拉起成功后等一次
  /// 「离开 App → 回到 App」，回来就自动关掉这一页（于是付完款直接落回发起页）。
  /// 任意网页都不要开：默认 false 才保留「打开支付宝？」的确认闸。
  final bool cashier;

  @override
  State<WebViewPage> createState() => _WebViewPageState();
}

/// 网页里的接口垫片由 [kWebViewBridgeShim] 提供；内核只在加载前后负责注入与回填。
class _WebViewPageState extends State<WebViewPage>
    with WidgetsBindingObserver
    implements WebBridgeEventSink {
  late final WebViewController _controller;
  double _progress = 0; // 0 = 没在加载
  String? _error;

  /// 网页下载交给 Android DownloadManager（见 `ExtWebViewFilesBridge.kt`）；
  /// DownloadListener 挂在原生 WebView 上，每个页面装一次即可。
  static const MethodChannel _webFilesChannel = MethodChannel(
    'antisit/webview_files',
  );

  /// 代理是进程级的（Android WebView ProxyController，见 `WebViewProxyBridge.kt`）：
  /// 设过就必须在本页销毁时清掉，否则后面所有 WebView 都还在走校园隧道。
  static const MethodChannel _proxyChannel = MethodChannel('antisit/webview');
  bool _proxyApplied = false;
  bool _downloadListenerInstalled = false;

  /// 主框架当前地址（跨站导航后桥接能力要关掉，见 [bridgeAllowedOnPage]）。
  String? _currentUrl;

  /// 网页自己的页面栈是否还有页面（`ctx.ui.push` 叠上去没退完）。
  /// 为 true 时系统返回先让网页回退栈内页面，栈空才关整页。
  bool _hasStackPage = false;

  /// 本页已经确认过的「支付 scheme + 发起站点」：收银台会重定向反复触发，一次确认就够。
  final Set<String> _confirmedSchemes = <String>{};

  /// 本页已经从加载错误里捡起来过的 scheme 地址：同一处失败只拉一次，换页时清空。
  final Set<String> _schemeUrlsSeen = <String>{};

  /// 收银台模式：拉起支付 App 成功后的关页计时器（页面已经没用了，见 [_closeCashierSoon]）。
  Timer? _cashierClose;

  /// WebView 的浏览历史还有没有上一页 / 下一页：只驱动工具栏的前后按钮，
  /// **不参与返回键判定**（登录站点的历史永远非空，按它拦返回键就退不出去）。
  /// 必须记成状态：按钮的可用性要在 build 里同步读，拿不到 `canGoBack()` 的异步结果。
  bool _canGoBackHistory = false;
  bool _canGoForwardHistory = false;

  /// 这份内容是「内联 html」（压缩包拓展）还是「网址」——导航判定按它分岔。
  bool get _inline =>
      widget.html != null && (widget.url == null || widget.url!.trim().isEmpty);

  /// 导航判定要不要按网址型走：url 形态一律是；html 形态只有「跳转载体」页才是。
  bool get _webLike => !_inline || widget.treatAsWeb;

  bool get _canUseBridge => bridgeAllowedOnPage(
    currentUrl: _currentUrl ?? widget.url,
    initialUrl: widget.url ?? '',
    fromInlineHtml: _inline,
  );

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(SemColors.bg)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (p) =>
              mounted ? setState(() => _progress = p / 100) : null,
          onPageStarted: (url) {
            _currentUrl = url;
            // 上一页的错误（含「打不开外部应用」）不该挂在新页面上；
            // 捡过的子框架 scheme 也清空，刷新后同一处失败还能再拉一次。
            _schemeUrlsSeen.clear();
            if (_error != null && mounted) setState(() => _error = null);
          },
          onUrlChange: (change) {
            _currentUrl = change.url;
            _refreshHistory();
          },
          onPageFinished: (_) {
            _injectBridge();
            _injectSchemeShim();
            _installDownloadListener();
            _refreshHistory();
          },
          onNavigationRequest: _onNavigationRequest,
          onWebResourceError: (e) {
            // 子框架里的 scheme 跳转（收银台常把支付按钮放 iframe）不走导航守卫，
            // 只会以 ERR_UNKNOWN_URL_SCHEME 回到这里：照样交给系统，不再弹加载错误。
            if (e.errorType == WebResourceErrorType.unsupportedScheme &&
                !(e.isForMainFrame ?? false)) {
              final failing = e.url;
              if (failing != null &&
                  isAppSchemeUrl(failing) &&
                  _schemeUrlsSeen.add(failing)) {
                unawaited(_handOff(failing));
                return;
              }
            }
            // 主文档失败才提示；子资源（图片等）失败不打扰。
            if (e.isForMainFrame ?? false) {
              if (mounted) setState(() => _error = e.description);
            }
          },
        ),
      );
    if (widget.bridge != null) {
      _controller.addJavaScriptChannel(
        'antiSITBridge',
        onMessageReceived: _onBridgeCall,
      );
      widget.bridge!.attachEventSink(this);
      widget.bridge!.attachBackGuard(_onBackGuard);
    }
    unawaited(_configureFileChooser());
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _installDownloadListener(),
    );
    SemColors.palette.addListener(_onPaletteChanged);
    unawaited(_boot());
  }

  /// 首次加载：代理必须在第一个请求之前设好——ProxyController 是进程级的，
  /// 设晚了首个请求已经直连出去，只有内网能到的站点就直接报加载失败。
  Future<void> _boot() async {
    await _applyProxy();
    if (mounted) await _load();
  }

  Future<void> _applyProxy() async {
    if (widget.proxy.isEmpty) return;
    try {
      final ok = await _proxyChannel.invokeMethod<bool>('setProxy', {
        'url': widget.proxy,
      });
      _proxyApplied = ok == true;
      if (!_proxyApplied) {
        debugPrint('[WebViewPage] 当前内核不支持网页代理，按直连处理');
      }
    } catch (e) {
      // iOS / 桌面端没有这条通道：保持直连，页面自己会给出加载失败。
      debugPrint('[WebViewPage] 设置代理失败：$e');
    }
  }

  /// 主题 / 夜间模式切换：WebView 自身的底色也跟着换，页面切换时不会闪白。
  void _onPaletteChanged() {
    if (!mounted) return;
    unawaited(() async {
      try {
        await _controller.setBackgroundColor(SemColors.bg);
      } catch (_) {
        // 旧内核 / 平台不支持时忽略。
      }
    }());
  }

  @override
  void dispose() {
    _cashierClose?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    SemColors.palette.removeListener(_onPaletteChanged);
    widget.bridge?.attachEventSink(null);
    widget.bridge?.attachBackGuard(null);
    // 代理是进程级的：不恢复的话，离开本页后其它 WebView 也会继续走校园隧道。
    if (_proxyApplied) {
      unawaited(() async {
        try {
          await _proxyChannel.invokeMethod('setProxy', {'url': null});
        } catch (_) {}
      }());
    }
    super.dispose();
  }

  /// 刷新「WebView 还有没有上一页」：每次导航结束都重查一遍，PopScope 靠它决定
  /// 要不要拦下返回键（拦下才有机会回退，而不是把整页关掉）。
  void _refreshHistory() {
    if (!mounted) return;
    unawaited(() async {
      var back = false;
      var forward = false;
      try {
        back = await _controller.canGoBack();
        forward = await _controller.canGoForward();
      } catch (_) {
        back = false;
        forward = false;
      }
      if (!mounted) return;
      if (_canGoBackHistory == back && _canGoForwardHistory == forward) return;
      setState(() {
        _canGoBackHistory = back;
        _canGoForwardHistory = forward;
      });
    }());
  }

  /// 网页告诉我们它的页面栈空了没有：还有页面时拦下系统返回，先让它回退一层。
  void _onBackGuard(bool canGoBack) {
    if (!mounted || _hasStackPage == canGoBack) return;
    setState(() => _hasStackPage = canGoBack);
  }

  /// 系统返回键 / 侧滑：先退网页自己的页面栈（拓展叠的子页面），栈空就**关整页**。
  ///
  /// 刻意不看 WebView 的浏览历史：融合门户这类要登录的站点，登录页一被退回去就
  /// 凭据重新登录、自己再压一页进历史——历史里永远有「上一页」，按它拦下来返回键
  /// 就再也退不出去了。站内前后翻页交给工具栏的「后退 / 前进」按钮。
  Future<void> _handleBack() async {
    switch (decideBackAction(hasWebStackPage: _hasStackPage)) {
      case BackAction.webStack:
        if (await _popWebStack()) return;
        if (!mounted) return;
        setState(() => _hasStackPage = false);
        if (mounted) Navigator.of(context).pop();
      case BackAction.webHistory:
        // 返回键不会走到这一支（decideBackAction 只给 webStack / closeRoute）。
        await _controller.goBack();
      case BackAction.closeRoute:
        if (mounted) Navigator.of(context).pop();
    }
  }

  /// 工具栏「后退」：有浏览历史就退一层；没有就当无事发生（不关页面）。
  Future<void> _goBackHistory() async {
    if (!_canGoBackHistory) return;
    await _controller.goBack();
    _refreshHistory();
  }

  /// 工具栏「前进」：同理，没有就什么都不做。
  Future<void> _goForwardHistory() async {
    if (!_canGoForwardHistory) return;
    await _controller.goForward();
    _refreshHistory();
  }

  /// 让网页退回它的栈内页面；它说退不掉就返回 false。
  Future<bool> _popWebStack() async {
    try {
      final value = await _controller.runJavaScriptReturningResult(
        'window.__antiSITBack ? window.__antiSITBack() : false',
      );
      return value == true || value == 'true';
    } catch (_) {
      return false;
    }
  }

  /// [WebBridgeEventSink]：App → 网页的下行事件（流式输出等）。
  @override
  void emit(String event, Object? data) {
    // 跨站页面不再持有桥接能力，流式 AI 的增量也不能再推过去。
    if (!_canUseBridge) return;
    unawaited(
      _controller
          .runJavaScript(
            'window.__antiSITEvent && window.__antiSITEvent(${jsonEncode(event)}, ${jsonEncode(data)})',
          )
          .catchError((_) {}),
    );
  }

  /// 导航守卫：内联页里的外链不在这儿加载，交给系统浏览器；
  /// 网址页点到应用 scheme（支付宝 / 微信支付 …）也不在这儿加载，交给系统拉起对应 App。
  Future<NavigationDecision> _onNavigationRequest(NavigationRequest req) async {
    switch (decideMainFrameNavigation(
      req.url,
      isMainFrame: req.isMainFrame,
      fromInlineHtml: !_webLike,
    )) {
      case NavAction.allow:
        return NavigationDecision.navigate;
      case NavAction.openExternal:
        await _handOff(req.url);
        return NavigationDecision.prevent;
      case NavAction.block:
        // intent:// 是收银台拉起 App 的写法之一：能还原成 scheme 就照样交给系统。
        // 内联拓展页不还原（那条边界只认 ctx.app.openExternal）。
        final appUrl = schemeUrlFromIntent(req.url, fromInlineHtml: _inline);
        if (appUrl != null) {
          await _handOff(req.url, schemeHint: Uri.tryParse(appUrl)?.scheme);
        }
        return NavigationDecision.prevent;
    }
  }

  /// 把一条应用 scheme 交给系统：支付类先确认，其余直接拉起。
  /// 取消或打不开都不会让网页停在这一跳上（调用方一律 prevent）。
  ///
  /// [schemeHint] 给 `intent://` 用：还原出来的才是真正要打开的方案
  /// （`intent://…#Intent;scheme=alipays;end` 的 scheme 是 intent，不是 alipays）。
  Future<void> _handOff(String raw, {String? schemeHint}) async {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null) return;
    final scheme = (schemeHint ?? uri.scheme).toLowerCase();
    if (scheme.isEmpty) return;
    if (shouldConfirmPaymentApp(scheme: scheme, cashier: widget.cashier) &&
        !await _confirmOpenPayment(scheme)) {
      return;
    }
    final opened = await _openExternally(raw, scheme: scheme);
    // 收银台：支付 App 已经顶到前台了，这一页的使命就结束了。
    if (opened && isPaymentHandoff(scheme: scheme, cashier: widget.cashier)) {
      _closeCashierSoon();
    }
  }

  /// 收银台：拉起支付 App 成功后**尽快关掉本页**，付完款回到 App 就直接落在发起页。
  ///
  /// 不能等「回到前台」再关：这一页留在栈里只会在后台继续加载支付网关 / 回跳页，
  /// 用户回来时看到的是「无权限访问」这类中间页（2026-12-11 实测），而不是校园码。
  /// 有两条触发线，谁先到就关：
  /// * 系统报「切到后台」（hidden / paused）——正常路径，立即关；
  /// * 计时器兜底——某些 ROM 拉起别的 App 只报 inactive、或者计时器先到。
  /// 稍等一下再关是为了让支付 App 的窗口先盖住我们，别让用户看见页面在后台被关掉。
  void _closeCashierSoon() {
    if (_cashierClose != null) return;
    _cashierClose = Timer(const Duration(milliseconds: 500), _popCashierPage);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_cashierClose == null) return;
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _popCashierPage();
    }
  }

  /// 关掉收银台页（只关一次；上面还压着别的页面时不动，让用户自己返回）。
  void _popCashierPage() {
    _cashierClose?.cancel();
    _cashierClose = null;
    if (!mounted) return;
    if (!(ModalRoute.of(context)?.isCurrent ?? false)) return;
    Navigator.of(context).pop();
  }

  /// 用系统打开（不是应用内）：http(s) 交给浏览器，应用 scheme 交给对应的 App。
  /// 应用 scheme 走原生 `antisit/app_launch`（CATEGORY_BROWSABLE + 包名 / Intent.parseUri），
  /// 没有原生桥时（测试 / 其它平台）退回 url_launcher。
  /// 打不开时区分文案——手机里没装支付宝，和链接本身失效，不是一件事。
  /// 返回是否真的交给了系统（收银台据此决定要不要等用户回来）。
  Future<bool> _openExternally(String raw, {required String scheme}) async {
    final ok = await WebAppLaunch.open(raw);
    if (ok) return true;
    if (!mounted) return false;
    setState(
      () => _error = scheme == 'http' || scheme == 'https'
          ? wv('page.openFailed', [raw])
          : wv('page.openAppFailed', [scheme]),
    );
    return false;
  }

  /// 支付类 scheme 跳出去之前确认一次（每页每种 scheme 只问一次）：
  /// 网页能静默把支付宝 / 微信顶到前台，这一个确认让它变成用户看得见的动作。
  Future<bool> _confirmOpenPayment(String scheme) async {
    // 来源写发起这一跳的页面域名：收银台可能已经跳到第三方网关，
    // 用户看到的是页面上那个站，`_currentUrl` 才对得上。
    final from = Uri.tryParse(_currentUrl ?? '')?.host ?? '';
    // 确认按「scheme + 发起站点」记：换了站点的页面要重新确认一次。
    final key = '$scheme|$from';
    if (_confirmedSchemes.contains(key)) return true;
    if (!mounted) return false;
    final app = switch (scheme) {
      'alipays' || 'alipay' => wv('page.payAppAlipay'),
      'weixin' || 'wechat' => wv('page.payAppWechat'),
      'unionpay' || 'upwallet' => wv('page.payAppUnionPay'),
      _ => wv('page.payAppOther'),
    };
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(wv('page.payConfirmTitle', [app])),
        content: Text(
          wv('page.payConfirmFrom', [
            from.isEmpty ? wv('page.thisPage') : from,
          ]),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(wv('page.cancelAction')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(wv('page.openAction')),
          ),
        ],
      ),
    );
    if (ok != true) return false;
    _confirmedSchemes.add(key);
    return true;
  }

  /// 网页里的 `<input type=file>`：Android 走系统文件选择器，选完把文件 URI 交回 WebView。
  Future<void> _configureFileChooser() async {
    final platform = _controller.platform;
    if (platform is! AndroidWebViewController) return;
    try {
      await platform.setOnShowFileSelector(_onShowFileSelector);
    } catch (_) {
      // 旧内核没有这个回调：网页上传保持不可用，不影响浏览。
    }
  }

  Future<List<String>> _onShowFileSelector(FileSelectorParams params) async {
    if (params.mode == FileSelectorMode.save) return const [];
    final extensions = <String>{};
    final mimeTypes = <String>{};
    for (final raw in params.acceptTypes) {
      final value = raw.trim().toLowerCase();
      if (value.isEmpty) continue;
      if (value.startsWith('.')) {
        extensions.add(value.substring(1));
      } else if (value.contains('/')) {
        mimeTypes.add(value);
      }
    }
    final groups = <XTypeGroup>[
      if (extensions.isNotEmpty || mimeTypes.isNotEmpty)
        XTypeGroup(
          label: wv('page.fileType'),
          extensions: extensions.isEmpty ? null : extensions.toList(),
          mimeTypes: mimeTypes.isEmpty ? null : mimeTypes.toList(),
        ),
    ];
    try {
      final files = params.mode == FileSelectorMode.openMultiple
          ? await openFiles(acceptedTypeGroups: groups)
          : [if (await openFile(acceptedTypeGroups: groups) case final f?) f];
      return [for (final f in files) _fileUri(f.path)];
    } catch (_) {
      // 用户取消 / 选择器不可用：回空列表，网页收到一次空的 change。
      return const [];
    }
  }

  /// file_selector 给的是本地路径，WebView 的 file chooser 要 URI；已带 scheme 的原样返回。
  static String _fileUri(String path) {
    final uri = Uri.tryParse(path);
    return uri != null && uri.hasScheme ? path : Uri.file(path).toString();
  }

  /// 挂原生下载监听：点击下载链接交给系统 DownloadManager（通知栏进度 + 可点开），不在 WebView 里开二进制页面。
  Future<void> _installDownloadListener() async {
    if (_downloadListenerInstalled || !mounted) return;
    final platform = _controller.platform;
    if (platform is! AndroidWebViewController) return;
    try {
      final ok = await _webFilesChannel.invokeMethod<bool>(
        'installDownloadListener',
        {'id': platform.webViewIdentifier},
      );
      _downloadListenerInstalled = ok == true;
    } catch (_) {
      // 桌面 / iOS / 旧内核：保持默认行为。
    }
  }

  Future<void> _load() async {
    final url = widget.url;
    if (url != null && url.trim().isNotEmpty) {
      final uri = Uri.tryParse(url.trim());
      if (uri == null || !uri.hasScheme) {
        if (mounted) setState(() => _error = wv('page.badUrl', [url]));
        return;
      }
      await _controller.loadRequest(uri);
    } else if (widget.html != null) {
      // 内联页：垫片写进 html 本身，网页第一个同步脚本就能用 antiSIT。
      final html = widget.bridge == null
          ? widget.html!
          : injectBridgeShim(widget.html!, kWebViewBridgeShim);
      await _controller.loadHtmlString(html);
    }
  }

  /// 每次页面加载完挂一次 scheme 兜底垫片：窗口 / 隐藏 iframe 触发的应用 scheme
  /// 不走主框架导航，导航守卫收不到，垫片把它们改成 `location.href` 再走一遍。
  /// 内联 html 拓展不挂——那是拓展自己的页面，跳外部应用要走 `ctx.app.openExternal`。
  Future<void> _injectSchemeShim() async {
    if (!_webLike) return;
    try {
      await _controller.runJavaScript(kWebViewSchemeShim);
    } catch (_) {
      // 页面拒绝执行脚本也不该影响浏览：最多少了窗口 / iframe 的兜底。
    }
  }

  /// 页面加载完成后注入垫片：网页里才有 `window.antiSIT`；跨站导航后不注入，
  /// 直接调通道的也会在 [_onBridgeCall] 被拒。
  Future<void> _injectBridge() async {
    if (widget.bridge == null) return;
    if (!_canUseBridge) return;
    try {
      await _controller.runJavaScript(kWebViewBridgeShim);
    } catch (_) {
      // 注入失败（页面拒绝执行脚本之类）不该把整页搞崩：网页仍可正常使用。
    }
  }

  /// 网页发来的一次调用：分发 → 把结果（或错误）回填给它那个 Promise。
  Future<void> _onBridgeCall(JavaScriptMessage message) async {
    final bridge = widget.bridge;
    if (bridge == null) return;
    Object? id;
    try {
      final req = jsonDecode(message.message);
      if (req is! Map) throw FormatException(wv('bridge.badCall'));
      id = req['id'];
      if (!_canUseBridge) {
        throw FormatException(wv('bridge.foreignPage'));
      }
      final result = await bridge.call('${req['method']}', req['args']);
      await _reply('__antiSITResolve', id, result);
    } catch (e) {
      // 分发出错（未知方法 / 参数不对）也要回给网页，否则它的 Promise 永远悬着。
      await _reply('__antiSITReject', id, '$e');
    }
  }

  Future<void> _reply(String fn, Object? id, Object? payload) async {
    try {
      await _controller.runJavaScript(
        'window.$fn(${jsonEncode(id)}, ${jsonEncode(payload)})',
      );
    } catch (_) {
      // 页面已经走了：没人接就没人接。
    }
  }

  /// 顶栏里的前后翻页按钮（悬浮玻璃圆钮，与其它页顶栏一致）。
  Widget _navButton(
    IconData icon,
    String tooltip,
    bool enabled,
    Future<void> Function() onPressed,
  ) => glassTopBarAction(
    IconButton(
      tooltip: tooltip,
      // 不可用时也保留按钮位置（只变灰）：顶栏宽度别跟着历史变化跳来跳去。
      onPressed: enabled ? () => onPressed() : null,
      icon: Icon(
        icon,
        size: 20,
        color: enabled ? SemColors.textSecondary : SemColors.textMuted,
      ),
      padding: EdgeInsets.zero,
    ),
    edge: 4,
  );

  @override
  Widget build(BuildContext context) {
    return PopScope<Object?>(
      // 网页自己的页面栈还在就先拦下返回（拓展叠的子页面要一层层退）；
      // 栈空就放行——系统直接关整页，不看浏览历史（见 _handleBack 的原因）。
      canPop: !_hasStackPage,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _handleBack();
      },
      child: ListenableBuilder(
        listenable: AppState.I,
        builder: (context, _) {
          // 先算顶栏留白：body 里的 MediaQuery 已扣掉状态栏。
          final topInset = glassTopInset(context);
          return Scaffold(
            extendBodyBehindAppBar: glassTopBarEnabled,
            appBar: glassAppBar(
              context,
              title: Text(
                widget.title.isEmpty ? wv('page.untitled') : widget.title,
                overflow: TextOverflow.ellipsis,
              ),
              actions: [
                // 站内前后翻页：与返回键分开。带浏览历史的状态按钮，禁用了就是灰的，
                // 「按了没反应」和「退不出去」在观感上是两件不同的事。
                _navButton(
                  Icons.arrow_back_rounded,
                  wv('page.back'),
                  _canGoBackHistory,
                  _goBackHistory,
                ),
                _navButton(
                  Icons.arrow_forward_rounded,
                  wv('page.forward'),
                  _canGoForwardHistory,
                  _goForwardHistory,
                ),
              ],
              // 加载进度条是顶栏的 bottom。
              bottom: _progress > 0 && _progress < 1
                  ? PreferredSize(
                      preferredSize: const Size.fromHeight(2),
                      child: LinearProgressIndicator(
                        value: _progress,
                        minHeight: 2,
                      ),
                    )
                  : null,
            ),
            // 平台视图不滚动：用 Padding 把网页从悬浮顶栏下面顶出来。
            body: GlassFadedBody(
              barHeight: topInset,
              child: Padding(
                padding: EdgeInsets.only(top: topInset),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_error != null)
                      Material(
                        color: SemColors.dangerSoft,
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Text(
                            _error!,
                            style: TextStyle(
                              fontSize: 12,
                              color: SemColors.danger,
                              height: 1.5,
                            ),
                          ),
                        ),
                      ),
                    Expanded(child: WebViewWidget(controller: _controller)),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
