import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

void main() {
  setUpExtensionEnv();

  testWidgets('net.campus 拒绝拓展自带 proxy，不能改走任意隧道', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: SizedBox())),
    );
    final bridge = ExtBridge(
      extId: 'e1',
      context: tester.element(find.byType(SizedBox)),
      store: ExtensionStore.I,
    );
    await expectLater(
      bridge.call('net.campus', {
        'url': 'http://10.1.2.3:8003/login',
        'proxy': 'http://127.0.0.1:1',
      }),
      throwsA(
        isA<ArgumentError>().having(
          (e) => e.message.toString(),
          'message',
          contains('proxy'),
        ),
      ),
    );
  });

  testWidgets('net.campus 没有 proxy 参数时不报代理错误（后续校验照常）', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: SizedBox())),
    );
    final bridge = ExtBridge(
      extId: 'e1',
      context: tester.element(find.byType(SizedBox)),
      store: ExtensionStore.I,
    );
    await expectLater(
      bridge.call('net.campus', {
        'method': 'GET',
        'url': 'https://210.35.98.35:8003/login',
      }),
      throwsA(isA<ExtNetException>()), // 走到 URL 校验（只允许 http），不是代理拒绝
    );
  });
}
