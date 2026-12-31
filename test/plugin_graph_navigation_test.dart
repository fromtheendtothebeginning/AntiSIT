import 'package:campus_core/campus_core.dart';
import 'package:campus_service/pages/plugin_graph_card.dart';
import 'package:campus_service/pages/plugin_manager_page.dart';
import 'package:campus_service/plugins/bootstrap.dart';
import 'package:campus_service/widgets/plugin_graph.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PluginRegistry.I = buildAppRegistry();
  });

  Future<void> pumpPage(WidgetTester tester, {double width = 390}) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: PluginManagerPage()));
    await tester.pumpAndSettle();
  }

  Finder node(String name) => find.descendant(
    of: find.byType(PluginGraphView),
    matching: find.text(name),
  );

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  test('同向关系合并但保留全部类型，反向关系独立显示', () {
    final graph = PluginGraph.fromRegistry(PluginRegistry.I);
    final tools = graph
        .neighbors('course_select', incoming: false)
        .singleWhere((n) => n.node.id == PluginIds.tools);
    expect(tools.kinds, {PluginRelation.required, PluginRelation.host});
    for (final incoming in [true, false]) {
      final reminder = graph
          .neighbors(PluginIds.timetable, incoming: incoming)
          .singleWhere((n) => n.node.id == PluginIds.reminder);
      expect(
        reminder.kinds.single,
        incoming ? PluginRelation.required : PluginRelation.optional,
      );
    }
  });

  testWidgets('窄屏仍能点到两排插件，箭头两端可互相跳转', (tester) async {
    await pumpPage(tester, width: 320);
    final center = tester.getCenter(node('课程表'));
    expect(tester.getCenter(node('抢课')).dy, lessThan(center.dy));
    expect(tester.getCenter(node('网络与登录')).dy, greaterThan(center.dy));
    expect(node('上课提醒'), findsNWidgets(2));
    expect(node('流体云课程通知'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(PluginGraphView),
        matching: find.byIcon(Icons.pause_circle_outline_rounded),
      ),
      findsOneWidget,
    );
    for (final label in ['抢课', '课程表', '网络与登录']) {
      final target = find
          .ancestor(of: node(label), matching: find.byType(InkWell))
          .first;
      expect(tester.getSize(target).shortestSide, greaterThanOrEqualTo(48));
    }
    await tap(tester, node('抢课'));
    expect(node('工具中心'), findsOneWidget);
    expect(node('上课提醒'), findsNothing);
    await tap(tester, node('课程表'));
    expect(node('上课提醒'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('关系过多时可以从完整分组查找，切换后仍能从图中启停', (tester) async {
    await pumpPage(tester);
    await tap(tester, node('网络与登录'));
    await tap(tester, find.textContaining('查看全部'));
    await tester.enterText(find.byType(TextField), 'timetable');
    await tester.pumpAndSettle();
    await tap(tester, find.text('课程表 → 网络与登录 · 必需依赖'));
    expect(node('上课提醒'), findsNWidgets(2));
    final toggle = find.descendant(
      of: find.byType(PluginGraphCard),
      matching: find.byType(Switch),
    );
    await tap(tester, toggle);
    expect(find.text('连带停用'), findsOneWidget);
    await tap(tester, find.text('取消'));
    expect(PluginRegistry.I.isEnabled(PluginIds.timetable), isTrue);
  });

  testWidgets('窄屏大字号自动减少每排数量，展开仍能选到其余插件', (tester) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
          child: Scaffold(
            body: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                PluginGraphCard(
                  registry: PluginRegistry.I,
                  selected: PluginIds.timetable,
                  onSelected: (_) {},
                  onToggleFeature: (_, _) async {},
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('查看全部 3 个'), findsNWidgets(2));
    await tap(tester, find.text('查看全部 3 个').first);
    expect(find.text('流体云课程通知 → 课程表 · 必需依赖'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('通过名字查找无连线的主题，空搜索结果可恢复，可原地切换主题', (tester) async {
    await pumpPage(tester);
    await tap(tester, find.byTooltip('查找插件'));
    await tester.enterText(find.byType(TextField), 'no-such-plugin');
    await tester.pumpAndSettle();
    expect(find.text('未找到匹配的插件'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '墨白');
    await tester.pumpAndSettle();
    await tap(
      tester,
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('墨白极简'),
      ),
    );
    expect(node('墨白极简'), findsOneWidget);
    expect(find.text('无关联插件'), findsOneWidget);
    await tap(tester, find.text('用这个主题'));
    expect(PluginRegistry.I.theme.name, '墨白极简');
    expect(find.text('用这个主题'), findsNothing);
  });

  testWidgets('全图按类型筛选，点选后返回对应插件', (tester) async {
    Finder tab(String label) =>
        find.descendant(of: find.byType(GlassTabs), matching: find.text(label));
    await pumpPage(tester);
    await tap(tester, find.text('全图'));
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(node('墨白极简'), findsOneWidget);
    await tap(tester, tab('工具挂载'));
    expect(node('墨白极简'), findsNothing);
    expect(node('网络与登录'), findsNothing);
    expect(node('工具中心'), findsOneWidget);
    await tap(tester, tab('可选依赖'));
    expect(node('AI 设置'), findsOneWidget);
    expect(node('网络与登录'), findsNothing);
    await tap(tester, tab('必需依赖'));
    await tap(tester, node('网络与登录'));
    expect(find.byType(InteractiveViewer), findsNothing);
    expect(find.textContaining('查看全部'), findsOneWidget);
    expect(
      tester
          .widget<Switch>(
            find.descendant(
              of: find.byType(PluginGraphCard),
              matching: find.byType(Switch),
            ),
          )
          .onChanged,
      isNull,
    );
  });
}
