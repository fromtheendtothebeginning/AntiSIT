import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_course_select/course_select_models.dart';

CourseOffer _offer({
  String id = 'K1',
  String code = 'C001',
  String name = '课程',
}) => CourseOffer(
  id: id,
  name: name,
  teacher: '',
  time: '',
  location: '',
  credit: '',
  capacity: 1,
  selected: 0,
  scopeId: 's',
  raw: {if (code.isNotEmpty) 'kch': code},
);

SelectedCourse _screened({
  String courseId = 'C001',
  String name = '课程',
  Map<String, String> raw = const {},
}) => SelectedCourse(
  id: '',
  name: name,
  teacher: '',
  courseId: courseId,
  sectionId: '',
  raw: raw,
  enrollmentState: CourseEnrollmentState.rejected,
);

void main() {
  test('课程代码优先且忽略大小写空白，教师和教学班不要求相同', () {
    expect(
      courseMatchesScreenedHistory(
        _offer(code: ' C001 ', name: '新课程名'),
        _screened(courseId: 'c001', name: '旧课程名'),
      ),
      isTrue,
    );
    expect(
      courseMatchesScreenedHistory(
        _offer(code: 'C001', name: '同名课程'),
        _screened(courseId: 'C002', name: '同名课程'),
      ),
      isFalse,
    );
  });

  test('任一方缺可读代码才按完整规范化课程名兜底，GUID 不算代码', () {
    final withCode = _offer(code: 'C001', name: '  大学  英语 ');
    final guidOnly = _offer(
      id: '0123456789abcdef0123456789abcdef',
      code: '',
      name: '大学 英语',
    );
    final screenedWithoutCode = _screened(courseId: '', name: '大学  英语');
    final screenedWithCode = _screened(courseId: 'C999', name: '大学 英语');
    final guidScreened = _screened(
      courseId: 'abcdef0123456789abcdef0123456789',
      name: '大学 英语',
    );
    expect(courseMatchesScreenedHistory(withCode, screenedWithoutCode), isTrue);
    expect(courseMatchesScreenedHistory(guidOnly, screenedWithCode), isTrue);
    expect(courseMatchesScreenedHistory(withCode, screenedWithCode), isFalse);
    expect(courseMatchesScreenedHistory(guidOnly, guidScreened), isTrue);
    expect(
      courseMatchesScreenedHistory(
        _offer(code: 'C001', name: '大学英语'),
        _screened(courseId: '', name: '大学英语（口语）'),
      ),
      isFalse,
    );
  });

  test('课程组任一 offer 命中即命中，演示数据可筛出未选候选且已有已选历史', () {
    final group = groupCourseOffers([
      _offer(id: 'K1', code: 'C001', name: '课程甲'),
      _offer(id: 'K1', code: 'C002', name: '课程甲'),
    ]).single;
    expect(
      courseGroupMatchesScreenedHistory(group, [_screened(courseId: 'C002')]),
      isTrue,
    );
    expect(
      courseGroupMatchesScreenedHistory(
        const CourseOfferGroup(
          key: 'empty',
          name: '',
          offers: [],
          teachers: [],
        ),
        [_screened()],
      ),
      isFalse,
    );

    const scope = CourseScope(id: 'demo', name: '主修课程', params: {});
    final offers = DemoData.courseOffers(scope);
    final selected = DemoData.selectedCourses(scope);
    final history = DemoData.screenedOutCourses();
    final groups = groupCourseOffers(offers);
    final candidates = [
      for (final g in groups)
        if (courseGroupMatchesScreenedHistory(g, history) &&
            !selected.any(
              (s) => courseMatchesScreenedHistory(g.offers.first, s),
            ))
          g.name,
    ];
    expect(candidates, contains('人工智能导论'));
    expect(candidates, isNot(contains('音乐鉴赏')));
  });
}
