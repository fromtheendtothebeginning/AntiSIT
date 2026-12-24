import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_course_select/course_select_models.dart';

CourseOffer _offer({
  String id = 'K1',
  String code = 'C001',
  String name = '课程',
  String? codeId,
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
  raw: {if (code.isNotEmpty) 'kch': code, if (codeId != null) 'kch_id': codeId},
);

ClassRecommendedCourse _classCourse({
  String code = 'C001',
  String name = '课程',
  String codeId = '',
}) => ClassRecommendedCourse(
  name: name,
  courseCode: code,
  courseCodeId: codeId,
  teacher: '',
  weekday: null,
  weekdayName: '',
  periods: '',
  weeks: '',
  location: '',
  teachingClassId: '',
  teachingClassNumber: '',
  category: '',
);

void main() {
  test('班级课表匹配任一可读课程代码，忽略大小写和空白', () {
    final offer = _offer(code: ' C001 ', name: '课程甲');
    expect(
      courseExistsInClassTimetable(offer, [
        _classCourse(code: 'c001', name: '课程乙'),
      ]),
      isTrue,
    );
    expect(
      courseExistsInClassTimetable(offer, [
        _classCourse(code: 'C002', name: '课程乙'),
      ]),
      isFalse,
    );
    expect(
      courseExistsInClassTimetable(
        _offer(code: '', codeId: 'K-INTERNAL', name: '课程甲'),
        [_classCourse(code: 'K-INTERNAL', name: '课程乙')],
      ),
      isTrue,
    );
    expect(
      courseExistsInClassTimetable(_offer(code: 'C001', name: '课程甲'), [
        _classCourse(code: 'OLD-C001', name: '课程乙', codeId: 'C001'),
      ]),
      isTrue,
    );
  });

  test('代码不一致但规范化课程名相同仍命中，名称也不同才排除', () {
    final offer = _offer(code: 'C001', name: '同名课程');
    expect(
      courseExistsInClassTimetable(offer, [
        _classCourse(code: 'C002', name: '同名课程'),
      ]),
      isTrue,
    );
    expect(
      courseExistsInClassTimetable(offer, [
        _classCourse(code: 'C002', name: '另一门课程'),
      ]),
      isFalse,
    );
  });

  test('缺有效代码或只有内部代码时按规范化课程名兜底', () {
    final withCode = _offer(code: 'C001', name: '  大学  英语 ');
    final withoutCode = _offer(
      id: '0123456789abcdef0123456789abcdef',
      code: '',
      name: '大学 英语',
    );
    final classWithoutCode = _classCourse(code: '', name: '大学  英语');
    final classWithCode = _classCourse(code: 'C999', name: '大学 英语');
    expect(courseExistsInClassTimetable(withCode, [classWithoutCode]), isTrue);
    expect(courseExistsInClassTimetable(withoutCode, [classWithCode]), isTrue);
    expect(courseExistsInClassTimetable(withCode, [classWithCode]), isTrue);
    expect(
      courseExistsInClassTimetable(
        _offer(code: '', codeId: '123456', name: '计算机组成原理'),
        [_classCourse(code: 'COMP-01', name: '计算机组成原理')],
      ),
      isTrue,
    );
    expect(courseExistsInClassTimetable(withCode, const []), isFalse);
  });

  test('演示推荐课表仅覆盖部分可选课程且能与真实代码匹配', () {
    const scope = CourseScope(id: 'demo', name: '主修课程', params: {});
    final offers = DemoData.courseOffers(scope);
    final timetable = DemoData.classRecommendedTimetable(scope);
    final matched = offers
        .where((o) => courseExistsInClassTimetable(o, timetable))
        .toList();
    expect(offers.length, 5);
    expect(timetable.length, 3);
    expect(matched.length, 3);
    expect(matched.any((o) => o.name == '机器人创新实践'), isFalse);
  });
}
