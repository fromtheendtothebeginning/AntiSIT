import 'package:campus_core/campus_core.dart';
import 'package:campus_service/pages/profile_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 「我的」页的「学籍信息」卡可收起，默认展开；「服务状态」已移到连接设置。
void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    PluginRegistry.I = PluginRegistry();
    await AppState.I.load();
    // 只要求登录态：两张卡只在登录后出现，用服务器模式 token（不走演示数据，免得模拟定时器收尾还挂着）。
    AppState.I.mode = AppMode.server;
    AppState.I.token = 'test-token';
  });

  tearDown(() => AppState.I.token = null);

  Future<void> pumpPage(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: ProfilePage()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  /// 学籍信息的正文（没取到学籍时是那句「…后自动获取」的提示）。
  final infoBody = find.textContaining('自动获取');

  testWidgets('默认展开：学籍信息在；服务状态已经搬到连接设置', (tester) async {
    await pumpPage(tester);
    expect(find.text('学籍信息'), findsOneWidget);
    expect(infoBody, findsOneWidget);
    expect(find.text('服务状态'), findsNothing);
    expect(find.text('学工登录'), findsNothing, reason: '服务状态的明细跟卡片一起搬走了');
  });

  testWidgets('点标题收起，再点展开', (tester) async {
    await pumpPage(tester);
    await tester.tap(find.text('学籍信息'));
    await tester.pumpAndSettle();
    expect(find.text('学籍信息'), findsOneWidget, reason: '标题留着');
    expect(infoBody, findsNothing, reason: '正文收起来了');

    await tester.tap(find.text('学籍信息'));
    await tester.pumpAndSettle();
    expect(infoBody, findsOneWidget);
  });

  testWidgets('收起学籍卡不影响设置卡', (tester) async {
    await pumpPage(tester);
    await tester.tap(find.text('学籍信息'));
    await tester.pumpAndSettle();
    expect(find.text('连接设置'), findsOneWidget);
    expect(find.text('配置'), findsOneWidget);
  });
}
