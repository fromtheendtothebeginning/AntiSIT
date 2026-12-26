import 'package:campus_core/campus_core.dart';
import 'package:plugin_timetable/plugin_timetable.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 日程时间结束后也要淡下去（0.55，同周视图里已上完的课），判定按结束时刻。
void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppState.I.load();
    AppState.I.dimCompleted = true; // 「上完的课淡化」开关默认开

    // 学期起点放三天前：今天落在第 1 周中间，「三天前」和「三天后」同在一周且一个必定已结束、一个必定还没到。
    final now = DateTime.now();
    final start = now.subtract(const Duration(days: 3));
    final (xnm, xqm) = AppState.inferSemester(now);
    TimetableStore.instance.semesters = {
      '$xnm-$xqm': SemesterTt(
        startDate: TimetableStore.iso(start),
        weekCount: 20,
        events: [
          TtEvent(
            id: 'e-past',
            name: '已结束的日程',
            date: TimetableStore.iso(start), // 三天前 08:20~09:55，早就过去了
            start: '08:20',
            end: '09:55',
            place: '二教101',
          ),
          TtEvent(
            id: 'e-future',
            name: '还没到的日程',
            date: TimetableStore.iso(start.add(const Duration(days: 6))), // 三天后
            start: '13:00',
            end: '14:35',
            place: '二教102',
          ),
        ],
      ),
    };
    TimetableStore.instance.active = '$xnm-$xqm';
  });

  Future<void> pumpWeek(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2200);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: TimetablePage()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  Color nameColor(WidgetTester tester, String id, String name) {
    final t = tester.widget<Text>(
      find.descendant(
        of: find.byKey(ValueKey('tt-event-$id')),
        matching: find.text(name),
      ),
    );
    return t.style!.color!;
  }

  testWidgets('周视图里：已结束的日程压暗，还没到的正常；不再用整块 Opacity', (tester) async {
    await pumpWeek(tester);

    expect(find.byKey(const ValueKey('tt-event-e-past')), findsOneWidget);
    expect(find.byKey(const ValueKey('tt-event-e-future')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('tt-event-e-past')),
        matching: find.byType(Opacity),
      ),
      findsNothing,
      reason: '淡化已预合成进不透明底色与文字色，不挂离屏合成层',
    );
    final past = nameColor(tester, 'e-past', '已结束的日程');
    final future = nameColor(tester, 'e-future', '还没到的日程');
    expect(past.a, 1.0, reason: '预合成后的文字本身不透明');
    expect(past, isNot(future), reason: '已结束的文字色已向背景淡化');
    expect(future, SemColors.textPrimary);
  });

  testWidgets('关掉「上完的课淡化显示」后，日程也按正常显示', (tester) async {
    AppState.I.dimCompleted = false;
    await pumpWeek(tester);
    final past = nameColor(tester, 'e-past', '已结束的日程');
    expect(past, SemColors.textPrimary);
    expect(past, nameColor(tester, 'e-future', '还没到的日程'));
  });
}
