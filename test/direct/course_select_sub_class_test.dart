import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_course_select/course_select_models.dart';

void main() {
  const html = '''
<form id="ajaxForm">
  <input type="hidden" name="current_xsdm" value="00">
  <input type="hidden" id="xsmc_00" value="理论">
  <input type="hidden" id="select_jxb_00" value="">
  <input type="hidden" id="select_do_jxb_00" name="select_do_jxb" value="">
  <table><tr id="sub_tr_JXB_A1">
    <td class="jsxm">李老师</td><td class="sksj">周一第1-2节</td><td class="jxdd">A101</td>
    <input type="hidden" name="do_jxb_id" value="TOKEN_A1">
  </tr><tr id="sub_tr_JXB_A2">
    <td class="jsxm">王老师</td><td class="sksj">周二第3-4节</td><td class="jxdd">B202</td>
    <input type="hidden" name="do_jxb_id" value="TOKEN_A2">
  </tr></table>
  <input type="hidden" name="current_xsdm" value="01">
  <input type="hidden" id="xsmc_01" value="实验">
  <input type="hidden" id="select_do_jxb_01" name="select_do_jxb" value="">
  <table><tr id="sub_tr_JXB_B1">
    <td class="jsxm">赵老师</td><td class="sksj">周三第5-6节</td><td class="jxdd">C303</td>
    <input type="radio" value="TOKEN_B1_LONG_123456" onclick="pick('01')">
  </tr></table>
</form>''';

  const offer = CourseOffer(
    id: 'K1',
    name: '物理',
    teacher: '李老师',
    time: '周一第1-2节',
    location: 'A101',
    credit: '2',
    capacity: 30,
    selected: 1,
    scopeId: 'S1',
    raw: {},
  );
  const section = CourseSection(
    id: 'JXB_P',
    courseId: 'K1',
    name: '物理01班',
    teacher: '李老师',
    time: '周一第1-2节',
    location: 'A101',
    capacity: 30,
    selected: 1,
    raw: {'jxbzls': '2', 'do_jxb_id': 'TOKEN_P'},
  );

  group('子教学班弹窗解析', () {
    test('按类别读取候选并保留顺序与令牌', () {
      final groups = parseZfSubClassGroups(html);
      expect(groups.map((g) => g.xsdm), ['00', '01']);
      expect(groups[0].xsmc, '理论');
      expect(groups[0].options.map((o) => o.jxbId), ['JXB_A1', 'JXB_A2']);
      expect(groups[0].options.first.doJxbId, 'TOKEN_A1');
      expect(groups[0].options.first.teacher, '李老师');
      expect(groups[0].options.first.time, '周一第1-2节');
      expect(groups[1].options.single.doJxbId, 'TOKEN_B1_LONG_123456');
    });

    test('无法识别的页面抛错而不是返回空组', () {
      expect(
        () => parseZfSubClassGroups('<html>login</html>'),
        throwsA(isA<ApiError>()),
      );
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

    test('选课提交按顺序拼全部子班令牌且不额外加父令牌', () {
      final out = buildZfSelectParams(
        offer,
        section,
        subClassTokens: ['TOKEN_B1', 'TOKEN_A1'],
      );
      expect(out['jxb_ids'], 'TOKEN_B1,TOKEN_A1');
    });

    test('弹窗与已选子班参数', () {
      final dialog = buildZfSubClassParams(offer, section);
      expect(dialog['jxbzls'], '2');
      expect(dialog['do_jxb_id'], 'TOKEN_P');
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
        xsdm: '00',
        xsmc: '实验',
        jxbId: 'JXB_B1',
        name: '实验B1',
        teacher: '赵老师',
        time: '周三第5-6节',
        location: 'C303',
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
      expect(picked.entry.rawTime, contains('周一第1-2节'));
      expect(picked.entry.rawTime, contains('周三第5-6节'));
      expect(picked.entry.location, contains('C303'));
    });
  });
}
