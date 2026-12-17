/// 电费历史折线图的按日序列：与网页端 `dailyMinSeries` 同一口径。
library;

import 'direct/direct_history.dart';
import 'json_num.dart';

/// 把原始电费记录整理成最近 [days] 个本地自然日的折线数据。
///
/// - 同一天取余额最低值；`recharge > 0` 的日期标记为充值日（充值行余额为空也照记）；
/// - 窗口终点 = 最后一条有效余额记录所在的本地自然日，起点 = 终点 -(days-1)；
/// - 某天没有记录时沿用前一天的值；窗口开头没有数据时用窗口内最早已知值兜底；
/// - 余额为空 / 非有限、时间无法解析的记录不参与曲线；窗口内有效自然日不足 2 天返回空
///   （交给图表显示「数据不足」）。
///
/// 返回按日期升序的 `[{time: 'yyyy-MM-dd', balance, recharge}]`，固定 [days] 个点。
List<Map<String, dynamic>> buildElectricitySeries(
  List<Map<String, dynamic>> records,
  int days,
) {
  final n = days.clamp(2, 365);
  final mins = <int, double>{};
  final dayDates = <int, DateTime>{};
  final rechargeDays = <int>{};
  for (final r in records) {
    final t = parseHistoryTime(r['time']);
    if (t == null) continue;
    final local = t.toLocal();
    final key = _dayKey(local);
    final recharge = asDouble(r['recharge']) ?? 0;
    if (recharge > 0) rechargeDays.add(key);
    final b = asDouble(r['balance']);
    if (b == null || !b.isFinite) continue;
    final prev = mins[key];
    if (prev == null || b < prev) mins[key] = b;
    dayDates[key] = DateTime(local.year, local.month, local.day);
  }
  if (mins.isEmpty) return const [];
  final lastKey = mins.keys.reduce((a, b) => a > b ? a : b);
  final end = dayDates[lastKey]!;
  final keys = <int>[];
  for (var i = n - 1; i >= 0; i--) {
    final d = DateTime(end.year, end.month, end.day - i);
    keys.add(_dayKey(d));
  }
  var validInWindow = 0;
  double? seed;
  for (final k in keys) {
    final v = mins[k];
    if (v != null) {
      validInWindow++;
      seed ??= v;
    }
  }
  if (validInWindow < 2 || seed == null) return const [];
  var prev = seed;
  final out = <Map<String, dynamic>>[];
  for (final k in keys) {
    final v = mins[k];
    if (v != null) prev = v;
    out.add({
      'time': _fmtDay(k),
      'balance': prev,
      'recharge': rechargeDays.contains(k),
    });
  }
  return out;
}

int _dayKey(DateTime d) => d.year * 10000 + d.month * 100 + d.day;

String _fmtDay(int key) {
  final y = key ~/ 10000;
  final m = (key ~/ 100) % 100;
  final d = key % 100;
  return '${y.toString().padLeft(4, '0')}-${m.toString().padLeft(2, '0')}-${d.toString().padLeft(2, '0')}';
}
