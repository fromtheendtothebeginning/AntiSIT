import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_course_select/course_select_text.dart';
import 'package:plugin_course_select/course_select_widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppState.I.load();
    await PluginI18n.load(kCourseSelectTextId);
  });

  testWidgets('多位教师渲染为胶囊，点击回调选中的教师', (tester) async {
    String? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CourseTeacherPicker(
            teachers: const ['李老师', '王老师', ''],
            selected: '李老师',
            onSelected: (name) => picked = name,
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('教师'), findsOneWidget);
    expect(find.byType(ChoiceChip), findsNWidgets(3));
    expect(find.text('待定'), findsOneWidget);
    final selectedChip = tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, '李老师'),
    );
    expect(selectedChip.selected, isTrue);

    await tester.tap(find.text('王老师'));
    await tester.pump();
    expect(picked, '王老师');
  });
}
