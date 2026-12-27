import 'dart:convert';

import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_activities/plugin_activities.dart';
import 'package:plugin_electricity/plugin_electricity.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 回归：提醒偏好不再阻塞插件启动，但页面 / 检查使用前必须幂等读回，不能拿默认值评估。
void main() {
  test('二课与电费插件 init 不读提醒偏好；显式 ensureLoaded 后恢复真实阈值', () async {
    SharedPreferences.setMockInitialValues({
      'activities.watch_rule': jsonEncode({
        'enabled': true,
        'dl': ['思想成长'],
        'lb': <String>[],
      }),
      ElectricityWatchService.settingsKey: jsonEncode({
        'enabled': true,
        'lowBalanceYuan': 12.5,
        'warnDaysLeft': 4,
      }),
    });
    ActivityWatchService.I.rule = const ActivityWatchRule();
    ActivityWatchService.I.loaded = false;
    ElectricityWatchService.I.resetForTest();

    await const ActivitiesPlugin().init();
    await const ElectricityPlugin().init();
    expect(ActivityWatchService.I.loaded, isFalse);
    expect(ElectricityWatchService.I.isLoaded, isFalse);
    expect(ElectricityWatchService.I.enabled, isFalse, reason: '加载前只是默认值');

    final first = ActivityWatchService.I.ensureLoaded();
    final second = ActivityWatchService.I.ensureLoaded();
    expect(identical(first, second), isTrue, reason: '并发调用共用同一趟读取');
    await Future.wait([first, second]);
    await ElectricityWatchService.I.ensureLoaded();

    expect(ActivityWatchService.I.loaded, isTrue);
    expect(ActivityWatchService.I.enabled, isTrue);
    expect(ActivityWatchService.I.rule.dl, ['思想成长']);
    expect(ElectricityWatchService.I.isLoaded, isTrue);
    expect(ElectricityWatchService.I.enabled, isTrue);
    expect(ElectricityWatchService.I.settings.lowBalanceYuan, 12.5);
    expect(ElectricityWatchService.I.settings.warnDaysLeft, 4);
  });
}
