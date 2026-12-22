import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

void main() {
  setUpExtensionEnv();
  const channel = MethodChannel('antisit/cookies');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  Future<ExtBridge> pumpBridge(WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: SizedBox())),
    );
    return ExtBridge(
      extId: 'e1',
      context: tester.element(find.byType(SizedBox)),
      store: ExtensionStore.I,
    );
  }

  testWidgets('逐域授权：拒绝第二个域时只清第一个域，不调用全局清理', (tester) async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return <Object?, Object?>{
        'ok': true,
        'scoped': true,
        'needsFullClear': false,
      };
    });
    final bridge = await pumpBridge(tester);
    final future = bridge.call('login.clear', {
      'cookieUrls': [
        'https://a.example.com/login',
        'https://b.example.com/login',
      ],
    });
    await tester.pumpAndSettle();
    expect(find.textContaining('a.example.com'), findsWidgets);
    await tester.tap(find.text('允许'));
    await tester.pumpAndSettle();
    expect(find.textContaining('b.example.com'), findsWidgets);
    await tester.tap(find.text('拒绝'));
    await tester.pumpAndSettle();

    final result = await future as Map;
    expect(result['ok'], isFalse);
    expect(result['scoped'], isTrue);
    expect(result['skipped'], ['b.example.com']);
    expect(calls.map((c) => c.method), ['remove']);
    final urls = (calls.single.arguments as Map)['urls'] as List;
    expect(urls, ['https://a.example.com/login']);
    expect(
      (await ExtConsentService.I.grants('e1'))['login.clear:a.example.com'],
      isTrue,
    );
    expect(
      (await ExtConsentService.I.grants('e1'))['login.clear:b.example.com'],
      isFalse,
    );
  });

  testWidgets('全部拒绝：抛错且不调用原生清理', (tester) async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return <Object?, Object?>{'ok': true, 'scoped': true};
    });
    final bridge = await pumpBridge(tester);
    final rejected = expectLater(
      bridge.call('login.clear', {
        'cookieUrls': ['https://a.example.com/login'],
      }),
      throwsArgumentError,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('拒绝'));
    await tester.pumpAndSettle();
    await rejected;
    expect(calls, isEmpty);
  });

  testWidgets('按域清不干净：不自动全局清，用户拒绝只返回部分结果', (tester) async {
    await ExtConsentService.I.allow('e1', 'login.clear:a.example.com');
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'remove') {
        return <Object?, Object?>{
          'ok': false,
          'scoped': true,
          'needsFullClear': true,
        };
      }
      return <Object?, Object?>{'ok': true, 'scoped': false};
    });
    final bridge = await pumpBridge(tester);
    final future = bridge.call('login.clear', {
      'cookieUrls': ['https://a.example.com/login'],
    });
    await tester.pumpAndSettle();
    expect(find.text('清除本机全部网页数据？'), findsOneWidget);
    expect(find.textContaining('所有 WebView'), findsOneWidget);
    await tester.tap(find.text('只清当前站点'));
    await tester.pumpAndSettle();

    final result = await future as Map;
    expect(result['ok'], isFalse);
    expect(result['scoped'], isTrue);
    expect(result['needsFullClear'], isTrue);
    expect(calls.map((c) => c.method), ['remove']);
  });

  testWidgets('按域清不干净且用户明确确认：才调用 removeAll 并返回 scoped=false', (tester) async {
    await ExtConsentService.I.allow('e1', 'login.clear:a.example.com');
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'remove') {
        return <Object?, Object?>{
          'ok': true,
          'scoped': true,
          'needsFullClear': true,
        };
      }
      return <Object?, Object?>{'ok': true, 'scoped': false};
    });
    final bridge = await pumpBridge(tester);
    final future = bridge.call('login.clear', {
      'cookieUrls': ['https://a.example.com/login'],
    });
    await tester.pumpAndSettle();
    await tester.tap(find.text('清空全部'));
    await tester.pumpAndSettle();

    final result = await future as Map;
    expect(result['ok'], isTrue);
    expect(result['scoped'], isFalse);
    expect(calls.map((c) => c.method), ['remove', 'removeAll']);
    expect((calls.last.arguments as Map)['urls'], [
      'https://a.example.com/login',
    ]);
  });
}
