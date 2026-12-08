import 'dart:convert';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_activities/plugin_activities.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 回归：二课新活动提醒的开关是长期偏好，重开 App 后不能又显示成「未开启」。
///
/// 以前规则只在 `ActivityWatchService.check()` 里读，冷启动后单例回到默认关；
/// 现在插件的启动初始化会先 `load()`，配置页条目还必须订阅服务（否则从设置页
/// 返回时文案不刷新）。
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'activities.watch_rule': jsonEncode({
        'enabled': true,
        'dl': ['思想成长'],
        'lb': <String>[],
      }),
    });
    // 单例不能换实例：手动回到「刚启动、还没读盘」的状态（与 activity_watch_test 同一套做法）。
    ActivityWatchService.I.rule = const ActivityWatchRule();
    ActivityWatchService.I.loaded = false;
    ActivityWatchService.I.lastError = null;
  });

  testWidgets('冷启动：插件 init 读回已保存的规则，配置条目显示已开启', (tester) async {
    await const ActivitiesPlugin().init();

    expect(ActivityWatchService.I.enabled, isTrue, reason: '启动初始化要读回开关');
    expect(
      ActivityWatchService.I.rule.dl,
      contains('思想成长'),
      reason: '分类也要一起恢复',
    );

    final registry = PluginRegistry(features: const [ActivitiesPlugin()]);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => Column(
              children: const ActivitiesPlugin().configTiles(ctx, registry),
            ),
          ),
        ),
      ),
    );

    expect(find.text('已开启 · 选中分类出现新活动时弹通知'), findsOneWidget);

    // 开关变了条目要跟着重绘：配置页本身只听 AppState / 注册表，不会因为提醒服务变化重建。
    await ActivityWatchService.I.setEnabled(false);
    await tester.pump();
    expect(find.text('按分类提醒新的第二课堂活动'), findsOneWidget);
  });
}
