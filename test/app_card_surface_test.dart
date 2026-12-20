import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Color _cardSurfaceColor(WidgetTester tester) {
  final decorated = tester.widgetList<DecoratedBox>(
    find.descendant(
      of: find.byType(AppCard),
      matching: find.byType(DecoratedBox),
    ),
  );
  for (final box in decorated) {
    final decoration = box.decoration;
    if (decoration is BoxDecoration && decoration.gradient is LinearGradient) {
      return (decoration.gradient! as LinearGradient).colors.last;
    }
  }
  throw StateError('AppCard 未找到卡面渐变');
}

void main() {
  tearDown(() => SemColors.p = GlassPalette.light);

  testWidgets('默认 AppCard 在浅色、深色与自定义色板下都使用高遮盖力主题表面', (tester) async {
    final palettes = <(String, GlassPalette)>[
      ('light', GlassPalette.light),
      ('dark', GlassPalette.dark),
      (
        'flat',
        GlassPalette.flat(
          isDark: true,
          bg: const Color(0xFF101820),
          surface: const Color(0x66FFFFFF),
          accent: const Color(0xFF7FB3E8),
          gold: const Color(0xFFE4B863),
          success: const Color(0xFF3DDC97),
          danger: const Color(0xFFFF6B5E),
          text: Colors.white,
        ),
      ),
    ];
    for (final (name, palette) in palettes) {
      SemColors.p = palette;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppCard(key: ValueKey(name), child: const Text('card-body')),
          ),
        ),
      );
      final actual = _cardSurfaceColor(tester);
      final expected = Color.alphaBlend(palette.card, palette.bg);
      expect(
        actual.a,
        closeTo(appCardSurfaceOpacity, 0.001),
        reason: '$name 卡面必须明显更实',
      );
      expect(actual.r, closeTo(expected.r, 0.001), reason: name);
      expect(actual.g, closeTo(expected.g, 0.001), reason: name);
      expect(actual.b, closeTo(expected.b, 0.001), reason: name);
    }
  });

  testWidgets('AppCard 显式 surface 可给浮层提供近实底色', (tester) async {
    SemColors.p = GlassPalette.dark;
    const floating = Color(0xF5111A2B);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: AppCard(surface: floating, child: Text('dock')),
        ),
      ),
    );
    final actual = _cardSurfaceColor(tester);
    expect(actual, floating);
    expect(actual.a, greaterThanOrEqualTo(0.96));
  });
}
