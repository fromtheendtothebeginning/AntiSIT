import 'dart:async';
import 'dart:convert';

import 'package:campus_core/campus_core.dart';
import 'package:campus_service/main.dart' show CampusApp;
import 'package:campus_service/pages/boot_page.dart';
import 'package:campus_service/pages/boot_splash.dart';
import 'package:campus_service/pages/home_page.dart';
import 'package:campus_service/plugins/core_bundles.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_timetable/plugin_timetable.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 可控安全存储：会话包读取挂在 Completer 上，直到测试放行。
class _GatedBundleStore implements SecureStore {
  final Completer<void> gate = Completer<void>();
  bool bundleReadStarted = false;
  String? bundle;
  bool fail = false;
  final reads = <String>[];

  @override
  Future<String?> read(String key) async {
    reads.add(key);
    if (fail) throw StateError('storage unavailable');
    if (key == 'session_bundle_v1') {
      bundleReadStarted = true;
      await gate.future;
      return bundle;
    }
    return null;
  }

  @override
  Future<void> write(String key, String value) async {}

  @override
  Future<void> remove(String key) async {}
}

class _AccountPage extends FeaturePlugin {
  @override
  String get id => PluginIds.ecard;
  @override
  String get name => '校园码';
  @override
  String get description => name;
  int builds = 0;

  @override
  List<PluginNavItem> navItems(
    PluginRegistry registry,
    ValueListenable<int> tab,
  ) => [
    PluginNavItem(
      icon: Icons.payment,
      activeIcon: Icons.payment,
      label: name,
      build: (_) {
        builds++;
        return Text(AppState.I.loggedIn ? '账号已恢复' : '游客页');
      },
    ),
  ];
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

  test('解密失败也会结束等待，账号页可以按未登录状态显示', () async {
    final state = AppState.I;
    await state.loadStartupPreferences();
    store.fail = true;
    final credentials = state.loadStartupCredentials();
    final pending = state.pendingCredentials;
    expect(pending, isNotNull);
    await expectLater(credentials, throwsStateError);
    await pending!.timeout(const Duration(seconds: 1));
    expect(state.pendingCredentials, isNull);
    expect(state.loaded, isFalse);
    expect(state.loggedIn, isFalse);
  });

  testWidgets('静态启动在主页首帧之后解密和调度插件，密码按需读取', (tester) async {
    SecureStore.I = store = _GatedBundleStore();
    TimetableStore.instance.resetForImport();
    addTearDown(TimetableStore.instance.resetForImport);
    SharedPreferences.setMockInitialValues({
      'app_mode': 'server',
      'session_bundle_v1_ready': true,
      'remember': true,
    });
    PluginRegistry.I = PluginRegistry(
      features: [const NetworkPlugin(), _AccountPage()],
      featurePackages: const {PluginIds.ecard: 'plugin_ecard'},
    );
    StartupTrace.resetForTest();
    addTearDown(() => StartupTrace.resetForTest(enabled: false));
    await tester.pumpWidget(const MaterialApp(home: BootPage()));
    await tester.pumpAndSettle();
    final marks = StartupTrace.marks.map((m) => m.name).toList();
    expect(
      marks,
      containsAllInOrder([
        'timetable.load.end',
        'home.firstFrame',
        'registry.initAll.begin',
      ]),
    );
    expect(
      marks,
      containsAllInOrder(['home.firstFrame', 'state.credentials.begin']),
    );
    expect(find.byType(StartupLoadingView), findsOneWidget);
    expect(find.text('游客页'), findsNothing);
    store.gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('游客页'), findsOneWidget);
    expect(store.reads, isNot(contains('password')));
    await AppState.I.ensureSavedPassword();
    expect(store.reads.where((key) => key == 'password'), hasLength(1));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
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

  testWidgets('静态启动不绘制被遮住的光斑，放行首屏后再启动其他插件', (tester) async {
    final registry = _ProbeRegistry();
    PluginRegistry.I = registry;
    SharedPreferences.setMockInitialValues({'boot_animation': false});
    final firstScreens = <bool>[];
    await tester.pumpWidget(
      CampusApp(onFirstScreen: () => firstScreens.add(registry.initialized)),
    );
    GlassBackground scene() => tester.widget(find.byType(GlassBackground));
    expect(scene().wells, isEmpty);
    await tester.pumpAndSettle();
    expect(find.byType(HomePage), findsOneWidget);
    expect(scene().wells, isNotEmpty);
    expect(firstScreens, [false]);
    expect(registry.initialized, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
  });

  testWidgets('偏好一读完就挂启动动画，不等安全存储返回', (tester) async {
    SecureStore.I = store = _GatedBundleStore();
    final registry = _ProbeRegistry();
    PluginRegistry.I = registry;
    var firstScreens = 0;
    await tester.pumpWidget(
      MaterialApp(home: BootPage(onFirstScreen: () => firstScreens++)),
    );
    var shown = false;
    for (var i = 0; i < 100 && !shown; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 5));
      shown = find.byType(BootSplash).evaluate().isNotEmpty;
    }
    expect(shown, isTrue, reason: '偏好读完就该出现 logo 动画');
    expect(firstScreens, 1);
    expect(store.bundleReadStarted, isTrue, reason: '动画播放期间安全存储读取已发起');
    expect(store.gate.isCompleted, isFalse, reason: '安全存储仍卡着，但动画已经开播');
    expect(registry.loading, isTrue, reason: '插件资源读取与凭据读取重叠');
    expect(registry.initialized, isFalse, reason: '非首屏插件在主页首帧后初始化');
    expect(find.byType(BootSplash), findsOneWidget);
    expect(find.byType(HomePage), findsNothing, reason: '动画尚未播完');

    var navigated = false;
    for (var i = 0; i < 120 && !navigated; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 20));
      navigated = find.byType(BootSplash).evaluate().isEmpty;
    }
    expect(navigated, isTrue, reason: '动画结束后进入主页，不等凭据');
    expect(firstScreens, 1, reason: '动画和主页只需放行一次首帧');
    expect(AppState.I.pendingCredentials, isNotNull);
    store.gate.complete();
    await tester.pump();
    expect(AppState.I.pendingCredentials, isNull);
    expect(registry.initialized, isTrue);
    final home = tester.element(find.byType(HomePage));
    expect(ModalRoute.of(home)!.isFirst, isTrue);
    expect(ModalRoute.of(home)!.animation!.isCompleted, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
  });

  testWidgets('解密未完成也能看本地课表和翻周，账号页和直连年级在恢复后才就绪', (tester) async {
    // 在测试时钟内创建 Completer，pump 可以推进凭据恢复和页面重建。
    SecureStore.I = store = _GatedBundleStore();
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final now = DateTime.now();
    final (year, term) = AppState.inferSemester(now);
    final semester = SemesterTt(
      startDate: TimetableStore.iso(
        now.subtract(Duration(days: now.weekday - 1 + 28)),
      ),
    );
    TimetableStore.instance.resetForImport();
    addTearDown(TimetableStore.instance.resetForImport);
    SharedPreferences.setMockInitialValues({
      'app_mode': 'direct',
      'session_bundle_v1_ready': true,
      'campus_timetable': jsonEncode({
        'semesters': {'$year-$term': semester.toJson()},
      }),
    });
    store.bundle = jsonEncode({
      'v': 1,
      'direct_creds': jsonEncode({
        'studentId': 'demo',
        'password': 'test',
        'grade': year,
      }),
    });
    final account = _AccountPage();
    PluginRegistry.I = PluginRegistry(
      features: [const NetworkPlugin(), const TimetablePlugin(), account],
      featurePackages: const {PluginIds.timetable: 'plugin_timetable'},
      packagesWithTexts: const {'plugin_timetable'},
    );
    await tester.pumpWidget(const CampusApp());
    for (var i = 0; i < 30 && find.byType(HomePage).evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(find.byType(HomePage), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(store.bundleReadStarted, isTrue);
    expect(AppState.I.loaded, isFalse);
    expect(find.byType(TimetablePage), findsOneWidget);
    expect(find.text('第 5 周'), findsOneWidget);
    final pager = tester.widget<PageView>(find.byType(PageView).first);
    expect(pager.controller!.page, 4, reason: '主页首帧的网格内容也应在本周');
    expect(find.textContaining('未登录'), findsNothing);
    expect(account.builds, 0);
    await tester.tap(find.byIcon(Icons.chevron_right));
    await tester.pumpAndSettle();
    expect(find.text('第 6 周'), findsOneWidget);
    await tester.tap(find.text('校园码'));
    await tester.pumpAndSettle();
    expect(account.builds, 0);
    expect(find.byType(StartupLoadingView), findsOneWidget);
    store.gate.complete();
    await tester.pumpAndSettle();
    expect(AppState.I.pendingCredentials, isNull);
    expect(AppState.I.loggedIn, isTrue);
    expect(account.builds, greaterThan(0));
    expect(find.text('账号已恢复'), findsOneWidget);
    expect(TimetableStore.instance.nj, year);
    await tester.tap(find.text('课程表'));
    await tester.pumpAndSettle();
    expect(find.text('第 6 周'), findsOneWidget);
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
