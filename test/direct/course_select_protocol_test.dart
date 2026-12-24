import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';

/// 选课协议的精确白名单、控制参数配对与成功判定回归（不联网）。
void main() {
  group('ZfSelectionControl 只补齐同一控制对', () {
    test('只有一个 id 时绝不借用其他来源的 xkkz_xh', () {
      const own = ZfSelectionControl(id: 'ID-A');
      final filled = own.fillFromSameControl(
        const ZfSelectionControl(xh: 'XH-B'),
      );
      expect(filled.id, 'ID-A');
      expect(filled.xh, isEmpty);
    });

    test('id 相同或一方为空时可以补齐', () {
      const own = ZfSelectionControl(id: 'ID-A');
      final filled = own.fillFromSameControl(
        const ZfSelectionControl(id: 'ID-A', xh: 'XH-A'),
      );
      expect(filled.id, 'ID-A');
      expect(filled.xh, 'XH-A');
      final xhOnly = const ZfSelectionControl(
        xh: 'XH-A',
      ).fillFromSameControl(const ZfSelectionControl(id: 'ID-A', xh: 'XH-A'));
      expect(xhOnly.id, 'ID-A');
      expect(xhOnly.xh, 'XH-A');
    });

    test('冲突时保持原值', () {
      const own = ZfSelectionControl(id: 'ID-A', xh: 'XH-A');
      const other = ZfSelectionControl(id: 'ID-B', xh: 'XH-B');
      expect(own.fillFromSameControl(other).id, 'ID-A');
      expect(own.fillFromSameControl(other).xh, 'XH-A');
    });

    test('fromMap 不从 first 字段借另一组的 xh', () {
      final control = ZfSelectionControl.fromMap({
        'xkkz_id': 'ID-A',
        'firstXkkzXh': 'XH-OTHER',
      });
      expect(control.id, 'ID-A');
      expect(control.xh, isEmpty);
    });

    test('类别合并时展示页对不上的 xkkz_xh 不原样透传', () {
      const cat = ZfCourseCategory(
        category: '1',
        control: ZfSelectionControl(id: 'ID-A'),
        grade: '2025',
        major: 'ZY1',
      );
      final params = cat.merge(
        {'xkxnm': '2026'},
        {'xkkz_xh': 'XH-OTHER', 'kklxmc': '主修选课'},
      );
      expect(params['xkkz_id'], 'ID-A');
      expect(params.containsKey('xkkz_xh'), isFalse);
    });
  });

  group('请求参数精确白名单', () {
    const common = [
      'rwlx',
      'xklc',
      'xkly',
      'bklx_id',
      'sfkkjyxdxnxq',
      'kzkcgs',
      'xqh_id',
      'jg_id',
      'njdm_id',
      'zyh_id',
      'zyfx_id',
      'bh_id',
      'xbm',
      'xslbdm',
      'mzm',
      'xz',
      'ccdm',
      'xsbj',
      'gnjkxdnj',
      'sfkknj',
      'sfkkzy',
      'kzybkxy',
      'sfznkx',
      'zdkxms',
      'sfkxq',
      'sfkcfx',
      'kkbk',
      'kkbkdj',
      'bklbkcj',
      'xkxnm',
      'xkxqm',
      'kklxdm',
      'bbhzxjxb',
      'zxgbxkkg',
      'rlkz',
      'adzxk',
      'kxqxsbj',
    ];
    const courseFields = [
      ...common,
      'njdm_id_1',
      'zyh_id_1',
      'bjgkczxbbjwcx',
      'bhbcyxkjxb',
      'sfkgbcx',
      'sfrxtgkcxd',
      'tykczgxdcs',
      'xkzgbj',
      'jxbzb',
      'zh',
      'kspage',
      'jspage',
    ];
    const sectionFields = [
      ...common,
      'kch_id',
      'bhbcyxkjxb',
      'jxbzcxskg',
      'xkxskcgskg',
      'cxbj',
      'fxbj',
      'cxcykclxxskg',
      'rlzlkz',
      'txbsfrl',
      'cdrlkz',
      'dzm',
    ];
    const selectionFields = [
      'jxb_ids',
      'kch_id',
      'kcmc',
      'rwlx',
      'rlkz',
      'cdrlkz',
      'rlzlkz',
      'sxbj',
      'xxkbj',
      'qz',
      'cxbj',
      'njdm_id',
      'zyh_id',
      'kklxdm',
      'xklc',
      'xkxnm',
      'xkxqm',
      'jcxx_id',
    ];
    const selectedFields = [
      'xkxnm',
      'xkxqm',
      'xqh_id',
      'jg_id',
      'njdm_id',
      'zyh_id',
      'zyfx_id',
      'bh_id',
      'xz',
      'ccdm',
      'xkly',
    ];

    Map<String, String> values(Iterable<String> keys) => {
      for (final key in keys) key: 'v-$key',
    };

    test('课程列表：只保留参考实现白名单 + 控制值 + 过滤词', () {
      final source = <String, String>{
        ...values(courseFields),
        'xkkz_id': 'ID1',
        'xkkz_xh': 'XH1',
        'jg_id_1': 'JG1',
        'jxbzb': 'ZB',
        'jxbzbkg': '1',
        'zh': 'ZH',
        'jxbzhkg': '1',
        'filter_list[1]': '其他筛选',
        'unrelated': 'drop-me',
      };
      final params = buildZfCourseListParams(
        source,
        keyword: '数学',
        start: 50,
        pageSize: 50,
      );
      expect(params.keys.toSet(), {
        ...courseFields,
        'xkkz_id',
        'xkkz_xh',
        'filter_list[0]',
        'filter_list[1]',
      });
      expect(params['jxbzb'], 'ZB');
      expect(params['zh'], 'ZH');
      expect(params['filter_list[0]'], '数学');
      expect(params['kspage'], '1');
      expect(params['jspage'], '$zfCourseListAllPages');
      expect(params.containsKey('jg_id_1'), isFalse);
      expect(params['jg_id'], 'JG1');
    });

    test('基础白名单存在时：显示页 7 个字段、展示页只带 xkkz_id', () {
      final source = <String, String>{
        ...values(courseFields),
        'xkkz_id': 'ID1',
        'xkkz_xh': 'XH1',
        'xszxzt': '9',
      };
      const cat = ZfCourseCategory(
        category: '1',
        control: ZfSelectionControl(id: 'ID1', xh: 'XH1'),
        grade: '2025',
        major: 'ZY1',
      );
      final params = buildZfDisplayParams(source, cat);
      expect(params.keys.toSet(), {
        'kklxdm',
        'xszxzt',
        'njdm_id',
        'zyh_id',
        'kspage',
        'jspage',
        'xkkz_id',
      });
      expect(params['xszxzt'], '1');
      expect(params['kspage'], '0');
      expect(params['jspage'], '0');
      expect(params.containsKey('xkkz_xh'), isFalse);
    });

    test('教学班：使用 section 白名单，同时带 xkkz_id / xkkz_xh', () {
      final source = <String, String>{
        ...values(sectionFields),
        'kch_id': 'OLD-COURSE',
        'xkkz_id': 'ID1',
        'xkkz_xh': 'XH1',
        'jg_id_1': 'JG1',
        'unrelated': 'drop-me',
      };
      final withRaw = CourseOffer(
        id: 'K001',
        name: '高等数学',
        teacher: '',
        time: '',
        location: '',
        credit: '',
        capacity: null,
        selected: null,
        scopeId: 's',
        raw: source,
      );
      final params = buildZfSectionParams(withRaw);
      expect(params.keys.toSet(), {...sectionFields, 'xkkz_id', 'xkkz_xh'});
      expect(params['kch_id'], 'K001');
      expect(params['jg_id'], 'JG1');
      expect(params['xkkz_xh'], 'XH1');
      expect(params['dzm'], 'v-dzm');
      expect(params.containsKey('unrelated'), isFalse);
    });

    test('选课提交：使用 selection 白名单，jxb_ids 取最新的 do_jxb_id', () {
      final raw = <String, String>{
        ...values(selectionFields),
        'kklxdm': '1',
        'xkkz_id': 'ID1',
        'xkkz_xh': 'XH1',
        'unrelated': 'drop-me',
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
        scopeId: 's',
        raw: raw,
      );
      const section = CourseSection(
        id: 'JXB1',
        courseId: 'K001',
        name: '01 班',
        teacher: '',
        time: '',
        location: '',
        capacity: null,
        selected: null,
        raw: {'jxb_id': 'JXB1', 'do_jxb_id': 'TOKEN1'},
      );
      final params = buildZfSelectParams(offer, section);
      expect(params.keys.toSet(), {...selectionFields, 'xkkz_id'});
      expect(params['jxb_ids'], 'TOKEN1');
      expect(params['kch_id'], 'K001');
      expect(params['kcmc'], '高等数学');
      expect(params['kklxdm'], '1');
      expect(params['sxbj'], '0');
      expect(params['jcxx_id'], '');
      expect(params.containsKey('xkkz_xh'), isFalse);
      expect(params.containsKey('unrelated'), isFalse);
    });

    test('选课提交：rlkz / cdrlkz / rlzlkz 任一为 1 时 sxbj=1', () {
      for (final key in const ['rlkz', 'cdrlkz', 'rlzlkz']) {
        final offer = CourseOffer(
          id: 'K001',
          name: '高等数学',
          teacher: '',
          time: '',
          location: '',
          credit: '',
          capacity: null,
          selected: null,
          scopeId: 's',
          raw: {'xkkz_id': 'ID1', 'xkkz_xh': 'XH1', 'kklxdm': '1', key: '1'},
        );
        const section = CourseSection(
          id: 'JXB1',
          courseId: 'K001',
          name: '01 班',
          teacher: '',
          time: '',
          location: '',
          capacity: null,
          selected: null,
          raw: {'jxb_id': 'JXB1', 'do_jxb_id': 'TOKEN1'},
        );
        final params = buildZfSelectParams(offer, section);
        expect(params['sxbj'], '1', reason: key);
        expect(params['jcxx_id'], '');
        expect(params.containsKey('xkkz_xh'), isFalse);
      }
    });

    test('选课提交：补齐实测必填默认值，kcmc 用课程标题完整文本', () {
      final offer = CourseOffer(
        id: '07CE0001',
        name: '通识示例',
        teacher: '',
        time: '',
        location: '',
        credit: '2.0',
        capacity: null,
        selected: null,
        scopeId: 's',
        raw: const {
          'kch': 'G5100001',
          'xkkz_id': 'ID10',
          'xkkz_xh': 'XH10',
          'kklxdm': '10',
          'xkxnm': '2026',
          'xkxqm': '12',
          'njdm_id': '2025',
          'zyh_id': 'ZY1',
          'xklc': '1',
        },
      );
      const section = CourseSection(
        id: 'JXB1',
        courseId: '07CE0001',
        name: '2650001',
        teacher: '',
        time: '',
        location: '',
        capacity: null,
        selected: null,
        raw: {'jxb_id': 'JXB1', 'do_jxb_id': 'TOKEN1'},
      );
      final params = buildZfSelectParams(offer, section);
      expect(params.keys.toSet(), {...selectionFields, 'xkkz_id'});
      expect(params['jxb_ids'], 'TOKEN1');
      expect(params['kch_id'], '07CE0001');
      expect(params['kcmc'], '(G5100001)通识示例 - 2.0 学分');
      expect(params['kklxdm'], '10');
      expect(params['rwlx'], '1');
      expect(params['rlkz'], '0');
      expect(params['cdrlkz'], '0');
      expect(params['rlzlkz'], '0');
      expect(params['sxbj'], '0');
      expect(params['xxkbj'], '0');
      expect(params['qz'], '0');
      expect(params['cxbj'], '0');
      expect(params['jcxx_id'], '');
      expect(params['xkkz_id'], 'ID10');
      expect(params.containsKey('xkkz_xh'), isFalse);
    });

    test('已选列表：只保留 selected 白名单，jg_id 由 jg_id_1 回填', () {
      final source = <String, String>{
        ...values(selectedFields),
        'jg_id_1': 'JG1',
        'xkkz_id': 'ID1',
        'unrelated': 'drop-me',
      };
      final params = buildZfSelectedParams(source);
      expect(params.keys.toSet(), {...selectedFields});
      expect(params['jg_id'], 'JG1');
      expect(params.containsKey('unrelated'), isFalse);
    });
  });

  group('选课提交响应严格判定', () {
    test('只认纯文本 1 与 JSON flag=1 / success=true / code=0', () {
      expect(
        parseZfSelectResponse('1', 200).status,
        CourseSelectStatus.success,
      );
      expect(
        parseZfSelectResponse('"1"', 200).status,
        CourseSelectStatus.success,
      );
      expect(
        parseZfSelectResponse('{"flag":"1"}', 200).status,
        CourseSelectStatus.success,
      );
      expect(
        parseZfSelectResponse('{"success":true}', 200).status,
        CourseSelectStatus.success,
      );
      expect(
        parseZfSelectResponse('{"success":"true"}', 200).status,
        CourseSelectStatus.success,
      );
      expect(
        parseZfSelectResponse('{"code":"0"}', 200).status,
        CourseSelectStatus.success,
      );
      expect(
        parseZfSelectResponse('{"code":0}', 200).status,
        CourseSelectStatus.success,
      );
    });

    test('code=200 与中文成功文案不再当成成功', () {
      for (final body in const [
        '{"code":"200"}',
        '{"code":200}',
        '{"flag":"0","msg":"选课成功"}',
        '选课成功',
      ]) {
        final r = parseZfSelectResponse(body, 200);
        expect(r.status, CourseSelectStatus.unknown, reason: body);
        expect(r.ok, isFalse, reason: body);
      }
    });

    test('success=false 时 flag=1 也不算成功', () {
      final r = parseZfSelectResponse('{"success":false,"flag":"1"}', 200);
      expect(r.status, CourseSelectStatus.unknown);
      expect(r.ok, isFalse);
    });

    test('已知业务错误优先于成功标记，非 2xx 一律不判成功', () {
      expect(
        parseZfSelectResponse('{"flag":"1","msg":"上课时间冲突"}', 200).status,
        CourseSelectStatus.conflict,
      );
      expect(
        parseZfSelectResponse('{"flag":"1"}', 200).status,
        CourseSelectStatus.success,
      );
      for (final status in const [400, 418, 500]) {
        final r = parseZfSelectResponse('{"flag":"1"}', status);
        expect(r.status, CourseSelectStatus.unknown, reason: 'HTTP $status');
        expect(r.ok, isFalse, reason: 'HTTP $status');
      }
      expect(
        parseZfSelectResponse('1', 500).status,
        CourseSelectStatus.unknown,
      );
    });

    test('名额格式只在 2xx 下识别', () {
      expect(
        parseZfSelectResponse('{"flag":"-1","msg":"60,TOKEN2,0,"}', 200).status,
        CourseSelectStatus.noCapacity,
      );
      expect(
        parseZfSelectResponse('{"flag":"-1","msg":"60,TOKEN2,0,"}', 500).status,
        CourseSelectStatus.unknown,
      );
    });

    test('页面脚本：flag=3 成功且优先于学分上限文案，flag=6 已选中', () {
      expect(
        parseZfSelectResponse('{"flag":"3"}', 200).status,
        CourseSelectStatus.success,
      );
      final capped = parseZfSelectResponse(
        '{"flag":"3","msg":"选课成功，免费学分已达上限！"}',
        200,
      );
      expect(capped.status, CourseSelectStatus.success);
      expect(capped.ok, isTrue);
      final already = parseZfSelectResponse(
        '{"flag":"6","msg":"该教学班已选中，刷新页面可见！"}',
        200,
      );
      expect(already.status, CourseSelectStatus.alreadySelected);
      expect(already.message, contains('已选中'));
      for (final body in const ['{"flag":"3"}', '{"flag":"6"}']) {
        final r = parseZfSelectResponse(body, 500);
        expect(r.ok, isFalse, reason: body);
      }
    });

    test('登录页与 401/403 仍是会话失效', () {
      expect(
        parseZfSelectResponse('<html>login_slogin</html>', 200).status,
        CourseSelectStatus.sessionExpired,
      );
      expect(
        parseZfSelectResponse('', 401).status,
        CourseSelectStatus.sessionExpired,
      );
      expect(
        parseZfSelectResponse('', 403).status,
        CourseSelectStatus.sessionExpired,
      );
    });

    test('非法操作是学校明确拒绝并保留原文，不退成结果不确定', () {
      for (final body in const [
        '{"flag":"0","msg":"警告:你正在非法操作！"}',
        '警告:你正在非法操作！',
        '<div>警告:你正在非法操作！</div>',
      ]) {
        final r = parseZfSelectResponse(body, 200);
        expect(r.status, CourseSelectStatus.rejected, reason: body);
        expect(r.message, contains('非法操作'), reason: body);
        expect(r.ok, isFalse, reason: body);
      }
    });

    test('子教学班未选是学校明确拒绝并保留原文，不退成结果不确定', () {
      for (final body in const [
        '{"flag":"-1","msg":"该教学班有子教学班未选，请刷新页面重新选择！"}',
        '该教学班有子教学班未选，请刷新页面重新选择！',
        '<div>该教学班有子教学班未选，请刷新页面重新选择！</div>',
      ]) {
        final r = parseZfSelectResponse(body, 200);
        expect(r.status, CourseSelectStatus.rejected, reason: body);
        expect(r.message, contains('子教学班未选'), reason: body);
        expect(r.ok, isFalse, reason: body);
      }
    });
  });

  group('退课参数与响应', () {
    const scope = CourseScope(
      id: 's1',
      name: '主修选课',
      params: {'xkxnm': '2025', 'xkxqm': '12', 'txbsfrl': 'SCOPE-FLAG'},
    );

    test('只发已核实五字段，jxb_ids 用当前已选行的 do_jxb_id', () {
      final course = SelectedCourse(
        id: 'JXB1',
        name: '高等数学',
        teacher: '',
        courseId: 'K001',
        sectionId: 'JXB1',
        raw: const {
          'jxb_id': 'JXB1',
          'do_jxb_id': 'CURRENT-TOKEN',
          'kch_id': 'RAW-K001',
          'xkxnm': '2026',
          'xkxqm': '6',
          'txbsfrl': 'ROW-FLAG',
        },
      );
      final params = buildZfDropParams(scope, course);
      expect(params, {
        'kch_id': 'K001',
        'jxb_ids': 'CURRENT-TOKEN',
        'xkxnm': '2026',
        'xkxqm': '6',
        'txbsfrl': 'ROW-FLAG',
      });
    });

    test('已选行缺字段时回退 scope.params；缺课程号或凭证拒绝构造', () {
      final course = SelectedCourse(
        id: 'FALLBACK-TOKEN',
        name: '大学英语',
        teacher: '',
        courseId: 'K002',
        sectionId: '',
        raw: const {'jxb_id': 'JXB2'},
      );
      final params = buildZfDropParams(scope, course);
      expect(params['xkxnm'], '2025');
      expect(params['xkxqm'], '12');
      expect(params['txbsfrl'], 'SCOPE-FLAG');

      final defaults = buildZfDropParams(
        const CourseScope(
          id: 's2',
          name: '主修选课',
          params: {'xkxnm': '2025', 'xkxqm': '12'},
        ),
        course,
      );
      expect(defaults['txbsfrl'], '0', reason: '已选行和轮次都没有时按页面默认传 0');

      expect(
        () => buildZfDropParams(
          scope,
          const SelectedCourse(
            id: '',
            name: '高等数学',
            teacher: '',
            courseId: 'K001',
            sectionId: '',
          ),
        ),
        throwsA(isA<ApiError>()),
      );
      expect(
        () => buildZfDropParams(
          scope,
          const SelectedCourse(
            id: 'TOKEN',
            name: '高等数学',
            teacher: '',
            courseId: '',
            sectionId: '',
          ),
        ),
        throwsA(isA<ApiError>()),
      );
    });

    test('仅 2xx 正文 1 判成功；不套用选课 flag 3/6 成功标记', () {
      expect(parseZfDropResponse('1', 200).status, CourseSelectStatus.success);
      expect(
        parseZfDropResponse('"1"', 200).status,
        CourseSelectStatus.success,
      );
      expect(parseZfDropResponse('1', 500).status, CourseSelectStatus.unknown);
      expect(
        parseZfDropResponse('{"flag":"1"}', 200).status,
        CourseSelectStatus.unknown,
      );
      expect(
        parseZfDropResponse('{"flag":"6"}', 200).status,
        CourseSelectStatus.unknown,
      );
      expect(
        parseZfDropResponse('', 401).status,
        CourseSelectStatus.sessionExpired,
      );
      expect(
        parseZfDropResponse('<html>login_slogin</html>', 200).status,
        CourseSelectStatus.sessionExpired,
      );
      expect(
        parseZfDropResponse('{"flag":"-1","msg":"退课时间已过"}', 200).status,
        CourseSelectStatus.roundClosed,
      );
      expect(
        parseZfDropResponse('{"flag":"-1","msg":"警告:你正在非法操作！"}', 200).status,
        CourseSelectStatus.rejected,
      );
    });
  });
}
