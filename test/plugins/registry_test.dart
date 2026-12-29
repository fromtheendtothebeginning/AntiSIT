import 'dart:async';
import 'dart:convert';

import 'package:campus_core/campus_core.dart';
import 'package:campus_service/plugins/bootstrap.dart';
import 'package:plugin_theme_bamboo/plugin_theme_bamboo.dart';
import 'package:plugin_theme_glass/plugin_theme_glass.dart';
import 'package:plugin_theme_ink/plugin_theme_ink.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 测试用插件：只有 id / 依赖 / 几个贡献点，不拉任何真实页面。
class _Fake extends FeaturePlugin {
  const _Fake(
    this.id, {
    this.deps = const [],
    this.opt = const [],
    this.core = false,
    this.navOrder,
    this.tool = false,
    this.tiles = const [],
    this.migrationTiles = const [],
    this.settingsOrder = 50,
  });

  @override
  final String id;
  final List<String> deps;
  final List<String> opt;
  final bool core;
  final int? navOrder;
  final bool tool;

  /// 贡献的设置条目（用文字代替真实控件，便于断言顺序）。
  final List<String> tiles;

  /// 贡献到「更新与迁移」页的条目。
  final List<String> migrationTiles;

  @override
  final int settingsOrder;

  @override
  String get name => 'P-$id';
  @override
  String get description => '测试插件 $id';
  @override
  List<String> get dependencies => deps;
  @override
  List<String> get optionalDependencies => opt;
  @override
  bool get removable => !core;

  @override
  List<PluginNavItem> navItems(
    PluginRegistry registry,
    ValueListenable<int> tab,
  ) => navOrder == null
      ? const []
      : [
          PluginNavItem(
            icon: Icons.tab,
            activeIcon: Icons.tab,
            label: id,
            order: navOrder!,
            build: (_) => const SizedBox.shrink(),
          ),
        ];

  @override
  List<PluginTool> tools(PluginRegistry registry) => tool
      ? [
          PluginTool(
            icon: Icons.build,
            color: Colors.blue,
            title: '工具-$id',
            subtitle: () => '副标题-$id',
            open: () => const SizedBox.shrink(),
          ),
        ]
      : const [];

  @override
  List<Widget> settingsTiles(BuildContext context, PluginRegistry registry) => [
    for (final t in tiles) Text(t),
  ];

  @override
  List<Widget> updateTiles(BuildContext context, PluginRegistry registry) => [
    for (final t in migrationTiles) Text('迁移-$t'),
  ];
}

void main() {
  // 「真实清单」= 宿主按 pubspec 依赖组装出来的那份（生成器产出的 manifest.g.dart）
  final features = buildAppRegistry().features;
  final themes = buildAppRegistry().themes;

  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('清单自检', () {
    test('真实清单：id 不重复、依赖都存在、硬依赖无环', () {
      expect(PluginRegistry.validate(features), isEmpty);
      expect(features, isNotEmpty);
    });

    test('核心插件不会被构建开关剔掉，且都在清单里', () {
      final ids = features.map((p) => p.id).toSet();
      expect(ids, containsAll(['network', 'profile']));
      expect(features.where((p) => !p.removable).length, 2);
    });

    test('基础设施按 id 引用的插件确实在清单里（防止字符串写错后静默失效）', () {
      // 期望：ai_vision.dart 取 'ai'、class_reminder_service.dart 取 'reminder'。
      final ids = features.map((p) => p.id).toSet();
      expect(ids, contains('ai'));
      expect(ids, contains('reminder'));
    });

    test('摄像头与扫一扫各自成插件，能力都已就位', () {
      final registry = buildAppRegistry();
      expect(registry.isEnabled(PluginIds.camera), isTrue);
      expect(registry.isEnabled(PluginIds.scan), isTrue);
      expect(
        registry.capability<CameraCapability>(PluginIds.camera),
        isNotNull,
      );
      expect(registry.capability<ScanCapability>(PluginIds.scan), isNotNull);
      expect(
        registry.capability<ActivitiesCapability>(PluginIds.activities),
        isNotNull,
      );
    });

    test('默认主题在主题清单里', () {
      final registry = buildAppRegistry();
      expect(
        registry.themes.any((t) => t.id == registry.defaultThemeId),
        isTrue,
      );
      expect(registry.theme.id, GlassTheme.themeId);
    });

    test('能抓出重复 id', () {
      expect(
        PluginRegistry.validate(const [_Fake('a'), _Fake('a')]),
        contains('插件 id 重复：a'),
      );
    });

    test('能抓出依赖不存在的插件', () {
      final problems = PluginRegistry.validate(const [
        _Fake('a', deps: ['ghost']),
      ]);
      expect(problems.single, contains('依赖了不存在的插件：ghost'));
    });

    test('能抓出硬依赖成环，并给出环路径', () {
      const features = [
        _Fake('a', deps: ['b']),
        _Fake('b', deps: ['a']),
      ];
      expect(PluginRegistry.validate(features).single, startsWith('硬依赖成环：'));
      expect(PluginRegistry.hardCycles(features).single.length, 3); // a → b → a
    });

    test('软依赖指向不存在的插件不报错（软依赖就该允许缺席）', () {
      expect(
        PluginRegistry.validate(const [
          _Fake('a', opt: ['ghost']),
        ]),
        isEmpty,
      );
    });
  });

  group('依赖联动', () {
    const chain = [
      _Fake('lib'),
      _Fake('mid', deps: ['lib']),
      _Fake('top', deps: ['mid']),
    ];

    test('停用会被下游连带停掉，但不动上游与无关插件', () async {
      final r = PluginRegistry(features: [...chain, const _Fake('other')]);
      final off = await r.disable('lib');
      expect(off.toSet(), {'lib', 'mid', 'top'});
      expect(r.isEnabled('other'), isTrue);
    });

    test('enable 会把硬依赖闭包一起打开', () async {
      final r = PluginRegistry(features: chain);
      await r.disable('lib');
      expect(r.enabled, isEmpty);
      final turned = await r.enable('top');
      expect(turned.toSet(), {'top', 'mid', 'lib'});
      expect(r.enabled.length, 3);
    });

    test('disableClosure 只列下游，不含自身', () async {
      final r = PluginRegistry(features: chain);
      expect(r.disableClosure('lib').toSet(), {'mid', 'top'});
      expect(r.disableClosure('top'), isEmpty);
      expect(r.dependentsOf('lib'), ['mid']);
    });

    test('软依赖不参与启停联动', () async {
      final r = PluginRegistry(
        features: const [
          _Fake('base'),
          _Fake('deco', opt: ['base']),
        ],
      );
      expect(r.disableClosure('base'), isEmpty);
      await r.disable('base');
      expect(r.isEnabled('deco'), isTrue);
    });

    test('核心插件停不掉，enable/disable 都返回空', () async {
      final r = PluginRegistry(features: const [_Fake('core', core: true)]);
      expect(await r.disable('core'), isEmpty);
      expect(r.isEnabled('core'), isTrue);
      expect(await r.enable('core'), isEmpty);
    });

    test('未知 id 不报错', () async {
      final r = PluginRegistry(features: const [_Fake('a')]);
      expect(await r.enable('ghost'), isEmpty);
      expect(await r.disable('ghost'), isEmpty);
      expect(r.isEnabled('ghost'), isFalse);
    });
  });

  group('贡献点汇集', () {
    const fakes = [
      _Fake('nav-c', navOrder: 30),
      _Fake('nav-a', navOrder: 10),
      _Fake('nav-b', navOrder: 20),
      _Fake('tool-1', tool: true),
      _Fake('tile-late', tiles: ['晚'], settingsOrder: 70),
      _Fake('tile-early', tiles: ['早'], settingsOrder: 30),
    ];

    test('底栏页面按 order 排序，停用后消失', () async {
      final r = PluginRegistry(features: fakes);
      final tab = ValueNotifier<int>(0);
      expect(r.navPages(tab).map((e) => e.$2.label), [
        'nav-a',
        'nav-b',
        'nav-c',
      ]);
      await r.disable('nav-b');
      expect(r.navPages(tab).map((e) => e.$2.label), ['nav-a', 'nav-c']);
    });

    test('工具卡片只来自已启用的插件', () async {
      final r = PluginRegistry(features: fakes);
      expect(r.toolCards.map((t) => t.title), ['工具-tool-1']);
      await r.disable('tool-1');
      expect(r.toolCards, isEmpty);
    });

    testWidgets('设置条目按 settingsOrder 排序，停用后消失', (tester) async {
      final r = PluginRegistry(features: fakes);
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
      expect(r.settingsTiles(ctx).map((w) => (w as Text).data), ['早', '晚']);
      expect(
        r.settingsTileGroups(ctx).map((g) => g.$1),
        [30, 70],
        reason: '分组保留 settingsOrder，宿主要靠它插固定条目',
      );
      await r.disable('tile-early');
      expect(r.settingsTiles(ctx).map((w) => (w as Text).data), ['晚']);
    });

    testWidgets('迁移条目同样按 settingsOrder 排序，停用后消失', (tester) async {
      final r = PluginRegistry(
        features: const [
          _Fake('m-late', migrationTiles: ['晚'], settingsOrder: 60),
          _Fake('m-early', migrationTiles: ['早'], settingsOrder: 40),
          _Fake('m-none'),
        ],
      );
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
      expect(r.updateTiles(ctx).map((w) => (w as Text).data), ['迁移-早', '迁移-晚']);
      await r.disable('m-early');
      expect(r.updateTiles(ctx).map((w) => (w as Text).data), ['迁移-晚']);
    });
  });

  group('持久化与自愈', () {
    const fakeFeatures = [
      _Fake('lib'),
      _Fake('mid', deps: ['lib']),
      _Fake('core', core: true),
    ];

    /// 主题相关行为要带上真实主题包（core 自己不认识任何主题）。
    PluginRegistry make() =>
        PluginRegistry(features: fakeFeatures, themes: themes);

    test('启停与主题往返', () async {
      final a = make();
      await a.disable('lib');
      await a.setTheme(InkTheme.themeId);

      final b = make();
      await b.load();
      expect(b.isEnabled('lib'), isFalse);
      expect(b.isEnabled('mid'), isFalse); // 连带
      expect(b.theme.id, InkTheme.themeId);
      expect(b.loaded, isTrue);
    });

    test('已删插件留下的记录 / 未知主题被忽略，回落到默认主题', () async {
      SharedPreferences.setMockInitialValues({
        'plugin_disabled': ['ghost', 'core'],
        'plugin_theme': 'theme.ghost',
      });
      final r = make();
      await r.load();
      expect(r.enabled.length, 3, reason: 'ghost 忽略、core 核心不可停');
      expect(r.theme.id, GlassTheme.themeId);
    });

    test('启用的插件其硬依赖关着（旧数据）时，load 会把它一起关掉', () async {
      SharedPreferences.setMockInitialValues({
        'plugin_disabled': ['lib'],
      });
      final r = make();
      await r.load();
      expect(r.isEnabled('mid'), isFalse);
    });

    test('setTheme 不认识的 id 是空操作', () async {
      final r = make();
      await r.setTheme('theme.ghost');
      expect(r.theme.id, GlassTheme.themeId);
    });
  });

  group('工具排序', () {
    const fakes = [
      _Fake('a', tool: true),
      _Fake('b', tool: true),
      _Fake('c', tool: true),
    ];

    test('默认按清单（pubspec 依赖）顺序', () {
      final r = PluginRegistry(features: fakes);
      expect(r.toolCards.map((t) => t.title), ['工具-a', '工具-b', '工具-c']);
    });

    test('排过序的按用户顺序，没排到的排在后面且保持原有相对顺序', () async {
      final r = PluginRegistry(features: fakes);
      await r.setToolOrder(const ['c', 'a']);
      expect(r.toolCards.map((t) => t.title), ['工具-c', '工具-a', '工具-b']);
    });

    test('元素相同只是换了顺序，也要真的存下去（回归）', () async {
      final r = PluginRegistry(features: fakes);
      await r.setToolOrder(const ['b', 'a', 'c']);
      expect(r.toolCards.map((t) => t.title), ['工具-b', '工具-a', '工具-c']);
    });

    test('持久化；已删插件残留的 id 被忽略', () async {
      final a = PluginRegistry(features: fakes);
      await a.setToolOrder(const ['c', 'b', 'a', 'ghost']);
      final b = PluginRegistry(features: fakes);
      await b.load();
      expect(b.toolCards.map((t) => t.title), ['工具-c', '工具-b', '工具-a']);
    });

    test('清空顺序 = 回到清单顺序', () async {
      final r = PluginRegistry(features: fakes);
      await r.setToolOrder(const ['c', 'a']);
      await r.setToolOrder(const []);
      expect(r.toolCards.map((t) => t.title), ['工具-a', '工具-b', '工具-c']);
    });
  });

  group('工具卡片尺寸', () {
    const fakes = [_Fake('a', tool: true), _Fake('b', tool: true)];

    test('默认 2x3；设过的落盘、重开读回；恢复默认会删键', () async {
      final r = PluginRegistry(features: fakes);
      await r.load();
      expect(r.toolSize('a'), GridCardSize.standard);
      expect(r.hasCustomToolSizes, isFalse);

      await r.setToolSize('a', GridCardSize.wide);
      await r.setToolSize('b', GridCardSize.tall);
      expect(r.toolSize('a'), GridCardSize.wide);
      expect(r.toolSize('b'), GridCardSize.tall);
      expect(r.hasCustomToolSizes, isTrue);

      final sp = await SharedPreferences.getInstance();
      expect(jsonDecode(sp.getString('plugin_tool_sizes')!), {
        'a': '1x3',
        'b': '2x2',
      });
      final r2 = PluginRegistry(features: fakes);
      await r2.load();
      expect(r2.toolSize('a'), GridCardSize.wide, reason: '重启后读回');
      expect(r2.toolSize('b'), GridCardSize.tall);
      expect(
        r2.toolSize('ghost'),
        GridCardSize.standard,
        reason: '没设过的插件用默认尺寸',
      );

      // 改回默认 = 从表里删掉，不留一个和默认一样的条目
      await r2.setToolSize('a', GridCardSize.standard);
      expect(r2.toolSize('a'), GridCardSize.standard);
      expect(jsonDecode(sp.getString('plugin_tool_sizes')!), {'b': '2x2'});

      await r2.resetToolSizes();
      expect(r2.hasCustomToolSizes, isFalse);
      expect(sp.getString('plugin_tool_sizes'), isNull);
    });

    test('坏数据 / 已删插件 / 认不出的尺寸都不会把页面带崩', () async {
      SharedPreferences.setMockInitialValues({
        'plugin_tool_sizes': '{"a":"9x9","ghost":"1x3","b":"2x2"}',
      });
      final r = PluginRegistry(features: fakes);
      await r.load();
      expect(r.toolSize('a'), GridCardSize.standard, reason: '坏值回落默认');
      expect(r.toolSize('b'), GridCardSize.tall);
      expect(r.hasCustomToolSizes, isTrue, reason: '只剩 b 一条，默认值不占位');

      SharedPreferences.setMockInitialValues({'plugin_tool_sizes': '{oops'});
      final broken = PluginRegistry(features: fakes);
      await broken.load();
      expect(broken.hasCustomToolSizes, isFalse);
      expect(broken.toolSize('a'), GridCardSize.standard);
    });

    test('1x1 是最小尺寸：能落盘也能读回', () async {
      final r = PluginRegistry(features: fakes);
      await r.setToolSize('a', GridCardSize.single);
      final sp = await SharedPreferences.getInstance();
      expect(jsonDecode(sp.getString('plugin_tool_sizes')!), {'a': '1x1'});

      final r2 = PluginRegistry(features: fakes);
      await r2.load();
      expect(r2.toolSize('a'), GridCardSize.single);
    });
  });

  group('主题插件', () {
    test('每个主题的浅/深色板都取得出来，isDark 与请求一致', () {
      for (final t in themes) {
        for (final brightness in [Brightness.light, Brightness.dark]) {
          final p = t.palette(brightness);
          expect(p.isDark, brightness == Brightness.dark, reason: t.id);
          // 派生色板最容易漏的就是文字与强调色被写成半透明；玻璃主题深色主文字本就是白 95%，所以只要求足够实。
          expect(p.textPrimary.a, greaterThan(0.9), reason: '${t.id} 主文字色太透');
          expect(p.accent.a, greaterThan(0.9), reason: '${t.id} 强调色太透');
        }
      }
    });

    test('只有玻璃主题自带场景光斑', () {
      expect(const GlassTheme().wells(Brightness.light), isNotEmpty);
      expect(const GlassTheme().wells(Brightness.dark), isNotEmpty);
      expect(const InkTheme().wells(Brightness.light), isEmpty);
      expect(const BambooTheme().wells(Brightness.dark), isEmpty);
    });

    test('清单里每个主题的 id 唯一', () {
      final ids = themes.map((t) => t.id).toList();
      expect(ids.toSet().length, ids.length);
    });
  });

  group('AI 提供商（一家一个包，只选不关）', () {
    final reg = buildAppRegistry();

    test('真实清单里装了提供商：id 不重复、都带说明与基址、自检无告警', () {
      final providers = reg.providers;
      expect(providers.length, greaterThanOrEqualTo(3));
      expect(PluginRegistry.validateProviders(providers), isEmpty);
      expect(reg.problems, isEmpty);
      for (final p in providers.where((p) => !p.isCustom)) {
        expect(p.baseUrl, isNotEmpty, reason: p.id);
        expect(p.description, isNotEmpty, reason: p.id);
      }
    });

    test('id 重复会被自检报出来', () {
      final dup = PluginRegistry.validateProviders(const [
        _FakeProvider('x'),
        _FakeProvider('x'),
      ]);
      expect(dup, hasLength(1));
      expect(dup.single, contains('id 重复'));
    });

    test('没装那家就回退：第一个非自定义 → 只剩下自定义 → 兜底', () {
      final r = PluginRegistry(
        providers: const [
          _FakeProvider('a'),
          _FakeProvider('custom', custom: true),
        ],
      );
      expect(r.resolveProvider('a').id, 'a');
      expect(r.resolveProvider('ghost').id, 'a', reason: '回退到第一个能真正用的');
      expect(r.providerById('ghost'), isNull);

      final onlyCustom = PluginRegistry(
        providers: const [_FakeProvider('custom', custom: true)],
      );
      expect(onlyCustom.resolveProvider('ghost').id, 'custom');

      expect(
        PluginRegistry().resolveProvider('ghost').baseUrl,
        isEmpty,
        reason: '一个都没装 → 兜底提供商的空基址，ready 为假而不是崩',
      );
    });

    test('挑选用列表把内置的「自定义」排在最后', () {
      final r = PluginRegistry(
        providers: const [
          _FakeProvider('custom', custom: true),
          _FakeProvider('a'),
          _FakeProvider('b'),
        ],
      );
      expect(r.providerChoices.map((p) => p.id).toList(), ['a', 'b', 'custom']);
      expect(r.providerList.map((p) => p.id).toList(), ['a', 'b', 'custom']);
    });

    test('停用 / 启用一家：只影响它自己，AI 设置里不再列出', () async {
      final r = PluginRegistry(
        providers: const [
          _FakeProvider('a'),
          _FakeProvider('b'),
          _FakeProvider('custom', custom: true),
        ],
      );
      expect(r.enabledProviders.map((p) => p.id).toList(), [
        'a',
        'b',
        'custom',
      ]);

      await r.setProviderEnabled('a', false);
      expect(r.isProviderEnabled('a'), isFalse);
      expect(r.providerById('a'), isNotNull, reason: '停用 ≠ 没装：管理页还要显示这一行');
      expect(r.enabledProviders.map((p) => p.id).toList(), ['b', 'custom']);
      expect(r.providerChoices.map((p) => p.id).toList(), [
        'b',
        'custom',
      ], reason: 'AI 设置的选择器里不该出现停用的那家');
      expect(r.providerList.map((p) => p.id).toList(), [
        'a',
        'b',
        'custom',
      ], reason: '管理页连停用的一起列（那里要有开关）');
      expect(r.resolveProvider('a').id, 'b', reason: '停用的当没装：回退到启用中的');

      await r.setProviderEnabled('a', true);
      expect(r.isProviderEnabled('a'), isTrue);
      expect(r.resolveProvider('a').id, 'a');
    });

    test('停用状态会被持久化（与功能插件共用 plugin_disabled 键）', () async {
      SharedPreferences.setMockInitialValues({
        'plugin_disabled': ['a', 'ghost'],
      });
      final r = PluginRegistry(
        providers: const [_FakeProvider('a'), _FakeProvider('b')],
      );
      await r.load();
      expect(r.isProviderEnabled('a'), isFalse);
      expect(r.isProviderEnabled('b'), isTrue);
      expect(r.problems, isEmpty, reason: '残留的 ghost 不该报成清单问题');
    });

    test('全部停用 → 兜底提供商（空基址 → AI 判未配置，不崩）', () async {
      final r = PluginRegistry(
        providers: const [
          _FakeProvider('a'),
          _FakeProvider('custom', custom: true),
        ],
      );
      await r.setProviderEnabled('a', false);
      await r.setProviderEnabled('custom', false);
      expect(r.enabledProviders, isEmpty);
      expect(r.providerChoices, isEmpty);
      expect(r.resolveProvider('a').baseUrl, isEmpty);
    });

    test('声明 removable=false 的提供商不给停用', () async {
      final r = PluginRegistry(
        providers: const [_FakeProvider('a', removable: false)],
      );
      await r.setProviderEnabled('a', false);
      expect(r.isProviderEnabled('a'), isTrue);
    });
  });

  group('启动调度与资源归属', () {
    test('initAll 并发启动已启用插件，不被慢插件串行阻塞', () async {
      final events = <String>[];
      final gateA = Completer<void>();
      final gateB = Completer<void>();
      final a = _InitFake('a', events: events, gate: gateA);
      final b = _InitFake('b', events: events, gate: gateB);
      final r = PluginRegistry(features: [a, b]);
      final all = r.initAll();
      await Future<void>.delayed(Duration.zero);
      expect(events, ['start:a', 'start:b'], reason: '不能等 a 完成才启动 b');
      gateA.complete();
      await Future<void>.delayed(Duration.zero);
      expect(events, contains('done:a'));
      expect(events, isNot(contains('done:b')), reason: 'b 仍在等自己的异步初始化');
      gateB.complete();
      await all;
      expect(events, containsAll(['done:a', 'done:b']));
    });

    test('initAll 隔离单个插件异常，其他插件仍正常完成', () async {
      final events = <String>[];
      final broken = _InitFake('broken', events: events, fail: true);
      final healthy = _InitFake('healthy', events: events);
      final r = PluginRegistry(features: [broken, healthy]);
      await r.initAll();
      expect(
        events,
        containsAll(['start:broken', 'start:healthy', 'done:healthy']),
      );
      expect(events, isNot(contains('done:broken')));
    });

    test('单插件初始化幂等且一旦结束就可查询；失败也标记结束供页面降级', () async {
      final events = <String>[];
      final gate = Completer<void>();
      final slow = _InitFake('slow', events: events, gate: gate);
      final broken = _InitFake('broken', events: events, fail: true);
      final r = PluginRegistry(features: [slow, broken]);
      final a = r.ensureInitialized('slow');
      final b = r.ensureInitialized('slow');
      expect(identical(a, b), isTrue);
      expect(events.where((e) => e == 'start:slow'), hasLength(1));
      expect(r.isInitialized('slow'), isFalse);
      gate.complete();
      await a;
      expect(r.isInitialized('slow'), isTrue);
      await r.ensureInitialized('slow');
      expect(events.where((e) => e == 'start:slow'), hasLength(1));
      await r.ensureInitialized('broken');
      expect(r.isInitialized('broken'), isTrue);
    });

    test('生成清单：每个插件部件都能找到所属包，资源表只列真实存在的包', () {
      final r = buildAppRegistry();
      expect(r.featurePackages['activities'], 'plugin_activities');
      expect(r.featurePackages['ai'], 'plugin_ai');
      expect(r.providerPackages['custom'], 'plugin_ai');
      expect(r.providerPackages['deepseek'], 'plugin_ai_deepseek');
      expect(r.themePackages['theme.glass'], 'plugin_theme_glass');
      for (final p in r.features) {
        if (p.id == PluginIds.network || p.id == PluginIds.profile) continue;
        expect(r.featurePackages[p.id], isNotNull, reason: '功能 ${p.id} 缺包归属');
      }
      for (final pkg in [
        ...r.featurePackages.values,
        ...r.providerPackages.values,
        ...r.themePackages.values,
      ]) {
        expect(r.packagesWithTexts, contains(pkg), reason: '有部件却不装文案：$pkg');
      }
      expect(
        r.packagesWithConfig,
        isNot(contains('plugin_home_widget')),
        reason: '没有 config.json 的包不应被请求',
      );
      expect(r.packagesWithTexts, contains('plugin_home_widget'));
      expect(r.packagesWithConfig, contains('plugin_electricity'));
    });
  });

  group('能力注册表（插件之间只按 id 取能力）', () {
    test('真实清单：课表能取到 ai / reminder 的能力，且都来自对的那家', () {
      final r = buildAppRegistry();
      expect(r.capability<AiCapability>(PluginIds.ai), isA<AiCapability>());
      expect(
        r.capability<ReminderCapability>(PluginIds.reminder),
        isA<ReminderCapability>(),
      );
      expect(
        r.capability<AiCapability>(PluginIds.reminder),
        isNull,
        reason: '类型对不上也当没有',
      );
      expect(
        r.capability<AiCapability>('ghost'),
        isNull,
        reason: 'id 写错就当没有，不崩',
      );
      expect(r.problems, isEmpty);
    });

    test('提供方被停用 / 没装：查不到能力（调用方据此降级）', () async {
      final r = buildAppRegistry();
      final reminder = r.capability<ReminderCapability>(PluginIds.reminder);
      expect(reminder, isNotNull);

      await r.disable('reminder');
      expect(
        r.capability<ReminderCapability>(PluginIds.reminder),
        isNull,
        reason: '停用后取不到 → 课表页铃铛消失、课表存储不再排期',
      );

      await r.enable('reminder');
      expect(
        r.capability<ReminderCapability>(PluginIds.reminder),
        isNotNull,
        reason: '开回来就有',
      );
    });

    test('能力挂在不存在的插件 id 上：清单自检报出来', () {
      final r = PluginRegistry(
        features: const [_Fake('lib')],
        capabilities: const {PluginIds.ai: _FakeCapability()},
      );
      expect(r.problems, contains(contains('能力挂在不存在的插件 id 上：ai')));
    });
  });
}

/// 可观测启动时序 / 抛异常的测试插件。
class _InitFake extends _Fake {
  _InitFake(super.id, {required this.events, this.gate, this.fail = false});

  final List<String> events;
  final Completer<void>? gate;
  final bool fail;

  @override
  Future<void> init() async {
    events.add('start:$id');
    await gate?.future;
    if (fail) throw StateError('broken $id');
    events.add('done:$id');
  }
}

/// 测试用提供商：不碰任何真实包。
class _FakeProvider extends AiProviderPlugin {
  const _FakeProvider(this.id, {this.custom = false, this.removable = true});

  @override
  final String id;
  final bool custom;

  @override
  final bool removable;

  @override
  String get label => id;
  @override
  String get description => '说明 $id';
  @override
  String get baseUrl => custom ? '' : 'https://$id.example/v1';
  @override
  List<String> get models => const ['m'];
  @override
  String get defaultModel => 'm';
  @override
  String get docs => '';
  @override
  String get applyLabel => '申请 API Key';
  @override
  String get logo => '';
}

/// 测试用能力（不碰真实 AI/提醒实现）。
class _FakeCapability extends PluginCapability {
  const _FakeCapability();
}
