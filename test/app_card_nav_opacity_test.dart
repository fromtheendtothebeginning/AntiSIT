import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// AppCard.followNavOpacity：卡面 / 顶光 / 描边取底栏同一套 NavSkin，并按底栏「不透明度」缩放。
void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppState.I.load(); // navOpacity 回到默认 1.0
    SemColors.p = GlassPalette.light;
  });

  tearDown(() {
    SemColors.p = GlassPalette.light;
  });

  Future<void> pumpCard(WidgetTester tester, {bool follow = true}) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppCard(followNavOpacity: follow, child: const Text('card')),
        ),
      ),
    );
    await tester.pump();
  }

  BoxDecoration decorationOf(WidgetTester tester) {
    final box = tester.widget<DecoratedBox>(
      find
          .descendant(
            of: find.byType(AppCard),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    return box.decoration as BoxDecoration;
  }

  testWidgets('跟随底栏：100% 时与底栏同一套面 / 顶光 / 描边', (tester) async {
    await pumpCard(tester);
    final deco = decorationOf(tester);
    final nav = GlassPalette.light.nav;
    final gradient = deco.gradient! as LinearGradient;
    expect(gradient.colors, [nav.faceTop, nav.face]);
    expect((deco.border! as Border).top.color, nav.border);
  });

  testWidgets('拖动底栏不透明度：卡片面与描边实时跟着缩放', (tester) async {
    await pumpCard(tester);
    final nav = GlassPalette.light.nav;

    await AppState.I.setNavOpacity(0.5);
    await tester.pump();

    final deco = decorationOf(tester);
    final face = (deco.gradient! as LinearGradient).colors.last;
    final border = (deco.border! as Border).top.color;
    expect(face.a, closeTo(nav.face.a * 0.5, 0.01));
    expect(border.a, closeTo(nav.border.a * 0.5, 0.01));
  });

  testWidgets('不跟随的卡片保持原来的玻璃面（其它页面零影响）', (tester) async {
    await pumpCard(tester, follow: false);
    final deco = decorationOf(tester);
    final palette = GlassPalette.light;
    expect((deco.gradient! as LinearGradient).colors.last, palette.card);
    expect((deco.border! as Border).top.color, palette.border);
  });

  testWidgets('深色：跟随底栏即底栏的墨底面', (tester) async {
    SemColors.p = GlassPalette.dark;
    await pumpCard(tester);
    final deco = decorationOf(tester);
    final nav = GlassPalette.dark.nav;
    final gradient = deco.gradient! as LinearGradient;
    expect(gradient.colors, [nav.faceTop, nav.face]);
  });
}
