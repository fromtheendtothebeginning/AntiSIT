import 'package:campus_core/campus_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_reminder/class_reminder_service.dart';
import 'package:plugin_course_cloud/course_cloud_service.dart';

/// 手动运行 flutter test --no-pub -r expanded test/timetable_benchmark.dart。
/// 只对输出数量做断言，耗时用于同一环境的前后对比。
void main() {
  test('20 周教务课表的课次展开、排期和日历性能', () {
    final start = DateTime(2026, 3, 2);
    final tt = SemesterTt(startDate: '2026-03-02', weekCount: 20);
    final store = TimetableStore.instance..semesters = {'2025-12': tt};
    for (var w = 1; w <= 20; w++) {
      tt.jwxtWeeks['$w'] = [
        for (var i = 0; i < 25; i++)
          TtCourse(
            id: 'jw-$i',
            name: '课程$i',
            teachers: '教师$i',
            place: '教室$i',
            day: i % 5,
            slotStart: i ~/ 5 * 2,
            slotEnd: i ~/ 5 * 2 + 1,
            weekType: 'all',
            weekStart: w,
            weekEnd: w,
            code: '${100 + i}',
            clazz: 'A$i',
          ),
      ];
    }
    void measure(String label, int expected, int Function() run) {
      for (var i = 0; i < 12; i++) {
        run();
      }
      final times = <int>[];
      var count = 0;
      for (var i = 0; i < 51; i++) {
        final timer = Stopwatch()..start();
        count = run();
        times.add(timer.elapsedMicroseconds);
      }
      times.sort();
      expect(count, expected, reason: label);
      debugPrint(
        'BENCH $label count=$count median=${times[25]}us p90=${times[45]}us',
      );
    }

    measure('project', 500, () => ttProjectLessons(tt).length);
    measure(
      'reminder',
      50,
      () => ClassReminderService.plan(
        store,
        start,
        leadMinutes: 10,
        horizonDays: 14,
        maxScheduled: 80,
      ).length,
    );
    measure(
      'cloud',
      50,
      () => CourseCloudService.planWindows(
        store,
        start,
        lead: 10,
        horizon: 14,
        max: 80,
      ).length,
    );
    final lessons = ttProjectLessons(tt);
    measure(
      'ics',
      500,
      () => TimetableIcs.occurrences(
        tt: tt,
        courses: lessons,
        events: [],
        scope: IcsScope.semester,
        slotStarts: TimetableStore.slotStarts,
        slotEnds: TimetableStore.slotEnds,
        today: start,
      ).length,
    );
    for (var i = 0; i < 60; i++) {
      final c = lessons[i * 8];
      tt.courseChanges.add(
        TtCourseChange(
          id: 'x$i',
          groupId: 'x',
          kind: 'replace',
          sourceDate: c.dateISO,
          targetDate: c.dateISO,
          source: TtCourseRef.of(c),
          name: c.name,
          code: c.code,
          clazz: c.clazz,
          excelCode: c.code,
          startMin: c.startMin + 5,
          endMin: c.endMin + 5,
        ),
      );
    }
    expect(ttProjectLessons(tt).where((l) => l.adjusted), hasLength(60));
    measure('projectExcel', 500, () => ttProjectLessons(tt).length);
    measure('cleanupExcel', 0, () => ttDropMismatchedExcelChanges(tt));
  });
}
