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

  /// 调度器默认节奏：冷启动 / 回前台都先让首帧、启动动画与输入先走完，
  /// 不把隐藏 WebView 的初始化塞进首屏黄金时间。
  @visibleForTesting
  Duration coldStartDelay = const Duration(seconds: 8);
  @visibleForTesting
  Duration foregroundDelay = const Duration(seconds: 3);
  @visibleForTesting
  Duration periodicDelay = const Duration(seconds: 1);

  /// 多条拓展逐个执行时，每条之间至少让出主线程一小段，避免同帧连续建 WebView。
  @visibleForTesting
  Duration betweenItems = const Duration(seconds: 1);

  /// 测试可替换运行体 / 等待实现，避免真的起 WebView 或真的等数秒。
  @visibleForTesting
  Future<void> Function()? debugRunOverride;
  @visibleForTesting
  Future<void> Function(Duration)? debugDelay;

  final Set<String> _open = <String>{};
  bool _started = false;
  bool _running = false;
  Timer? _periodic;
  Timer? _deferred;
  Timer? _retry;
  int _retryCount = 0;

  static const String _lastPrefix = 'plugin.ext.autoRefresh.last.';

  /// 正在可见页里打开的拓展 id：可见页开着时跳过自动刷新，避免两个 WebView 同时同步。
  void markOpen(String extId) => _open.add(extId);
  void markClosed(String extId) => _open.remove(extId);

  @visibleForTesting
  bool get isRunning => _running;

  @visibleForTesting
  Set<String> get openExtIds => Set<String>.unmodifiable(_open);

  /// 由 ExtPlugin.init 在首帧后调一次（幂等）。
  void start() {
    if (_started) return;
    _started = true;
    try {
      WidgetsBinding.instance.addObserver(this);
    } catch (_) {
      // 测试 / 没有 binding：不挂生命周期，仍可手动触发 runOnce。
    }
    _startPeriodic();
    // 冷启动不立即跑：等首屏稳定后（默认 8s）再让隐藏 WebView 工作。
    _scheduleRun(coldStartDelay);
  }

  Future<void> _wait(Duration d) => (debugDelay ?? Future<void>.delayed)(d);

  /// 延后一次执行；等待期间退后台会由 [_cancelDeferred] 撤销，回前台重新计时。
  void _scheduleRun(Duration delay) {
    _deferred?.cancel();
    _deferred = Timer(delay, () {
      _deferred = null;
      if (mountedLifecycle) unawaited(_run());
    });
  }

  void _cancelDeferred() {
    _deferred?.cancel();
    _deferred = null;
  }

  @visibleForTesting
  void debugResetScheduler() {
    _periodic?.cancel();
    _periodic = null;
    _deferred?.cancel();
    _deferred = null;
    _retry?.cancel();
    _retry = null;
    _retryCount = 0;
    _running = false;
    _started = false;
    debugRunOverride = null;
    debugDelay = null;
    coldStartDelay = const Duration(seconds: 8);
    foregroundDelay = const Duration(seconds: 3);
    periodicDelay = const Duration(seconds: 1);
    betweenItems = const Duration(seconds: 1);
    try {
      WidgetsBinding.instance.removeObserver(this);
    } catch (_) {}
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
      // 回前台也先让转场 / 输入走完，默认 3s 后再补这一轮。
      _scheduleRun(foregroundDelay);
    } else {
      _stopPeriodic();
      _cancelDeferred();
    }
  }

  void _startPeriodic() {
    _periodic?.cancel();
    _periodic = Timer.periodic(interval, (_) {
      // 到点也先让出当前帧与输入，不打断正在进行的滚动 / 手势。
      if (mountedLifecycle) _scheduleRun(periodicDelay);
    });
  }

  void _stopPeriodic() {
    _periodic?.cancel();
    _periodic = null;
  }

  Future<void> _run() async {
    if (_running) return;
    final override = debugRunOverride;
    if (override != null) {
      _running = true;
      try {
        await override();
      } catch (e) {
        debugPrint('[ext] 自动刷新调度失败：$e');
      } finally {
        _running = false;
      }
      return;
    }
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
      final eligible = <ExtensionItem>[];
      for (final item in ExtensionStore.I.items) {
        // 清单判定含异步读 ext.json，不阻塞 UI isolate 的帧。
        if (await isEligible(item, appVersion: appVersion)) eligible.add(item);
      }
      if (eligible.isEmpty) return;
      final sp = await SharedPreferences.getInstance();
      var ranAny = false;
      for (final item in eligible) {
        if (_open.contains(item.id)) continue;
        final now = DateTime.now().millisecondsSinceEpoch;
        final last = sp.getInt('$_lastPrefix${item.id}') ?? 0;
        if (!dueForRefresh(lastRunMs: last, nowMs: now)) continue;
        await sp.setInt('$_lastPrefix${item.id}', now);
        if (!context.mounted) break;
        // 多条之间留出空档：每条隐藏 WebView 的创建 / 加载 / 释放分帧进行。
        if (ranAny) await _wait(betweenItems);
        if (!mountedLifecycle || !context.mounted) break;
        await _runOne(item, context);
        ranAny = true;
      }
    } catch (e) {
      debugPrint('[ext] 自动刷新调度失败：$e');
    } finally {
      _running = false;
    }
  }

  static Future<bool> isEligible(
    ExtensionItem item, {
    String appVersion = '',
  }) async {
    if (!item.isCordis) return false;
    if (item.needsNewerApp(appVersion)) return false;
    if (!item.permissions.contains('background') ||
        !item.permissions.contains('notification')) {
      return false;
    }
    return manifestAutoRefresh(item);
  }

  /// 读拓展目录里的 ext.json，确认作者声明了 "autoRefresh": true。
  /// 异步读文件：不再在 UI isolate 同步碰磁盘（冷启动调度路径会调用它）。
  static Future<bool> manifestAutoRefresh(ExtensionItem item) async {
    final url = item.url.trim();
    if (url.isEmpty || url.startsWith('asset:') || url.startsWith('demo://')) {
      return false;
    }
    try {
      final manifest = File(
        '${File(url).parent.path}${Platform.pathSeparator}ext.json',
      );
      if (!await manifest.exists()) return false;
      final raw = jsonDecode(await manifest.readAsString());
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
