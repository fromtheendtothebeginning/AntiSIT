import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_timetable/plugin_timetable.dart';
import 'package:plugin_timetable/timetable_detail_sheets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 点中的是投影后的单次课次，删除时必须回到原手动课程或调课记录，
/// 不能因为投影快照只剩一周就删掉整门课，也不能对调课新课什么也不做。
void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppState.I.load();
    AppState.I.demo = false;
    AppState.I.mode = AppMode.server;
    TimetableStore.instance.semesters = {};
    TimetableStore.instance.active = '';
  });

  TtCourse manual({
    String id = 'manual',
    String name = '高等数学',
    String weekType = 'all',
    int weekStart = 1,
    int weekEnd = 20,
  }) => TtCourse(
    id: id,
    name: name,
    place: '二教A101',
    teachers: '张老师',
    day: 0,
    slotStart: 0,
    slotEnd: 1,
    weekType: weekType,
    weekStart: weekStart,
    weekEnd: weekEnd,
    code: '2602137',
    clazz: '高数-01班',
  );

  SemesterTt semester({List<TtCourse> courses = const []}) => SemesterTt(
    name: '测试学期',
    startDate: '2026-09-07',
    weekCount: 20,
    courses: [...courses],
  );

  List<int> shownWeeks(SemesterTt tt, String name) => [
    for (var w = 1; w <= tt.weekCount; w++)
      if (ttProjectLessons(tt).any((l) => l.week == w && l.name == name)) w,
  ];

  test('手动多周课删第5周：只拆掉这一周，其余周与课程代码/教学班都保留', () {
    final tt = semester(courses: [manual()]);
    final displayed = ttProjectLessons(
      tt,
    ).firstWhere((l) => l.week == 5 && l.id == 'manual');
    expect(displayed.weekStart, 5, reason: '投影课次已被压成单周，正是旧实现误判的根因');
    deleteCourseOccurrence(
      tt,
      course: displayed,
      week: 5,
      imported: false,
      all: false,
    );
    expect(shownWeeks(tt, '高等数学'), [
      1,
      2,
      3,
      4,
      6,
      7,
      8,
      9,
      10,
      11,
      12,
      13,
      14,
      15,
      16,
      17,
      18,
      19,
      20,
    ]);
    expect(tt.courses, hasLength(2));
    for (final c in tt.courses) {
      expect(c.id, isNot('manual'));
      expect(c.code, '2602137');
      expect(c.clazz, '高数-01班');
      expect(c.teachers, '张老师');
      expect(c.place, '二教A101');
    }
  });

  test('单双周手动课删一次不会把双周/单周补出来，也不留无效空段', () {
    final odd = semester(courses: [manual(weekType: 'odd', weekEnd: 19)]);
    final displayed = ttProjectLessons(odd).firstWhere((l) => l.week == 5);
    deleteCourseOccurrence(
      odd,
      course: displayed,
      week: 5,
      imported: false,
      all: false,
    );
    expect(shownWeeks(odd, '高等数学'), [1, 3, 7, 9, 11, 13, 15, 17, 19]);
    expect(odd.courses, hasLength(2));

    // 1-2 周的“单周”实际只有第1周有一次；删掉后不能留下永远不显示的 2-2 奇周残片。
    final narrow = semester(
      courses: [manual(weekType: 'odd', weekStart: 1, weekEnd: 2)],
    );
    final only = ttProjectLessons(narrow).single;
    expect(only.week, 1);
    deleteCourseOccurrence(
      narrow,
      course: only,
      week: 1,
      imported: false,
      all: false,
    );
    expect(narrow.courses, isEmpty);
    expect(ttProjectLessons(narrow), isEmpty);
  });

  test('调课新增的单次安排删除自身；同组其它调整保留，最后一条删完清空组', () {
    final tt = semester();
    tt.courseChangeGroups.add(
      TtCourseChangeGroup(id: 'excel-1', name: '调课.xlsx', source: 'excel'),
    );
    for (final (id, date) in [
      ('add-1', '2026-09-08'),
      ('add-2', '2026-09-09'),
    ]) {
      tt.courseChanges.add(
        TtCourseChange(
          id: id,
          groupId: 'excel-1',
          kind: 'add',
          sourceDate: '',
          targetDate: date,
          startMin: 500,
          endMin: 850,
          name: '一次调课',
          teachers: '李老师',
          place: '二教B201',
        ),
      );
    }
    final first = ttProjectLessons(tt).firstWhere((l) => l.id == 'add-1');
    deleteCourseOccurrence(
      tt,
      course: first,
      week: 1,
      imported: false,
      all: false,
    );
    expect(tt.courseChanges.map((c) => c.id), ['add-2']);
    expect(tt.courseChangeGroups, hasLength(1));
    expect(ttProjectLessons(tt).where((l) => l.adjusted).map((l) => l.id), [
      'add-2',
    ]);

    final second = ttProjectLessons(tt).firstWhere((l) => l.id == 'add-2');
    deleteCourseOccurrence(
      tt,
      course: second,
      week: 1,
      imported: false,
      all: false,
    );
    expect(tt.courseChanges, isEmpty);
    expect(tt.courseChangeGroups, isEmpty);
    expect(ttProjectLessons(tt), isEmpty);
  });

  test('替换型新安排单次删除后不复现被替换原课，其它周原课照常，撤销数据仍自洽', () {
    final base = manual();
    final tt = semester(courses: [base]);
    tt.courseChangeGroups.add(
      TtCourseChangeGroup(id: 'excel-r', name: '调课.xlsx', source: 'excel'),
    );
    tt.courseChanges.add(
      TtCourseChange(
        id: 'replace-1',
        groupId: 'excel-r',
        kind: 'replace',
        sourceDate: '2026-09-07',
        source: TtCourseRef.of(base),
        targetDate: '2026-09-08',
        startMin: 500,
        endMin: 850,
        name: base.name,
        teachers: base.teachers,
        place: base.place,
        code: base.code,
        clazz: base.clazz,
        excelCode: '2602137',
      ),
    );
    final adjusted = ttProjectLessons(tt).firstWhere((l) => l.adjusted);
    deleteCourseOccurrence(
      tt,
      course: adjusted,
      week: 1,
      imported: false,
      all: false,
    );
    final ch = tt.courseChanges.single;
    expect(ch.kind, 'cancel');
    expect(ch.hasTarget, isFalse);
    expect(ttProjectLessons(tt).where((l) => l.week == 1), isEmpty);
    expect(shownWeeks(tt, '高等数学'), [for (var w = 2; w <= 20; w++) w]);
    expect(tt.courseChangeGroups, hasLength(1));
    final back = SemesterTt.fromJson(tt.toJson());
    expect(back.courseChanges.single.kind, 'cancel');
    back.courseChanges.clear();
    back.courseChangeGroups.clear();
    expect(shownWeeks(back, '高等数学'), [for (var w = 1; w <= 20; w++) w]);
  });

  testWidgets('界面点删除→仅本周一次：真实手动多周课只少这一周', (tester) async {
    final now = DateTime.now();
    final start = now.subtract(const Duration(days: 3));
    final (xnm, xqm) = AppState.inferSemester(now);
    final key = '$xnm-$xqm';
    final tt = SemesterTt(
      startDate: TimetableStore.iso(start),
      weekCount: 20,
      courses: [manual(id: 'manual-ui', name: '界面手动课')],
    );
    TimetableStore.instance.semesters = {key: tt};
    TimetableStore.instance.active = key;
    TimetableStore.instance.loaded = true;
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: TimetablePage()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byKey(const ValueKey('tt-course-manual-ui')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(find.textContaining('仅第 1 周'), findsOneWidget);
    await tester.tap(find.textContaining('仅第 1 周'));
    await tester.pumpAndSettle();
    final stored = TimetableStore.instance.semesters[key]!;
    expect(stored.courses, hasLength(1));
    expect(stored.courses.single.weekStart, 2);
    expect(stored.courses.single.weekEnd, 20);
    expect(shownWeeks(stored, '界面手动课'), [for (var w = 2; w <= 20; w++) w]);
    expect(tester.takeException(), isNull);
  });
}
