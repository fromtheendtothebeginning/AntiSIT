import 'package:campus_core/campus_core.dart';
import 'package:campus_service/pages/home_page.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_theme_glass/plugin_theme_glass.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ProbePlugin extends FeaturePlugin {
  _ProbePlugin(this.id, this.label, this.order, this.events);

  @override
  final String id;
  final String label;
  final int order;
  final List<String> events;

  @override
  String get name => '插件$id';
  @override
  String get description => '测试插件';

  @override
  List<PluginNavItem> navItems(
    PluginRegistry registry,
    ValueListenable<int> tab,
  ) => [
    PluginNavItem(
      icon: Icons.home_outlined,
      activeIcon: Icons.home,
      label: label,
      order: order,
      build: (_) => _ProbePage(id: id, events: events),
    ),
  ];
}

class _ProbePage extends StatefulWidget {
  const _ProbePage({required this.id, required this.events});

  final String id;
  final List<String> events;

  @override
  State<_ProbePage> createState() => _ProbePageState();
}

class _ProbePageState extends State<_ProbePage> {
  @override
  void initState() {
    super.initState();
    widget.events.add('init:${widget.id}');
  }

  @override
  void dispose() {
    widget.events.add('dispose:${widget.id}');
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Center(child: Text('内容${widget.id}'));
}

class _PrefetchProbe extends FeaturePlugin {
  _PrefetchProbe(this.id, this.counts);

  @override
  final String id;
  final Map<String, int> counts;

  @override
  String get name => '预取$id';
  @override
  String get description => '测试预取';

  @override
  Future<void> prefetch() async {
    counts[id] = (counts[id] ?? 0) + 1;
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppState.I.demo = false;
  });

  testWidgets('首帧只实体化当前页与相邻页，切到更远的页再建并保持状态', (tester) async {
    final events = <String>[];
    PluginRegistry.I = PluginRegistry(
      features: [
        _ProbePlugin('a', '一', 10, events),
        _ProbePlugin('b', '二', 20, events),
        _ProbePlugin('c', '三', 30, events),
        _ProbePlugin('d', '四', 40, events),
      ],
      themes: const [GlassTheme()],
    );
    await tester.pumpWidget(const MaterialApp(home: HomePage()));
    await tester.pumpAndSettle();

    expect(events.where((e) => e == 'init:a'), hasLength(1));
    expect(
      events.where((e) => e == 'init:b'),
      hasLength(1),
      reason: '相邻页预先建好供横滑',
    );
    expect(events, isNot(contains('init:c')), reason: '第三页首帧不构建');
    expect(events, isNot(contains('init:d')), reason: '第四页首帧不构建');
    expect(find.text('内容c', skipOffstage: false), findsNothing);
    expect(find.text('内容d', skipOffstage: false), findsNothing);
    expect(find.text('内容a'), findsOneWidget);

    await tester.tap(find.text('四'));
    await tester.pumpAndSettle();
    expect(events.where((e) => e == 'init:c'), hasLength(1));
    expect(events.where((e) => e == 'init:d'), hasLength(1));
    expect(find.text('内容d'), findsOneWidget);
    expect(find.text('内容c', skipOffstage: false), findsOneWidget);

    await tester.tap(find.text('一'));
    await tester.pumpAndSettle();
    expect(
      events.where((e) => e == 'init:a'),
      hasLength(1),
      reason: '回到第一页不重建 State',
    );
    expect(events, isNot(contains('dispose:a')), reason: '建过的页面留在树里保持状态');
    expect(find.text('内容a'), findsOneWidget);
    expect(
      find.text('内容c', skipOffstage: false),
      findsOneWidget,
      reason: '离开的页仍留在树里 Offstage',
    );
  });

  test('工具速览预取并发或重复调用只真正跑一次', () async {
    final counts = <String, int>{};
    final reg = PluginRegistry(
      features: [_PrefetchProbe('a', counts), _PrefetchProbe('b', counts)],
      themes: const [GlassTheme()],
    );
    await Future.wait([reg.prefetchTools(), reg.prefetchTools()]);
    await reg.prefetchTools();
    expect(counts, {'a': 1, 'b': 1});
  });
}
