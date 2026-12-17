import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_electricity/plugin_electricity.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _rec(String time, Object? balance, {num recharge = 0}) => {
  'time': time,
  'balance': balance,
  'recharge': recharge,
};

String _two(int n) => n.toString().padLeft(2, '0');

String _ymd(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';

void main() {
  group('buildElectricitySeries', () {
    test('同一天多条取最低余额，充值日标记，缺日沿用前一天', () {
      final s = buildElectricitySeries([
        _rec('2026-12-01 08:00:00', 100),
        _rec('2026-12-01 20:00:00', 95),
        _rec('2026-12-02 22:00:00', 90, recharge: 50),
        _rec('2026-12-04 22:00:00', 80),
      ], 5);
      expect(s.map((e) => e['time']).toList(), [
        '2026-11-30',
        '2026-12-01',
        '2026-12-02',
        '2026-12-03',
        '2026-12-04',
      ]);
      expect(s.map((e) => e['balance']).toList(), [
        95.0,
        95.0,
        90.0,
        90.0,
        80.0,
      ]);
      expect(s.map((e) => e['recharge']).toList(), [
        false,
        false,
        true,
        false,
        false,
      ]);
    });

    test('截图同款：同日重复 + 缺失日压缩后还原成 30 个自然日', () {
      final base = DateTime(2026, 11, 17);
      final records = <Map<String, dynamic>>[];
      for (var i = 0; i < 30; i++) {
        // 12-05 ~ 12-08 四天没有记录。
        if (i >= 18 && i <= 21) continue;
        final d = base.add(Duration(days: i));
        records.add(_rec('${_ymd(d)} 22:00:00', 162 - 3 * i));
      }
      // 11-20 ~ 11-24 每天多一条更早、更高的同日查询。
      for (var i = 3; i <= 7; i++) {
        final d = base.add(Duration(days: i));
        records.add(_rec('${_ymd(d)} 08:00:00', 162 - 3 * i + 10));
      }
      // 充值行余额为空也要标记当天有充值。
      records.add(_rec('2026-11-28 22:00:00', null, recharge: 50));
      expect(records, hasLength(32));

      final s = buildElectricitySeries(records, 30);
      expect(s, hasLength(30));
      expect(s.first['time'], '2026-11-17');
      expect(s.last['time'], '2026-12-16');
      // 图表取 (n-1)~/2 = 14 作为中点标签，必须是真实日期而不是第 N 条记录的日期。
      expect(s[14]['time'], '2026-12-01');
      expect(s.first['balance'], 162.0);
      expect(s.last['balance'], 162.0 - 3 * 29);
      // 缺失的 12-05 ~ 12-08 沿用 12-04 的值。
      for (final d in [
        '2026-12-05',
        '2026-12-06',
        '2026-12-07',
        '2026-12-08',
      ]) {
        expect(s.firstWhere((e) => e['time'] == d)['balance'], 162.0 - 3 * 17);
      }
      expect(
        s.firstWhere((e) => e['time'] == '2026-12-09')['balance'],
        162.0 - 3 * 22,
      );
      expect(
        s.firstWhere((e) => e['time'] == '2026-11-28')['recharge'],
        isTrue,
      );
      expect(s.where((e) => e['recharge'] == true), hasLength(1));
    });

    test('窗口开头缺数据时用窗口内最早已知值兜底', () {
      final s = buildElectricitySeries([
        _rec('2026-11-17 22:00:00', 100),
        _rec('2026-11-20 22:00:00', 90),
      ], 7);
      expect(s.map((e) => e['time']).toList(), [
        '2026-11-14',
        '2026-11-15',
        '2026-11-16',
        '2026-11-17',
        '2026-11-18',
        '2026-11-19',
        '2026-11-20',
      ]);
      expect(s.map((e) => e['balance']).toList(), [
        100.0,
        100.0,
        100.0,
        100.0,
        100.0,
        100.0,
        90.0,
      ]);
    });

    test('空余额 / NaN / 无穷 / 非法时间忽略，不会变成 0 元，乱序可处理', () {
      final s = buildElectricitySeries([
        _rec('not-a-time', 10),
        _rec('2026-12-03 22:00:00', 50),
        _rec('2026-12-02 22:00:00', null),
        _rec('2026-12-02 21:00:00', double.nan),
        _rec('2026-12-02 20:00:00', double.infinity),
        _rec('2026-12-02 12:00:00', null, recharge: 30),
        _rec('2026-12-01 22:00:00', 60),
      ], 3);
      expect(s.map((e) => e['time']).toList(), [
        '2026-12-01',
        '2026-12-02',
        '2026-12-03',
      ]);
      expect(s.map((e) => e['balance']).toList(), [60.0, 60.0, 50.0]);
      expect(s.map((e) => e['recharge']).toList(), [false, true, false]);
    });

    test('窗口内有效自然日不足 2 天返回空（同日多条也算一天）', () {
      expect(
        buildElectricitySeries([
          _rec('2026-12-01 08:00:00', 100),
          _rec('2026-12-01 20:00:00', 90),
        ], 30),
        isEmpty,
      );
      // 另一条有效记录在 7 天窗口之外，窗口里仍只有一天。
      expect(
        buildElectricitySeries([
          _rec('2026-11-20 22:00:00', 50),
          _rec('2026-12-01 22:00:00', 100),
        ], 7),
        isEmpty,
      );
    });

    test('跨月跨年按本地自然日连续补齐', () {
      final s = buildElectricitySeries([
        _rec('2026-12-31 10:00:00', 100),
        _rec('2027-01-02 10:00:00', 80),
      ], 4);
      expect(s.map((e) => e['time']).toList(), [
        '2026-12-30',
        '2026-12-31',
        '2027-01-01',
        '2027-01-02',
      ]);
      expect(s.map((e) => e['balance']).toList(), [100.0, 100.0, 100.0, 80.0]);
    });
  });

  testWidgets('BalanceChart 忽略空余额记录，不足两天才提示数据不足', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: BalanceChart(
            records: [
              {'time': '2026-12-01', 'balance': null, 'recharge': 0},
              {'time': '2026-12-02', 'balance': 10.0, 'recharge': 0},
            ],
          ),
        ),
      ),
    );
    expect(find.text('数据不足，需至少两天的记录'), findsOneWidget);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: BalanceChart(
            records: [
              {'time': '2026-12-01', 'balance': 10.0, 'recharge': 0},
              {'time': '2026-12-02', 'balance': null, 'recharge': 0},
              {'time': '2026-12-03', 'balance': 8.0, 'recharge': true},
            ],
          ),
        ),
      ),
    );
    expect(find.text('数据不足，需至少两天的记录'), findsNothing);
    expect(find.byType(CustomPaint), findsWidgets);
  });

  testWidgets('电费页 7/30/90 切换只在本地重算，不进入加载态', (tester) async {
    SharedPreferences.setMockInitialValues({});
    ElectricityWatchService.I.resetForTest();
    AppState.I.demo = true;
    AppState.I.autoRefreshTools = true;
    DemoData.eleBalance = 23.45;
    addTearDown(() {
      ElectricityWatchService.I.resetForTest();
      AppState.I.demo = false;
      AppState.I.autoRefreshTools = true;
    });

    await tester.pumpWidget(const MaterialApp(home: ElectricityPage()));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('数据不足，需至少两天的记录'), findsNothing);

    await tester.tap(find.text('7天'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('7天'), findsOneWidget);
    expect(find.text('数据不足，需至少两天的记录'), findsNothing);

    await tester.tap(find.text('30天'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('数据不足，需至少两天的记录'), findsNothing);
  });
}
