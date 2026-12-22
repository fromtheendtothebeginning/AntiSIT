import 'package:campus_core/campus_core.dart';
import 'package:campus_service/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 服务器模式的「校园卡与抢课凭据」卡：学号 / 统一身份认证密码 / 校园卡支付密码 / 寝室 / 姓名，填完保存落盘。
///
/// 服务器模式下校园码与电费由本机直连校付宝，这几项不再从服务器读，必须能在 App 里填。
void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    SecureStore.I = MemorySecureStore();
    await AppState.I.load();
    AppState.I
      ..mode = AppMode.server
      ..serverUrl = 'https://example.com'
      ..token =
          null // 不登录：连接设置页不去拉服务状态，测试不碰网络
      ..creds = CampusCreds();
  });

  Future<void> pumpConnect(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2600);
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

  /// 某张卡里某个标签对应的输入框。
  Finder fieldIn(Finder card, String label) => find.descendant(
    of: find.ancestor(of: find.text(label), matching: find.byType(GlassField)),
    matching: find.byType(TextFormField),
  );

  Finder campusCard() => find.ancestor(
    of: find.text('校园卡与抢课凭据'),
    matching: find.byType(ConnectCollapsibleCard),
  );

  testWidgets('服务器面板有校园卡与抢课凭据卡：含统一身份认证密码，没有年级', (tester) async {
    await pumpConnect(tester);

    expect(find.text('校园卡与抢课凭据'), findsOneWidget);
    final card = campusCard();
    expect(card, findsOneWidget);
    for (final label in ['学号', '统一身份认证密码', '校园卡支付密码', '楼号', '寝室号', '姓名']) {
      expect(
        find.descendant(of: card, matching: find.text(label)),
        findsOneWidget,
        reason: '服务器模式要填 $label（校付宝 / 电费 / 服务器代理抢课要用）',
      );
    }
    expect(
      find.descendant(of: card, matching: find.text('年级')),
      findsNothing,
      reason: '年级是直连模式的教务导入用',
    );
    expect(find.text('仅用于自建服务器代理'), findsOneWidget);
    expect(
      find.text('支付密码默认身份证后六位，带X将X变为10算作一位'),
      findsNothing,
      reason: '支付密码默认规则只在直连模式提示',
    );
  });

  testWidgets('直连模式在支付密码旁提示默认规则，代理提醒只在服务器模式显示', (tester) async {
    const serverHint = '仅用于自建服务器代理';
    const payHint = '支付密码默认身份证后六位，带X将X变为10算作一位';
    await pumpConnect(tester);

    expect(find.text(serverHint), findsOneWidget);
    expect(find.text(payHint), findsNothing);

    await tester.tap(find.text('直连模式'));
    await tester.pumpAndSettle();

    expect(find.text(serverHint), findsNothing);
    expect(find.text(payHint), findsOneWidget);
    final payGlass = find.ancestor(
      of: find.text(payHint),
      matching: find.byType(GlassField),
    );
    expect(
      find.descendant(of: payGlass, matching: find.text('校园卡支付密码')),
      findsOneWidget,
      reason: '说明要贴在校园卡支付密码字段上',
    );
    final payField = tester.widget<TextField>(
      find.descendant(of: payGlass, matching: find.byType(TextField)),
    );
    expect(payField.decoration?.helperMaxLines, 3);
  });

  testWidgets('填完点保存：校园与抢课凭据落盘，模式仍是服务器', (tester) async {
    await pumpConnect(tester);

    final card = campusCard();
    await tester.enterText(fieldIn(card, '学号'), '25110001');
    await tester.enterText(fieldIn(card, '统一身份认证密码'), 'unified-pw');
    await tester.enterText(fieldIn(card, '校园卡支付密码'), '888888');
    await tester.enterText(fieldIn(card, '楼号'), '24');
    await tester.enterText(fieldIn(card, '寝室号'), '1016');
    await tester.enterText(fieldIn(card, '姓名'), '张三');
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, '保存').last);
    await tester.pumpAndSettle();

    final creds = AppState.I.creds;
    expect(creds.studentId, '25110001');
    expect(creds.password, 'unified-pw');
    expect(creds.payPassword, '888888');
    expect(creds.dorm, '24号楼1016');
    expect(creds.realName, '张三');
    expect(AppState.I.mode, AppMode.server, reason: '保存服务器凭据不该把模式改成直连');
    expect(AppState.I.serverUrl, 'https://example.com');

    final stored =
        (SecureStore.I as MemorySecureStore).mem['direct_creds'] ?? '';
    expect(stored, contains('25110001'));
    expect(stored, contains('unified-pw'), reason: '统一身份认证密码只进加密存储');
    expect(stored, contains('888888'), reason: '支付密码只进加密存储');
    expect(stored, contains('24号楼1016'));
  });

  testWidgets('一边保存后切到另一边：输入框按最新凭据重灌，不会用旧值盖回去', (tester) async {
    await pumpConnect(tester);

    final card = campusCard();
    await tester.enterText(fieldIn(card, '学号'), '25110001');
    await tester.enterText(fieldIn(card, '统一身份认证密码'), 'unified-pw');
    await tester.enterText(fieldIn(card, '校园卡支付密码'), '888888');
    await tester.enterText(fieldIn(card, '姓名'), '张三');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '保存').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('直连模式'));
    await tester.pumpAndSettle();

    final directCard = find.ancestor(
      of: find.text('校园凭据'),
      matching: find.byType(ConnectCollapsibleCard),
    );
    final sid = tester.widget<TextFormField>(fieldIn(directCard, '学号'));
    expect(sid.controller?.text, '25110001');
    final pay = tester.widget<TextFormField>(fieldIn(directCard, '校园卡支付密码'));
    expect(pay.controller?.text, '888888');
    final pwd = tester.widget<TextFormField>(fieldIn(directCard, '统一身份认证密码'));
    expect(pwd.controller?.text, 'unified-pw');
  });
}
