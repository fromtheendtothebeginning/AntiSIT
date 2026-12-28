import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_timetable/plugin_timetable.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 「课表调整」二级页：规则清单 / 删除 / 手动添加 / 校历识别入口的可用性；
/// 以及「不带学期进来时改的是课表最近显示过的那个学期」。
void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppState.I.load();
    TimetableStore.instance.semesters = {};
    TimetableStore.instance.active = '';
    PluginRegistry.I = PluginRegistry(features: const [TimetablePlugin()]);
  });

  /// 建好目标学期（默认设了起点），返回供用例继续塞规则。
  SemesterTt seed({String startDate = '2025-09-01'}) {
    final tt = TimetableStore.instance.semester('2026', '3');
    tt.startDate = startDate;
    tt.weekCount = 18;
    return tt;
  }

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(home: TimetableAdjustPage(semesterKey: '2026-3')),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('空状态：三块卡片都在，AI 没配置时按钮点不动', (tester) async {
    seed();
    await open(tester);

    expect(find.text('课表调整'), findsOneWidget, reason: '页面标题');
    expect(find.text('调休规则'), findsOneWidget);
    expect(find.text('暂无调休规则'), findsOneWidget);
    expect(find.text('添加规则'), findsNWidgets(2), reason: '卡片标题 + 按钮');
    expect(find.text('AI识别'), findsOneWidget);
    expect(find.text('选择校历截图'), findsOneWidget);
    expect(find.text('未配置 AI：到「我的 → AI 设置」填识图模型后可用'), findsOneWidget);

    // `OutlinedButton.icon` 是 OutlinedButton 的私有子类，byType 匹配不到。
    final aiButton = tester.widget<OutlinedButton>(
      find.ancestor(
        of: find.text('选择校历截图'),
        matching: find.byWidgetPredicate((w) => w is OutlinedButton),
      ),
    );
    expect(aiButton.onPressed, isNull, reason: '没有 AI 能力时别让点了再空指针');
    expect(find.text('导入 Excel 表格'), findsOneWidget);
    final excelButton = tester.widget<OutlinedButton>(
      find.ancestor(
        of: find.text('导入 Excel 表格'),
        matching: find.byWidgetPredicate((w) => w is OutlinedButton),
      ),
    );
    expect(excelButton.onPressed, isNotNull, reason: 'Excel 在本机解析，不依赖 AI 配置');
    expect(find.textContaining('仅支持 .xlsx'), findsOneWidget);
  });

  testWidgets('规则清单：放假 / 调课文案与日期，删除后同步到 store', (tester) async {
    final tt = seed();
    tt.adjustments = [
      TtAdjust(date: '2025-10-01', type: 'off'),
      TtAdjust(date: '2025-10-11', type: 'follow', day: 2),
    ];
    await open(tester);

    expect(find.text('放假（当天无课）'), findsOneWidget);
    expect(find.text('按周三的课表上课'), findsOneWidget);
    expect(find.text('2025-10-01'), findsOneWidget);
    expect(find.text('2025-10-11'), findsOneWidget);
    expect(find.text('2 条调休规则'), findsOneWidget);

    await tester.tap(find.byTooltip('删除这条规则').first);
    await tester.pumpAndSettle();

    expect(find.text('2025-10-01'), findsNothing);
    expect(find.text('1 条调休规则'), findsOneWidget);
    expect(tt.adjustments.length, 1);
    expect(tt.adjustments.single.date, '2025-10-11', reason: '删的是按日期主键那一条');
  });

  testWidgets('没设学期起点：给警示、不给识别（先在学期设置里填起点）', (tester) async {
    seed(startDate: '');
    await open(tester);

    expect(find.textContaining('请先在「学期设置」里设定学期起点'), findsOneWidget);
    final aiButton = tester.widget<OutlinedButton>(
      find.ancestor(
        of: find.text('选择校历截图'),
        matching: find.byWidgetPredicate((w) => w is OutlinedButton),
      ),
    );
    expect(aiButton.onPressed, isNull, reason: '没起点识别出来的日期也对不上周次');
  });

  testWidgets('不带学期进来：改的是课表最近显示过的那个学期', (tester) async {
    final tt = TimetableStore.instance.semester('2026', '3');
    tt.startDate = '2025-09-01';
    tt.adjustments = [TtAdjust(date: '2025-10-01', type: 'off')];
    TimetableStore.instance.active = '2026-3';
    await tester.pumpWidget(const MaterialApp(home: TimetableAdjustPage()));
    await tester.pumpAndSettle();

    expect(find.text('2025-10-01'), findsOneWidget);
    expect(find.text('1 条调休规则'), findsOneWidget);
  });
}
