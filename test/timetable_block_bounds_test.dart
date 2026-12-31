import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_timetable/timetable_config.dart';
import 'package:plugin_timetable/timetable_geometry.dart';
import 'package:plugin_timetable/timetable_grid.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 上午/下午最后一节的卡片不能把底边伸到午休、晚饭和下一时段的色带里；
/// 色带也不能画在卡片上层盖住老师、地点或拦住点击。
void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppState.I.load();
    AppState.I.dimCompleted = false;
    TtConfig.reset();
  });
  tearDown(TtConfig.reset);

  test('节次结束边界取上一节底部，不跨午休、晚饭空档和下一条色带', () {
    for (var row = 1; row <= 11; row++) {
      expect(weekRowEndY(row), closeTo(weekRowY(row - 1) + kSlotH, 0.001));
    }
    expect(weekRowEndY(4), lessThan(weekRowY(4)));
    expect(weekRowEndY(4), lessThan(kBandH + 4 * kSlotH + kNoonH));
    expect(weekRowEndY(8), lessThan(weekRowY(8)));
    expect(
      weekRowEndY(8),
      lessThan(kBandH + 4 * kSlotH + kNoonH + kBandH + 4 * kSlotH + kGapH),
    );
  });

  SemesterTt semester({List<TtEvent> events = const []}) => SemesterTt(
    name: '测试学期',
    startDate: '2026-09-07',
    weekCount: 20,
    events: events,
  );

  TtCourse course({
    required String id,
    required String name,
    required int day,
    required int slotStart,
    required int slotEnd,
    String place = '奉贤机房',
    String teachers = '肖立中',
  }) => TtCourse(
    id: id,
    name: name,
    place: place,
    teachers: teachers,
    day: day,
    slotStart: slotStart,
    slotEnd: slotEnd,
    weekType: 'all',
    weekStart: 1,
    weekEnd: 20,
  );

  Future<void> pumpGrid(
    WidgetTester tester,
    SemesterTt tt, {
    required List<TtCourse> courses,
    void Function(TtEvent)? onEventTap,
  }) async {
    tester.view.physicalSize = const Size(1080, 2344);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.15)),
          child: child!,
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            child: buildWeekGrid(
              tt: tt,
              week: 1,
              todayWeek: null,
              allCourses: TtCourseColumns(courses),
              loggedIn: true,
              directMode: true,
              onCourseTap: (_, _) {},
              onEventTap: onEventTap ?? (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('截图同款 360 宽：绿色课程的地点、教师完整留在卡片内且在午休线之上', (tester) async {
    final c = course(
      id: 'morning',
      name: '数据原理及应用课程设计',
      day: 1,
      slotStart: 0,
      slotEnd: 3,
    );
    await pumpGrid(tester, semester(), courses: [c]);
    final card = tester.getRect(
      find.byKey(const ValueKey('tt-course-morning')),
    );
    final afternoon = tester.getRect(find.text('下午'));
    final place = tester.getRect(find.text('奉贤机房'));
    final teacher = tester.getRect(find.text('肖立中'));
    expect(card.height, closeTo(weekRowEndY(4) - weekRowY(0) - 4, 0.01));
    expect(place.top, greaterThanOrEqualTo(card.top));
    expect(teacher.bottom, lessThanOrEqualTo(card.bottom));
    expect(card.bottom, lessThan(afternoon.top), reason: '卡片底边不得进入下午色带');
    expect(place.bottom, lessThan(afternoon.top));
    expect(teacher.bottom, lessThan(afternoon.top));
    expect(tester.takeException(), isNull);
  });

  testWidgets('下午连上第5-8节：底部不伸进晚饭空档和晚上色带', (tester) async {
    final c = course(
      id: 'afternoon',
      name: '数据库原理及应用',
      day: 2,
      slotStart: 4,
      slotEnd: 7,
      place: '二教H402',
      teachers: '肖立中',
    );
    await pumpGrid(tester, semester(), courses: [c]);
    final card = tester.getRect(
      find.byKey(const ValueKey('tt-course-afternoon')),
    );
    final evening = tester.getRect(find.text('晚上'));
    final teacher = tester.getRect(find.text('肖立中'));
    expect(card.height, closeTo(weekRowEndY(8) - weekRowY(4) - 4, 0.01));
    expect(teacher.bottom, lessThanOrEqualTo(card.bottom));
    expect(card.bottom, lessThan(evening.top), reason: '卡片底边不得进入晚上色带');
    expect(tester.takeException(), isNull);
  });

  testWidgets('跨午休的长日程画在色带之上：色带区域仍能点中卡片', (tester) async {
    final tt = semester();
    final date = TimetableStore.iso(
      TimetableStore.dateOfWeekDay(tt.startDate, 1, 3),
    );
    final event = TtEvent(
      id: 'long',
      name: '跨午休的考试',
      date: date,
      start: '10:00',
      end: '14:00',
    );
    final ttEvents = semester(events: [event]);
    var taps = 0;
    await pumpGrid(
      tester,
      ttEvents,
      courses: const [],
      onEventTap: (_) => taps++,
    );
    final rect = tester.getRect(find.byKey(const ValueKey('tt-event-long')));
    final bandPoint = tester.getCenter(find.text('下午'));
    expect(rect.contains(bandPoint), isTrue, reason: '用例点应同时落在长日程与下午色带上');
    await tester.tapAt(bandPoint);
    await tester.pump();
    expect(taps, 1, reason: '色带在卡片下层，不能吃掉卡片上的点击');
    expect(tester.takeException(), isNull);
  });
}
