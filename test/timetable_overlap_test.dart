import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_timetable/plugin_timetable.dart';
import 'package:plugin_timetable/timetable_geometry.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 周视图同一列里时间重叠的课程 / 日程并排分栏，不能再叠在一起。
void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppState.I.load();
    AppState.I.dimCompleted = false;
    TimetableStore.instance.semesters = {};
    TimetableStore.instance.active = '';
  });

  test('分栏算法：首尾相接不算重叠，链式重叠复用栏位', () {
    final touching = assignTtLanes([(540, 600), (600, 660)]);
    expect(touching.map((e) => e.lane), [0, 0]);
    expect(touching.map((e) => e.lanes), [1, 1]);

    // A(0-100) / B(10-200) 重叠；C(150-250) 只和 B 重叠，可以回到 A 的栏位。
    final chain = assignTtLanes([(0, 100), (10, 200), (150, 250)]);
    expect(chain.map((e) => e.lane), [0, 1, 0]);
    expect(chain.map((e) => e.lanes), [2, 2, 2]);

    // 三块两两重叠：三栏。
    final triple = assignTtLanes([(500, 660), (550, 710), (615, 770)]);
    expect(triple.map((e) => e.lane), [0, 1, 2]);
    expect(triple.map((e) => e.lanes), [3, 3, 3]);

    // 完全不重叠的各自整栏。
    final apart = assignTtLanes([(500, 560), (600, 660)]);
    expect(apart.map((e) => e.lanes), [1, 1]);
  });

  int dayIndex() {
    final start = DateTime.now().subtract(const Duration(days: 3));
    return start.add(const Duration(days: 2)).weekday - 1;
  }

  void setSemester({
    required List<TtCourse> courses,
    List<TtEvent> events = const [],
  }) {
    final now = DateTime.now();
    final start = now.subtract(const Duration(days: 3));
    final (xnm, xqm) = AppState.inferSemester(now);
    final key = '$xnm-$xqm';
    TimetableStore.instance.semesters = {
      key: SemesterTt(
        startDate: TimetableStore.iso(start),
        weekCount: 20,
        courses: courses,
        events: events,
      ),
    };
    TimetableStore.instance.active = key;
  }

  TtCourse course({
    required String id,
    required String name,
    int slotStart = 0,
    int slotEnd = 1,
    String weekType = 'all',
    int weekStart = 1,
    int weekEnd = 20,
    String place = '一教A101',
    String teachers = '张三',
  }) => TtCourse(
    id: id,
    name: name,
    day: dayIndex(),
    slotStart: slotStart,
    slotEnd: slotEnd,
    weekType: weekType,
    weekStart: weekStart,
    weekEnd: weekEnd,
    place: place,
    teachers: teachers,
  );

  TtEvent event({
    required String id,
    required String name,
    required String start,
    required String end,
  }) => TtEvent(
    id: id,
    name: name,
    date: TimetableStore.iso(
      DateTime.now()
          .subtract(const Duration(days: 3))
          .add(const Duration(days: 2)),
    ),
    start: start,
    end: end,
  );

  Future<void> pumpTimetable(
    WidgetTester tester, {
    Size size = const Size(1080, 1920),
    double dpr = 2,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = dpr;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: TimetablePage()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  Rect rectOf(WidgetTester tester, String key) =>
      tester.getRect(find.byKey(ValueKey('tt-course-$key')));

  testWidgets('两门课同一节次：并排两栏，矩形不相交', (tester) async {
    setSemester(
      courses: [
        course(id: 'a', name: '行业交际英语', slotStart: 0, slotEnd: 1),
        course(id: 'b', name: '高等数学', slotStart: 0, slotEnd: 1),
      ],
    );
    await pumpTimetable(tester);
    final a = rectOf(tester, 'a');
    final b = rectOf(tester, 'b');
    expect(find.text('行业交际英语'), findsWidgets);
    expect(find.text('高等数学'), findsWidgets);
    expect(a.overlaps(b), isFalse);
    expect(a.width, lessThan(60));
    expect(tester.takeException(), isNull);
  });

  testWidgets('同开始不同结束节次（1-2 与 1-3）：共享区间分栏，短块不被盖住', (tester) async {
    setSemester(
      courses: [
        course(id: 'short', name: '短课程', slotStart: 0, slotEnd: 1),
        course(id: 'long', name: '长课程', slotStart: 0, slotEnd: 2),
      ],
    );
    await pumpTimetable(tester);
    final s = rectOf(tester, 'short');
    final l = rectOf(tester, 'long');
    expect(s.top, closeTo(l.top, 0.5));
    expect(l.bottom, greaterThan(s.bottom));
    expect(s.overlaps(l), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('三块链式重叠：三栏等宽，两两不相交', (tester) async {
    setSemester(
      courses: [
        course(id: 'a', name: '课程甲', slotStart: 0, slotEnd: 2),
        course(id: 'b', name: '课程乙', slotStart: 1, slotEnd: 3),
        course(id: 'c', name: '课程丙', slotStart: 2, slotEnd: 4),
      ],
    );
    await pumpTimetable(tester);
    final a = rectOf(tester, 'a');
    final b = rectOf(tester, 'b');
    final c = rectOf(tester, 'c');
    expect(a.overlaps(b), isFalse);
    expect(a.overlaps(c), isFalse);
    expect(b.overlaps(c), isFalse);
    expect(a.width, closeTo(b.width, 0.5));
    expect(b.width, closeTo(c.width, 0.5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('相邻不重叠（1-2 节与 3-4 节）：保持整列宽', (tester) async {
    setSemester(
      courses: [
        course(id: 'a', name: '上午课', slotStart: 0, slotEnd: 1),
        course(id: 'b', name: '下午课', slotStart: 2, slotEnd: 3),
      ],
    );
    await pumpTimetable(tester);
    final a = rectOf(tester, 'a');
    final b = rectOf(tester, 'b');
    expect(a.left, closeTo(b.left, 0.5));
    expect(a.width, closeTo(b.width, 0.5));
    expect(a.overlaps(b), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('课程与日程时间重叠：一起分栏', (tester) async {
    setSemester(
      courses: [course(id: 'c', name: '高数课', slotStart: 0, slotEnd: 1)],
      events: [event(id: 'e', name: '课程冲突日程', start: '09:00', end: '10:00')],
    );
    await pumpTimetable(tester);
    final c = rectOf(tester, 'c');
    final e = tester.getRect(find.byKey(const ValueKey('tt-event-e')));
    expect(c.overlaps(e), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('不同周次的课不同时出现：当前周保持整列宽', (tester) async {
    setSemester(
      courses: [
        course(
          id: 'odd',
          name: '单周课',
          slotStart: 0,
          slotEnd: 1,
          weekType: 'odd',
        ),
        course(
          id: 'even',
          name: '双周课',
          slotStart: 0,
          slotEnd: 1,
          weekType: 'even',
        ),
        course(id: 'other', name: '邻节课', slotStart: 2, slotEnd: 3),
      ],
    );
    await pumpTimetable(tester);
    // 第 1 周只显示单周课；它和邻节课都不该被分栏。
    expect(find.byKey(const ValueKey('tt-course-even')), findsNothing);
    final a = rectOf(tester, 'odd');
    final b = rectOf(tester, 'other');
    expect(a.width, closeTo(b.width, 0.5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('完全相同的重复课程条目只画一张卡', (tester) async {
    final dup = course(id: 'dup1', name: '重复课程', slotStart: 0, slotEnd: 1);
    setSemester(
      courses: [
        dup,
        course(id: 'dup2', name: '重复课程', slotStart: 0, slotEnd: 1),
      ],
    );
    await pumpTimetable(tester);
    expect(find.byKey(const ValueKey('tt-course-dup1')), findsOneWidget);
    expect(find.byKey(const ValueKey('tt-course-dup2')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('360 窄屏三栏并存长文本：省略号收尾、不溢出', (tester) async {
    setSemester(
      courses: [
        course(
          id: 'a',
          name: '高等数学（一）与工程应用基础',
          slotStart: 0,
          slotEnd: 1,
          place: '第二教学楼 A301 多媒体教室',
          teachers: '张老师、李老师',
        ),
        course(id: 'b', name: '线性代数', slotStart: 0, slotEnd: 1),
        course(id: 'c', name: '大学物理', slotStart: 0, slotEnd: 1),
      ],
    );
    await pumpTimetable(tester, size: const Size(360, 800), dpr: 1);
    final a = rectOf(tester, 'a');
    final b = rectOf(tester, 'b');
    final c = rectOf(tester, 'c');
    expect(a.overlaps(b), isFalse);
    expect(a.overlaps(c), isFalse);
    expect(b.overlaps(c), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('360 窄屏单节高长课名卡片不溢出', (tester) async {
    setSemester(
      courses: [
        course(
          id: 'one',
          name: '高等数学（一）与工程应用基础',
          slotStart: 0,
          slotEnd: 0,
          place: '第二教学楼 A301 多媒体教室',
          teachers: '张老师、李老师',
        ),
      ],
    );
    await pumpTimetable(tester, size: const Size(360, 800), dpr: 1);
    expect(find.textContaining('高等数学'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
