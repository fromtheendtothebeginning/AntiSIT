import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';

/// 正方 9.0 选课协议解析/参数拼装的纯函数用例（不联网）。
void main() {
  group('首页隐藏域与选课类别', () {
    const html = '''
<html><body>
<input type="hidden" name="xkxnm" value="2026">
<input type="hidden" name="xkxqm" value="12">
<input type="hidden" name="kklxdm" value="1">
<input type="hidden" name="firstXkkzId" value="FIRSTID">
<input type="hidden" name="firstXkkzXh" value="FIRSTXH">
<script>
  queryCourse('1', 'XKKZ1', '2025', 'ZY1', 'XH1');
  queryCourse('2', 'XKKZ2', '2025', 'ZY1');
  queryCourse('1', 'XKKZ1', '2025', 'ZY1', 'XH1');
</script>
</body></html>
''';

    test('隐藏域解析：属性顺序/单双引号都不敏感', () {
      final hidden = parseZfHiddenFields(html);
      expect(hidden['xkxnm'], '2026');
      expect(hidden['firstXkkzId'], 'FIRSTID');
    });

    test('queryCourse 解析出类别与两个独立控制值，重复项去掉', () {
      final hidden = parseZfHiddenFields(html);
      final cats = parseZfCourseCategories(html, hidden);
      expect(cats, hasLength(2));
      expect(cats[0].category, '1');
      expect(cats[0].control.id, 'XKKZ1');
      expect(cats[0].control.xh, 'XH1');
      expect(cats[0].grade, '2025');
      expect(cats[0].major, 'ZY1');
      expect(cats[1].category, '2');
      expect(cats[1].control.id, 'XKKZ2');
      expect(cats[1].control.xh, isEmpty);
    });

    test('queryCourse 从承载它的 <a> 文本取类别名，嵌套标签只留文字', () {
      const labeled = '''
<a href="javascript:;" onclick="queryCourse(this,'01','XKKZ1','2025','ZY1','XH1')">主修课程</a>
<a href="javascript:;" onclick="queryCourse(this,'06','XKKZ2','2025','ZY1','XH2')"><span>板块课(大学英语Ⅱ)</span></a>
''';
      final cats = parseZfCourseCategories(labeled, const {});
      expect(cats, hasLength(2));
      expect(cats[0].name, '主修课程');
      expect(cats[1].name, '板块课(大学英语Ⅱ)');
    });

    test('没有 queryCourse 时退回隐藏域里的默认类别', () {
      final hidden = parseZfHiddenFields(
        '<input type="hidden" name="firstKklxdm" value="3">'
        '<input type="hidden" name="firstXkkzId" value="ID3">'
        '<input type="hidden" name="firstNjdmId" value="2025">'
        '<input type="hidden" name="firstZyhId" value="ZY3">'
        '<input type="hidden" name="firstKklxmc" value="通识课">',
      );
      final cats = parseZfCourseCategories('', hidden);
      expect(cats, hasLength(1));
      expect(cats.first.category, '3');
      expect(cats.first.control.id, 'ID3');
      expect(cats.first.name, '通识课');
    });

    test('类别合并展示页隐藏域：控制值补齐，冲突时保留首页原值', () {
      final cat = ZfCourseCategory(
        category: '1',
        control: const ZfSelectionControl(id: 'ID1', xh: 'XH1'),
        grade: '2025',
        major: 'ZY1',
        name: '主修',
      );
      final params = cat.merge(
        {'xkxnm': '2026', 'xkkz_id': 'OLD', 'firstXkkzId': 'ID1'},
        {'xkkz_id': 'ID1', 'xkkz_xh': 'XH1', 'kklxmc': '主修'},
      );
      expect(params['xkkz_id'], 'ID1');
      expect(params['xkkz_xh'], 'XH1');
      expect(params['kklxdm'], '1');
      expect(params['njdm_id'], '2025');
      expect(params['zyh_id'], 'ZY1');
      expect(params['xkxnm'], '2026');
      expect(params.containsKey('firstXkkzId'), isFalse);
    });
  });

  group('课程 / 教学班 / 已选列表', () {
    test('课程列表兼容 tmpList 包法，带名额与余量', () {
      final list = parseZfCourseOffers(
        {
          'tmpList': [
            {
              'kch_id': 'K001',
              'kcmc': '高等数学',
              'jsxm': '王老师',
              'sksj': '周一 1-2 节',
              'jxdd': '二教 A101',
              'xf': '4.0',
              'jxbrl': '60',
              'yxzrs': '60',
            },
            {'kch': 'K002', 'kcmc': '大学英语', 'jxbrl': 40, 'yxrs': 12},
          ],
        },
        scopeId: 'zf-0-1',
        scopeParams: {'kklxdm': '1', 'xkxnm': '2026'},
      );
      expect(list, hasLength(2));
      expect(list[0].id, 'K001');
      expect(list[0].name, '高等数学');
      expect(list[0].capacity, 60);
      expect(list[0].selected, 60);
      expect(list[0].isFull, isTrue);
      expect(list[0].remaining, 0);
      expect(list[0].raw['kklxdm'], '1');
      expect(list[1].selected, 12);
      expect(list[1].isFull, isFalse);
    });

    test('教师/时间/地点清洗：jsxx 提取姓名、br 分段、地点去重', () {
      final list = parseZfCourseOffers({
        'tmpList': [
          {
            'kch_id': 'K001',
            'kcmc': '高等数学',
            'jsxx': '1001/张明/讲师,1002/李华/副教授',
            'sksj': '星期二第5-6节{1-10周}<br/>星期四第3-4节{1-3周(单)}',
            'jxdd': '一教A101<br/>一教A101',
          },
        ],
      }, scopeId: 's');
      expect(list.single.teacher, '张明、李华');
      expect(list.single.time, '星期二第5-6节{1-10周}；星期四第3-4节{1-3周(单)}');
      expect(list.single.location, '一教A101');
    });

    test('教学班列表：do_jxb_id 作为选课令牌，与 jxb_id 区分', () {
      final course = const CourseOffer(
        id: 'K001',
        name: '高等数学',
        teacher: '',
        time: '',
        location: '',
        credit: '',
        capacity: 60,
        selected: 60,
        scopeId: 'zf-0-1',
        raw: {},
      );
      final sections = parseZfCourseSections({
        'tmpList': [
          {
            'jxb_id': 'JXB1',
            'do_jxb_id': 'TOKEN1',
            'jxbmc': '01 班',
            'jsxm': '王老师',
            'sksj': '周一 1-2 节',
            'jxdd': '二教 A101',
            'jxbrl': '60',
            'yxzrs': '59',
          },
        ],
      }, course);
      expect(sections, hasLength(1));
      expect(sections.first.id, 'JXB1');
      expect(sections.first.selectionId, 'TOKEN1');
      expect(sections.first.remaining, 1);
    });

    test('教学班响应带回新控制值：根级被捕获，行级冲突时取行级', () {
      final course = const CourseOffer(
        id: 'K001',
        name: '高等数学',
        teacher: '',
        time: '',
        location: '',
        credit: '',
        capacity: 60,
        selected: 60,
        scopeId: 'zf-0-1',
        raw: {},
      );
      final sections = parseZfCourseSections({
        'xkkz_id': 'ROOT-ID',
        'xkkz_xh': 'ROOT-XH',
        'tmpList': [
          {'jxb_id': 'JXB1', 'do_jxb_id': 'TOKEN1'},
          {'jxb_id': 'JXB2', 'do_jxb_id': 'TOKEN2', 'xkkz_id': 'ROW-ID'},
        ],
      }, course);
      expect(sections[0].control.id, 'ROOT-ID');
      expect(sections[0].control.xh, 'ROOT-XH');
      expect(sections[1].control.id, 'ROW-ID');
      expect(
        sections[1].control.xh,
        isEmpty,
        reason: '行级 id 与根级冲突时只取行级，不拼根级 xh',
      );
    });

    test('教学班根级控制值位于 data 内也能读到', () {
      final course = const CourseOffer(
        id: 'K001',
        name: '高等数学',
        teacher: '',
        time: '',
        location: '',
        credit: '',
        capacity: null,
        selected: null,
        scopeId: 's',
        raw: {},
      );
      final sections = parseZfCourseSections({
        'data': {
          'xkkz_id': 'DATA-ID',
          'tmpList': [
            {'jxb_id': 'JXB1', 'do_jxb_id': 'TOKEN1'},
          ],
        },
      }, course);
      expect(sections.single.control.id, 'DATA-ID');
    });

    test('已选课程解析', () {
      final list = parseZfSelectedCourses({
        'tmpList': [
          {'jxb_id': 'JXB1', 'kch_id': 'K001', 'kcmc': '高等数学', 'jsxm': '王老师'},
        ],
      });
      expect(list, hasLength(1));
      expect(list.first.name, '高等数学');
      expect(list.first.courseId, 'K001');
      expect(list.first.sectionId, 'JXB1');
    });

    test('已选课程取真实教学班名称与编号，不把提交令牌当编号', () {
      final list = parseZfSelectedCourses({
        'tmpList': [
          {
            'do_jxb_id': 'SUBMIT-TOKEN-ONLY',
            'jxb_id': '2650889',
            'kch_id': 'K001',
            'kcmc': '高等数学',
            'jxbmc': '',
            'jsxm': '王老师',
          },
          {
            'do_jxb_id': 'TOKEN-NAME',
            'jxb_id': '2650890',
            'kch_id': 'K002',
            'kcmc': '大学英语',
            'jxbmc': '大学英语01班',
            'jsxm': '李老师',
          },
          {'do_jxb_id': 'TOKEN-NO-ID', 'kch_id': 'K003', 'kcmc': '无编号课程'},
        ],
      });
      expect(list, hasLength(3));
      expect(list[0].id, 'SUBMIT-TOKEN-ONLY');
      expect(list[0].teachingClassName, isEmpty);
      expect(list[0].teachingClassNumber, '2650889');
      expect(list[0].sectionJxbId, '2650889');
      expect(list[1].id, 'TOKEN-NAME');
      expect(list[1].teachingClassName, '大学英语01班');
      expect(list[1].teachingClassNumber, '2650890');
      expect(list[2].teachingClassName, isEmpty);
      expect(list[2].teachingClassNumber, isEmpty);

      final restored = SelectedCourse.fromJson(list[0].toJson());
      expect(restored.id, 'SUBMIT-TOKEN-ONLY');
      expect(restored.teachingClassNumber, '2650889');
      expect(restored.raw['do_jxb_id'], 'SUBMIT-TOKEN-ONLY');
      expect(restored.raw['jxb_id'], '2650889');
      expect(list[1].toJson()['raw']['jxbmc'], '大学英语01班');
    });

    test('长内部 ID 不作教学班展示编号，纯数字 jxbmc 保持可读短号', () {
      const jxbHex = '5FFC37309753BE77E065E2219BB20201';
      const doHex = 'A1B2C3D4E5F60718293A4B5C6D7E8F90';
      final list = parseZfSelectedCourses({
        'tmpList': [
          {
            'do_jxb_id': doHex,
            'jxb_id': jxbHex,
            'kch_id': 'K001',
            'kcmc': 'JAVA程序设计',
            'jxbmc': '',
            'jsxm': '王老师',
          },
          {
            'do_jxb_id': 'TOKEN-NUM',
            'jxb_id': jxbHex,
            'kch_id': 'K002',
            'kcmc': '数据结构',
            'jxbmc': '2650889',
            'jsxm': '李老师',
          },
          {
            'do_jxb_id': 'TOKEN-TEXT',
            'jxb_id': jxbHex,
            'kch_id': 'K003',
            'kcmc': '大学英语',
            'jxbmc': '大学英语01班',
            'jsxm': '赵老师',
          },
        ],
      });
      expect(list[0].id, doHex);
      expect(list[0].sectionJxbId, jxbHex);
      expect(list[0].teachingClassName, isEmpty);
      expect(list[0].teachingClassNumber, isEmpty);
      expect(list[1].teachingClassName, isEmpty);
      expect(list[1].teachingClassNumber, '2650889');
      expect(list[2].teachingClassName, '大学英语01班');
      expect(list[2].teachingClassNumber, isEmpty);
      final restored = SelectedCourse.fromJson(list[0].toJson());
      expect(restored.id, doHex);
      expect(restored.sectionJxbId, jxbHex);
      expect(restored.teachingClassNumber, isEmpty);
    });
  });

  group('请求参数', () {
    test('课程列表：一次请求完整页码范围，保留筛选词与控制值', () {
      final params = buildZfCourseListParams(
        {
          'xkxnm': '2026',
          'xkxqm': '12',
          'kklxdm': '1',
          'xkkz_id': 'ID1',
          'xkkz_xh': 'XH1',
          'jg_id_1': 'JG1',
          'unrelated': 'x',
        },
        keyword: '数学',
        start: 50,
        pageSize: 50,
      );
      expect(params['kspage'], '1');
      expect(params['jspage'], '$zfCourseListAllPages');
      expect(params['filter_list[0]'], '数学');
      expect(params['xkkz_id'], 'ID1');
      expect(params['xkkz_xh'], 'XH1');
      expect(params['jg_id'], 'JG1');
      expect(params.containsKey('unrelated'), isFalse);
    });

    test('教学班/选课参数只带控制字段与目标课程', () {
      final offer = const CourseOffer(
        id: 'K001',
        name: '高等数学',
        teacher: '',
        time: '',
        location: '',
        credit: '',
        capacity: null,
        selected: null,
        scopeId: 's',
        raw: {
          'kklxdm': '1',
          'xkkz_id': 'ID1',
          'xkkz_xh': 'XH1',
          'xkxnm': '2026',
          'xkxqm': '12',
        },
      );
      final section = const CourseSection(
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
      final sectionParams = buildZfSectionParams(offer);
      expect(sectionParams['kch_id'], 'K001');
      expect(sectionParams['xkkz_id'], 'ID1');
      expect(sectionParams['xkkz_xh'], 'XH1');
      expect(sectionParams['dzm'], '');

      final selectParams = buildZfSelectParams(offer, section);
      expect(selectParams['jxb_ids'], 'TOKEN1');
      expect(selectParams['kch_id'], 'K001');
      expect(selectParams['kcmc'], '高等数学');
      expect(selectParams['kklxdm'], '1');
      expect(selectParams['sxbj'], '0');
      expect(selectParams['jcxx_id'], '');
      expect(selectParams.containsKey('xkkz_xh'), isFalse);
    });

    test('提交优先使用教学班响应带回的控制值；没带才回退课程上的旧值', () {
      const offer = CourseOffer(
        id: 'K001',
        name: '高等数学',
        teacher: '',
        time: '',
        location: '',
        credit: '',
        capacity: null,
        selected: null,
        scopeId: 's',
        raw: {
          'kklxdm': '1',
          'xkkz_id': 'OLD-ID',
          'xkxnm': '2026',
          'xkxqm': '12',
        },
      );
      final fresh = buildZfSelectParams(
        offer,
        const CourseSection(
          id: 'JXB1',
          courseId: 'K001',
          name: '01 班',
          teacher: '',
          time: '',
          location: '',
          capacity: null,
          selected: null,
          raw: {'jxb_id': 'JXB1', 'do_jxb_id': 'TOKEN1'},
          control: ZfSelectionControl(id: 'NEW-ID'),
        ),
      );
      expect(fresh['xkkz_id'], 'NEW-ID');
      expect(fresh['jxb_ids'], 'TOKEN1');

      final old = buildZfSelectParams(
        offer,
        const CourseSection(
          id: 'JXB1',
          courseId: 'K001',
          name: '01 班',
          teacher: '',
          time: '',
          location: '',
          capacity: null,
          selected: null,
          raw: {'jxb_id': 'JXB1', 'do_jxb_id': 'TOKEN1'},
        ),
      );
      expect(old['xkkz_id'], 'OLD-ID');
    });
  });

  group('选课响应', () {
    test('正方返回 1 = 成功', () {
      final r = parseZfSelectResponse('1', 200);
      expect(r.status, CourseSelectStatus.success);
      expect(r.ok, isTrue);
    });

    test('flag -1 + 人数/令牌/余量格式 = 名额已满', () {
      final r = parseZfSelectResponse(
        '{"flag":"-1","msg":"60,abc123,0,"}',
        200,
      );
      expect(r.status, CourseSelectStatus.noCapacity);
      expect(r.ok, isFalse);
    });

    test('常见业务错误分类', () {
      expect(
        parseZfSelectResponse('{"flag":"0","msg":"已经选过该课程"}', 200).status,
        CourseSelectStatus.alreadySelected,
      );
      expect(
        parseZfSelectResponse('{"flag":"-1","msg":"上课时间冲突"}', 200).status,
        CourseSelectStatus.conflict,
      );
      expect(
        parseZfSelectResponse('{"flag":"-1","msg":"当前不属于选课阶段"}', 200).status,
        CourseSelectStatus.roundClosed,
      );
      expect(
        parseZfSelectResponse('{"flag":"-1","msg":"超过学分上限"}', 200).status,
        CourseSelectStatus.creditLimit,
      );
      expect(
        parseZfSelectResponse('{"flag":"-1","msg":"名额不足"}', 200).status,
        CourseSelectStatus.noCapacity,
      );
      expect(
        parseZfSelectResponse(
          '{"flag":"-1","msg":"该教学班有子教学班未选，请刷新页面重新选择！"}',
          200,
        ).status,
        CourseSelectStatus.rejected,
      );
    });

    test('登录页 / 401 = 会话失效', () {
      expect(
        parseZfSelectResponse('<html>login_slogin</html>', 200).status,
        CourseSelectStatus.sessionExpired,
      );
      expect(
        parseZfSelectResponse('', 401).status,
        CourseSelectStatus.sessionExpired,
      );
    });

    test('HTML 错误页取原文，不再当成成功', () {
      final r = parseZfSelectResponse(
        '<div class="error_text">该教学班已满，请选择其他教学班</div>',
        200,
      );
      expect(r.status, CourseSelectStatus.noCapacity);
      expect(r.message, contains('已满'));
    });
  });
}
