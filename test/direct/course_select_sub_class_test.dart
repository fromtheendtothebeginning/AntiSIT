import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_course_select/course_select_models.dart';

void main() {
  final displayRows = [
    {
      'rwn1': '1',
      'rwn2': '1',
      'xsdm': '01',
      'xsmc': '理论',
      'jxb_id': 'JXB_P',
      'do_jxb_id': 'TOKEN_P',
      'jxbmc': '2650889',
      'jsxx': '3589/孙怀英/讲师',
      'sksj': '星期二第5-6节{1-10周}',
      'jxdd': '一教A108',
    },
    {
      'rwn1': '2',
      'rwn2': '1',
      'xsdm': '02',
      'xsmc': '实验',
      'jxb_id': 'JXB_LAB',
      'do_jxb_id': 'TOKEN_LAB',
      'jxbmc': '2650889A',
      'jsxx': '3589/孙怀英/讲师',
      'sksj': '星期四第3-4节{2-4周(双),5-10周}',
      'jxdd': '七科A512',
    },
    {
      'rwn1': '2',
      'rwn2': '1',
      'xsdm': '02',
      'xsmc': '实验',
      'jxb_id': 'JXB_LAB2',
      'do_jxb_id': 'TOKEN_LAB2',
      'jxbmc': '2650890A',
      'jsxx': '1234/王老师/讲师;2345/赵老师/助教',
      'sksj': '星期一第1-2节<br/>星期三第3-4节',
      'jxdd': 'A101<br/>A101',
    },
  ];

  const offer = CourseOffer(
    id: 'K1',
    name: 'JAVA程序设计',
    teacher: '孙怀英',
    time: '星期二第5-6节',
    location: '一教A108',
    credit: '2',
    capacity: 30,
    selected: 1,
    scopeId: 'S1',
    raw: {
      'xkxnm': '2026',
      'xkxqm': '12',
      'qzz': '100',
      'xkly': '0',
      'zyfx_id': 'wfx',
      'bh_id': 'BH-1',
      'zyh_id': 'ZY-1',
      'njdm_id': '2025',
      'kklxdm': '01',
      'xh_id': 'XH-1',
      'sfkknj': '1',
      'gnjkxdnj': '0',
      'sfkkzy': '0',
      'sfznkx': '0',
      'bklx_id': '0',
      'xklc': '1',
      'kkbk': '0',
      'kkbkdj': '0',
      'bklbkcj': '0',
      'bhbcyxkjxb': '0',
      'kzybkxy': '0',
      'rwlx': '1',
      'fxbj': '0',
      'cxbj': '0',
      'zcongbj': '0',
      'txbsfrl': '0',
    },
  );
  const section = CourseSection(
    id: 'JXB_P',
    courseId: 'K1',
    name: '2650889',
    teacher: '孙怀英',
    time: '星期二第5-6节',
    location: '一教A108',
    capacity: 30,
    selected: 1,
    raw: {'jxbzls': '2', 'do_jxb_id': 'TOKEN_P'},
  );

  group('子教学班 display JSON 解析', () {
    test('跳过主班头行，按 xsdm 分组并保留顺序与令牌', () {
      final groups = parseZfSubClassGroups(displayRows);
      expect(groups.map((g) => g.xsdm), ['02']);
      expect(groups.single.xsmc, '实验');
      expect(groups.single.options.map((o) => o.jxbId), [
        'JXB_LAB',
        'JXB_LAB2',
      ]);
      expect(groups.single.options.first.doJxbId, 'TOKEN_LAB');
      expect(groups.single.options.first.name, '2650889A');
      expect(groups.single.options.first.teacher, '孙怀英');
      expect(groups.single.options.first.time, '星期四第3-4节{2-4周(双),5-10周}');
      expect(groups.single.options.first.location, '七科A512');
      expect(groups.single.options.last.teacher, '王老师、赵老师');
      expect(groups.single.options.last.time, '星期一第1-2节；星期三第3-4节');
      expect(groups.single.options.last.location, 'A101');
    });

    test('兼容 tmpList 包装', () {
      final groups = parseZfSubClassGroups({'tmpList': displayRows});
      expect(groups.single.options, hasLength(2));
    });

    test('没有可选子班时抛错而不是返回空组', () {
      expect(
        () => parseZfSubClassGroups('<html>login</html>'),
        throwsA(isA<ApiError>()),
      );
      expect(
        () => parseZfSubClassGroups([displayRows.first]),
        throwsA(isA<ApiError>()),
      );
    });
  });

  group('课程行 jxbzls 继承', () {
    test('教学班缺少 jxbzls 时继承课程行并标记含子班', () {
      final offers = parseZfCourseOffers({
        'tmpList': [
          {
            'kch_id': 'K1',
            'kcmc': 'JAVA程序设计',
            'jxb_id': 'JXB_P',
            'jxbmc': '2650889',
            'jxbzls': '2',
          },
        ],
      }, scopeId: 'S1');
      final sections = parseZfCourseSections({
        'tmpList': [
          {
            'jxb_id': 'JXB_P',
            'do_jxb_id': 'TOKEN_P',
            'jxbmc': '2650889',
            'jsxx': '3589/孙怀英/讲师',
          },
        ],
      }, offers.single);
      expect(offers.single.hasSubClasses, isTrue);
      expect(sections.single.raw['jxbzls'], '2');
      expect(sections.single.hasSubClasses, isTrue);
    });
  });

  group('已选子教学班解析', () {
    test('读取父 id、类别与时间', () {
      final rows = parseZfSelectedSubClasses([
        {
          'fjxb_id': 'JXB_P',
          'do_jxb_id': 'TOKEN_A1',
          'xsdm': '00',
          'xsmc': '理论',
          'jsxx': '1/李老师/讲师',
          'sksj': '周一第1-2节',
          'jxdd': 'A101',
        },
      ]);
      expect(rows, hasLength(1));
      expect(rows.single.parentJxbId, 'JXB_P');
      expect(rows.single.doJxbId, 'TOKEN_A1');
      expect(rows.single.teacher, '李老师');
    });
  });

  group('协议参数与令牌拼接', () {
    test('父子教学班未提供子令牌时不可提交/退课', () {
      expect(section.hasSubClasses, isTrue);
      expect(
        () => buildZfSelectParams(offer, section),
        throwsA(isA<ApiError>()),
      );
      expect(
        () => buildZfDropParams(
          const CourseScope(id: 'S1', name: '主修', params: {}),
          const SelectedCourse(
            id: 'TOKEN_P',
            name: '物理',
            teacher: '',
            courseId: 'K1',
            sectionId: 'JXB_P',
            raw: {'jxbzls': '2', 'jxb_id': 'JXB_P'},
          ),
        ),
        throwsA(isA<ApiError>()),
      );
    });

    test('选课提交按父令牌在前、子令牌顺序拼接', () {
      final out = buildZfSelectParams(
        offer,
        section,
        subClassTokens: ['TOKEN_LAB', 'TOKEN_LAB2'],
      );
      expect(out['jxb_ids'], 'TOKEN_P,TOKEN_LAB,TOKEN_LAB2');
    });

    test('普通教学班仍只提交自己的令牌', () {
      const plain = CourseSection(
        id: 'JXB',
        courseId: 'K1',
        name: '普通班',
        teacher: '',
        time: '',
        location: '',
        capacity: null,
        selected: null,
        raw: {'jxbzls': '1', 'do_jxb_id': 'TOKEN_ONLY'},
      );
      expect(buildZfSelectParams(offer, plain)['jxb_ids'], 'TOKEN_ONLY');
    });

    test('弹窗、display 与已选子班参数', () {
      final dialog = buildZfSubClassParams(offer, section);
      expect(dialog['jxb_id'], 'JXB_P');
      expect(dialog['do_jxb_id'], 'TOKEN_P');
      expect(dialog['jxbzls'], '2');
      expect(dialog['syqz'], '100');
      expect(dialog['rwlx'], '1');
      expect(dialog['fxbj'], '0');
      expect(dialog['cxbj'], '0');
      expect(dialog['zcongbj'], '0');

      final display = buildZfSubClassDisplayParams(offer, section);
      expect(display['xkxnm'], '2026');
      expect(display['xkxqm'], '12');
      expect(display['xkly'], '0');
      expect(display['jxb_id'], 'TOKEN_P');
      expect(display['jxbzls'], '2');
      expect(display['cdrlkz'], '0');
      expect(display['rlkz'], '0');
      expect(display['rlzlkz'], '0');
      expect(display['rwlx'], '1');
      expect(display['syqz'], '100');
      expect(display['zyfx_id'], 'wfx');
      expect(display['bh_id'], 'BH-1');
      expect(display['zyh_id'], 'ZY-1');
      expect(display['txbsfrl'], '0');
      expect(display['njdm_id'], '2025');
      expect(display['sfkknj'], '1');
      expect(display['gnjkxdnj'], '0');
      expect(display['sfkkzy'], '0');
      expect(display['zh'], '');
      expect(display['sfznkx'], '0');
      expect(display['kklxdm'], '01');
      expect(display['xh_id'], 'XH-1');
      expect(display['bklx_id'], '0');
      expect(display['xklc'], '1');
      expect(display['kkbk'], '0');
      expect(display['kkbkdj'], '0');
      expect(display['bklbkcj'], '0');
      expect(display['bhbcyxkjxb'], '0');
      expect(display['fxbj'], '0');
      expect(display['cxbj'], '0');
      expect(display['kzybkxy'], '0');
      expect(display['zcongbj'], '0');

      final selectedParams = buildZfSelectedSubClassParams(
        const CourseScope(
          id: 'S1',
          name: '主修',
          params: {'xkkz_id': 'KZ', 'xjdm': 'x'},
        ),
        const [
          SelectedCourse(
            id: 'TOKEN_P',
            name: '物理',
            teacher: '',
            courseId: 'K1',
            sectionId: 'JXB_P',
            raw: {'jxbzls': '2', 'jxb_id': 'JXB_P'},
          ),
        ],
      );
      expect(selectedParams['jxb_ids'], 'JXB_P');
      expect(selectedParams['xkkz_id'], 'KZ');
    });

    test('父子退课拼接父令牌与全部子令牌', () {
      final out = buildZfDropParams(
        const CourseScope(id: 'S1', name: '主修', params: {}),
        const SelectedCourse(
          id: 'TOKEN_P',
          name: '物理',
          teacher: '',
          courseId: 'K1',
          sectionId: 'JXB_P',
          raw: {'jxbzls': '2', 'jxb_id': 'JXB_P'},
        ),
        childTokens: ['TOKEN_A1', 'TOKEN_B1_LONG_123456'],
      );
      expect(out['jxb_ids'], 'TOKEN_P,TOKEN_A1,TOKEN_B1_LONG_123456');
    });
  });

  group('计划与冲突包含子班时间', () {
    test('子班选择进入条目时间且未选时标记缺失', () {
      const choice = CourseSubClassChoice(
        xsdm: '02',
        xsmc: '实验',
        jxbId: 'JXB_LAB',
        name: '2650889A',
        teacher: '孙怀英',
        time: '星期四第3-4节',
        location: '七科A512',
      );
      final scope = const CourseScope(id: 'S1', name: '主修', params: {});
      final target = CourseGrabTarget(
        scope: scope,
        offer: offer,
        section: section,
        entry: targetPlanEntry(scope, offer, section),
      );
      expect(target.needsSubClassChoice, isTrue);
      final picked = target.withSubClasses([choice]);
      expect(picked.needsSubClassChoice, isFalse);
      expect(picked.entry.rawTime, contains('星期二第5-6节'));
      expect(picked.entry.rawTime, contains('星期四第3-4节'));
      expect(picked.entry.location, contains('七科A512'));
    });
  });
}
