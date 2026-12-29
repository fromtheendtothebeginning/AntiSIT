import 'dart:async';

import 'package:campus_core/campus_core.dart';
import 'package:campus_service/main.dart' show CampusApp;
import 'package:campus_service/pages/boot_page.dart';
import 'package:campus_service/pages/boot_splash.dart';
import 'package:campus_service/pages/home_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 可控安全存储：会话包读取挂在 Completer 上，直到测试放行。
class _GatedBundleStore implements SecureStore {
  final Completer<void> gate = Completer<void>();
  bool bundleReadStarted = false;

  @override
  Future<String?> read(String key) async {
    if (key == 'session_bundle_v1') {
      bundleReadStarted = true;
      await gate.future;
    }
    return null;
  }

  @override
  Future<void> write(String key, String value) async {}

  @override
  Future<void> remove(String key) async {}
}

class _ProbeRegistry extends PluginRegistry {
  bool loading = false;
  bool initialized = false;

  @override
  Future<void> load() async {
    loading = true;
  }

  @override
  Future<void> initAll() async {
    initialized = true;
  }
}

class _HangingInitRegistry extends _ProbeRegistry {
  final Completer<void> gate = Completer<void>();

  @override
  Future<void> initAll() async {
    initialized = true;
    await gate.future;
  }
}

Future<void> tick([int rounds = 8]) async {
  for (var i = 0; i < rounds; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late _GatedBundleStore store;

  setUp(() {
    StartupTrace.enabled = false;
    store = _GatedBundleStore();
    SecureStore.I = store;
    SharedPreferences.setMockInitialValues({
      'server_url': 'https://example.test',
      'app_mode': 'server',
      'remember': true,
      'boot_animation': true,
      'session_bundle_v1_ready': true,
    });
  });

  tearDown(() {
    SecureStore.I = MemorySecureStore();
  });

  test('偏好读完即可决定动画；安全存储没回来前 loaded 仍为假', () async {
    final st = AppState.I;
    await st.loadStartupPreferences().timeout(const Duration(seconds: 5));
    expect(st.bootAnimation, isTrue);
    expect(st.loaded, isFalse, reason: '半读状态不能当成登录态就绪');

    final credentials = st.loadStartupCredentials();
    await tick();
    expect(store.bundleReadStarted, isTrue);
    expect(store.gate.isCompleted, isFalse);
    expect(st.loaded, isFalse, reason: '凭据补齐前仍停留在读取设置阶段');

    store.gate.complete();
    await credentials.timeout(const Duration(seconds: 5));
    expect(st.loaded, isTrue);
  });

  test('装配与最短展示共用同一个时长常量', () {
    expect(bootMinShow, bootAssembleDuration);
    expect(bootAssembleDuration, const Duration(milliseconds: 1000));
    expect(bootMinShowFor(false), bootMinShowWhenOff);
  });

  testWidgets('非外观设置不重建应用，切换深浅色仍更新主题', (tester) async {
    PluginRegistry.I = _ProbeRegistry();
    SharedPreferences.setMockInitialValues({'theme_mode': 'light'});
    await tester.pumpWidget(const CampusApp());
    await tester.pumpAndSettle();
    expect(find.byType(HomePage), findsOneWidget);
    MaterialApp app() => tester.widget<MaterialApp>(find.byType(MaterialApp));
    final original = app();
    expect(original.themeMode, ThemeMode.light);
    await AppState.I.setBootAnimation(true);
    await tester.pump();
    expect(app(), same(original));
    await AppState.I.setThemeMode(ThemeMode.dark);
    await tester.pumpAndSettle();
    expect(app().themeMode, ThemeMode.dark);
    expect(SemColors.isDark, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
  });

  testWidgets('偏好一读完就挂启动动画，不等安全存储返回', (tester) async {
    final registry = _ProbeRegistry();
    PluginRegistry.I = registry;
    await tester.pumpWidget(const MaterialApp(home: BootPage()));
    var shown = false;
    for (var i = 0; i < 100 && !shown; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 5));
      shown = find.byType(BootSplash).evaluate().isNotEmpty;
    }
    expect(shown, isTrue, reason: '偏好读完就该出现 logo 动画');
    expect(store.bundleReadStarted, isTrue, reason: '动画播放期间安全存储读取已发起');
    expect(store.gate.isCompleted, isFalse, reason: '安全存储仍卡着，但动画已经开播');
    expect(registry.loading, isTrue, reason: '插件资源读取与凭据读取重叠');
    expect(registry.initialized, isFalse, reason: '插件初始化必须等凭据和课表就绪');
    expect(find.byType(BootSplash), findsOneWidget);
    expect(find.byType(BootPage), findsOneWidget, reason: '凭据没回来前不能提前进主页');

    store.gate.complete();
    var navigated = false;
    for (var i = 0; i < 120 && !navigated; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 20));
      navigated = find.byType(BootSplash).evaluate().isEmpty;
    }
    expect(navigated, isTrue, reason: '凭据放行后应完成启动并离开启动页');
    expect(registry.initialized, isTrue);
    final home = tester.element(find.byType(HomePage));
    expect(ModalRoute.of(home)!.isFirst, isTrue);
    expect(ModalRoute.of(home)!.animation!.isCompleted, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
  });

  testWidgets('关闭启动动画时首帧就有静态品牌加载面，之后直接进入主页', (tester) async {
    SharedPreferences.setMockInitialValues({
      'server_url': 'https://example.test',
      'app_mode': 'server',
      'remember': false,
      'boot_animation': false,
    });
    PluginRegistry.I = _ProbeRegistry();
    await tester.pumpWidget(const MaterialApp(home: BootPage()));
    expect(find.byKey(const ValueKey('startup-loading')), findsOneWidget);
    expect(find.byType(BootSplash), findsNothing);
    await tester.pumpAndSettle();
    expect(find.byType(HomePage), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
  });

  testWidgets('插件全部初始化尚未完成时仍进入主页，不再被它挡住', (tester) async {
    SharedPreferences.setMockInitialValues({
      'server_url': 'https://example.test',
      'app_mode': 'server',
      'remember': false,
      'boot_animation': false,
    });
    final registry = _HangingInitRegistry();
    PluginRegistry.I = registry;
    await tester.pumpWidget(const MaterialApp(home: BootPage()));
    var ready = false;
    for (var i = 0; i < 100 && !ready; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 20));
      ready = find.byType(HomePage).evaluate().isNotEmpty;
    }
    expect(ready, isTrue, reason: '全局收尾任务未结束不应把用户锁在启动页');
    expect(registry.initialized, isTrue, reason: '已并发发起初始化');
    expect(registry.gate.isCompleted, isFalse);
    registry.gate.complete();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
  });

  test('启动计时器关闭时不记录，开启时记录阶段、耗时与插件明细', () async {
    StartupTrace.resetForTest(enabled: false);
    StartupTrace.mark('ignored');
    expect(StartupTrace.marks, isEmpty);

    StartupTrace.resetForTest(enabled: true);
    StartupTrace.mark('boot.begin', detail: 'on');
    await StartupTrace.measure('demo.work', () async {
      await Future<void>.delayed(const Duration(milliseconds: 2));
    });
    StartupTrace.record('plugin.init', 2500, detail: 'timetable');
    final marks = StartupTrace.marks;
    expect(
      marks.map((m) => m.name),
      containsAll(['boot.begin', 'dur.demo.work', 'plugin.init']),
    );
    expect(marks.first.detail, 'on');
    expect(marks.last.detail, 'timetable 2.5ms');
    expect(marks[1].ms, greaterThanOrEqualTo(marks[0].ms));
    StartupTrace.enabled = false;
  });
}
