import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_appearance/plugin_appearance.dart';
import 'package:plugin_theme_glass/plugin_theme_glass.dart';
import 'package:plugin_theme_ink/plugin_theme_ink.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 导航栏不透明度滑块：拖动只改内存预览，松手才落盘一次。
void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({'nav_opacity': 1.0});
    AppState.I.navOpacity = 1.0;
    await AppState.I.setNavOpacity(1.0);
    PluginRegistry.I = PluginRegistry(
      features: const [AppearancePlugin()],
      themes: const [GlassTheme(), InkTheme()],
    );
    AppState.I.followSlider = true;
  });

  test('预览多步只改内存并 clamp/量化，commit 写最终值', () async {
    final sp = await SharedPreferences.getInstance();
    AppState.I.previewNavOpacity(0.1);
    expect(AppState.I.navOpacity, 0.30);
    AppState.I.previewNavOpacity(1.5);
    expect(AppState.I.navOpacity, 1.00);
    AppState.I.previewNavOpacity(0.734);
    expect(AppState.I.navOpacity, 0.73);
    expect(sp.getDouble('nav_opacity'), 1.0, reason: '预览不落盘');
    await AppState.I.commitNavOpacity();
    expect(sp.getDouble('nav_opacity'), 0.73);
  });

  testWidgets('拖动过程多次变化都不写盘，松手才写一次最终值', (tester) async {
    tester.view.physicalSize = const Size(1080, 2000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => Column(
              children: AppearancePlugin().settingsTiles(ctx, PluginRegistry.I),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('外观'));
    await tester.pumpAndSettle();

    final sp = await SharedPreferences.getInstance();
    expect(sp.getDouble('nav_opacity'), 1.0);
    final slider = find.byType(Slider);
    expect(slider, findsOneWidget);
    await tester.ensureVisible(slider);
    await tester.pumpAndSettle();
    final rect = tester.getRect(slider);
    final gesture = await tester.startGesture(rect.center);
    await gesture.moveBy(const Offset(-20, 0));
    await tester.pump();
    expect(AppState.I.navOpacity, lessThan(1.0));
    expect(sp.getDouble('nav_opacity'), 1.0, reason: '拖动中不写盘');
    final first = AppState.I.navOpacity;

    await gesture.moveBy(const Offset(-60, 0));
    await tester.pump();
    expect(AppState.I.navOpacity, lessThan(first));
    expect(sp.getDouble('nav_opacity'), 1.0, reason: '连续拖动仍不写盘');
    final second = AppState.I.navOpacity;

    await gesture.moveBy(const Offset(-40, 0));
    await tester.pump();
    expect(AppState.I.navOpacity, lessThan(second));
    expect(sp.getDouble('nav_opacity'), 1.0, reason: '松手前不写盘');
    final finalValue = AppState.I.navOpacity;

    await gesture.up();
    await tester.pumpAndSettle();
    expect(sp.getDouble('nav_opacity'), finalValue, reason: '松手落盘最终值');
  });
}
