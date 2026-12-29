import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';

/// 启动关键路径的轻量计时：只在本进程内存里留标记，不读写磁盘，也不包含任何凭据。
///
/// release 默认关闭（由宿主 `main()` 按构建模式打开）；debug/profile 下可用
/// [printSummary] 打出一份从首个标记到各阶段的耗时表，同时发 Dart Timeline 事件。
class StartupTrace {
  StartupTrace._();

  /// 是否记录；关闭时 [mark]/[measure] 几乎零开销。
  static bool enabled = false;

  static final Stopwatch _clock = Stopwatch()..start();
  static final List<StartupTraceMark> _marks = <StartupTraceMark>[];
  static bool _summaryPrinted = false;

  /// 当前相对计时起点的毫秒数。
  static double get nowMs => _clock.elapsedMicroseconds / 1000;

  /// 记一个瞬时时间点；[detail] 放插件 id / 等待毫秒等非敏感诊断信息。
  static void mark(String name, {String detail = ''}) {
    if (!enabled) return;
    final ms = nowMs;
    _marks.add(StartupTraceMark(name, ms, detail));
    developer.Timeline.instantSync(
      'startup.$name',
      arguments: <String, Object?>{
        'ms': (ms * 1000).round() / 1000,
        if (detail.isNotEmpty) 'detail': detail,
      },
    );
  }

  /// 包一段异步工作的耗时，完成或失败都会记一条 `[name]`（毫秒放 detail）。
  static Future<T> measure<T>(String name, Future<T> Function() run) async {
    if (!enabled) return run();
    final sw = Stopwatch()..start();
    try {
      return await run();
    } finally {
      _recordDuration(name, sw.elapsedMicroseconds);
    }
  }

  static void record(
    String name,
    int elapsedMicroseconds, {
    String detail = '',
  }) {
    if (!enabled) return;
    final ms = elapsedMicroseconds / 1000;
    final value = detail.isEmpty ? '${_fmt(ms)}ms' : '$detail ${_fmt(ms)}ms';
    mark(name, detail: value);
  }

  static void _recordDuration(String name, int elapsedMicroseconds) {
    record('dur.$name', elapsedMicroseconds);
  }

  /// 取一份只读快照（测试/诊断用）。
  static List<StartupTraceMark> get marks => List.unmodifiable(_marks);

  /// 把当前已记下的时间线打到日志；同一进程只打一次，重复首帧不刷屏。
  static void printSummary() {
    if (!enabled || _summaryPrinted) return;
    _summaryPrinted = true;
    final out = StringBuffer('[启动计时] 相对首个计时起点（ms）');
    double? last;
    for (final m in _marks) {
      final delta = last == null ? m.ms : m.ms - last;
      last = m.ms;
      out.write(
        '\n  ${_fmt(m.ms).padLeft(9)}  +${_fmt(delta).padLeft(8)}  ${m.name}',
      );
      if (m.detail.isNotEmpty) out.write('  ${m.detail}');
    }
    debugPrint(out.toString());
  }

  static String _fmt(double ms) => ms.toStringAsFixed(1);

  /// 测试用：清空记录并重新起表。
  @visibleForTesting
  static void resetForTest({bool enabled = true}) {
    StartupTrace.enabled = enabled;
    _clock
      ..reset()
      ..start();
    _marks.clear();
    _summaryPrinted = false;
  }
}

/// 一条启动计时标记。
class StartupTraceMark {
  const StartupTraceMark(this.name, this.ms, this.detail);

  final String name;
  final double ms;
  final String detail;
}
