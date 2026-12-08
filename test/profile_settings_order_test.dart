import 'package:campus_core/campus_core.dart';
import 'package:campus_service/main.dart';
import 'package:campus_service/pages/profile_page.dart';
import 'package:campus_service/update_check.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_appearance/plugin_appearance.dart';
import 'package:plugin_feedback/plugin_feedback.dart';
import 'package:plugin_risk/plugin_risk.dart';
import 'package:plugin_theme_glass/plugin_theme_glass.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 「我的」设置卡：学籍信息卡已移除，条目固定顺序
/// 连接设置 → 外观 → 配置 → 插件管理 → 更新与迁移 → 风险提醒 → 提交反馈。
void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    UpdateChecker.I.reset();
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

  testWidgets('设置项固定顺序：连接设置 / 外观 / 配置 / 插件管理 / 更新与迁移 / 风险提醒 / 提交反馈', (
    tester,
  ) async {
    await pumpPage(tester);

    const order = ['连接设置', '外观', '配置', '插件管理', '更新与迁移', '风险提醒', '提交反馈'];
    for (final title in order) {
      expect(find.text(title), findsOneWidget, reason: '缺少设置项：$title');
    }
    for (var i = 0; i + 1 < order.length; i++) {
      expect(
        topOf(tester, order[i]),
        lessThan(topOf(tester, order[i + 1])),
        reason: '${order[i]} 应排在 ${order[i + 1]} 上方',
      );
    }
  });
}
