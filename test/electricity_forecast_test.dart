import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';

String _t(DateTime t) =>
    '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')} '
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';

void main() {
  final now = DateTime(2026, 3, 10, 12);

  test('真实接口形态：只有 balance（remain 为 null）也能预测可用时间', () {
    final history = <Map<String, dynamic>>[
      for (var i = 7; i >= 0; i--)
        {
          'balance': 70.0 - (7 - i),
          'remain': null,
          'time': _t(now.subtract(Duration(days: i))),
          'recharge': 0,
        },
    ];
    final data = <String, dynamic>{
      'balance': 3.0,
      'remain': null,
      'dorm': '24号楼1016',
    };
    final f = forecastElectricity(
      data: data,
      history: history,
      now: now,
      windowDays: 7,
      minForecastHours: 24,
    );
    expect(f, isNotNull);
    expect(f!.dailyCost, closeTo(1.0, 1e-9));
    expect(f.daysLeft, closeTo(3.0, 1e-9));
    expect(f.emptyAt, now.add(const Duration(days: 3)));
  });

  test('充值跳升与 recharge>0 的区间不计入消耗，避免低估日均', () {
    final history = <Map<String, dynamic>>[
      {
        'balance': 20.0,
        'time': _t(now.subtract(const Duration(days: 3))),
        'recharge': 0,
      },
      {
        'balance': 18.0,
        'time': _t(now.subtract(const Duration(days: 2))),
        'recharge': 0,
      },
      {
        'balance': 25.0,
        'time': _t(now.subtract(const Duration(days: 1))),
        'recharge': 20.0,
      },
      {'balance': 24.0, 'time': _t(now), 'recharge': 0},
    ];
    final f = forecastElectricity(
      data: {'balance': 6.0},
      history: history,
      now: now,
      windowDays: 7,
      minForecastHours: 24,
    );
    expect(f, isNotNull);
    expect(f!.dailyCost, closeTo(1.5, 1e-9));
    expect(f.daysLeft, closeTo(4.0, 1e-9));
  });

  test('历史不足、无有效消耗或只有充值上升时无法预测', () {
    expect(
      forecastElectricity(
        data: {'balance': 9.0},
        history: [
          {
            'balance': 10.0,
            'time': _t(now.subtract(const Duration(hours: 12))),
          },
        ],
        now: now,
        windowDays: 7,
        minForecastHours: 24,
      ),
      isNull,
    );
    expect(
      forecastElectricity(
        data: {'balance': 9.0},
        history: [
          {'balance': 10.0, 'time': _t(now.subtract(const Duration(days: 1)))},
          {'balance': 10.0, 'time': _t(now)},
        ],
        now: now,
        windowDays: 7,
        minForecastHours: 24,
      ),
      isNull,
    );
    expect(
      forecastElectricity(
        data: {'balance': 9.0},
        history: [
          {'balance': 10.0, 'time': _t(now.subtract(const Duration(days: 1)))},
          {'balance': 12.0, 'time': _t(now)},
        ],
        now: now,
        windowDays: 7,
        minForecastHours: 24,
      ),
      isNull,
    );
  });

  test('余额为 0 时耗尽时间为当前时刻；非有限余额返回 null', () {
    final f = forecastElectricity(
      data: {'balance': 0.0},
      history: const [],
      now: now,
    );
    expect(f, isNotNull);
    expect(f!.daysLeft, 0);
    expect(f.emptyAt, now);

    expect(
      forecastElectricity(
        data: {'balance': 'NaN'},
        history: const [],
        now: now,
      ),
      isNull,
    );
  });

  test('乱序记录按时间重排，窗口外旧记录只作基线', () {
    final history = <Map<String, dynamic>>[
      {'balance': 90.0, 'time': _t(now.subtract(const Duration(days: 2)))},
      {'balance': 100.0, 'time': _t(now.subtract(const Duration(days: 10)))},
      {'balance': 88.0, 'time': _t(now)},
    ];
    final f = forecastElectricity(
      data: {'balance': 10.0},
      history: history,
      now: now,
      windowDays: 7,
      minForecastHours: 24,
    );
    expect(f, isNotNull);
    // 基线 → 2 天前跨了 8 天、6 天在窗口内；再 2 天降 2 元。
    // 总消耗 = (10/8)*6 + (2/2)*2 = 9.5，观察 8 天？窗口内重叠 6+2=8 但窗口宽 7 天，
    // 第一段是 7 天前到 2 天前共 5 天，第二段 2 天，合计 7 天。
    expect(f!.observedDays, closeTo(7.0, 1e-9));
    expect(f.dailyCost, closeTo((10 / 8 * 5 + 2) / 7, 1e-9));
  });
}
