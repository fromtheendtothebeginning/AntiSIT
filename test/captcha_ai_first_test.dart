import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'extensions/harness.dart';

/// 验证码处理：先让 AI 静默识码，认不出来才弹窗。
///
/// 这里直接驱动 installDirectCaptchaPrompt() 注入的两个 prompt，覆盖直连与服务器模式
/// 共用的那一条逻辑。
void main() {
  // 1×1 透明 PNG：弹窗里的 Image.memory 要真能解码
  final image = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
  );
  late _ScriptedAi ai;

  setUp(() {
    ai = _ScriptedAi();
    PluginRegistry.I = PluginRegistry(
      features: [FakeAiPlugin(ai)],
      capabilities: {PluginIds.ai: ai},
    );
    installDirectCaptchaPrompt();
  });

  tearDown(() {
    CampusDirect.I.captchaPrompt = null;
    ApiClient.I.captchaPrompt = null;
    PluginRegistry.I = PluginRegistry();
  });

  Future<void> pumpHost(WidgetTester tester) async {
    // 队列是进程级 Future；它必须在当前用例的 fake-async zone 里重建，
    // 否则监听回调会被排到上一个用例已经结束的 zone 里，永远跑不到。
    resetCaptchaPromptStateForTests();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navKey,
        home: const Scaffold(body: Center(child: Text('host'))),
      ),
    );
    await tester.pump();
  }

  /// 触发一次验证码请求（结果通过回调写出），并把异步推进到「AI 已出结果」。
  Future<void> fire(
    WidgetTester tester, {
    String? error,
    required void Function(String?) onDone,
  }) async {
    unawaited(
      CampusDirect
          .I
          .captchaPrompt!(image, '教务系统验证码', () async => image, error: error)
          .then(onDone),
    );
    await tester.pump();
    await tester.pump();
  }

  testWidgets('AI 认出来：直接用结果，不弹窗', (tester) async {
    ai.result = 'ab12';
    await pumpHost(tester);

    String? result;
    await fire(tester, onDone: (v) => result = v);

    expect(ai.captchaCalls, 1);
    expect(result, 'ab12');
    expect(find.byType(CaptchaDialog), findsNothing, reason: '认出来就不该弹窗');
  });

  testWidgets('AI 没认出来：才弹窗，并提示改为手输', (tester) async {
    ai.result = null;
    await pumpHost(tester);

    String? result;
    await fire(tester, onDone: (v) => result = v);
    await tester.pump(const Duration(milliseconds: 400));

    expect(ai.captchaCalls, 1);
    expect(find.byType(CaptchaDialog), findsOneWidget);
    expect(find.text('AI 没能识别出验证码，请手动输入'), findsOneWidget);

    await tester.enterText(find.byType(EditableText), 'k7');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(result, 'k7');
  });

  testWidgets('AI 未开启 / 未配模型：不调用 AI，直接弹窗', (tester) async {
    ai.available = false;
    await pumpHost(tester);

    String? result;
    await fire(tester, onDone: (v) => result = v);
    await tester.pump(const Duration(milliseconds: 400));

    expect(ai.captchaCalls, 0);
    expect(find.byType(CaptchaDialog), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(result, isNull);
  });

  testWidgets('密码类错误：不再折腾 AI，直接带原因弹窗', (tester) async {
    ai.result = 'ab12';
    await pumpHost(tester);

    await fire(tester, error: '用户名或密码错误', onDone: (_) {});
    await tester.pump(const Duration(milliseconds: 400));

    expect(ai.captchaCalls, 0, reason: '上次失败不是验证码问题，验证码应该是对的');
    expect(find.text('上次提交失败：用户名或密码错误'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
  });

  testWidgets('验证码输错：AI 再补一次，仍不行才带原因弹窗；预算用尽后不再试', (tester) async {
    ai.result = null;
    await pumpHost(tester);

    // 第一次（error = null）：AI 试第 1 次 → 弹窗 → 用户取消（流程收到 null）
    String? firstResult;
    var firstDone = false;
    await fire(
      tester,
      onDone: (v) {
        firstResult = v;
        firstDone = true;
      },
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(firstDone, isFalse, reason: '弹窗正在等用户输入');
    expect(ai.captchaCalls, 1);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(firstDone, isTrue);
    expect(firstResult, isNull);

    // 第二次（验证码错误）：AI 试第 2 次 → 仍失败 → 带原因弹窗
    await fire(tester, error: '验证码错误', onDone: (_) {});
    await tester.pump(const Duration(milliseconds: 400));
    expect(ai.captchaCalls, 2);
    expect(find.text('上次提交失败：验证码错误'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    // 第三次：AI 预算已用尽 → 直接弹窗，不再调用 AI
    await fire(tester, error: '验证码错误', onDone: (_) {});
    await tester.pump(const Duration(milliseconds: 400));
    expect(ai.captchaCalls, 2, reason: 'maxAiTries = 2，用尽后一律手输');
    expect(find.byType(CaptchaDialog), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
  });

  testWidgets('AI 识图抛异常：视为失败，退手动输入', (tester) async {
    ai.throwError = true;
    await pumpHost(tester);

    await fire(tester, onDone: (_) {});
    await tester.pump(const Duration(milliseconds: 400));

    expect(ai.captchaCalls, 1);
    expect(find.byType(CaptchaDialog), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
  });

  testWidgets('服务器模式的 prompt 走同一条流程', (tester) async {
    ai.result = 'cd34';
    await pumpHost(tester);

    String? result;
    unawaited(
      ApiClient.I.captchaPrompt!(image, '统一身份认证验证码', () async => image).then(
        (v) => result = v,
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(result, 'cd34');
    expect(find.byType(CaptchaDialog), findsNothing);
  });

  test('没有 Navigator（后台任务触发）：AI 失败按取消返回，不挂起', () async {
    resetCaptchaPromptStateForTests();
    ai.result = null;
    final out = await CampusDirect.I.captchaPrompt!(
      image,
      '教务系统验证码',
      () async => image,
    );
    expect(ai.captchaCalls, 1);
    expect(out, isNull);
  });
}

/// 可控的 AI：返回值、是否抛错、被调用几次。
class _ScriptedAi extends FakeAiCapability {
  String? result;
  bool throwError = false;
  int captchaCalls = 0;

  @override
  Future<String?> solveCaptcha(Uint8List image) async {
    captchaCalls++;
    if (throwError) throw StateError('识图服务挂了');
    return result;
  }
}
