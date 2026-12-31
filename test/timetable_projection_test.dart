import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_course_cloud/plugin_course_cloud.dart';
import 'package:plugin_reminder/plugin_reminder.dart';
import 'package:plugin_timetable/timetable_geometry.dart';
import 'package:plugin_timetable/timetable_import.dart';
import 'package:plugin_timetable/timetable_projection.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late SemesterTt tt;
  late TtCourse course;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppState.I.load();
    AppState.I.mode = AppMode.server;
    course = TtCourse(
      id: 'a',
      name: '数学',
      day: 0,
      slotStart: 0,
      slotEnd: 1,
      weekType: 'all',
      weekStart: 1,
      weekEnd: 2,
    );
    tt = SemesterTt(startDate: '2026-03-02', weekCount: 2, courses: [course]);
    TimetableStore.instance.semesters = {'2025-12': tt};
  });

  test('视图复用当前学期课次，改作息、保存和替换学期时重新计算', () async {
    final cache = TimetableProjection();
    final columns = cache.columnsFor(tt);
    expect(cache.columnsFor(tt), same(columns));
    expect(columns.onDay(1, 0, 0).single.name, '数学');
    final starts = List.of(TimetableStore.slotStarts)..[0] = '08:30';
    await TimetableStore.setSlotTimes(
      starts: starts,
      ends: TimetableStore.slotEnds,
    );
    addTearDown(() => TimetableStore.setSlotTimes());
    expect(cache.lessonsFor(tt).first.startMin, 510);
    expect(cache.columnsFor(tt), isNot(same(columns)));
    course.name = '新课程';
    await TimetableStore.instance.save();
    expect(cache.columnsFor(tt).onDay(1, 0, 0).single.name, '新课程');
    expect(cache.lessonsFor(SemesterTt()), isEmpty);
  });

  test('跨学期边界的提前提醒和正在进行的调课不会被窗口过滤掉', () {
    final store = TimetableStore.instance;
    tt.courseChanges.add(
      TtCourseChange(
        id: 'early',
        groupId: 'm',
        kind: 'add',
        sourceDate: '',
        targetDate: '2026-03-02',
        name: '临时课',
        startMin: 5,
        endMin: 30,
      ),
    );
    store.semesters['2025-3'] = SemesterTt(
      startDate: '2025-09-01',
      events: [
        TtEvent(
          id: 'e',
          name: '单次',
          date: '2026-03-01',
          start: '16:00',
          end: '17:00',
        ),
      ],
    );
    final reminders = ClassReminderService.plan(
      store,
      DateTime(2026, 3, 1),
      leadMinutes: 15,
      horizonDays: 1,
    );
    expect(reminders.map((r) => r.at), [
      DateTime(2026, 3, 1, 15, 45),
      DateTime(2026, 3, 1, 23, 50),
    ]);
    final windows = CourseCloudService.planWindows(
      store,
      DateTime(2026, 3, 2, 0, 15),
      horizon: 1,
    );
    expect(windows.map((w) => w.title), ['临时课', '数学']);
    expect(
      windows.first.endAt,
      DateTime(2026, 3, 2, 0, 30).millisecondsSinceEpoch,
    );
  });

  test('带来源的补课保留原课，向前跨日补课须有对应来源', () {
    tt.courseChanges.add(
      TtCourseChange(
        id: 'extra',
        groupId: 'm',
        kind: 'add',
        sourceDate: '2026-03-09',
        source: TtCourseRef.of(course),
        targetDate: '2026-03-04',
        startMin: 520,
        endMin: 570,
      ),
    );
    final lessons = ttProjectLessons(tt);
    expect(lessons.map((l) => l.dateISO), [
      '2026-03-02',
      '2026-03-04',
      '2026-03-09',
    ]);
    expect(lessons[1].startMin, 520);
    course.weekEnd = 1;
    expect(ttProjectLessons(tt).single.dateISO, '2026-03-02');
  });

  test('补课列的自定义日程按借用星期选时段，放假仍显示单次日程', () {
    tt.events.addAll([
      TtEvent(
        id: 'e',
        name: '分段',
        date: '',
        start: '',
        end: '',
        segments: [
          TtEventSegment(weekdays: [0], start: '09:15', end: '10:00'),
          TtEventSegment(weekdays: [5], start: '14:00', end: '16:00'),
        ],
      ),
      TtEvent(
        id: 'once',
        name: '单次',
        date: '2026-03-07',
        start: '11:00',
        end: '11:30',
      ),
    ]);
    final events = eventsInColumn(tt, '2026-03-07', 5, 0);
    expect(events.map((e) => e.start), ['09:15', '11:00']);
    expect(eventsInColumn(tt, '2026-03-07', 5, null).single.event.id, 'once');
  });

  test('导入首周失败不清空原课表，不保存或通知', () async {
    tt.jwxtWeeks['1'] = [course];
    final revision = TimetableStore.revision.value;
    final result = await loadSemesterWeeks(
      xnm: '2025',
      xqm: '12',
      maxWeeks: 2,
      fetch: (_) async => throw ApiError('断网'),
    );
    expect(result, (lastWeek: 0, error: '断网'));
    expect(tt.jwxtWeeks['1']!.single, same(course));
    expect(TimetableStore.revision.value, revision);
  });

  test('拉取期间云端替换学期，导入合并到最新课表并保留用户设置', () async {
    final adopted = SemesterTt(startDate: '2026-03-09', courses: [course]);
    final result = await loadSemesterWeeks(
      xnm: '2025',
      xqm: '12',
      maxWeeks: 1,
      fetch: (_) async {
        TimetableStore.instance.semesters = {'2025-12': adopted};
        return {
          'dates': [
            {'xqj': 1, 'rq': '2026-03-02'},
          ],
          'courses': [
            {'name': '导入课'},
          ],
        };
      },
    );
    expect(result.lastWeek, 1);
    expect(tt.jwxtWeeks, isEmpty);
    expect(adopted.startDate, '2026-03-09');
    expect(adopted.courses.single, same(course));
    expect(adopted.jwxtWeeks['1']!.single.name, '导入课');
  });

  test('导入中断只更新成功的周，完整导入清掉过期数据', () async {
    tt.jwxtWeeks['2'] = [course];
    final revision = TimetableStore.revision.value;
    final result = await loadSemesterWeeks(
      xnm: '2025',
      xqm: '12',
      maxWeeks: 2,
      fetch: (w) async {
        if (w == 2) throw ApiError('断网');
        return {
          'nj': '2025',
          'courses': [
            {'name': '新课'},
          ],
        };
      },
    );
    expect(result, (lastWeek: 1, error: '断网'));
    expect(tt.jwxtWeeks['1']!.single.name, '新课');
    expect(tt.jwxtWeeks['2']!.single, same(course));
    expect(TimetableStore.instance.nj, '2025');
    expect(TimetableStore.revision.value, revision + 1);
    await loadSemesterWeeks(
      xnm: '2025',
      xqm: '12',
      maxWeeks: 2,
      fetch: (w) async {
        if (w == 2) throw ApiError('没有课表');
        return {'courses': []};
      },
    );
    expect(tt.jwxtWeeks.keys, ['1']);
    expect(tt.jwxtWeeks['1'], isEmpty);
    expect(tt.courses.single, same(course));
    expect(TimetableStore.revision.value, revision + 2);
  });
}
