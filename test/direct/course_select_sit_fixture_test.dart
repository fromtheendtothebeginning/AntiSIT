import 'dart:convert';
import 'dart:io';

import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';

/// 依据 SIT 真实抓包结构制作的脱敏夹具（不含真实身份信息）。
/// 教学班无 jxbmc 时展示教务真实编号 jxb_id；提交仍用 do_jxb_id 令牌。
void main() {
  group('SIT 选课脱敏夹具', () {
    late String details;
    late Map<String, dynamic> partDisplay;
    late List<dynamic> sectionsJson;
    late List<dynamic> selectedJson;

    setUpAll(() {
      details = File(
        'test/fixtures/course_select/sit_details.html',
      ).readAsStringSync();
      partDisplay =
          jsonDecode(
                File(
                  'test/fixtures/course_select/sit_part_display.json',
                ).readAsStringSync(),
              )
              as Map<String, dynamic>;
      sectionsJson =
          jsonDecode(
                File(
                  'test/fixtures/course_select/sit_sections.json',
                ).readAsStringSync(),
              )
              as List<dynamic>;
      selectedJson =
          jsonDecode(
                File(
                  'test/fixtures/course_select/sit_selected.json',
                ).readAsStringSync(),
              )
              as List<dynamic>;
    });

    test('首页壳没有类别，详情从 8 个 queryCourse 锚点取标签与参数', () {
      const shell = '<input type="hidden" name="csrftoken" value="x">';
      expect(
        parseZfCourseCategories(shell, parseZfHiddenFields(shell)),
        isEmpty,
      );
      final hidden = parseZfHiddenFields(details);
      expect(hidden['xkxnm'], '2026');
      expect(hidden['xkxqm'], '12');
      expect(hidden['adzxk'], '0');
      expect(hidden['kxqxsbj'], '0');
      expect(hidden['firstKklxmc'], '主修课程');
      final cats = parseZfCourseCategories(details, hidden);
      expect(cats, hasLength(8));
      expect(cats.map((c) => c.name).toList(), [
        '主修课程',
        '板块课(大学英语Ⅱ)',
        '板块课(体育2)',
        '板块课(大学英语4)',
        '板块课(体育4)',
        '板块课(体育（下）)',
        '通识选修课',
        '非计划课程',
      ]);
      expect(cats.first.category, '01');
      expect(cats.first.control.id, 'KZ-MAIN');
      expect(cats.first.control.xh, 'XH-MAIN');
      expect(cats[1].category, '06');
      expect(cats[1].control.id, 'KZ-ENG2');
      expect(cats.last.category, '15');
    });

    test('课程列表：tmpList、无 jxbrl/jsxx 时容量为空且教师为空', () {
      final offers = parseZfCourseOffers(
        partDisplay,
        scopeId: 'zf-0-01',
        scopeParams: const {'xkxnm': '2026', 'xkxqm': '12'},
      );
      expect(offers, hasLength(3));
      expect(offers[0].id, 'K001');
      expect(offers[0].teacher, isEmpty);
      expect(offers[0].capacity, isNull);
      expect(offers[0].selected, 58);
      expect(offers[0].isFull, isFalse);
      expect(offers[0].raw['xxkbj'], '0');
      expect(offers[1].raw['xxkbj'], '1');
      expect(offers[1].raw['cxbj'], '1');
      expect(offers[2].raw['fxbj'], '1');
      expect(offers[0].raw['xkxnm'], '2026');
    });

    test('教学班：顶层数组、无控制值、jsxx 取姓名、br 分段、地点去重', () {
      const course = CourseOffer(
        id: 'K001',
        name: '高等数学',
        teacher: '',
        time: '',
        location: '',
        credit: '',
        capacity: null,
        selected: null,
        scopeId: 'zf-0-01',
        raw: {},
      );
      final sections = parseZfCourseSections(sectionsJson, course);
      expect(sections, hasLength(2));
      expect(sections[0].id, 'JXB-1');
      expect(sections[0].name, isEmpty);
      expect(sections[0].teachingClassNumber, 'JXB-1');
      expect(sections[1].teachingClassNumber, 'JXB-2');
      expect(sections[0].selectionId, 'TOKEN-1');
      expect(sections[0].courseId, 'K001');
      expect(sections[0].teacher, '张明');
      expect(sections[0].time, '星期二第5-6节{1-10周}；星期四第3-4节{1-3周(单)}');
      expect(sections[0].location, '一教A101');
      expect(sections[0].capacity, 60);
      expect(sections[0].selected, 58);
      expect(sections[0].remaining, 2);
      expect(sections[0].control.isEmpty, isTrue);
      expect(sections[0].raw.containsKey('kch_id'), isFalse);
      expect(sections[0].raw.containsKey('xkkz_id'), isFalse);
      expect(sections[1].teacher, '李华');
      expect(sections[1].location, '二教B202');
      final roundTrip = CourseSection.fromJson(
        jsonDecode(jsonEncode(sections[1].toJson())) as Map<String, dynamic>,
      );
      expect(roundTrip.id, 'JXB-2');
      expect(roundTrip.teachingClassNumber, 'JXB-2');
      expect(roundTrip.selectionId, 'TOKEN-2');
      expect(sections[1].toJson().containsKey('ordinal'), isFalse);
      final meetings = parseCourseMeetings(sections[1].time);
      expect(meetings, hasLength(1));
      expect(meetings.single.weeks, {3, 5, 7, 9, 11, 13, 15, 16});
    });

    test('教学班编号取真实 jxb_id，不把提交令牌当作展示号或误提交编号', () {
      const course = CourseOffer(
        id: 'K-JAVA',
        name: 'JAVA程序设计',
        teacher: '',
        time: '',
        location: '',
        credit: '',
        capacity: null,
        selected: null,
        scopeId: 'zf-0-01',
        raw: {},
      );
      final list = parseZfCourseSections([
        {
          'jxb_id': '2650889',
          'do_jxb_id': 'SUBMIT-TOKEN-ONLY',
          'jxbmc': '',
          'jsxx': '1001/孙怀英/讲师',
          'sksj': '星期二第5-6节{1-10周}',
          'jxdd': '一教A108',
          'jxbrl': '79',
          'yxzrs': '74',
          'xf': '2.0',
        },
      ], course);
      expect(list, hasLength(1));
      expect(list.single.name, isEmpty);
      expect(list.single.teachingClassNumber, '2650889');
      expect(list.single.selectionId, 'SUBMIT-TOKEN-ONLY');
      expect(
        buildZfSelectParams(course, list.single)['jxb_ids'],
        'SUBMIT-TOKEN-ONLY',
      );
    });

    test('已选：顶层数组与 jsxx/时间清洗', () {
      final selected = parseZfSelectedCourses(selectedJson);
      expect(selected, hasLength(2));
      expect(selected[0].courseId, 'K001');
      expect(selected[0].sectionId, 'JXB-1');
      expect(selected[0].teacher, '张明');
      expect(selected[0].time, '星期二第5-6节{1-10周}；星期四第3-4节{1-3周(单)}');
      expect(selected[0].location, '一教A101');
      expect(selected[1].teacher, '李华');
      expect(selected[1].time, '星期四第3-4节{1-3周(单)}');
    });

    test('请求字段：教学班带两个控制值，提交计算 sxbj 与空 jcxx_id', () {
      final hidden = parseZfHiddenFields(details);
      final cat = parseZfCourseCategories(details, hidden).first;
      final raw = <String, String>{
        ...hidden,
        'xkkz_id': cat.control.id,
        'xkkz_xh': cat.control.xh,
        'kklxdm': cat.category,
        'njdm_id': cat.grade,
        'zyh_id': cat.major,
        'jg_id_1': 'JG-01',
      };
      final offer = CourseOffer(
        id: 'K001',
        name: '高等数学',
        teacher: '',
        time: '',
        location: '',
        credit: '',
        capacity: null,
        selected: null,
        scopeId: 'zf-0-01',
        raw: raw,
      );
      final sectionParams = buildZfSectionParams(offer);
      expect(sectionParams['kch_id'], 'K001');
      expect(sectionParams['xkkz_id'], 'KZ-MAIN');
      expect(sectionParams['xkkz_xh'], 'XH-MAIN');
      expect(sectionParams['adzxk'], '0');
      expect(sectionParams['kxqxsbj'], '0');
      expect(sectionParams['dzm'], '');
      expect(sectionParams['jg_id'], 'JG-01');

      final sections = parseZfCourseSections(sectionsJson, offer);
      final selectParams = buildZfSelectParams(offer, sections.first);
      expect(selectParams['jxb_ids'], 'TOKEN-1');
      expect(selectParams['kch_id'], 'K001');
      expect(selectParams['kcmc'], '高等数学');
      expect(selectParams['kklxdm'], '01');
      expect(selectParams['xkxnm'], '2026');
      expect(selectParams['xkxqm'], '12');
      expect(selectParams['xkkz_id'], 'KZ-MAIN');
      expect(selectParams['sxbj'], '0');
      expect(selectParams['jcxx_id'], '');
      expect(selectParams.containsKey('xkkz_xh'), isFalse);
      expect(selectParams.containsKey('adzxk'), isFalse);
      expect(selectParams.containsKey('kxqxsbj'), isFalse);

      final keepRaw = CourseOffer(
        id: 'K001',
        name: '高等数学',
        teacher: '',
        time: '',
        location: '',
        credit: '',
        capacity: null,
        selected: null,
        scopeId: 'zf-0-01',
        raw: {...raw, 'rlzlkz': '1'},
      );
      expect(buildZfSelectParams(keepRaw, sections.first)['sxbj'], '1');
    });
  });
}
