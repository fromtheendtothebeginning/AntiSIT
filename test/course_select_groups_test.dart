import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_course_select/course_select_models.dart';

CourseOffer _offer({
  String id = 'K001',
  String name = '高等数学',
  String teacher = '',
  String scopeId = 's1',
  String time = '周一1-2节',
  Map<String, String> raw = const {},
}) => CourseOffer(
  id: id,
  name: name,
  teacher: teacher,
  time: time,
  location: 'A101',
  credit: '4.0',
  capacity: 60,
  selected: 10,
  scopeId: scopeId,
  raw: raw,
);

CourseSection _section(
  String id,
  String teacher, {
  String time = '周一1-2节',
  String? name,
}) => CourseSection(
  id: id,
  courseId: 'K001',
  name: name ?? id,
  teacher: teacher,
  time: time,
  location: 'A101',
  capacity: 60,
  selected: 10,
  raw: {'jxb_id': id},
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
    final numbered = [
      _section('2650889', '甲', name: ''),
      _section('2650890', '乙', name: ''),
      _section('2650891', '甲', name: ''),
    ];
    final filtered = sectionsForTeacher(numbered, '甲');
    expect(filtered.map((s) => s.teachingClassNumber), ['2650889', '2650891']);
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

  test('课程类型优先类别与性质，缺失时回退类别名/代码', () {
    expect(
      courseTypeLabel(_offer(raw: const {'kclbmc': '通识课', 'kcxzmc': '必修'})),
      '通识课 · 必修',
    );
    expect(
      courseTypeLabel(_offer(raw: const {'kclbmc': '通识选修课', 'kcxzmc': '选修'})),
      '通识课 · 选修',
    );
    expect(courseTypeLabel(_offer(raw: const {'kcxzmc': '必修'})), '必修');
    expect(courseTypeLabel(_offer(raw: const {'kcbj': '主修'})), '主修');
    expect(
      courseTypeLabel(_offer(raw: const {'kklxmc': '板块课(体育)'})),
      '板块课(体育)',
    );
    expect(courseTypeLabel(_offer(), scopeName: '通识选修课'), '通识课');
    expect(courseTypeLabel(_offer(raw: const {'kklxdm': '10'})), '通识课');
    expect(
      courseTypeLabel(
        _offer(raw: const {'kklxdm': '10', 'kzmc': '通识课,企业文化与职业素养'}),
      ),
      '企业文化与职业素养',
    );
    expect(
      courseTypeLabel(
        _offer(raw: const {'kklxdm': '10', 'kzmc': '通识课,人文精神与明德修养'}),
      ),
      '人文精神与明德修养',
    );
    expect(
      courseTypeLabel(
        _offer(raw: const {'kzmc': '通识课，人文精神与明德修养', 'kcxzmc': '必修'}),
      ),
      '人文精神与明德修养',
    );
    expect(
      courseTypeLabel(
        _offer(raw: const {'kklxdm': '10', 'kzmc': '通识课,历史文化与公民素养、人文精神与明德修养'}),
      ),
      '历史文化与公民素养 · 人文精神与明德修养',
    );
    expect(
      courseTypeLabel(_offer(raw: const {'kklxdm': '10', 'kzmc': '人文精神与明德修养'})),
      '人文精神与明德修养',
    );
    expect(
      courseTypeLabel(_offer(raw: const {'kklxdm': '10', 'kzmc': '通识课'})),
      '通识课',
    );
    expect(
      courseTypeLabel(_offer(raw: const {'kklxdm': '10'}), nature: '选修'),
      '通识课 · 选修',
    );
    expect(
      courseTypeLabel(_offer(), scopeName: '通识选修课', nature: '必修'),
      '通识课 · 必修',
    );
    // 非通识课程不用教学班性质覆盖原来的回退标签。
    expect(courseTypeLabel(_offer(), scopeName: '主修选课', nature: '必修'), '主修选课');
    expect(courseTypeLabel(_offer()), '');
  });

  test('从 kzmc 解析通识课程的具体类别', () {
    expect(
      courseGeneralCategory(_offer(raw: const {'kzmc': '通识课,人文精神与明德修养'})),
      '人文精神与明德修养',
    );
    expect(
      courseGeneralCategory(_offer(raw: const {'kzmc': '通识选修课，历史文化与公民素养'})),
      '历史文化与公民素养',
    );
    expect(courseGeneralCategory(_offer(raw: const {'kzmc': '通识课'})), '');
    expect(courseGeneralCategory(_offer()), '');
  });

  test('从教学班读取课程性质，供通识课标签组合', () {
    const section = CourseSection(
      id: 'JXB1',
      courseId: 'K001',
      name: '01 班',
      teacher: '',
      time: '',
      location: '',
      capacity: null,
      selected: null,
      raw: {'kclbmc': '通识课', 'kcxzmc': '选修'},
    );
    expect(courseNatureFromSections(const [section]), '选修');
    expect(courseNatureFromSections(const []), '');
  });

  test('同一课程教学班不冲突在前且保持稳定顺序，可屏蔽冲突项', () {
    final scope = CourseScope(id: 's1', name: '主修', params: const {});
    final selected = SelectedCourse(
      id: 'SEL1',
      name: '已选课',
      teacher: '',
      courseId: 'K900',
      sectionId: 'SEL1',
      time: '周一1-2节',
      location: '',
      credit: '',
      raw: const {},
    );
    final plan = [selectedPlanEntry(scope, selected)];
    final sections = [
      _section('c1', '甲', time: '周一1-2节'),
      _section('f1', '乙', time: '周二1-2节'),
      _section('c2', '丙', time: '周一1-2节'),
      _section('f2', '丁', time: '周三1-2节'),
    ];

    final ordered = orderSectionsByConflict(scope, _offer(), sections, plan);
    expect(ordered.sections.map((s) => s.id), ['f1', 'f2', 'c1', 'c2']);
    expect(ordered.sections.map((s) => s.teachingClassNumber), [
      'f1',
      'f2',
      'c1',
      'c2',
    ]);
    expect(ordered.hiddenCount, 0);

    final hidden = orderSectionsByConflict(
      scope,
      _offer(),
      sections,
      plan,
      hideConflicting: true,
    );
    expect(hidden.sections.map((s) => s.id), ['f1', 'f2']);
    expect(hidden.sections.map((s) => s.teachingClassNumber), ['f1', 'f2']);
    expect(hidden.hiddenCount, 2);

    final noPlan = orderSectionsByConflict(
      scope,
      _offer(),
      sections,
      const [],
      hideConflicting: true,
    );
    expect(noPlan.sections.map((s) => s.id), ['c1', 'f1', 'c2', 'f2']);
    expect(noPlan.hiddenCount, 0);

    final pending = targetPlanEntry(
      scope,
      _offer(id: 'K002', time: '周二1-2节'),
      _section('p1', '戊', time: '周二1-2节'),
    );
    final withPending = orderSectionsByConflict(scope, _offer(), sections, [
      ...plan,
      pending,
    ], hideConflicting: true);
    expect(withPending.sections.map((s) => s.id), ['f2']);
    expect(withPending.hiddenCount, 3);
  });

  test('全部教学班都冲突才判定整门课冲突，混合或空列表不隐藏', () {
    final scope = CourseScope(id: 's1', name: '主修', params: const {});
    final selected = SelectedCourse(
      id: 'SEL1',
      name: '已选课',
      teacher: '',
      courseId: 'K900',
      sectionId: 'SEL1',
      time: '周一1-2节',
      location: '',
      credit: '',
      raw: const {},
    );
    final plan = [selectedPlanEntry(scope, selected)];
    final offer = _offer();
    expect(
      allSectionsConflict(scope, offer, [
        _section('c1', '甲', time: '周一1-2节'),
        _section('c2', '乙', time: '周一1-2节'),
      ], plan),
      isTrue,
    );
    expect(
      allSectionsConflict(scope, offer, [
        _section('c1', '甲', time: '周一1-2节'),
        _section('f1', '乙', time: '周二1-2节'),
      ], plan),
      isFalse,
    );
    final cache = SectionConflictCache()..updatePlan(plan);
    bool blocked(String id, String time) =>
        cache.conflicts(scope, offer, _section(id, '甲', time: time));
    expect(blocked('c1', '周一1-2节'), isTrue);
    expect(blocked('new', '周二1-2节'), isFalse);
    expect(blocked('c1', '周二1-2节'), isFalse);
    cache.updatePlan([]);
    expect(blocked('c1', '周一1-2节'), isFalse);
    expect(allSectionsConflict(scope, offer, const [], plan), isFalse);
    expect(
      allSectionsConflict(scope, offer, [
        _section('c1', '甲', time: '周一1-2节'),
      ], const []),
      isFalse,
    );
  });

  group('已选课程匹配', () {
    const scope = CourseScope(id: 's1', name: '主修', params: {});
    CoursePlanEntry selected({
      String courseId = '',
      String name = '',
      String sectionId = '',
    }) {
      final c = SelectedCourse(
        id: 'TOKEN-$sectionId',
        name: name,
        teacher: '',
        courseId: courseId,
        sectionId: sectionId,
        raw: {'jxb_id': sectionId, 'do_jxb_id': 'TOKEN-$sectionId'},
      );
      return selectedPlanEntry(scope, c);
    }

    test('课程 ID 优先，只有任一方缺 ID 才按规范化名称回退', () {
      final byId = selected(courseId: 'K001', name: '不同名称');
      expect(selectedPlanMatchesOffer(byId, _offer(id: 'K001')), isTrue);
      expect(selectedPlanMatchesOffer(byId, _offer(id: 'K002')), isFalse);
      final byName = selected(name: '  Java  程序设计 ');
      expect(
        selectedPlanMatchesOffer(byName, _offer(id: '', name: 'JAVA 程序设计')),
        isTrue,
      );
      expect(
        selectedPlanMatchesOffer(byName, _offer(id: '', name: '数据结构')),
        isFalse,
      );
      final pending = targetPlanEntry(
        scope,
        _offer(id: 'K001'),
        _section('1', '甲'),
      );
      expect(selectedPlanMatchesOffer(pending, _offer(id: 'K001')), isFalse);
    });

    test('精确教学班按稳定 ID 匹配，整组只要有已选即隐藏', () {
      const jxb = '5FFC37309753BE77E065E2219BB20201';
      final entry = selected(
        courseId: 'K001',
        name: 'JAVA程序设计',
        sectionId: jxb,
      );
      final offer = _offer(id: 'K001', name: 'JAVA程序设计');
      expect(
        selectedPlanMatchesSection(entry, offer, _section(jxb, '甲')),
        isTrue,
      );
      expect(
        selectedPlanMatchesSection(entry, offer, _section('OTHER-SEC', '甲')),
        isFalse,
      );
      final group = groupCourseOffers([offer]).single;
      expect(selectedGroupContainsCourse(group, [entry]), isTrue);
      expect(
        selectedGroupContainsCourse(
          groupCourseOffers([_offer(id: 'K002', name: '数据结构')]).single,
          [entry],
        ),
        isFalse,
      );
    });
  });
}
