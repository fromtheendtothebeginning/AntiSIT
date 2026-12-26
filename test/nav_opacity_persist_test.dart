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

  test('预览只通知底栏可见值并 clamp/量化，commit 写最终值；不惊动全局监听者', () async {
    final sp = await SharedPreferences.getInstance();
    var global = 0;
    void onGlobal() => global++;
    AppState.I.addListener(onGlobal);
    addTearDown(() => AppState.I.removeListener(onGlobal));
    var visual = 0;
    void onVisual() => visual++;
    AppState.I.navOpacityVisual.addListener(onVisual);
    addTearDown(() => AppState.I.navOpacityVisual.removeListener(onVisual));
    AppState.I.previewNavOpacity(0.1);
    expect(AppState.I.navOpacity, 0.30);
    AppState.I.previewNavOpacity(1.5);
    expect(AppState.I.navOpacity, 1.00);
    AppState.I.previewNavOpacity(0.734);
    expect(AppState.I.navOpacity, 0.73);
    expect(sp.getDouble('nav_opacity'), 1.0, reason: '预览不落盘');
    expect(global, 0, reason: '预览不应该让全站 AppState 监听者重建');
    expect(visual, greaterThan(0));
    await AppState.I.commitNavOpacity();
    expect(sp.getDouble('nav_opacity'), 0.73);
  });

  test('普通设置先同步通知，再只写自己的偏好键；不触碰安全存储', () async {
    final oldSecure = SecureStore.I;
    final secure = _CountingSecureStore();
    SecureStore.I = secure;
    addTearDown(() => SecureStore.I = oldSecure);
    SharedPreferences.setMockInitialValues({});
    var notified = 0;
    void onChanged() => notified++;
    AppState.I.addListener(onChanged);
    addTearDown(() => AppState.I.removeListener(onChanged));

    final write = AppState.I.setFollowSlider(false);
    expect(AppState.I.followSlider, isFalse, reason: '内存值先改，界面立即响应');
    expect(notified, greaterThan(0), reason: '通知在写盘之前已经发出');
    expect(secure.calls, 0, reason: '普通偏好不写安全存储');
    await write;
    final sp = await SharedPreferences.getInstance();
    expect(sp.getBool('follow_slider'), isFalse);
    expect(sp.getKeys(), {'follow_slider'}, reason: '只写对应的单个偏好键');
    expect(secure.calls, 0);

    await AppState.I.setEcardRefreshSeconds(15);
    expect(sp.getInt('ecard_refresh_seconds'), 15);
    expect(sp.getBool('follow_slider'), isFalse, reason: '串行落盘不能覆盖其它键');
    expect(secure.calls, 0);
    await AppState.I.setFollowSlider(true);
    addTearDown(() => AppState.I.setFollowSlider(true));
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

class _CountingSecureStore implements SecureStore {
  int calls = 0;
  @override
  Future<String?> read(String key) async {
    calls++;
    return null;
  }

  @override
  Future<void> write(String key, String value) async => calls++;
  @override
  Future<void> remove(String key) async => calls++;
}
