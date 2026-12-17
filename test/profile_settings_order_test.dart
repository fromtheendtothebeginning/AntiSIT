import 'package:campus_core/campus_core.dart';
import 'package:campus_service/main.dart';
import 'package:campus_service/pages/profile_page.dart';
import 'package:campus_service/update_check.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:plugin_appearance/plugin_appearance.dart';
import 'package:plugin_feedback/plugin_feedback.dart';
import 'package:plugin_risk/plugin_risk.dart';
import 'package:plugin_theme_glass/plugin_theme_glass.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 「我的」设置卡：学籍信息卡已移除，条目固定顺序
/// 连接设置 → 外观 → 配置 → 插件管理 → 风险提醒 → 关于AntiSIT。
void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    UpdateChecker.I.reset();
    PackageInfo.setMockInitialValues(
      appName: 'AntiSIT',
      packageName: 'top.anticraft.campus',
      version: '1.13.5',
      buildNumber: '92',
      buildSignature: '',
    );
    PluginRegistry.I = PluginRegistry(
      features: const [AppearancePlugin(), RiskPlugin(), FeedbackPlugin()],
      themes: const [GlassTheme()],
    );
    await AppState.I.load();
    AppState.I.mode = AppMode.server;
    AppState.I.token = 'test-token';
  });

  tearDown(() {
    AppState.I.token = null;
    PluginRegistry.I = PluginRegistry();
  });

  Future<void> pumpPage(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 3200);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(GlassPalette.light),
        home: const ProfilePage(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
  }

  double topOf(WidgetTester tester, String text) =>
      tester.getTopLeft(find.text(text)).dy;

  testWidgets('学籍信息卡已移除，服务状态也不在「我的」', (tester) async {
    await pumpPage(tester);
    expect(find.text('学籍信息'), findsNothing);
    expect(find.textContaining('自动获取'), findsNothing);
    expect(find.text('服务状态'), findsNothing, reason: '服务状态在连接设置里');
  });

  testWidgets('设置项固定顺序：连接设置 / 外观 / 配置 / 插件管理 / 风险提醒 / 关于AntiSIT', (
    tester,
  ) async {
    await pumpPage(tester);

    const order = ['连接设置', '外观', '配置', '插件管理', '风险提醒', '关于AntiSIT'];
    for (final title in order) {
      expect(find.text(title), findsOneWidget, reason: '缺少设置项：$title');
    }
    expect(find.text('提交反馈'), findsNothing, reason: '提交反馈移进了关于AntiSIT 二级页');
    expect(find.text('更新与迁移'), findsNothing, reason: '更新与迁移移进了关于AntiSIT 二级页');
    expect(
      find.textContaining('ICP备'),
      findsNothing,
      reason: '备案号移进了关于AntiSIT 二级页',
    );
    for (var i = 0; i + 1 < order.length; i++) {
      expect(
        topOf(tester, order[i]),
        lessThan(topOf(tester, order[i + 1])),
        reason: '${order[i]} 应排在 ${order[i + 1]} 上方',
      );
    }

    await tester.tap(find.text('关于AntiSIT'));
    await tester.pumpAndSettle();
    expect(find.text('关于AntiSIT'), findsOneWidget);
    expect(find.text('更新与迁移'), findsOneWidget);
    expect(find.text('提交反馈'), findsNothing);
    expect(find.text('提交 Issue'), findsOneWidget);
    expect(find.text('GPL-3.0 开源协议'), findsOneWidget);
  });
}
