import 'package:campus_core/campus_core.dart';
import 'package:campus_service/pages/about_page.dart';
import 'package:campus_service/pages/gpl_license_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:plugin_feedback/plugin_feedback.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 「我的 → 关于AntiSIT」：更新与迁移、备案号、GPL 协议二级页与 feedback 插件条目。
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PluginRegistry.I = PluginRegistry();
    PackageInfo.setMockInitialValues(
      appName: 'AntiSIT',
      packageName: 'top.anticraft.campus',
      version: '1.13.5',
      buildNumber: '92',
      buildSignature: '',
    );
  });

  tearDown(() {
    PluginRegistry.I = PluginRegistry();
  });

  Future<void> pumpAbout(WidgetTester tester, {String? beian}) async {
    tester.view.physicalSize = const Size(1080, 3200);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: AboutPage(beian: beian)));
    await tester.pumpAndSettle();
  }

  testWidgets('备案号配置了就显示，未配置则整条隐藏', (tester) async {
    await pumpAbout(tester, beian: '豫ICP备2026032132号-2A');
    expect(find.text('备案号'), findsOneWidget);
    expect(find.text('豫ICP备2026032132号-2A'), findsOneWidget);
    expect(find.text('GPL-3.0 开源协议'), findsOneWidget);
    expect(find.text('更新与迁移'), findsOneWidget);

    await pumpAbout(tester, beian: '');
    expect(find.text('备案号'), findsNothing);
    expect(find.textContaining('ICP备'), findsNothing);
    expect(find.text('GPL-3.0 开源协议'), findsOneWidget);
  });

  testWidgets('点击 GPL 协议进入二级页，离线显示协议原文', (tester) async {
    await pumpAbout(tester, beian: '');
    await tester.tap(find.text('GPL-3.0 开源协议'));
    await tester.pumpAndSettle();

    expect(find.byType(GplLicensePage), findsOneWidget);
    final body = tester.widget<SelectableText>(find.byType(SelectableText));
    expect(body.data, contains('GNU GENERAL PUBLIC LICENSE'));
    expect(body.data, contains('Version 3, 29 June 2007'));
  });

  testWidgets('feedback 插件的三种方式直接拆开显示在关于页，不再有「提交反馈」入口', (tester) async {
    PluginRegistry.I = PluginRegistry(features: const [FeedbackPlugin()]);
    await pumpAbout(tester, beian: '');
    expect(find.text('提交反馈'), findsNothing);
    expect(find.text('提交 Issue'), findsOneWidget);
    expect(find.text('提交 PR'), findsOneWidget);
    expect(find.text('Fork 成自己的项目'), findsOneWidget);
  });
}
