import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:campus_core/campus_core.dart';

/// 系统分享收件 → 直达课表调整。原生已把内容复制到私有缓存；这里只分派、排队和清理。
///
/// 页面一次只开一个：识别／预览进行中再来的分享留在队列里，当前页返回后才交付，
/// 不覆盖用户正在编辑的选择。分派入口可注入，路由与原生协议可分别测试。
class ShareIntakeCoordinator {
  ShareIntakeCoordinator({
    MethodChannel? channel,
    Future<void> Function(BuildContext, TimetableIntake)? openAdjustment,
    void Function(String)? report,
  }) : _channel = channel ?? const MethodChannel(channelName),
       _open = openAdjustment ?? _defaultOpen,
       _report = report;

  static const channelName = 'antisit/share_intake';
  static final ShareIntakeCoordinator instance = ShareIntakeCoordinator();

  final MethodChannel _channel;
  final Future<void> Function(BuildContext, TimetableIntake) _open;
  final void Function(String)? _report;
  final List<Map<String, dynamic>> _incoming = [];
  final List<String> _earlyNotices = [];
  bool _started = false;
  bool _uiReady = false;
  bool _dispatching = false;

  static Future<void> _defaultOpen(
    BuildContext context,
    TimetableIntake input,
  ) async {
    final capability = PluginRegistry.I.capability<TimetableCapability>(
      PluginIds.timetable,
    );
    if (capability == null) {
      throw StateError('课表插件未启用，无法打开 AI调课');
    }
    await capability.openAdjustment(context, intake: input);
  }

  /// 在 runApp 前登记处理器，再告诉原生可以投递；尚未就绪的结果由原生排队。
  Future<void> start() async {
    if (_started) return;
    _started = true;
    _channel.setMethodCallHandler(_onNative);
    try {
      await _channel.invokeMethod<void>('markReady');
    } catch (_) {
      // 非 Android／测试环境没有原生端：保持安静，正常启动不受影响。
    }
  }

  Future<dynamic> _onNative(MethodCall call) async {
    if (call.method != 'onShare') return null;
    final args = call.arguments;
    if (args is! Map) {
      _notice('收到无法解析的分享内容');
      return null;
    }
    final map = Map<String, dynamic>.from(args);
    if (map['error'] is String) {
      _notice(errorText(map['error'] as String));
      return null;
    }
    _incoming.add(map);
    _drain();
    return null;
  }

  /// 启动完成、主导航已在树上后调用。冷启动先到的结果在这里才开始打开页面。
  void uiReady() {
    _uiReady = true;
    for (final message in _earlyNotices) {
      _notice(message);
    }
    _earlyNotices.clear();
    _drain();
  }

  void _drain() {
    if (!_uiReady || _dispatching) return;
    // Overlay 在 Navigator 之下；直接用 navigatorKey.currentContext 再 Navigator.of()
    // 会找不到祖先。取 Overlay 的 context，底层无论停在哪个页面都能压栈。
    final context =
        navKey.currentState?.overlay?.context ?? navKey.currentContext;
    if (context == null) return;
    while (_incoming.isNotEmpty) {
      final input = _parse(_incoming.removeAt(0));
      if (input == null) {
        _notice('分享的文件信息不完整，无法打开 AI调课');
        continue;
      }
      _dispatching = true;
      unawaited(
        _open(context, input)
            .catchError((Object e) {
              _notice(e is StateError ? e.message : '暂时无法打开 AI调课：$e');
            })
            .whenComplete(() {
              _cleanup(input.path);
              _dispatching = false;
              _drain();
            }),
      );
      return;
    }
  }

  TimetableIntake? _parse(Map<String, dynamic> raw) {
    final kind = switch (raw['kind']) {
      'image' => TimetableIntakeKind.image,
      'xlsx' => TimetableIntakeKind.spreadsheet,
      _ => null,
    };
    final path = raw['path'];
    final name = raw['name'];
    final mime = raw['mime'];
    if (kind == null || path is! String || name is! String || mime is! String) {
      return null;
    }
    if (path.isEmpty ||
        name.isEmpty ||
        mime.isEmpty ||
        !File(path).existsSync()) {
      return null;
    }
    return TimetableIntake(
      path: path,
      displayName: name,
      mime: mime,
      kind: kind,
    );
  }

  void _cleanup(String path) {
    try {
      final file = File(path);
      final dir = file.parent;
      if (file.existsSync()) file.deleteSync();
      // 只清自己建的 incoming 子目录，不碰缓存里的其他内容。
      if (dir.existsSync() &&
          dir.path.contains('shared_intake') &&
          (file.uri.pathSegments.lastOrNull ?? '').startsWith('incoming.')) {
        dir.deleteSync(recursive: true);
      }
    } catch (_) {
      // 下一轮冷启动原生还会清残留，不因清理失败打断页面返回。
    }
  }

  void _notice(String message) {
    if (!_uiReady) {
      _earlyNotices.add(message);
      return;
    }
    final report = _report;
    if (report != null) {
      report(message);
      return;
    }
    final messenger = navKey.currentContext
        ?.findAncestorStateOfType<ScaffoldMessengerState>();
    messenger?.showSnackBar(SnackBar(content: Text(message)));
  }

  static String errorText(String code) => switch (code) {
    'unsupported' => '这个文件不是可识别的校历图片或 Excel 课表，未打开',
    'multiple' => '一次只能分享一个文件，请选择一个校历图片或 Excel 课表',
    'too_large' => '文件超过大小限制（课表表格 10 MB、图片 20 MB），未打开',
    'empty' => '分享里没有文件，请重新选择',
    _ => '无法读取分享的文件，请重新分享或先保存到本机',
  };
}
