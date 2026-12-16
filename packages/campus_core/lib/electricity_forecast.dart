import 'package:flutter/foundation.dart';

import 'direct/direct_history.dart';
import 'json_num.dart';

/// 电费可用时间预测结果（纯数据，便于单测）。
@immutable
class ElectricityForecast {
  const ElectricityForecast({
    required this.balance,
    required this.dailyCost,
    required this.daysLeft,
    required this.emptyAt,
    required this.observedDays,
  });

  /// 当前电费余额（元）。
  final double balance;

  /// 近窗口日均消耗（元/天）；余额已用完时为 0。
  final double dailyCost;

  /// 预计还能用多少天；余额 <= 0 时为 0。
  final double daysLeft;

  /// 预计用完时刻（本机时间）。
  final DateTime emptyAt;

  /// 参与计算的有效观察时长（天）。
  final double observedDays;
}

/// 根据余额与历史记录预测可用时间。
///
/// 只使用 [balance]：真实校付宝查询不返回度数（remain 恒为 null）。
/// 充值/余额上升的区间视为重置，不计入消耗；其余区间按与窗口重叠的时长折算。
/// 数据覆盖不足 [minForecastHours] 小时或没有有效消耗时返回 null。
ElectricityForecast? forecastElectricity({
  required Map<String, dynamic>? data,
  required List<Map<String, dynamic>> history,
  DateTime? now,
  int windowDays = 7,
  int minForecastHours = 24,
}) {
  final current = asDouble(data?['balance']);
  if (current == null || !current.isFinite) return null;
  final at = now ?? DateTime.now();
  final windowStart = at.subtract(Duration(days: windowDays));

  final points = <_BalancePoint>[];
  for (final r in history) {
    final t = parseHistoryTime(r['time']);
    final b = asDouble(r['balance']);
    if (t == null || b == null || !b.isFinite || t.isAfter(at)) continue;
    final recharge = asDouble(r['recharge']) ?? 0;
    points.add(_BalancePoint(t, b, recharge > 0));
  }
  if (points.isEmpty) {
    if (current <= 0) {
      return ElectricityForecast(
        balance: current,
        dailyCost: 0,
        daysLeft: 0,
        emptyAt: at,
        observedDays: 0,
      );
    }
    return null;
  }
  points.sort((a, b) => a.time.compareTo(b.time));

  // 同一时刻只留最后一条，避免重复记录制造 0 时长区间。
  final deduped = <_BalancePoint>[];
  for (final p in points) {
    if (deduped.isNotEmpty &&
        deduped.last.time.millisecondsSinceEpoch ==
            p.time.millisecondsSinceEpoch) {
      deduped[deduped.length - 1] = p;
    } else {
      deduped.add(p);
    }
  }

  // 窗口内记录，外加窗口前最近一条作为基线，避免第一段被截断。
  _BalancePoint? baseline;
  final inside = <_BalancePoint>[];
  for (final p in deduped) {
    if (p.time.isBefore(windowStart)) {
      baseline = p;
    } else {
      inside.add(p);
    }
  }
  final windowPoints = <_BalancePoint>[
    if (baseline != null) baseline,
    ...inside,
  ];

  var totalCost = 0.0;
  var observedDays = 0.0;
  for (var i = 1; i < windowPoints.length; i++) {
    final prev = windowPoints[i - 1];
    final cur = windowPoints[i];
    final gapDays = cur.time.difference(prev.time).inMilliseconds / 86400000;
    if (gapDays <= 0) continue;
    // 充值或余额变多：这一段是重置，不拿净变化当消耗。
    if (cur.recharge || cur.balance > prev.balance) continue;
    final overlapStart = prev.time.isBefore(windowStart)
        ? windowStart
        : prev.time;
    final overlapEnd = cur.time.isAfter(at) ? at : cur.time;
    final overlapDays =
        overlapEnd.difference(overlapStart).inMilliseconds / 86400000;
    if (overlapDays <= 0) continue;
    final drop = prev.balance - cur.balance;
    if (drop <= 0) {
      observedDays += overlapDays;
      continue;
    }
    totalCost += (drop / gapDays) * overlapDays;
    observedDays += overlapDays;
  }

  if (current <= 0) {
    return ElectricityForecast(
      balance: current,
      dailyCost: observedDays > 0 ? totalCost / observedDays : 0,
      daysLeft: 0,
      emptyAt: at,
      observedDays: observedDays,
    );
  }
  if (observedDays * 24 < minForecastHours || totalCost <= 0) return null;
  final dailyCost = totalCost / observedDays;
  final daysLeft = current / dailyCost;
  return ElectricityForecast(
    balance: current,
    dailyCost: dailyCost,
    daysLeft: daysLeft,
    emptyAt: at.add(Duration(milliseconds: (daysLeft * 86400000).round())),
    observedDays: observedDays,
  );
}

class _BalancePoint {
  const _BalancePoint(this.time, this.balance, this.recharge);

  final DateTime time;
  final double balance;
  final bool recharge;
}
