import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_course_select/course_select_models.dart';

CourseOffer _offer({
  String id = 'K001',
  String name = '高等数学',
  String teacher = '',
  String scopeId = 's1',
}) => CourseOffer(
  id: id,
  name: name,
  teacher: teacher,
  time: '周一1-2节',
  location: 'A101',
  credit: '4.0',
  capacity: 60,
  selected: 10,
  scopeId: scopeId,
  raw: const {},
);

CourseSection _section(String id, String teacher) => CourseSection(
  id: id,
  courseId: 'K001',
  name: id,
  teacher: teacher,
  time: '周一1-2节',
  location: 'A101',
  capacity: 60,
  selected: 10,
  raw: const {},
);

void main() {
  test('同一 kch_id 的多位教师合并成一个组并保留顺序', () {
    final groups = groupCourseOffers([
      _offer(teacher: '李老师'),
      _offer(teacher: '王老师'),
      _offer(teacher: '李老师'),
    ]);
    expect(groups, hasLength(1));
    expect(groups.single.key, 's1|K001');
    expect(groups.single.name, '高等数学');
    expect(groups.single.offers, hasLength(3));
    expect(groups.single.teachers.map((t) => t.name), ['李老师', '王老师']);
    expect(groups.single.teachers.first.offer.teacher, '李老师');
    expect(groups.single.teachers.last.offer.teacher, '王老师');
  });

  test('不同课程不合并；没有 id 时按课程名分组', () {
    final groups = groupCourseOffers([
      _offer(id: 'K001', name: '高等数学', teacher: '李老师'),
      _offer(id: 'K002', name: '大学英语', teacher: '王老师'),
      _offer(id: '', name: '大学体育', teacher: '张老师'),
      _offer(id: '', name: '大学体育', teacher: '赵老师'),
    ]);
    expect(groups.map((g) => g.name), ['高等数学', '大学英语', '大学体育']);
    expect(groups[2].key, 's1|大学体育');
    expect(groups[2].teachers.map((t) => t.name), ['张老师', '赵老师']);
  });

  test('教师字段含多位教师时拆分去重', () {
    expect(teacherNamesOf('张三, 李四、张三'), ['张三', '李四']);
    final groups = groupCourseOffers([_offer(teacher: '张三, 李四')]);
    expect(groups.single.teachers.map((t) => t.name), ['张三', '李四']);
    expect(
      groups.single.teachers.every((t) => t.offer.teacher == '张三, 李四'),
      isTrue,
    );
  });

  test('没有教师名时生成待定选项', () {
    final groups = groupCourseOffers([_offer(teacher: '')]);
    expect(groups.single.teachers, hasLength(1));
    expect(groups.single.teachers.single.name, '');
  });

  test('sectionsForTeacher 按教师过滤，匹配不到时回退全部', () {
    final sections = [
      _section('s-li', '李老师'),
      _section('s-wang', '王老师'),
      _section('s-combo', '张三、李四'),
      _section('s-empty', ''),
    ];
    expect(sectionsForTeacher(sections, '王老师').map((s) => s.id), ['s-wang']);
    expect(sectionsForTeacher(sections, '张三').map((s) => s.id), ['s-combo']);
    expect(sectionsForTeacher(sections, '不存在'), sections);
    expect(sectionsForTeacher(sections, ''), sections);
  });

  test('教师关键词先精确后包含；教学班教师与课程行教师取并集', () {
    final sections = [
      _section('s-li', '李老师'),
      _section('s-zhang', '张明'),
      _section('s-zhanghua', '张明华'),
      _section('s-combo', '张三、李四'),
    ];
    expect(teacherNamesFromSections(sections), [
      '李老师',
      '张明',
      '张明华',
      '张三',
      '李四',
    ]);
    expect(matchingTeacherNames(['张明', '张明华', '李老师'], '张明'), ['张明']);
    expect(matchingTeacherNames(['张明', '张明华'], '张'), ['张明', '张明华']);
    expect(matchingTeacherNames(['张明', '张明华'], ''), isEmpty);
    expect(sectionsForTeacher(sections, '不存在', strict: true), isEmpty);

    final group = groupCourseOffers([_offer(teacher: '课程行教师')]).single;
    expect(teacherNamesOfGroup(group, [_section('s-wang', '王老师')]), [
      '课程行教师',
      '王老师',
    ]);
  });
}
