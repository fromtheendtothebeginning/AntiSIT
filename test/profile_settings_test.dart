import 'package:campus_core/campus_core.dart';
import 'package:campus_service/pages/profile_settings_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 「我的」设置卡：记住密码收进连接设置、课程表设置收进配置，这里不再占两行。
void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    PluginRegistry.I = PluginRegistry();
    await AppState.I.load();
    AppState.I.mode = AppMode.server;
  });

  testWidgets('「我的」不再有记住密码与课程表设置，连接设置 / 配置都在', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => profileSettingsCard(
              ctx,
              st: AppState.I,
              version: null,
              onOpenConnect: () {},
              onCheckUpdate: () {},
            ),
          ),
        ),
      ),
    );

    expect(find.text('连接设置'), findsOneWidget);
    expect(find.text('配置'), findsOneWidget);
    expect(find.text('记住密码并自动重登'), findsNothing, reason: '已移到连接设置');
    expect(find.text('课程表设置'), findsNothing, reason: '已移到配置');
  });
}
