import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('演示模式：已选课程可退课，重复退课明确拒绝', () {
    const scope = CourseScope(
      id: 'demo',
      name: '主修选课',
      params: {'xkxnm': '2025', 'xkxqm': '12'},
    );
    final selected = DemoData.selectedCourses(scope);
    final course = selected.firstWhere((c) => c.name == '音乐鉴赏');

    final result = DemoData.dropCourse(scope, course);
    expect(result.status, CourseSelectStatus.success);
    expect(
      DemoData.selectedCourses(scope).any((c) => c.courseId == course.courseId),
      isFalse,
    );

    final again = DemoData.dropCourse(scope, course);
    expect(again.status, CourseSelectStatus.rejected);
  });
}
