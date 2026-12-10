import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_ecard/plugin_ecard.dart';

/// 校园卡充值页的纯逻辑：金额档位 / 自定义输入 / 允许范围。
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
}
