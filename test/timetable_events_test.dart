import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:campus_core/campus_core.dart';
import 'package:plugin_timetable/plugin_timetable.dart';

/// 日程的重复规则：显式 repeat 字段 + occursOn，以及老数据（date 空 = 每周）的兼容。
void main() {
  // 2026-03-02 是周一
  final semesterStart = DateTime(2026, 3, 2);

  TtEvent event(
    String repeat, {
    String date = '',
    int day = 0,
    String repeatStart = '',
    String repeatEnd = '',
    String start = '19:00',
  }) => TtEvent(
    id: 'e',
    name: '组会',
    date: date,
    day: day,
    start: start,
    end: '20:00',
    repeat: repeat,
    repeatStart: repeatStart,
    repeatEnd: repeatEnd,
  );

  group('老数据兼容', () {
    test('没有 repeat 字段：date 空算每周，有日期算单次', () {
      final weekly = TtEvent.fromJson({
        'id': 'a',
        'name': '组会',
        'date': '',
        'day': 4,
      });
      expect(weekly.repeat, TtEvent.repeatWeekly);
      expect(weekly.isRepeating, isTrue);

      final once = TtEvent.fromJson({
        'id': 'b',
        'name': '考试',
        'date': '2026-03-12',
      });
      expect(once.repeat, TtEvent.repeatNone);
      expect(once.isRepeating, isFalse);
    });

    test('toJson 写回 repeat / repeatStart / repeatEnd，读回来一致', () {
      final e = event(
        TtEvent.repeatBiweekly,
        day: 2,
        repeatStart: '2026-03-02',
        repeatEnd: '2026-06-01',
      );
      final back = TtEvent.fromJson(e.toJson());
      expect(back.repeat, TtEvent.repeatBiweekly);
      expect(back.repeatStart, '2026-03-02');
      expect(back.repeatEnd, '2026-06-01');
      expect(back.isRepeating, isTrue);
    });
  });

  group('occursOn', () {
    test('单次只在那一天发生', () {
      final e = event(TtEvent.repeatNone, date: '2026-03-12');
      expect(
        e.occursOn(DateTime(2026, 3, 12), semesterStart: semesterStart),
        isTrue,
      );
      expect(
        e.occursOn(DateTime(2026, 3, 13), semesterStart: semesterStart),
        isFalse,
      );
    });

    test('每周按星期几发生（有学期起点当锚点时 function 正常）', () {
      final e = event(TtEvent.repeatWeekly, day: 4); // 周五
      expect(
        e.occursOn(DateTime(2026, 3, 6), semesterStart: semesterStart),
        isTrue,
      );
      expect(
        e.occursOn(DateTime(2026, 3, 13), semesterStart: semesterStart),
        isTrue,
      );
      expect(
        e.occursOn(DateTime(2026, 3, 5), semesterStart: semesterStart),
        isFalse,
      );
    });

    test('每两周从 repeatStart 那一周起算，隔周一次', () {
      final e = event(
        TtEvent.repeatBiweekly,
        day: 4,
        repeatStart: '2026-03-02',
      );
      expect(
        e.occursOn(DateTime(2026, 3, 6), semesterStart: semesterStart),
        isTrue,
      );
      expect(
        e.occursOn(DateTime(2026, 3, 13), semesterStart: semesterStart),
        isFalse,
      );
      expect(
        e.occursOn(DateTime(2026, 3, 20), semesterStart: semesterStart),
        isTrue,
      );
    });

    test('起止日期是闭区间', () {
      final e = event(
        TtEvent.repeatWeekly,
        day: 4,
        repeatStart: '2026-03-06',
        repeatEnd: '2026-03-20',
      );
      expect(
        e.occursOn(DateTime(2026, 2, 27), semesterStart: semesterStart),
        isFalse,
      );
      expect(
        e.occursOn(DateTime(2026, 3, 6), semesterStart: semesterStart),
        isTrue,
      );
      expect(
        e.occursOn(DateTime(2026, 3, 20), semesterStart: semesterStart),
        isTrue,
      );
      expect(
        e.occursOn(DateTime(2026, 3, 27), semesterStart: semesterStart),
        isFalse,
      );
    });

    test('每月按 repeatStart 的几号发生；当月没有这一天时取月末', () {
      final e = event(TtEvent.repeatMonthly, repeatStart: '2026-01-31');
      expect(
        e.occursOn(DateTime(2026, 1, 31), semesterStart: semesterStart),
        isTrue,
      );
      expect(
        e.occursOn(DateTime(2026, 2, 28), semesterStart: semesterStart),
        isTrue,
      );
      expect(
        e.occursOn(DateTime(2026, 3, 31), semesterStart: semesterStart),
        isTrue,
      );
      expect(
        e.occursOn(DateTime(2026, 3, 30), semesterStart: semesterStart),
        isFalse,
      );
    });
  });

  group('nextOccurrence', () {
    test('复现的下一次：单次 / 每周 / 每两周 / 每月', () {
      expect(
        event(
          TtEvent.repeatNone,
          date: '2026-03-12',
        ).nextOccurrence(DateTime(2026, 3, 10), semesterStart: semesterStart),
        DateTime(2026, 3, 12),
      );
      expect(
        event(
          TtEvent.repeatWeekly,
          day: 4,
        ).nextOccurrence(DateTime(2026, 3, 10), semesterStart: semesterStart),
        DateTime(2026, 3, 13),
      );
      expect(
        event(
          TtEvent.repeatBiweekly,
          day: 4,
          repeatStart: '2026-03-02',
        ).nextOccurrence(DateTime(2026, 3, 10), semesterStart: semesterStart),
        DateTime(2026, 3, 20),
      );
      expect(
        event(
          TtEvent.repeatMonthly,
          repeatStart: '2026-01-31',
        ).nextOccurrence(DateTime(2026, 3, 1), semesterStart: semesterStart),
        DateTime(2026, 3, 31),
      );
    });
  });

  group('自定义重复（分段）', () {
    // 学期从 2026-03-02（周一）起，第 1 周是 3/2~3/8。
    test('「每周一周二」：一段选两天，两天都发生', () {
      final e = TtEvent(
        id: 'x',
        name: '周一周二例会',
        date: '',
        start: '09:00',
        end: '10:00',
        segments: [
          TtEventSegment(weekdays: const [0, 1], start: '09:00', end: '10:00'),
        ],
      );
      expect(e.isCustomRepeat, isTrue);
      expect(
        e.occursOn(DateTime(2026, 3, 2), semesterStart: DateTime(2026, 3, 2)),
        isTrue,
      );
      expect(
        e.occursOn(DateTime(2026, 3, 3), semesterStart: DateTime(2026, 3, 2)),
        isTrue,
      );
      expect(
        e.occursOn(DateTime(2026, 3, 4), semesterStart: DateTime(2026, 3, 2)),
        isFalse,
      );
    });

    test('「单周周一 + 双周周二」：两段各自挑单双周', () {
      final e = TtEvent(
        id: 'y',
        name: '交替例会',
        date: '',
        start: '09:00',
        end: '10:00',
        segments: [
          TtEventSegment(
            weekdays: const [0],
            start: '09:00',
            end: '10:00',
            parity: TtEventSegment.parityOdd,
          ),
          TtEventSegment(
            weekdays: const [1],
            start: '14:00',
            end: '15:00',
            parity: TtEventSegment.parityEven,
          ),
        ],
      );
      final semester = DateTime(2026, 3, 2);
      // 第 1 周（单周）：3/2 周一有，3/3 周二（双周段）没有
      expect(e.occursOn(DateTime(2026, 3, 2), semesterStart: semester), isTrue);
      expect(
        e.occursOn(DateTime(2026, 3, 3), semesterStart: semester),
        isFalse,
      );
      // 第 2 周（双周）：3/9 周一（单周段）没有，3/10 周二有
      expect(
        e.occursOn(DateTime(2026, 3, 9), semesterStart: semester),
        isFalse,
      );
      expect(
        e.occursOn(DateTime(2026, 3, 10), semesterStart: semester),
        isTrue,
      );
      // 每一段有自己的时刻
      expect(e.timeOn(DateTime(2026, 3, 2), semesterStart: semester), (
        '09:00',
        '10:00',
      ));
      expect(e.timeOn(DateTime(2026, 3, 10), semesterStart: semester), (
        '14:00',
        '15:00',
      ));
    });

    test('「3/1~4/30 单周周一 9-10、双周周二 14-15」：日期范围按段各管各的', () {
      final e = TtEvent(
        id: 'z',
        name: '限定区间',
        date: '',
        start: '09:00',
        end: '10:00',
        segments: [
          TtEventSegment(
            weekdays: const [0],
            start: '09:00',
            end: '10:00',
            parity: TtEventSegment.parityOdd,
            from: '2026-03-02',
            to: '2026-04-30',
          ),
          TtEventSegment(
            weekdays: const [1],
            start: '14:00',
            end: '15:00',
            parity: TtEventSegment.parityEven,
            from: '2026-03-02',
            to: '2026-04-30',
          ),
        ],
      );
      final semester = DateTime(2026, 3, 2);
      expect(e.occursOn(DateTime(2026, 3, 2), semesterStart: semester), isTrue);
      expect(
        e.occursOn(DateTime(2026, 3, 10), semesterStart: semester),
        isTrue,
      );
      // 5/4（周一，单周）越过了 4/30 的结束日期
      expect(
        e.occursOn(DateTime(2026, 5, 4), semesterStart: semester),
        isFalse,
      );
    });

    test('ICS 导出：自定义重复展开成逐次发生，时刻用对应那一段', () {
      final e = TtEvent(
        id: 'ics',
        name: '分段导出',
        date: '',
        start: '09:00',
        end: '10:00',
        segments: [
          TtEventSegment(
            weekdays: const [0],
            start: '09:00',
            end: '10:00',
            parity: TtEventSegment.parityOdd,
          ),
          TtEventSegment(
            weekdays: const [1],
            start: '14:00',
            end: '15:00',
            parity: TtEventSegment.parityEven,
          ),
        ],
      );
      final sem = SemesterTt(
        startDate: '2026-03-02',
        weekCount: 4,
        events: [e],
      );
      final out = TimetableIcs.occurrences(
        tt: sem,
        courses: const [],
        events: [e],
        scope: IcsScope.semester,
        slotStarts: TimetableStore.slotStarts,
        slotEnds: TimetableStore.slotEnds,
      );
      // 4 周里：单周周一 (3/2, 3/16) + 双周周二 (3/10, 3/24) 共 4 场
      expect(out.length, 4);
      final byDay = {for (final o in out) o.date: (o.startMin, o.endMin)};
      expect(byDay[DateTime(2026, 3, 2)], (9 * 60, 10 * 60));
      expect(byDay[DateTime(2026, 3, 10)], (14 * 60, 15 * 60));
      // 展开的场次不带 RRULE（每段时刻不同，RRULE 表达不了）
      expect(out.every((o) => o.rrule.isEmpty), isTrue);
    });

    test('序列化：段随日程一起存取；去掉段就退回老式重复', () {
      final e = TtEvent(
        id: 'w',
        name: '分段',
        date: '',
        start: '09:00',
        end: '10:00',
        segments: [
          TtEventSegment(
            weekdays: const [0, 2],
            start: '09:00',
            end: '10:00',
            parity: TtEventSegment.parityOdd,
            from: '2026-03-02',
          ),
        ],
      );
      final back = TtEvent.fromJson(e.toJson());
      expect(back.repeat, TtEvent.repeatCustom);
      expect(back.segments.single.weekdays, [0, 2]);
      expect(back.segments.single.parity, TtEventSegment.parityOdd);
      expect(back.segments.single.from, '2026-03-02');

      final plain = TtEvent(
        id: 'p',
        name: '每周',
        date: '',
        start: '09:00',
        end: '10:00',
        day: 1,
        repeat: TtEvent.repeatWeekly,
      );
      expect(plain.segments, isEmpty);
      expect(plain.effectiveSegments.single.weekdays, [1]);
    });
  });

  group('表单（界面）', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      TimetableStore.instance.semesters = {};
      TimetableStore.instance.active = '';
    });

    Future<void> pumpTimetable(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const MaterialApp(home: TimetablePage()));
      await tester.pumpAndSettle();
    }

    Future<void> openMenu(WidgetTester tester, String item) async {
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      await tester.tap(find.text(item));
      await tester.pumpAndSettle();
    }

    testWidgets('添加日程：分段是「单次 / 重复」，切到重复后出现重复类型与起止日期', (tester) async {
      await pumpTimetable(tester);
      await openMenu(tester, '添加日程');

      expect(find.text('单次'), findsOneWidget);
      expect(find.text('重复'), findsOneWidget);
      expect(find.text('每周'), findsNothing, reason: '选「单次」时不显示重复类型');

      await tester.tap(find.text('重复'));
      await tester.pumpAndSettle();
      expect(find.text('每两周'), findsOneWidget);
      expect(find.text('每月'), findsOneWidget);
      expect(find.text('自定义'), findsOneWidget);
      // 起止日期是玻璃选择器：空值走 hint，不占一行文字
      expect(find.text('循环开始'), findsOneWidget);
      expect(find.text('循环结束'), findsOneWidget);
      expect(find.text('不限（排到学期末）'), findsOneWidget, reason: '结束默认不限');

      await tester.tap(find.text('每两周'));
      await tester.pumpAndSettle();
      expect(find.text('星期'), findsOneWidget);

      // 切到「自定义」：出现分段编辑器，可多选星期、可单双周、各段自己的时段
      await tester.tap(find.text('自定义'));
      await tester.pumpAndSettle();
      expect(find.text('每周哪几天'), findsOneWidget, reason: '分段编辑器列出星期');
      expect(find.text('再加一段'), findsOneWidget);
      expect(find.text('这段几点开始'), findsOneWidget);
    });

    testWidgets('重复日程创建后按重复规则显示（每周出现两次）', (tester) async {
      final now = DateTime.now();
      final start = now.subtract(const Duration(days: 2));
      final (xnm, xqm) = AppState.inferSemester(now);
      TimetableStore.instance.semesters = {
        '$xnm-$xqm': SemesterTt(
          startDate: TimetableStore.iso(start),
          weekCount: 20,
          events: [
            TtEvent(
              id: 'w1',
              name: '每周例会',
              date: '',
              day: now.weekday - 1,
              start: '20:00',
              end: '21:00',
              repeat: TtEvent.repeatWeekly,
            ),
          ],
        ),
      };
      TimetableStore.instance.active = '$xnm-$xqm';
      await pumpTimetable(tester);
      expect(find.text('每周例会'), findsWidgets, reason: '每周重复的日程要画在网格里');
    });

    testWidgets('切「单次 / 重复」不挪位置：两排选择条原地不动', (tester) async {
      await pumpTimetable(tester);
      await openMenu(tester, '添加日程');

      final onceY = tester.getTopLeft(find.text('单次')).dy;
      await tester.tap(find.text('重复'));
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.text('单次')).dy,
        onceY,
        reason: '第一排「单次 / 重复」切到重复后位置不变',
      );
      // 第二排（每周 / 每两周 / 每月 / 自定义）占据固定槽位：
      // 它在重复时的位置 = 单次时那一块空位的位置，切回来也不动。
      final weeklyY = tester.getTopLeft(find.text('每周')).dy;
      expect(weeklyY, greaterThan(onceY));

      await tester.tap(find.text('单次'));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('单次')).dy, onceY);
      await tester.tap(find.text('重复'));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('每周')).dy, weeklyY, reason: '第二排回到原位');
    });

    testWidgets('自定义重复：从表单选「自定义」能存下多段，网格里按段显示', (tester) async {
      final now = DateTime.now();
      final start = now.subtract(const Duration(days: 2));
      final (xnm, xqm) = AppState.inferSemester(now);
      TimetableStore.instance.semesters = {
        '$xnm-$xqm': SemesterTt(
          startDate: TimetableStore.iso(start),
          weekCount: 20,
        ),
      };
      TimetableStore.instance.active = '$xnm-$xqm';
      await pumpTimetable(tester);
      await openMenu(tester, '添加日程');

      await tester.enterText(find.byType(TextFormField).first, '双段日程');
      await tester.tap(find.text('重复'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('自定义'));
      await tester.pumpAndSettle();

      // 切到自定义时自动把当前这套落成第一段；再加一段、改成周二
      await tester.tap(find.text('再加一段'));
      await tester.pumpAndSettle();
      expect(find.text('第 2 段：每周哪几天'), findsOneWidget);
      await tester.tap(find.text('周二').last);
      await tester.pumpAndSettle();

      // 表单面板是固定高度、内容可滚：先把「保存」滚进可视区再点。
      await tester.scrollUntilVisible(
        find.text('保存'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      final tt = TimetableStore.instance.semester(xnm, xqm);
      expect(tt.events, hasLength(1));
      expect(tt.events.single.isCustomRepeat, isTrue);
      expect(tt.events.single.segments, hasLength(2));
      expect(tt.events.single.segments.last.weekdays, contains(1));
      expect(tt.events.single.name, '双段日程');
    });
  });
}
