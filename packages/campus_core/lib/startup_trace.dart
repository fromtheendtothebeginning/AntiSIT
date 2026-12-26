import 'package:flutter/foundation.dart';

/// 启动耗时的轻量记录器：只为定位冷启动慢在哪里，不是统计上报。
///
/// 默认完全静默；排查时用 `--dart-define=STARTUP_TRACE=true` 构建，
/// 主页首帧后会在日志里打印一条按开始时间排序的分阶段汇总。
/// 记录只存在内存里，不写偏好、不发网络，也不改变任何业务流程。
class StartupTrace {
  StartupTrace._();

  /// 编译期开关：未开启时各标记方法直接返回。
  static const bool enabled = bool.fromEnvironment('STARTUP_TRACE');

  static final Stopwatch _clock = Stopwatch()..start();
  static final List<_TraceRecord> _records = <_TraceRecord>[];

  /// 记一个瞬时点（例如进入 `main`、主页首帧）。
  static void mark(String name) {
    if (!enabled) return;
    _records.add(_TraceRecord(name, _clock.elapsedMicroseconds, null));
  }

  /// 记一段异步工作的耗时；工作抛错也照样记，错误原样向外抛。
  static Future<T> spanAsync<T>(
    String name,
    Future<T> Function() action,
  ) async {
    if (!enabled) return action();
    final startedAt = _clock.elapsedMicroseconds;
    try {
      return await action();
    } finally {
      final endedAt = _clock.elapsedMicroseconds;
      _records.add(_TraceRecord(name, startedAt, endedAt - startedAt));
    }
  }

  /// 把到目前为止的记录按开始时间打印出来；重复调用会再打印一份。
  static void report(String label) {
    if (!enabled) return;
    final sorted = [..._records]
      ..sort((a, b) => a.startedUs.compareTo(b.startedUs));
    final totalMs = _clock.elapsedMicroseconds / 1000;
    debugPrint('[启动耗时] $label：距计时起点 ${totalMs.toStringAsFixed(1)}ms');
    for (final r in sorted) {
      final at = (r.startedUs / 1000).toStringAsFixed(1);
      if (r.durationUs == null) {
        debugPrint('[启动耗时]   @${at}ms  ${r.name}');
      } else {
        final ms = (r.durationUs! / 1000).toStringAsFixed(1);
        debugPrint('[启动耗时]   @${at}ms  ${ms}ms  ${r.name}');
      }
    }
  }

  /// 测试用：清空记录并重置时钟。
  @visibleForTesting
  static void resetForTest() {
    _records.clear();
    _clock
      ..reset()
      ..start();
  }

  /// 测试用：当前记录数（默认关闭时应始终为 0）。
  @visibleForTesting
  static int get recordCount => _records.length;
}

class _TraceRecord {
  const _TraceRecord(this.name, this.startedUs, this.durationUs);

  final String name;
  final int startedUs;
  final int? durationUs;
}
