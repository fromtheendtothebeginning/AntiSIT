import 'dart:io';
import 'dart:typed_data';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_timetable/plugin_timetable.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Excel 预览默认全选但不写盘，确认后一次应用并显示撤销入口', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await AppState.I.load();
    final store = TimetableStore.instance;
    store.semesters = {};
    store.active = '';
    final tt = SemesterTt(name: '大一上', startDate: '2026-09-07', weekCount: 19);
    store.semesters['2026-3'] = tt;
    store.active = '2026-3';
    for (var d = 0; d < 5; d++) {
      tt.courses.add(
        TtCourse(
          id: 'oop-$d',
          name: '面向对象程序设计课程设计',
          place: '奉贤机房',
          teachers: '于万钧',
          day: d,
          slotStart: 0,
          slotEnd: 3,
          weekType: 'all',
          weekStart: 1,
          weekEnd: 19,
          code: '2602137',
          clazz: 'OOP-01班',
        ),
      );
      tt.courses.add(
        TtCourse(
          id: 'other-class',
          name: '面向对象程序设计课程设计',
          place: '奉贤机房',
          teachers: '于万钧',
          day: 0,
          slotStart: 2,
          slotEnd: 3,
          weekType: 'all',
          weekStart: 1,
          weekEnd: 19,
          code: '2602188',
          clazz: 'OOP-02班',
        ),
      );
    }
    final bytes = Uint8List.fromList(
      File('test/fixtures/timetable_excel_week18.xlsx').readAsBytesSync(),
    );
    final wb = readTtXlsx(bytes);
    final plan = buildTtExcelPlan(tt, wb);
    expect(plan.groups.single.originals, hasLength(5));
    expect(plan.groups, hasLength(1), reason: '同教师的其他教学班不得进入候选');
    expect(
      plan.groups.single.variants.every((c) => c.id.startsWith('oop-')),
      isTrue,
    );
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: TimetableExcelPreviewPage(
          semesterKey: '2026-3',
          fileName: '测试安排.xlsx',
          fingerprint: 'fp',
          workbook: wb,
          plan: plan,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('确认调整'), findsOneWidget);
    expect(find.textContaining('二教I106'), findsWidgets);
    expect(
      find.textContaining('本人课表：课程代码 2602137 · 教学班 OOP-01班'),
      findsOneWidget,
    );
    expect(find.textContaining('表内序号 2602137'), findsNWidgets(5));
    expect(find.textContaining('OOP-02班'), findsNothing);
    expect(find.byType(Checkbox), findsNWidgets(10));
    expect(tt.courseChanges, isEmpty, reason: '仅预览不修改');
    expect(tt.courseChangeGroups, isEmpty);
    final confirm = find.text('确认应用 5 节原安排 → 5 节新安排');
    await tester.ensureVisible(confirm);
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(tt.courseChangeGroups, hasLength(1));
    expect(tt.courseChanges, hasLength(5));
    expect(tt.courseChanges.every((c) => c.code == '2602137'), isTrue);
    expect(tt.courseChanges.every((c) => c.clazz == 'OOP-01班'), isTrue);
    expect(tt.courseChanges.every((c) => c.excelCode == '2602137'), isTrue);
    expect(tt.courseChangeGroups.single.name, '测试安排.xlsx');
    expect(
      TimetableStore.instance.toJson()['semesters']['2026-3']['courseChanges'],
      hasLength(5),
    );
  });
}
