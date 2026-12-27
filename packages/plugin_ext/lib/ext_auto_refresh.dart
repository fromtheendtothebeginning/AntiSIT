/// 拓展的「无页面自动刷新」：不打开拓展页，也用隐藏 WebView 把拓展跑一遍。
///
/// 只给清单里 `"autoRefresh": true`、同时声明了 `background` 与 `notification`
/// 权限的 Cordis 拓展用：宿主在冷启动、回到前台以及前台常驻期间周期性执行一次，
/// 让拓展自己同步数据并用 ctx.notify.schedule 重排系统通知。
///
/// 隐藏页不显示任何界面、不弹授权框、不启动前台保活；单个拓展失败只记日志。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'package:campus_core/campus_core.dart';

import 'cordis_bundle.dart';
import 'ext_bridge.dart';
import 'extension_item.dart';
import 'extension_store.dart';

class ExtAutoRefresh with WidgetsBindingObserver {
  ExtAutoRefresh._();

  static final ExtAutoRefresh I = ExtAutoRefresh._();

  /// 前台常驻时的刷新间隔（退到后台停表，回前台立刻补一轮）。
  static const Duration interval = Duration(minutes: 30);

  /// 同一条拓展两次自动刷新的最小间隔（反复切前后台不刷请求）。
  static const Duration minGap = Duration(minutes: 10);

  /// 单条隐藏页的最长等待时间（同步 + 排通知）。
  static const Duration runTimeout = Duration(seconds: 30);

  final Set<String> _open = <String>{};

  /// 冷启动后先让首屏与导航稳定，再启动第一条隐藏 WebView。
  static const Duration startupDelay = Duration(seconds: 5);

  bool _started = false;
  bool _running = false;
  Timer? _startup;
  Timer? _periodic;
  Timer? _retry;
  int _retryCount = 0;

  static const String _lastPrefix = 'plugin.ext.autoRefresh.last.';

  /// 正在可见页里打开的拓展 id：可见页开着时跳过自动刷新，避免两个 WebView 同时同步。
  void markOpen(String extId) => _open.add(extId);
  void markClosed(String extId) => _open.remove(extId);

  @visibleForTesting
  bool get isRunning => _running;

  /// 自动调度真正尝试执行 `_run()` 的次数（测试延迟 / 取消 / 重计时用）。
  @visibleForTesting
  int runAttempts = 0;

  @visibleForTesting
  Set<String> get openExtIds => Set<String>.unmodifiable(_open);

  /// 由 ExtPlugin.init 调用一次（幂等）：只挂生命周期与计时器，不在首帧跑隐藏页。
  void start() {
    if (_started) return;
    _started = true;
    try {
      WidgetsBinding.instance.addObserver(this);
    } catch (_) {
      // 测试 / 没有 binding：不挂生命周期，仍可手动触发 runOnce。
    }
    _startPeriodic();
    if (mountedLifecycle) _scheduleStartupRun();
  }

  /// 首次自动执行（以及每次回前台）都重新计 [startupDelay]；退到后台即取消。
  void _scheduleStartupRun() {
    _startup?.cancel();
    _startup = Timer(startupDelay, () {
      _startup = null;
      if (mountedLifecycle) unawaited(_run());
    });
  }

  void _cancelStartupRun() {
    _startup?.cancel();
    _startup = null;
    _retry?.cancel();
    _retry = null;
    _retryCount = 0;
  }

  bool get mountedLifecycle {
    try {
      final state = WidgetsBinding.instance.lifecycleState;
      return state == null || state == AppLifecycleState.resumed;
    } catch (_) {
      return true;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _startPeriodic();
      _scheduleStartupRun();
    } else {
      _stopPeriodic();
      _cancelStartupRun();
    }
  }

  void _startPeriodic() {
    _periodic?.cancel();
    _periodic = Timer.periodic(interval, (_) {
      if (mountedLifecycle) unawaited(_run());
    });
  }

  void _stopPeriodic() {
    _periodic?.cancel();
    _periodic = null;
  }

  @visibleForTesting
  void debugResetForTest() {
    _startup?.cancel();
    _startup = null;
    _periodic?.cancel();
    _periodic = null;
    _retry?.cancel();
    _retry = null;
    _retryCount = 0;
    _running = false;
    _started = false;
    runAttempts = 0;
    try {
      WidgetsBinding.instance.removeObserver(this);
    } catch (_) {}
  }

  Future<void> _run() async {
    runAttempts++;
    if (_running) return;
    if (AppState.I.demo) return;
    if (defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS) {
      return;
    }
    final context = _navContext();
    if (context == null || !context.mounted) {
      // 启动早期首帧已过但 MaterialApp 还没挂好：有限重试几次。
      if (_retryCount < 10) {
        _retryCount++;
        _retry?.cancel();
        _retry = Timer(const Duration(seconds: 1), () {
          if (mountedLifecycle) unawaited(_run());
        });
      }
      return;
    }
    _retryCount = 0;
    _running = true;
    try {
      if (!ExtensionStore.I.loaded) await ExtensionStore.I.load();
      final appVersion = await ExtensionItem.appVersionLoader();
      final eligible = [
        for (final item in ExtensionStore.I.items)
          if (isEligible(item, appVersion: appVersion)) item,
      ];
      if (eligible.isEmpty) return;
      final sp = await SharedPreferences.getInstance();
      for (final item in eligible) {
        if (_open.contains(item.id)) continue;
        final now = DateTime.now().millisecondsSinceEpoch;
        final last = sp.getInt('$_lastPrefix${item.id}') ?? 0;
        if (!dueForRefresh(lastRunMs: last, nowMs: now)) continue;
        await sp.setInt('$_lastPrefix${item.id}', now);
        if (!context.mounted) break;
        await _runOne(item, context);
      }
    } catch (e) {
      debugPrint('[ext] 自动刷新调度失败：$e');
    } finally {
      _running = false;
    }
  }

  static bool isEligible(ExtensionItem item, {String appVersion = ''}) {
    if (!item.isCordis) return false;
    if (item.needsNewerApp(appVersion)) return false;
    if (!item.permissions.contains('background') ||
        !item.permissions.contains('notification')) {
      return false;
    }
    return manifestAutoRefresh(item);
  }

  /// 读拓展目录里的 ext.json，确认作者声明了 "autoRefresh": true。
  static bool manifestAutoRefresh(ExtensionItem item) {
    final url = item.url.trim();
    if (url.isEmpty || url.startsWith('asset:') || url.startsWith('demo://')) {
      return false;
    }
    try {
      final manifest = File(
        '${File(url).parent.path}${Platform.pathSeparator}ext.json',
      );
      if (!manifest.existsSync()) return false;
      final raw = jsonDecode(manifest.readAsStringSync());
      return raw is Map && raw['autoRefresh'] == true;
    } catch (_) {
      return false;
    }
  }

  @visibleForTesting
  static bool dueForRefresh({
    required int lastRunMs,
    required int nowMs,
    Duration gap = minGap,
  }) => nowMs - lastRunMs >= gap.inMilliseconds;

  BuildContext? _navContext() {
    try {
      return navKey.currentContext;
    } catch (_) {
      return null;
    }
  }

  OverlayState? _navOverlay() {
    try {
      return navKey.currentState?.overlay;
    } catch (_) {
      return null;
    }
  }

  Future<void> _runOne(ExtensionItem item, BuildContext context) async {
    final bridge = ExtBridge(
      extId: item.id,
      context: context,
      item: item,
      headless: true,
    );
    WebViewController? controller;
    OverlayEntry? entry;
    try {
      final overlay = _navOverlay();
      if (overlay == null) throw StateError('主壳 Overlay 还没准备好');
      final appVersion = await ExtensionItem.appVersionLoader();
      final page = await CordisBundleLoader.load(
        item,
        appVersion: appVersion,
        headless: true,
      );
      final web = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted);
      controller = web;
      await web.addJavaScriptChannel(
        'antiSITBridge',
        onMessageReceived: (message) => _onBridgeMessage(bridge, web, message),
      );
      final c = web;
      entry = OverlayEntry(
        builder: (_) => Positioned(
          left: 0,
          top: 0,
          width: 1,
          height: 1,
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: Opacity(opacity: 0, child: WebViewWidget(controller: c)),
            ),
          ),
        ),
      );
      overlay.insert(entry);
      await web.loadHtmlString(_injectShim(page.html, kWebViewBridgeShim));
      await bridge.ready.timeout(runTimeout);
    } catch (e) {
      debugPrint('[ext] 后台刷新 ${item.id} 失败：$e');
    } finally {
      try {
        entry?.remove();
      } catch (_) {}
      try {
        await controller?.runJavaScript(
          'window.__antisitCtx && window.__antisitCtx.fiber && '
          'window.__antisitCtx.fiber.dispose && '
          'window.__antisitCtx.fiber.dispose()',
        );
      } catch (_) {}
    }
  }

  Future<void> _onBridgeMessage(
    ExtBridge bridge,
    WebViewController controller,
    JavaScriptMessage message,
  ) async {
    Object? id;
    try {
      final req = jsonDecode(message.message);
      if (req is! Map) throw const FormatException('bad bridge call');
      id = req['id'];
      final result = await bridge.call('${req['method']}', req['args']);
      await controller.runJavaScript(
        'window.__antiSITResolve && window.__antiSITResolve('
        '${jsonEncode(id)}, ${jsonEncode(result)})',
      );
    } catch (e) {
      try {
        await controller.runJavaScript(
          'window.__antiSITReject && window.__antiSITReject('
          '${jsonEncode(id)}, ${jsonEncode('$e')})',
        );
      } catch (_) {}
    }
  }

  static String _injectShim(String html, String shim) {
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
}
