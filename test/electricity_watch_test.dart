import 'dart:convert';

import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final svc = ElectricityWatchService.I;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    svc.resetForTest();
    AppState.I.demo = false;
  });

  tearDown(() {
    AppState.I.demo = false;
  });

  Future<void> configure({
    double low = 10,
    double days = 5,
    bool enabled = true,
  }) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(
      ElectricityWatchService.settingsKey,
      jsonEncode({
        'enabled': enabled,
        'lowBalanceYuan': low,
        'warnDaysLeft': days,
      }),
    );
    svc.resetForTest();
    await svc.load();
  }

  Map<String, dynamic> data(double balance) => {
    'balance': balance,
    'dorm': '24号楼1016',
  };

  test('余额跌破阈值只提醒一次；回升到阈值上后再次跌破会再提醒', () async {
    await configure();
    var sent = 0;
    Future<bool> deliver(String title, String body) async {
      sent++;
      expect(title, '宿舍电费提醒');
      expect(body, contains('余额'));
      expect(body, contains('10'));
      return true;
    }

    final first = await svc.evaluate(
      data: data(5),
      history: const [],
      deliver: deliver,
    );
    expect(first.balanceLow, isTrue);
    expect(first.shouldNotify, isTrue);
    expect(first.notified, isTrue);

    final stillLow = await svc.evaluate(
      data: data(4),
      history: const [],
      deliver: deliver,
    );
    expect(stillLow.shouldNotify, isFalse);
    expect(stillLow.notified, isFalse);
    expect(sent, 1);

    await svc.evaluate(data: data(20), history: const [], deliver: deliver);
    final again = await svc.evaluate(
      data: data(5),
      history: const [],
      deliver: deliver,
    );
    expect(again.shouldNotify, isTrue);
    expect(sent, 2);
  });

  test('余额不低但预计可用不足阈值时也会提醒', () async {
    await configure(low: 1, days: 5);
    final now = DateTime(2026, 3, 10, 12);
    final history = [
      {'balance': 13.0, 'time': '2026-03-08 12:00:00'},
      {'balance': 8.0, 'time': '2026-03-10 12:00:00'},
    ];
    final r = await svc.evaluate(
      data: data(8),
      history: history,
      now: now,
      deliver: (_, _) async => true,
    );
    expect(r.balanceLow, isFalse);
    expect(r.daysLow, isTrue);
    expect(r.forecast, isNotNull);
    expect(r.shouldNotify, isTrue);
    expect(r.notified, isTrue);
  });

  test('发送失败不置位，下次继续尝试；成功后清除错误', () async {
    await configure();
    var attempts = 0;
    Future<bool> fail(String title, String body) async {
      attempts++;
      return false;
    }

    final first = await svc.evaluate(
      data: data(5),
      history: const [],
      deliver: fail,
    );
    expect(first.notified, isFalse);
    expect(svc.lastError, '通知发送失败');

    final second = await svc.evaluate(
      data: data(5),
      history: const [],
      deliver: fail,
    );
    expect(second.shouldNotify, isTrue);
    expect(attempts, 2);

    final third = await svc.evaluate(
      data: data(5),
      history: const [],
      deliver: (_, _) async => true,
    );
    expect(third.notified, isTrue);
    expect(svc.lastError, isNull);
  });

  test('改阈值或换寝室会重新武装', () async {
    await configure();
    var sent = 0;
    Future<bool> deliver(String title, String body) async {
      sent++;
      return true;
    }

    await svc.evaluate(data: data(5), history: const [], deliver: deliver);
    expect(sent, 1);

    expect(
      await svc.updateThresholds(lowBalanceYuan: 8, warnDaysLeft: 5),
      isTrue,
    );
    await svc.evaluate(data: data(5), history: const [], deliver: deliver);
    expect(sent, 2);

    await svc.evaluate(
      data: {...data(5), 'dorm': '25号楼202'},
      history: const [],
      deliver: deliver,
    );
    expect(sent, 3);
  });

  test('阈值校验：NaN / Infinity / 越界 / 小数天数都拒绝并保持原值', () async {
    await configure();
    expect(
      await svc.updateThresholds(lowBalanceYuan: double.nan, warnDaysLeft: 5),
      isFalse,
    );
    expect(
      await svc.updateThresholds(
        lowBalanceYuan: double.infinity,
        warnDaysLeft: 5,
      ),
      isFalse,
    );
    expect(
      await svc.updateThresholds(lowBalanceYuan: 0, warnDaysLeft: 5),
      isFalse,
    );
    expect(
      await svc.updateThresholds(lowBalanceYuan: 1001, warnDaysLeft: 5),
      isFalse,
    );
    expect(
      await svc.updateThresholds(lowBalanceYuan: 10, warnDaysLeft: 1.5),
      isFalse,
    );
    expect(
      await svc.updateThresholds(lowBalanceYuan: 12.5, warnDaysLeft: 7),
      isTrue,
    );
    expect(svc.settings.lowBalanceYuan, 12.5);
    expect(svc.settings.warnDaysLeft, 7);

    svc.resetForTest();
    await svc.load();
    expect(svc.settings.lowBalanceYuan, 12.5);
    expect(svc.settings.warnDaysLeft, 7);
  });

  test('预测未知不清除已提醒标记；明确预测高于阈值后才重置', () async {
    await configure(low: 1, days: 5);
    final now = DateTime(2026, 3, 10, 12);
    final lowHistory = [
      {'balance': 13.0, 'time': '2026-03-08 12:00:00'},
      {'balance': 8.0, 'time': '2026-03-10 12:00:00'},
    ];
    var sent = 0;
    Future<bool> deliver(String title, String body) async {
      sent++;
      return true;
    }

    await svc.evaluate(
      data: data(8),
      history: lowHistory,
      now: now,
      deliver: deliver,
    );
    expect(sent, 1);

    // 历史暂时为空 → 天数条件未知，不应重置标记
    await svc.evaluate(
      data: data(8),
      history: const [],
      now: now,
      deliver: deliver,
    );
    await svc.evaluate(
      data: data(8),
      history: lowHistory,
      now: now,
      deliver: deliver,
    );
    expect(sent, 1);

    // 明确预测可用时间充足（余额 8、2 天只降 1 元 → 约 16 天）→ 清除标记
    final healthy = [
      {'balance': 9.0, 'time': '2026-03-08 12:00:00'},
      {'balance': 8.0, 'time': '2026-03-10 12:00:00'},
    ];
    await svc.evaluate(
      data: data(8),
      history: healthy,
      now: now,
      deliver: deliver,
    );
    await svc.evaluate(
      data: data(8),
      history: lowHistory,
      now: now,
      deliver: deliver,
    );
    expect(sent, 2);
  });

  test('未开启、演示模式或插件停用时 checkNow 直接跳过，不联网', () async {
    await svc.load();
    expect((await svc.checkNow()).skipped, isTrue);

    await configure();
    AppState.I.demo = true;
    expect((await svc.checkNow()).skipped, isTrue);

    AppState.I.demo = false;
    final sp = await SharedPreferences.getInstance();
    await sp.setStringList('plugin_disabled', ['electricity']);
    expect((await svc.checkNow()).skipped, isTrue);
  });
}
