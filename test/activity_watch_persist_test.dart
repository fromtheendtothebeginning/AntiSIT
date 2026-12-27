import 'dart:convert';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_activities/plugin_activities.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 回归：二课新活动提醒的开关是长期偏好，重开 App 后不能又显示成「未开启」。
///
/// 规则是长期偏好但不再阻塞启动：插件 init 只装资源，配置条目出现时按需读回；
/// 条目还必须订阅服务（否则从设置页返回时文案不刷新）。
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

  testWidgets('冷启动：init 不读偏好；配置条目出现前读回并显示已开启', (tester) async {
    await const ActivitiesPlugin().init();
    expect(ActivityWatchService.I.loaded, isFalse, reason: '启动初始化不再阻塞读偏好');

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
    // 加载完成前不应把默认值伪装成「未开启」。
    expect(find.text('按分类提醒新的第二课堂活动'), findsNothing);
    await tester.pumpAndSettle();

    expect(ActivityWatchService.I.enabled, isTrue, reason: '展示条目要读回开关');
    expect(
      ActivityWatchService.I.rule.dl,
      contains('思想成长'),
      reason: '分类也要一起恢复',
    );
    expect(find.text('已开启 · 选中分类出现新活动时弹通知'), findsOneWidget);

    // 开关变了条目要跟着重绘：配置页本身只听 AppState / 注册表，不会因为提醒服务变化重建。
    await ActivityWatchService.I.setEnabled(false);
    await tester.pump();
    expect(find.text('按分类提醒新的第二课堂活动'), findsOneWidget);
  });
}
