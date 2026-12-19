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

  testWidgets('多时段详情列出全部时间与配对地点，并显示可读课程代码', (tester) async {
    final data = TimetablePreviewData(
      title: '抢课预览',
      weekCount: 12,
      courses: [
        TimetablePreviewCourse(
          id: 'pv-0',
          name: '计算机组成原理',
          sectionName: '01 班',
          place: '二教F107',
          teachers: '林捷',
          code: 'B2180022',
          kind: 'selected',
          day: 0,
          startSlot: 6,
          endSlot: 7,
          weeks: {for (var w = 1; w <= 12; w++) w},
          weeksInferred: false,
          courseKey: 'selected:course-1',
        ),
        TimetablePreviewCourse(
          id: 'pv-1',
          name: '计算机组成原理',
          sectionName: '01 班',
          place: '二教F102',
          teachers: '林捷',
          code: 'B2180022',
          kind: 'selected',
          day: 3,
          startSlot: 6,
          endSlot: 7,
          weeks: {for (var w = 1; w <= 12; w++) w},
          weeksInferred: false,
          courseKey: 'selected:course-1',
        ),
      ],
    );
    await pumpPreview(tester, data);
    await tester.tap(find.text('计算机组成原理').first);
    await tester.pumpAndSettle();

    expect(find.text('周一 第7-8节 · 1-12周\n周四 第7-8节 · 1-12周'), findsOneWidget);
    expect(find.text('周一 第7-8节 二教F107；周四 第7-8节 二教F102'), findsOneWidget);
    expect(find.text('林捷'), findsWidgets);
    expect(find.text('B2180022'), findsOneWidget);
    expect(find.textContaining('385F94'), findsNothing);
  });

  testWidgets('详情不把 32 位 GUID 内部 ID 当课程代码', (tester) async {
    const data = TimetablePreviewData(
      title: '抢课预览',
      weekCount: 3,
      courses: [
        TimetablePreviewCourse(
          id: 'pv-0',
          name: '毛概',
          sectionName: '01 班',
          place: 'A101',
          teachers: '王老师',
          code: '385F94B64B058BEFE065E2219BB20201',
          kind: 'selected',
          day: 0,
          startSlot: 0,
          endSlot: 1,
          weeks: {1, 2},
          weeksInferred: false,
        ),
      ],
    );
    await pumpPreview(tester, data);
    await tester.tap(find.text('毛概'));
    await tester.pumpAndSettle();

    expect(find.textContaining('385F94'), findsNothing);
    expect(find.text('课程代码'), findsNothing);
  });
}
