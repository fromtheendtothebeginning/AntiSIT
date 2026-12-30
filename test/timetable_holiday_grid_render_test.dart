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
