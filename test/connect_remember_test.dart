import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 「记住密码并自动重登」收进连接设置（服务器模式）后，开关照旧能改、能落盘。
void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppState.I.load();
  });

  testWidgets('服务器面板里有「记住密码并自动重登」，改一下立即落盘', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final server = TextEditingController(text: 'https://example.com');
    addTearDown(server.dispose);
    var remember = true;
    var changes = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: StatefulBuilder(
              builder: (ctx, setState) => ConnectServerSection(
                server: server,
                probing: false,
                probe: null,
                onProbe: () {},
                onSave: () async {},
                demo: false,
                loggedIn: false,
                username: null,
                serverUrl: '',
                remember: remember,
                onRememberChanged: (v) async {
                  changes++;
                  setState(() => remember = v);
                  await AppState.I.setRemember(v);
                },
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('记住密码并自动重登'), findsOneWidget);
    final tile = tester.widget<SwitchListTile>(
      find.widgetWithText(SwitchListTile, '记住密码并自动重登'),
    );
    expect(tile.value, isTrue);

    await tester.tap(find.text('记住密码并自动重登'));
    await tester.pumpAndSettle();

    expect(changes, 1);
    expect(AppState.I.remember, isFalse);
    final sp = await SharedPreferences.getInstance();
    expect(sp.getBool('remember'), isFalse, reason: '开关要持久化');
  });
}
