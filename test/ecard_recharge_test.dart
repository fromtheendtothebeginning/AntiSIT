import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_ecard/plugin_ecard.dart';

/// 校园卡充值页的纯逻辑：金额档位 / 自定义输入 / 允许范围 / 收银台怎么交给内核。
void main() {
  group('充值金额', () {
    test('没填自定义金额时用选中的档位', () {
      expect(rechargeAmountOf(custom: '', preset: 50), 50);
      expect(rechargeAmountOf(custom: '   ', preset: 20), 20);
      expect(rechargeAmountOf(custom: '', preset: 200), 200);
    });

    test('填了自定义金额就用它，档位让位', () {
      expect(rechargeAmountOf(custom: '88', preset: 20), 88);
      expect(rechargeAmountOf(custom: '12.5', preset: 100), 12.5);
      expect(rechargeAmountOf(custom: 'abc', preset: 20), isNull);
      expect(rechargeAmountOf(custom: '--', preset: 20), isNull);
    });

    test('允许范围：0 < 金额 ≤ 500', () {
      expect(rechargeAmountAllowed(20), isTrue);
      expect(rechargeAmountAllowed(0.01), isTrue);
      expect(rechargeAmountAllowed(500), isTrue);
      expect(rechargeAmountAllowed(0), isFalse);
      expect(rechargeAmountAllowed(-1), isFalse);
      expect(rechargeAmountAllowed(500.01), isFalse);
      expect(rechargeAmountAllowed(null), isFalse);
    });
  });

  testWidgets('收银台按内核的 cashier 模式打开：不弹「打开支付宝？」，付完回来自动关页', (tester) async {
    final kernel = _RecordingKernel();
    late BuildContext ctx;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            ctx = c;
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    await openAlipayCashier(
      ctx,
      kernel,
      html: '<form action="https://openapi.alipay.com/gateway.do"></form>',
      title: '校园卡充值',
    );

    final call = kernel.calls.single;
    expect(call.cashier, isTrue, reason: '不开 cashier：会先弹「打开支付宝？」确认，付完也停不住收银台页');
    expect(call.treatAsWeb, isTrue, reason: '表单页要按网址型导航，支付宝网关才跳得出去');
    expect(call.html, contains('openapi.alipay.com'));
    expect(call.title, '校园卡充值');
  });
}

/// WebView 内核替身：只记录 openPage 的入参，不真的建 WebView。
class _RecordingKernel extends WebViewCapability {
  final List<({String? html, String title, bool treatAsWeb, bool cashier})>
  calls = [];

  @override
  bool get available => true;

  @override
  Widget view({String? url, String? html}) => const SizedBox.shrink();

  @override
  Future<void> openPage(
    BuildContext context, {
    String? url,
    String? html,
    String title = '',
    WebBridge? bridge,
    String proxy = '',
    bool treatAsWeb = false,
    bool cashier = false,
  }) async {
    calls.add((
      html: html,
      title: title,
      treatAsWeb: treatAsWeb,
      cashier: cashier,
    ));
  }
}
