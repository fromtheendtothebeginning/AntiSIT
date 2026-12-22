import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_timetable/plugin_timetable.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 回归：窄屏 + 只有 1 节课高的课程卡，时间 / 课名 / 地点 / 教师不能叠在一起溢出。
void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppState.I.load();
    AppState.I.dimCompleted = true;

    final now = DateTime.now();
    final start = now.subtract(const Duration(days: 3));
    final day = start.add(const Duration(days: 2));
    final (xnm, xqm) = AppState.inferSemester(now);
    TimetableStore.instance.semesters = {
      '$xnm-$xqm': SemesterTt(
        startDate: TimetableStore.iso(start),
        weekCount: 20,
        courses: [
          TtCourse(
            id: 'c-small',
            name: '高等数学（一）与工程应用基础',
            place: '第二教学楼 A301 多媒体教室',
            teachers: '张老师、李老师',
            day: day.weekday - 1,
            slotStart: 0,
            slotEnd: 0,
            weekType: 'all',
            weekStart: 1,
            weekEnd: 20,
          ),
        ],
        events: [
          TtEvent(
            id: 'e-small',
            name: '临时班会与学生座谈交流安排',
            date: TimetableStore.iso(day),
            start: '08:20',
            end: '09:05',
            place: '第二教学楼 A301 多媒体教室',
            seat: '12',
          ),
        ],
      ),
    };
    TimetableStore.instance.active = '$xnm-$xqm';
  });

  testWidgets('窄屏 1 节课程卡不溢出', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MaterialApp(home: TimetablePage()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('高等数学（一）与工程应用基础'), findsWidgets);
    expect(find.text('临时班会与学生座谈交流安排'), findsWidgets);
    // 一节课高的卡片也要露教室号（地点拆成「楼名 + 编号」，编号单独一行）
    expect(find.text('A301'), findsWidgets);
    // 卡片内容按像素预算取舍，不能再有 RenderFlex 溢出（文字叠在一起）
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏考试卡座位完整换行显示，不被省略号截断', (tester) async {
    final now = DateTime.now();
    final start = now.subtract(const Duration(days: 3));
    final day = start.add(const Duration(days: 2));
    final (xnm, xqm) = AppState.inferSemester(now);
    addTearDown(tester.view.reset);

    Future<void> pumpExam(String seat, String end) async {
      TimetableStore.instance.semesters = {
        '$xnm-$xqm': SemesterTt(
          startDate: TimetableStore.iso(start),
          weekCount: 20,
          courses: const [],
          events: [
            TtEvent(
              id: 'e-exam-seat',
              name: '离散数学',
              date: TimetableStore.iso(day),
              start: '08:20',
              end: end,
              place: '一教A201',
              seat: seat,
              kind: 'exam',
              repeat: TtEvent.repeatNone,
            ),
          ],
        ),
      };
      TimetableStore.instance.active = '$xnm-$xqm';
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(
        MaterialApp(home: TimetablePage(key: ValueKey('exam-$seat-$end'))),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }

    // 常规座位号：窄列放不下「座位 12」单行，允许折成两行完整显示。
    await pumpExam('12', '10:00');
    final shortSeat = find.text('座位 12');
    expect(shortSeat, findsOneWidget);
    final shortParagraph = tester.renderObject<RenderParagraph>(shortSeat);
    expect(shortParagraph.text.toPlainText(), '座位 12');
    expect(shortParagraph.didExceedMaxLines, isFalse);
    expect(shortParagraph.size.height, greaterThan(18));
    expect(tester.takeException(), isNull);

    // 较长座位号：高度允许时继续换行完整显示，数字一个不少。
    await pumpExam('123456', '11:55');
    final longSeat = find.text('座位 123456');
    expect(longSeat, findsOneWidget);
    final longParagraph = tester.renderObject<RenderParagraph>(longSeat);
    expect(longParagraph.text.toPlainText(), '座位 123456');
    expect(longParagraph.didExceedMaxLines, isFalse);
    expect(tester.takeException(), isNull);

    // 高度实在不够完整显示时整行不画（详情里仍可看完整座位），绝不留省略号。
    await pumpExam('123456', '10:00');
    expect(find.textContaining('座位'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
