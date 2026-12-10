import 'dart:convert';
import 'dart:typed_data';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 验证码弹窗本身：图片 + 手输 + 换一张 + 失败原因（AI 已经上移到弹窗之前，见
/// captcha_ai_first_test.dart）。
void main() {
  // 1×1 透明 PNG：弹窗里的 Image.memory 要真能解码，随便几个字节会抛「Invalid image data」
  final image = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
  );

  /// 弹出弹窗并拿到一个句柄：能查「关没关、返回值是什么」。
  Future<_Host> open(
    WidgetTester tester, {
    Uint8List? shown,
    String? error,
    bool aiFailed = false,
    Future<Uint8List> Function()? refresh,
  }) async {
    final host = _Host();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (ctx) => Center(
            child: TextButton(
              onPressed: () async {
                host.result = await showDialog<String>(
                  context: ctx,
                  barrierDismissible: false,
                  builder: (_) => CaptchaDialog(
                    image: shown ?? image,
                    hint: '教务系统验证码',
                    onRefresh: refresh ?? () async => image,
                    error: error,
                    aiFailed: aiFailed,
                  ),
                );
                host.closed = true;
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump(); // 弹窗入场
    await tester.pump(const Duration(milliseconds: 400));
    return host;
  }

  testWidgets('输入验证码后确定：把输入交给调用方', (tester) async {
    final host = await open(tester);
    await tester.enterText(find.byType(EditableText), ' k7 ');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(host.closed, isTrue);
    expect(host.result, 'k7', reason: '首尾空白要去掉');
  });

  testWidgets('取消：返回 null（登录流程按用户取消处理）', (tester) async {
    final host = await open(tester);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(host.closed, isTrue);
    expect(host.result, isNull);
  });

  testWidgets('上次失败原因显示在输入框上方', (tester) async {
    await open(tester, error: '验证码错误');
    expect(find.text('上次提交失败：验证码错误'), findsOneWidget);
  });

  testWidgets('AI 试过没认出来：提示改为手输，不再显示「AI 正在识别」', (tester) async {
    await open(tester, aiFailed: true);
    expect(find.text('AI 没能识别出验证码，请手动输入'), findsOneWidget);
  });

  testWidgets('换一张：调用刷新回调换图', (tester) async {
    var refreshed = 0;
    await open(
      tester,
      refresh: () async {
        refreshed++;
        return image;
      },
    );
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pump();
    await tester.pump();
    expect(refreshed, 1);
    expect(find.textContaining('换验证码失败'), findsNothing);
    // 换图失败也不能卡住：还要能继续手输
    await tester.enterText(find.byType(EditableText), 'q1');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
  });

  testWidgets('换一张失败：弹窗里说明原因，仍可手输', (tester) async {
    final host = await open(
      tester,
      refresh: () async => throw Exception('网络断了'),
    );
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('换验证码失败'), findsOneWidget);
    await tester.enterText(find.byType(EditableText), 'q1');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(host.result, 'q1');
  });
}

class _Host {
  String? result;
  bool closed = false;
}
