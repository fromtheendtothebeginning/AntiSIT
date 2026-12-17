import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_timetable/plugin_timetable.dart';
import 'package:plugin_timetable/timetable_text.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<void> pumpPreview(
    WidgetTester tester,
    TimetablePreviewData data,
  ) async {
    tester.view.physicalSize = const Size(1080, 1900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(home: TimetablePreviewPage(data: data)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppState.I.load();
    await PluginI18n.load(kTimetableTextId);
  });

  TimetablePreviewData demo() => const TimetablePreviewData(
    title: '抢课预览',
    weekCount: 3,
    courses: [
      TimetablePreviewCourse(
        id: 'pv-0',
        name: '高等数学',
        sectionName: '01 班',
        place: 'A101',
        teachers: '王老师',
        code: 'K001',
        kind: 'target',
        day: 0,
        startSlot: 0,
        endSlot: 1,
        weeks: {1, 2},
        weeksInferred: false,
      ),
    ],
  );

  testWidgets('预览只显示课程与周次，不出现日期或调休', (tester) async {
    await pumpPreview(tester, demo());

    expect(find.text('抢课预览'), findsOneWidget);
    expect(find.text('高等数学'), findsOneWidget);
    expect(find.textContaining('/'), findsNothing);
    expect(find.textContaining('调休'), findsNothing);
    expect(find.byIcon(Icons.edit_outlined), findsNothing);
    expect(find.byIcon(Icons.delete_outline), findsNothing);
  });

  testWidgets('课程详情只读并标明来源', (tester) async {
    await pumpPreview(tester, demo());
    await tester.tap(find.text('高等数学'));
    await tester.pumpAndSettle();

    expect(find.text('待抢'), findsOneWidget);
    expect(find.textContaining('第1-2节'), findsOneWidget);
    expect(find.textContaining('1-2周'), findsOneWidget);
    expect(find.byIcon(Icons.edit_outlined), findsNothing);
    expect(find.byIcon(Icons.delete_outline), findsNothing);
  });

  testWidgets('周/日视图可切换，不依赖日期', (tester) async {
    await pumpPreview(tester, demo());
    expect(find.byIcon(Icons.calendar_view_day_rounded), findsOneWidget);

    await tester.tap(find.byIcon(Icons.calendar_view_day_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byIcon(Icons.calendar_view_week_rounded), findsOneWidget);
    expect(find.textContaining('第 1 周'), findsWidgets);
    expect(find.textContaining('/'), findsNothing);
  });

  testWidgets('未知周次会显示推算提示', (tester) async {
    await pumpPreview(
      tester,
      const TimetablePreviewData(
        title: '抢课预览',
        weekCount: 20,
        inferredWeeks: true,
        courses: [
          TimetablePreviewCourse(
            id: 'pv-0',
            name: '体育',
            sectionName: '01 班',
            place: '',
            teachers: '',
            code: 'K002',
            kind: 'selected',
            day: 2,
            startSlot: 2,
            endSlot: 3,
            weeks: {1, 2, 3},
            weeksInferred: true,
          ),
        ],
      ),
    );

    expect(find.textContaining('没有提供周次'), findsOneWidget);
    expect(find.textContaining('/'), findsNothing);
  });
}
