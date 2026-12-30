import 'dart:async';
import 'dart:convert';

import 'package:campus_core/campus_core.dart';
import 'package:campus_service/background_tasks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final activity = ActivityWatchService.I;
  final electricity = ElectricityWatchService.I;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    activity.loaded = false;
    activity.rule = const ActivityWatchRule();
    electricity.resetForTest();
  });

  test('旧版残留任务在没有可执行提醒时跳过安全存储', () async {
    final store = SecureStore.I;
    addTearDown(() => SecureStore.I = store);
    await activity.setEnabled(true);
    await runReminderChecks();
    expect(SecureStore.I, same(store));
    expect(AppState.I.loaded, isFalse);
  });

  test('恢复电费开关，二课有分类时保留排期，最后一个提醒关闭后撤销', () async {
    SharedPreferences.setMockInitialValues({
      ElectricityWatchService.settingsKey: jsonEncode({'enabled': true}),
    });
    final changes = <bool>[];
    final schedule = ReminderSchedule((enabled) async => changes.add(enabled));
    addTearDown(schedule.dispose);
    await schedule.start();
    await activity.setRule(const ActivityWatchRule(enabled: true, dl: {'讲座'}));
    await electricity.disable();
    await activity.toggleDl('讲座');
    await schedule.settled;
    expect(changes, [true, false]);
  });

  test('冷启动撤销旧排期，快速切换时按顺序执行，空分类不注册', () async {
    final changes = <bool>[];
    final gate = Completer<void>();
    final schedule = ReminderSchedule((enabled) async {
      changes.add(enabled);
      if (enabled) await gate.future;
    });
    addTearDown(schedule.dispose);
    await schedule.start();
    await activity.setEnabled(true);
    await schedule.settled;
    expect(changes, [false]);
    await activity.toggleLb('实践');
    await activity.setEnabled(false);
    expect(changes, [false, true]);
    gate.complete();
    await schedule.settled;
    expect(changes, [false, true, false]);
  });
}
