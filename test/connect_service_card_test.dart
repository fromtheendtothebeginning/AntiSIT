import 'package:campus_core/campus_core.dart';
import 'package:campus_service/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 服务状态从「我的」移到连接设置：登录后在顶部看到状态卡与断开入口。
void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    PluginRegistry.I = PluginRegistry();
    await AppState.I.load();
    AppState.I.mode = AppMode.server;
    AppState.I.token = 'test-token';
    AppState.I.statusInfo = {
      'configured': true,
      'session': {'connected': true},
      'cas_ready': true,
      'jwxt_ready': false,
      'has_pay_password': true,
      'has_dorm': false,
    };
  });

  tearDown(() {
    AppState.I.token = null;
    AppState.I.statusInfo = null;
  });

  Future<void> pumpConnect(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(GlassPalette.light),
        home: const ConnectPage(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
  }

  testWidgets('登录后顶部有服务状态卡：连通状态、就绪项与断开入口', (tester) async {
    await pumpConnect(tester);
    expect(find.text('服务状态'), findsOneWidget);
    expect(find.text('学工登录'), findsOneWidget);
    expect(find.text('教务登录'), findsOneWidget);
    expect(find.text('断开 VPN'), findsOneWidget);
    expect(find.byTooltip('刷新状态'), findsOneWidget);
  });

  testWidgets('点标题能收起 / 展开状态明细', (tester) async {
    await pumpConnect(tester);
    await tester.tap(find.text('服务状态'));
    await tester.pumpAndSettle();
    expect(find.text('学工登录'), findsNothing);
    await tester.tap(find.text('服务状态'));
    await tester.pumpAndSettle();
    expect(find.text('学工登录'), findsOneWidget);
  });
}
