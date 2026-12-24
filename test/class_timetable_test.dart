import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_course_select/course_select_models.dart';
import 'package:plugin_course_select/course_select_text.dart';

void main() {
  const jxbHex = '60128FFD4569160AE065E2219BB20201';
  const otherHex = '60124A6EF97214B3E065E2219BB20201';

  test('从真实字段解析班级推荐课表，保留班级序号与安排', () {
    final rows = parseClassRecommendedTimetable({
      'qsxqj': '1',
      'kbList': [
        {
          'kcmc': 'JAVA程序设计',
          'kch': 'B3180012',
          'kch_id': 'OLD-KCH-0001',
          'xm': '孙怀英',
          'xqj': '2',
          'xqjmc': '星期二',
          'jcs': '5-6',
          'zcd': '1-10周',
          'cdmc': '二教I104',
          'jxb_id': jxbHex,
          'jxbmc': '2650889',
          'kclbmc': '专业必修',
        },
        {'kcmc': ''},
      ],
    });
    expect(rows, hasLength(1));
    final row = rows.single;
    expect(row.name, 'JAVA程序设计');
    expect(row.courseCode, 'B3180012');
    expect(row.courseCodeId, 'OLD-KCH-0001');
    expect(row.teacher, '孙怀英');
    expect(row.weekday, 2);
    expect(row.weekdayName, '星期二');
    expect(row.periods, '5-6');
    expect(row.weeks, '1-10周');
    expect(row.location, '二教I104');
    expect(row.teachingClassNumber, '2650889');
    expect(row.category, '专业必修');
  });

  test('班级推荐课表空列表合法，缺少 kbList 明确报解析失败', () {
    expect(parseClassRecommendedTimetable({'kbList': []}), isEmpty);
    expect(
      () => parseClassRecommendedTimetable({'message': '登录页'}),
      throwsA(isA<ApiError>()),
    );
  });

  test('选课轮次缺少班级/年级/专业标识时不发出无效查询', () {
    const incomplete = CourseScope(
      id: 's1',
      name: '主修',
      params: {'xkxnm': '2026', 'xkxqm': '12', 'njdm_id': '2025'},
    );
    expect(buildZfClassRecommendedTimetableParams(incomplete), isEmpty);
    const full = CourseScope(
      id: 's1',
      name: '主修',
      params: {
        'xkxnm': '2026',
        'xkxqm': '12',
        'njdm_id': '2025',
        'zyh_id': 'ZY-GUID',
        'bh_id': 'BH-GUID',
      },
    );
    expect(buildZfClassRecommendedTimetableParams(full), {
      'xnm': '2026',
      'xqm': '12',
      'njdm_id': '2025',
      'zyh_id': 'ZY-GUID',
      'bh_id': 'BH-GUID',
      'tjkbzdm': '1',
      'tjkbzxsdm': '0',
    });
  });

  test('真实结构下教学班行从同一 jxb_id 的课程行继承数字序号，且不串用其他班', () {
    const offer = CourseOffer(
      id: 'K001',
      name: 'JAVA程序设计',
      teacher: '',
      time: '',
      location: '',
      credit: '',
      capacity: 79,
      selected: 75,
      scopeId: 's1',
      raw: {'kcmc': 'JAVA程序设计', 'jxb_id': jxbHex, 'jxbmc': '2650889'},
    );
    final sections = parseZfCourseSections({
      'tmpList': [
        {
          'jxb_id': jxbHex,
          'do_jxb_id': 'SUBMIT-TOKEN',
          'jsxx': '1001/孙怀英/讲师',
          'sksj': '星期二第5-6节{1-10周}',
          'jxbrl': '79',
          'yxzrs': '75',
          'jxbzls': '2',
        },
        {
          'jxb_id': otherHex,
          'do_jxb_id': 'OTHER-TOKEN',
          'jxbrl': '30',
          'yxzrs': '2',
        },
      ],
    }, offer);
    expect(sections, hasLength(2));
    expect(sections[0].teachingClassNumber, '2650889');
    expect(sections[0].teachingClassNumberFor(offer), '2650889');
    expect(courseSectionLabel(sections[0]), '教学班 2650889');
    expect(courseSectionLabel(sections[0], offer: offer), '教学班 2650889');
    expect(sections[1].teachingClassNumber, isEmpty);
    expect(courseSectionLabel(sections[1], offer: offer), '教学班');
    const cachedOld = CourseSection(
      id: jxbHex,
      courseId: 'K001',
      name: '',
      teacher: '',
      time: '',
      location: '',
      capacity: 79,
      selected: 75,
      raw: {'jxb_id': jxbHex, 'do_jxb_id': 'SUBMIT-TOKEN'},
    );
    expect(courseSectionLabel(cachedOld), '教学班');
    expect(courseSectionLabel(cachedOld, offer: offer), '教学班 2650889');
    const plan = CourseScope(id: 's1', name: '主修', params: {});
    expect(targetPlanEntry(plan, offer, cachedOld).sectionName, '教学班 2650889');
  });
}
