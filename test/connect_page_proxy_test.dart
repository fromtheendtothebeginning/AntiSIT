import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:campus_service/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 连接设置不再分「服务器 / 直连」两套页签：一套校园账号 + 学校信息 + 可选的代理服务器。
void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppState.I.load();
    AppState.I.creds = CampusCreds();
    AppState.I.proxy = null;
  });

  tearDown(() {
    AppState.I.creds = CampusCreds();
    AppState.I.proxy = null;
  });

  Future<void> pumpPage(WidgetTester tester) async {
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
  }

  Future<void> showProxyCard(WidgetTester tester) async {
    await tester.scrollUntilVisible(
      find.text('代理服务器（可选）'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
  }

  /// 代理卡里的输入框：按标签文字定位（GlassField 的标签画在框外）。
  Finder proxyField() => find
      .descendant(
        of: find
            .ancestor(of: find.text('代理地址'), matching: find.byType(Column))
            .first,
        matching: find.byType(TextFormField),
      )
      .first;

  testWidgets('只有一套账号表单：没有「服务器模式 / 直连模式」切换', (tester) async {
    await pumpPage(tester);
    expect(find.text('学号'), findsWidgets);
    expect(find.textContaining('统一身份认证密码'), findsWidgets);
    expect(find.text('服务器模式'), findsNothing, reason: '不再区分模式');
    expect(find.text('直连模式'), findsNothing);
  });

  testWidgets('最下面有可选的代理服务器卡，保存后立即生效', (tester) async {
    await pumpPage(tester);
    await showProxyCard(tester);
    expect(find.text('代理服务器（可选）'), findsOneWidget);
    expect(find.textContaining('socks5://host:1080'), findsWidgets);

    await tester.enterText(proxyField(), 'socks5://10.0.0.2:1080');
    await tester.tap(find.widgetWithText(FilledButton, '保存').last);
    await tester.pumpAndSettle();
    expect(AppState.I.proxy?.isSocks, isTrue);
    expect(AppState.I.proxy?.port, 1080);
  });

  testWidgets('代理地址格式不对：就地报错，不落盘', (tester) async {
    await pumpPage(tester);
    await showProxyCard(tester);
    await tester.enterText(proxyField(), '10.0.0.2');
    await tester.tap(find.widgetWithText(FilledButton, '保存').last);
    await tester.pumpAndSettle();
    expect(AppState.I.proxy, isNull);
    expect(find.textContaining('代理地址要带端口'), findsOneWidget);
  });

  testWidgets('已配置代理：卡里显示当前出口', (tester) async {
    AppState.I.proxy = CampusProxyConfig.parse('http://proxy.example.cn:8888');
    await pumpPage(tester);
    await showProxyCard(tester);
    expect(find.textContaining('proxy.example.cn:8888'), findsWidgets);
  });
}
