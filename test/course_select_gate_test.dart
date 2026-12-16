import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_course_select/plugin_course_select.dart';

/// 抢课适配期间：唯一的工具入口只进入提示页，原页面与接口继续保留。
void main() {
  tearDown(() => CourseSelectPlugin.ready = false);

  testWidgets('工具入口显示正在适配中，没有其他操作', (tester) async {
    await PluginI18n.load(kCourseSelectTextId);

    final tool = const CourseSelectPlugin().tools(PluginRegistry()).single;
    expect(tool.open(), isA<CourseSelectAdaptingPage>());

    await tester.pumpWidget(MaterialApp(home: tool.open()));
    await tester.pumpAndSettle();

    expect(find.text('抢课'), findsOneWidget);
    expect(find.text('正在适配中'), findsOneWidget);
    expect(find.byType(IconButton), findsNothing);
    expect(find.byType(ElevatedButton), findsNothing);
    expect(find.byType(TextButton), findsNothing);
  });
}
