import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_timetable/plugin_timetable.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 截图里第 16 周顶部两块正常，正文却整块灰白。根因是放假列拿到空列表后，
/// 排序的级联仍对它调用 sort：不可变列表抛 UnsupportedError，分页子树在发布版
/// 被渲染成灰块。有调休的课表在当天没有课时最容易撞上，不能再回归。
void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppState.I.load();
    AppState.I.demo = false;
    AppState.I.mode = AppMode.server;
    TimetableStore.instance.semesters = {};
    TimetableStore.instance.active = '';
  });

  testWidgets('窄屏切周不重建顶部，日视图跨周后一次布局容纳最长的一天', (tester) async {
    final now = DateTime.now();
    final monday = now.subtract(Duration(days: now.weekday - 1));
    final (xnm, xqm) = AppState.inferSemester(now);
    final tt = SemesterTt(
      startDate: TimetableStore.iso(monday),
      weekCount: 3,
      courses: [
        for (var i = 0; i < 8; i++)
          TtCourse(
            id: 'c$i',
            name: '跨周课程$i',
            day: 0,
            slotStart: i,
            slotEnd: i,
            weekType: 'all',
            weekStart: 3,
            weekEnd: 3,
          ),
      ],
    );
    TimetableStore.instance
      ..semesters = {'$xnm-$xqm': tt}
      ..loaded = true;
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: TimetablePage()));
    await tester.pumpAndSettle();
    final header = tester.widget<AppBar>(find.byType(AppBar));
    await tester.tap(find.byIcon(Icons.chevron_right));
    await tester.pumpAndSettle();
    expect(tester.widget<AppBar>(find.byType(AppBar)), same(header));
    await tester.tap(find.byIcon(Icons.calendar_view_day_rounded));
    await tester.pumpAndSettle();
    final pager = find.byType(PageView);
    final controller = tester.widget<PageView>(pager).controller!;
    expect(controller.page, 7 + now.weekday - 1);
    final short = tester.getSize(pager).height;
    controller.jumpToPage(14);
    await tester.pump();
    final tall = tester.getSize(pager).height;
    expect(tall, greaterThan(short));
    expect(find.text('跨周课程7'), findsOneWidget);
    expect(
      tester.getBottomLeft(find.text('跨周课程7')).dy,
      lessThan(tester.getBottomLeft(pager).dy),
    );
    controller.jumpToPage(15);
    await tester.pump();
    expect(tester.getSize(pager).height, tall);
    expect(find.text('跨周课程7'), findsNothing);
    await tester.tap(find.byIcon(Icons.calendar_view_week_rounded));
    await tester.pumpAndSettle();
    expect(tester.widget<PageView>(pager).controller!.page, 2);
  });

  testWidgets('同周补课按实际列显示，停掉当天原课后周视图和日视图都不串课', (tester) async {
    final now = DateTime.now();
    final day = now.weekday - 1;
    final monday = now.subtract(Duration(days: day));
    final other = (day + 1) % 7;
    final (xnm, xqm) = AppState.inferSemester(now);
    final c = TtCourse(
      id: 'base',
      name: '仅补课列有课',
      day: day,
      slotStart: 0,
      slotEnd: 1,
      weekType: 'all',
      weekStart: 1,
      weekEnd: 2,
    );
    final tt = SemesterTt(
      startDate: TimetableStore.iso(monday),
      weekCount: 2,
      courses: [c],
      adjustments: [
        TtAdjust(
          date: TimetableStore.iso(monday.add(Duration(days: other))),
          type: 'follow',
          day: day,
        ),
      ],
      courseChanges: [
        TtCourseChange(
          id: 'cancel',
          groupId: 'manual',
          kind: 'cancel',
          sourceDate: TimetableStore.iso(now),
          source: TtCourseRef.of(c),
        ),
      ],
    );
    TimetableStore.instance
      ..semesters = {'$xnm-$xqm': tt}
      ..loaded = true;
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: TimetablePage()));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tt-course-base')), findsOneWidget);
    await tester.tap(find.byIcon(Icons.calendar_view_day_rounded));
    await tester.pumpAndSettle();
    expect(find.text(c.name), findsNothing);
    tt.courseChanges.clear();
    await TimetableStore.instance.save();
    await tester.pumpAndSettle();
    expect(find.text(c.name), findsWidgets, reason: '保存后应立即恢复今天的课');
  });

  testWidgets('有节假日放假列时整周网格仍能渲染其他日期的课程', (tester) async {
    final now = DateTime.now();
    // day 从周一算起。固定倒推三天会让周三的放假列和测试课程都落在第 4 列。
    final start = now.subtract(Duration(days: now.weekday - DateTime.monday));
    final (xnm, xqm) = AppState.inferSemester(now);
    final key = '$xnm-$xqm';
    final otherDay = now.weekday % 7; // 周一=0；取另一列，保证不是今天
    TimetableStore.instance.semesters = {
      key: SemesterTt(
        startDate: TimetableStore.iso(start),
        weekCount: 20,
        adjustments: [TtAdjust(date: TimetableStore.iso(now), type: 'off')],
        courses: [
          TtCourse(
            id: 'visible',
            name: '放假列之外仍要显示的课',
            day: otherDay,
            slotStart: 0,
            slotEnd: 1,
            weekType: 'all',
            weekStart: 1,
            weekEnd: 20,
            place: '一教A101',
            teachers: '测试教师',
          ),
        ],
      ),
    };
    TimetableStore.instance.active = key;
    TimetableStore.instance.loaded = true;
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MaterialApp(home: TimetablePage()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('tt-course-visible')), findsOneWidget);
    expect(find.text('放假列之外仍要显示的课'), findsWidgets);
  });
}
