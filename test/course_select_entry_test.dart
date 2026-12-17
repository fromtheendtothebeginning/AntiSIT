import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_course_select/plugin_course_select.dart';

void main() {
  test('抢课入口直接进入真实页面，不再停在适配提示页', () {
    final tool = const CourseSelectPlugin().tools(PluginRegistry()).single;
    expect(tool.open(), isA<CourseSelectPage>());
  });

  test('抢课插件声明课程表硬依赖与 AI 软依赖', () {
    const plugin = CourseSelectPlugin();
    expect(plugin.dependencies, contains(PluginIds.timetable));
    expect(plugin.optionalDependencies, contains(PluginIds.ai));
  });
}
