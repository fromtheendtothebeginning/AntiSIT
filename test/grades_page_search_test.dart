import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_grades/plugin_grades.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> row({
  required String kcmc,
  required String type,
  required String? teacher,
  required String xnmmc,
  required String xqmmc,
  String? cj = '90',
}) => {
  'kcmc': kcmc,
  'cj': cj,
  'xf': '3.0',
  'jd': 4.0,
  'xfjd': 12.0,
  'kclbmc': type,
  'kcxzmc': '主修',
  'khfsmc': '考试',
  'jsxm': teacher,
  'xnmmc': xnmmc,
  'xqmmc': xqmmc,
  'xnm': xnmmc.substring(0, 4),
  'xqm': xqmmc == '12' ? '12' : '3',
  'kch': 'B1221031',
  'jxbmc': '2501387',
  'kkbmmc': '测试学院',
  'jxb_id': 'demo-jxb-$kcmc',
  'xh_id': 'demo-xh-1',
};

const terms = [
  {'xnm': '2025', 'xqm': '3', 'xnmmc': '2025-2026学年', 'xqmmc': '第一学期'},
  {'xnm': '2025', 'xqm': '12', 'xnmmc': '2025-2026学年', 'xqmmc': '第二学期'},
  {'xnm': '2026', 'xqm': '3', 'xnmmc': '2026-2027学年', 'xqmmc': '第一学期'},
];

List<Map<String, dynamic>> initialRows() => [
  row(
    kcmc: '高等数学(上)',
    type: '必修',
    teacher: '张老师;李老师',
    xnmmc: '2025-2026学年',
    xqmmc: '3',
    cj: '92',
  ),
  row(
    kcmc: '大学英语(一)',
    type: '选修',
    teacher: '李老师',
    xnmmc: '2025-2026学年',
    xqmmc: '12',
    cj: '88',
  ),
  row(
    kcmc: '线性代数',
    type: '必修',
    teacher: '王老师',
    xnmmc: '2026-2027学年',
    xqmmc: '3',
    cj: '85',
  ),
];

List<Map<String, dynamic>> nextRows() => [
  row(
    kcmc: '大学英语(一)',
    type: '通识选修课',
    teacher: '李老师',
    xnmmc: '2026-2027学年',
    xqmmc: '3',
    cj: '89',
  ),
  row(
    kcmc: '程序设计基础',
    type: '选修',
    teacher: '李老师',
    xnmmc: '2026-2027学年',
    xqmmc: '3',
    cj: '95',
  ),
];

Map<String, dynamic> dataOf(
  List<Map<String, dynamic>> rows, {
  double? gpa = 4.0,
  List<Map<String, dynamic>> termList = terms,
}) => {'grades': rows, 'gpa': gpa, 'count': rows.length, 'terms': termList};

Map<String, dynamic> apiOf(
  List<Map<String, dynamic>> rows, {
  double? gpa = 4.0,
}) => {'data': dataOf(rows, gpa: gpa)};

Future<void> pumpGrades(
  WidgetTester tester, {
  GradesLoader? loader,
  List<Map<String, dynamic>>? cached,
}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  AppState.I.demo = true;
  AppState.I.autoRefreshTools = false;
  addTearDown(() {
    AppState.I.demo = false;
    AppState.I.autoRefreshTools = true;
  });
  if (cached != null) {
    await ToolPageCache.write('grades:v2:all:all', {'data': dataOf(cached)});
  }
  await tester.pumpWidget(
    MaterialApp(
      home: GradesPage(
        loadGrades:
            loader ??
            ({String? xnm, String? xqm, required bool force}) async =>
                apiOf(initialRows()),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> chooseFilter(WidgetTester tester, Key chip, String option) async {
  await tester.tap(find.byKey(chip));
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(ListTile, option));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('关键字跨课程、教师、学期与类型匹配，可清除且不误报原始空成绩', (tester) async {
    await pumpGrades(tester, cached: initialRows());
    expect(find.text('教师：张老师、李老师'), findsOneWidget);
    expect(find.text('教师：李老师'), findsOneWidget);
    expect(find.text('教师：王老师'), findsOneWidget);
    expect(find.text('共 3 门 · 满分绩点 5.0'), findsOneWidget);
    final field = find.byKey(const ValueKey('grades-search-field'));
    expect(field, findsOneWidget);
    expect(find.text('搜索课程 / 类型 / 教师 / 学期'), findsOneWidget);

    await tester.enterText(field, '张老师');
    await tester.pump();
    expect(find.text('高等数学(上)'), findsOneWidget);
    expect(find.text('大学英语(一)'), findsNothing);
    expect(find.text('线性代数'), findsNothing);
    expect(find.text('显示 1 / 共 3 门'), findsOneWidget);

    await tester.enterText(field, '2025-2026');
    await tester.pump();
    expect(find.text('高等数学(上)'), findsOneWidget);
    expect(find.text('大学英语(一)'), findsOneWidget);
    expect(find.text('线性代数'), findsNothing);
    expect(find.text('显示 2 / 共 3 门'), findsOneWidget);

    await tester.enterText(field, '必修 线性');
    await tester.pump();
    expect(find.text('高等数学(上)'), findsNothing);
    expect(find.text('大学英语(一)'), findsNothing);
    expect(find.text('线性代数'), findsOneWidget);

    await tester.enterText(field, '完全不存在的课程');
    await tester.pump();
    expect(find.text('没有符合条件的成绩'), findsOneWidget);
    expect(find.text('暂无成绩记录'), findsNothing);
    expect(field, findsOneWidget);
    expect(find.byKey(const ValueKey('grades-type-filter')), findsOneWidget);
    expect(find.text('显示 0 / 共 3 门'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('grades-search-clear')));
    await tester.pump();
    expect(find.text('没有符合条件的成绩'), findsNothing);
    expect(find.textContaining('高等数学'), findsOneWidget);
    expect(find.text('大学英语(一)'), findsOneWidget);
    expect(find.text('线性代数'), findsOneWidget);
    expect(find.text('共 3 门 · 满分绩点 5.0'), findsOneWidget);

    // 过滤只改展示，点开成绩仍能进入原来的详情弹层。
    await tester.tap(find.text('高等数学(上)'));
    await tester.pumpAndSettle();
    expect(find.text('成绩详情'), findsOneWidget);
  });

  testWidgets('类型与教师精确筛选可叠加、选项来自完整原始成绩，清除后恢复', (tester) async {
    await pumpGrades(tester, cached: initialRows());
    await chooseFilter(tester, const ValueKey('grades-type-filter'), '选修');
    expect(find.text('类型：选修'), findsOneWidget);
    expect(find.text('大学英语(一)'), findsOneWidget);
    expect(find.text('高等数学(上)'), findsNothing);
    expect(find.text('线性代数'), findsNothing);
    expect(find.text('显示 1 / 共 3 门'), findsOneWidget);

    // 即使当前只显示选修，教师面板仍列出原始成绩里的所有教师。
    await tester.tap(find.byKey(const ValueKey('grades-teacher-filter')));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ListTile, '张老师'), findsOneWidget);
    expect(find.widgetWithText(ListTile, '王老师'), findsOneWidget);
    await tester.tap(find.widgetWithText(ListTile, '张老师'));
    await tester.pumpAndSettle();
    expect(find.text('类型：选修'), findsOneWidget);
    expect(find.text('教师：张老师'), findsOneWidget);
    expect(find.text('没有符合条件的成绩'), findsOneWidget);
    expect(find.text('暂无成绩记录'), findsNothing);
    expect(find.byKey(const ValueKey('grades-search-field')), findsOneWidget);
    expect(find.byKey(const ValueKey('grades-type-filter')), findsOneWidget);
    expect(find.text('显示 0 / 共 3 门'), findsOneWidget);

    await chooseFilter(tester, const ValueKey('grades-type-filter'), '全部类型');
    expect(find.text('类型：全部'), findsOneWidget);
    expect(find.text('教师：张老师'), findsOneWidget);
    expect(find.text('高等数学(上)'), findsOneWidget);
    expect(find.text('大学英语(一)'), findsNothing);

    await chooseFilter(tester, const ValueKey('grades-teacher-filter'), '全部教师');
    expect(find.text('教师：全部'), findsOneWidget);
    expect(find.text('高等数学(上)'), findsOneWidget);
    expect(find.text('大学英语(一)'), findsOneWidget);
    expect(find.text('线性代数'), findsOneWidget);
    expect(find.text('共 3 门 · 满分绩点 5.0'), findsOneWidget);
  });

  testWidgets('切换学期重新加载时清空类型与教师，但保留搜索词', (tester) async {
    final calls = <String>[];
    Future<Map<String, dynamic>> loader({
      String? xnm,
      String? xqm,
      required bool force,
    }) async {
      calls.add('$xnm|$xqm|$force');
      return apiOf(nextRows());
    }

    await pumpGrades(tester, cached: initialRows(), loader: loader);
    await chooseFilter(tester, const ValueKey('grades-type-filter'), '必修');
    await chooseFilter(tester, const ValueKey('grades-teacher-filter'), '张老师');
    await tester.enterText(
      find.byKey(const ValueKey('grades-search-field')),
      '大学英语',
    );
    await tester.pump();
    expect(find.text('没有符合条件的成绩'), findsOneWidget);

    await chooseFilter(
      tester,
      const ValueKey('grades-term-filter'),
      '2026-2027学年 · 第一学期',
    );
    expect(calls, ['2026|3|false']);
    expect(find.text('类型：全部'), findsOneWidget);
    expect(find.text('教师：全部'), findsOneWidget);
    expect(find.text('学期：2026-2027学年 · 第一学期'), findsOneWidget);
    final field = tester.widget<TextField>(
      find.byKey(const ValueKey('grades-search-field')),
    );
    expect(field.controller?.text, '大学英语');
    expect(find.text('大学英语(一)'), findsOneWidget);
    expect(find.text('程序设计基础'), findsNothing);
    expect(find.text('显示 1 / 共 2 门'), findsOneWidget);
  });

  testWidgets('刷新后清理已不存在的筛选项；刷新失败保留旧成绩和当前筛选', (tester) async {
    var mode = 'prune';
    var calls = 0;
    final forced = <bool>[];
    Future<Map<String, dynamic>> loader({
      String? xnm,
      String? xqm,
      required bool force,
    }) async {
      calls++;
      forced.add(force);
      if (mode == 'fail') throw ApiError('网络不可用');
      return apiOf(nextRows());
    }

    await pumpGrades(tester, cached: initialRows(), loader: loader);
    await chooseFilter(tester, const ValueKey('grades-type-filter'), '必修');
    await chooseFilter(tester, const ValueKey('grades-teacher-filter'), '张老师');
    expect(find.text('高等数学(上)'), findsOneWidget);
    expect(find.text('线性代数'), findsNothing);

    tester.widget<ToolRefreshBar>(find.byType(ToolRefreshBar)).onRefresh();
    await tester.pump();
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(forced, [true]);
    // 新成绩里没有张老师和“必修”之外的原始选项：两个本地筛选自动回到全部。
    expect(find.text('类型：全部'), findsOneWidget);
    expect(find.text('教师：全部'), findsOneWidget);
    expect(find.text('高等数学(上)'), findsNothing);
    expect(find.text('大学英语(一)'), findsOneWidget);
    expect(find.text('程序设计基础'), findsOneWidget);
    expect(find.text('共 2 门 · 满分绩点 5.0'), findsOneWidget);

    await chooseFilter(tester, const ValueKey('grades-type-filter'), '选修');
    expect(find.text('类型：选修'), findsOneWidget);
    expect(find.text('程序设计基础'), findsOneWidget);
    expect(find.text('大学英语(一)'), findsNothing);
    expect(find.text('显示 1 / 共 2 门'), findsOneWidget);
    mode = 'fail';
    tester.widget<ToolRefreshBar>(find.byType(ToolRefreshBar)).onRefresh();
    await tester.pump();
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.text('类型：选修'), findsOneWidget);
    expect(find.text('程序设计基础'), findsOneWidget);
    expect(find.text('大学英语(一)'), findsNothing);
    expect(find.text('显示 1 / 共 2 门'), findsOneWidget);
  });

  testWidgets('汇总绩点不可用时显示占位，不伪装成 0.0', (tester) async {
    await pumpGrades(
      tester,
      loader: ({String? xnm, String? xqm, required bool force}) async =>
          apiOf(initialRows(), gpa: null),
    );
    expect(find.text('—'), findsOneWidget);
    expect(find.text('0.0'), findsNothing);
  });
}
