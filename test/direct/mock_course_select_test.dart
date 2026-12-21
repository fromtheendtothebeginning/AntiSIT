import 'dart:io';

import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 抢课直连链路：登录 → 选课轮次 → 课程列表（分页 / 搜索）→ 教学班 → 选课（满员重试）→ 已选课程。
void main() {
  final mock = MockCampusServer.instance;

  setUpAll(() async {
    HttpOverrides.global = null;
    await mock.start();
  });
  tearDownAll(() async => mock.stop());
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await mock.stop();
    await mock.start();
    mock.debugResetCourseSelection();
  });

  Future<JwxtClient> loggedIn() async {
    final c = JwxtClient(mock.baseUrl);
    addTearDown(c.dispose);
    await c.prepareLogin(MockCampusServer.studentId, MockCampusServer.password);
    await c.completeLogin(mock.debugJwxtCaptcha!);
    return c;
  }

  test('选课轮次：queryCourse 的 xkkz_id / xkkz_xh 各自独立，展示页再补齐名称', () async {
    final c = await loggedIn();
    final scopes = await c.courseScopes();

    expect(scopes, hasLength(2));
    expect(scopes[0].name, '主修选课');
    expect(scopes[0].params['xkkz_id'], 'KZ1');
    expect(scopes[0].params['xkkz_xh'], 'XH1');
    expect(scopes[0].params['xkxnm'], '2026');
    expect(scopes[0].params['xkxqm'], '12');
    expect(scopes[1].name, '通识选课');
    expect(scopes[1].params['xkkz_id'], 'KZ2');
    expect(scopes[1].params['xkkz_xh'], 'XH2');
  });

  test('课程列表：余量/满员判定、关键词过滤与 kspage/jspage 记录号分页', () async {
    final c = await loggedIn();
    final scopes = await c.courseScopes();

    final all = await c.courseOffers(scopes[0]);
    expect(all.map((e) => e.id), ['K001', 'K002']);
    expect(all[0].name, '高等数学');
    expect(all[0].isFull, isTrue);
    expect(all[0].remaining, 0);
    expect(all[1].isFull, isFalse);
    expect(all[1].remaining, 28);

    final searched = await c.courseOffers(scopes[0], keyword: '英语');
    expect(searched.map((e) => e.name), ['大学英语']);

    final page = await c.courseOffers(scopes[0], start: 1, pageSize: 1);
    expect(page.map((e) => e.id), ['K002']);
  });

  test('教学班：展开课程拿到 jxb_id / do_jxb_id 与余量', () async {
    final c = await loggedIn();
    final scopes = await c.courseScopes();
    final offers = await c.courseOffers(scopes[0]);

    final sections = await c.courseSections(offers[0]);
    expect(sections, hasLength(2));
    expect(sections[0].id, 'JXB1');
    expect(sections[0].selectionId, 'TOKEN1');
    expect(sections[0].isFull, isTrue);
    expect(sections[1].selectionId, 'TOKEN2');
    expect(sections[1].isFull, isFalse);
    expect(sections[1].remaining, 1);
  });

  test('选课：满员先返回 noCapacity，重试成功；提交表单带控制参数与 do_jxb_id', () async {
    final c = await loggedIn();
    final scopes = await c.courseScopes();
    final offers = await c.courseOffers(scopes[0]);
    final sections = await c.courseSections(offers[0]);

    mock.debugSelectFailures = 1;
    final first = await c.selectCourse(offers[0], sections[1]);
    expect(first.status, CourseSelectStatus.noCapacity);
    expect(first.ok, isFalse);
    expect(mock.debugLastSelectForm?['jxb_ids'], 'TOKEN2');
    expect(mock.debugLastSelectForm?['kch_id'], 'K001');
    expect(mock.debugLastSelectForm?['xkkz_id'], 'KZ1');
    expect(mock.debugLastSelectForm?['xkxnm'], '2026');
    expect(mock.debugLastSelectForm?['xkxqm'], '12');

    final second = await c.selectCourse(offers[0], sections[1]);
    expect(second.status, CourseSelectStatus.success);
    expect(second.ok, isTrue);

    final selected = await c.selectedCourses(scopes[0]);
    expect(selected, hasLength(1));
    expect(selected.first.name, '高等数学');
    expect(selected.first.courseId, 'K001');
    expect(selected.first.sectionId, 'TOKEN2');

    // 重复提交同一教学班：教务回「已选该教学班」，不当作失败重试。
    final again = await c.selectCourse(offers[0], sections[1]);
    expect(again.status, CourseSelectStatus.alreadySelected);
  });

  test('未登录时选课接口直接拒绝', () async {
    final c = JwxtClient(mock.baseUrl);
    addTearDown(c.dispose);
    expect(c.courseScopes(), throwsA(isA<ApiError>()));
  });

  test('抢课读接口非 2xx 抛错，401 按会话失效处理', () async {
    final c = await loggedIn();
    final scopes = await c.courseScopes();
    final offers = await c.courseOffers(scopes[0]);

    mock.debugCourseReadStatus = 500;
    for (final call in <Future<Object?> Function()>[
      () => c.courseOffers(scopes[0]),
      () => c.courseSections(offers[0]),
      () => c.selectedCourses(scopes[0]),
    ]) {
      await expectLater(
        call(),
        throwsA(
          isA<ApiError>().having(
            (e) => e.message,
            'message',
            contains('选课接口返回 HTTP 500'),
          ),
        ),
      );
    }

    mock.debugCourseReadStatus = 502;
    await expectLater(
      c.courseScopes(),
      throwsA(
        isA<ApiError>().having(
          (e) => e.message,
          'message',
          contains('选课首页加载失败（HTTP 502）'),
        ),
      ),
    );

    mock.debugCourseReadStatus = null;
    mock.debugCourseDisplayStatus = 503;
    await expectLater(
      c.courseScopes(),
      throwsA(
        isA<ApiError>().having(
          (e) => e.message,
          'message',
          contains('选课轮次「1」加载失败（HTTP 503）'),
        ),
      ),
    );

    mock.debugCourseDisplayStatus = null;
    mock.debugCourseReadStatus = 401;
    await expectLater(
      c.courseOffers(scopes[0]),
      throwsA(
        isA<ApiError>().having((e) => e.sessionLost, 'sessionLost', isTrue),
      ),
    );
    expect(c.loggedIn, isFalse);
  });

  test('选课提交遇到登录失效只提交一次', () async {
    final c = await loggedIn();
    final scopes = await c.courseScopes();
    final offers = await c.courseOffers(scopes[0]);
    final sections = await c.courseSections(offers[0]);
    mock.debugSelectExpiresSession = true;
    final result = await c.selectCourse(offers[0], sections[1]);
    expect(result.status, CourseSelectStatus.sessionExpired);
    expect(mock.debugSelectCalls, 1);
  });

  test('退课：使用当前已选行的 do_jxb_id，只提交一次并移出已选', () async {
    final c = await loggedIn();
    final scopes = await c.courseScopes();
    mock.debugAddSelectedCourse({
      'jxb_id': 'JXB-REAL',
      'do_jxb_id': 'DROP-TOKEN',
      'kch_id': 'K001',
      'kcmc': '高等数学',
      'xkxnm': '2026',
      'xkxqm': '12',
      'txbsfrl': 'TX-1',
    });
    final selected = await c.selectedCourses(scopes[0]);
    final target = selected.single;
    final result = await c.dropCourse(scopes[0], target);
    expect(result.status, CourseSelectStatus.success);
    expect(mock.debugDropCalls, 1);
    expect(mock.debugLastDropForm, {
      'kch_id': 'K001',
      'jxb_ids': 'DROP-TOKEN',
      'xkxnm': '2026',
      'xkxqm': '12',
      'txbsfrl': 'TX-1',
    });
    expect(await c.selectedCourses(scopes[0]), isEmpty);
  });

  test('退课失败保留已选课程，业务失败只提交一次', () async {
    final c = await loggedIn();
    final scopes = await c.courseScopes();
    mock.debugAddSelectedCourse({
      'jxb_id': 'JXB-REAL',
      'do_jxb_id': 'DROP-TOKEN',
      'kch_id': 'K001',
      'kcmc': '高等数学',
    });
    final target = (await c.selectedCourses(scopes[0])).single;
    mock.debugDropFailures = 1;
    final result = await c.dropCourse(scopes[0], target);
    expect(result.status, CourseSelectStatus.roundClosed);
    expect(mock.debugDropCalls, 1);
    expect(await c.selectedCourses(scopes[0]), hasLength(1));
  });

  test('退课遇到登录失效只提交一次且清登录态', () async {
    final c = await loggedIn();
    final scopes = await c.courseScopes();
    mock.debugAddSelectedCourse({
      'jxb_id': 'JXB-REAL',
      'do_jxb_id': 'DROP-TOKEN',
      'kch_id': 'K001',
      'kcmc': '高等数学',
    });
    final target = (await c.selectedCourses(scopes[0])).single;
    mock.debugDropExpiresSession = true;
    final result = await c.dropCourse(scopes[0], target);
    expect(result.status, CourseSelectStatus.sessionExpired);
    expect(mock.debugDropCalls, 1);
    expect(c.loggedIn, isFalse);
  });

  test('已选行按 ztbj/ztmc 区分选上与待选，并保留原始凭证', () async {
    final c = await loggedIn();
    final scopes = await c.courseScopes();
    mock.debugAddSelectedCourse({
      'jxb_id': 'J-ACC',
      'do_jxb_id': 'D-ACC',
      'kch_id': 'K001',
      'kcmc': '高等数学',
      'ztbj': '1',
      'ztmc': '已选上',
    });
    mock.debugAddSelectedCourse({
      'jxb_id': 'J-PEND',
      'do_jxb_id': 'D-PEND',
      'kch_id': 'K002',
      'kcmc': '大学英语',
      'ztbj': '0',
      'ztmc': '待筛选',
    });
    final rows = await c.selectedCourses(scopes[0]);
    expect(rows, hasLength(2));
    expect(rows[0].enrollmentState, CourseEnrollmentState.accepted);
    expect(rows[1].enrollmentState, CourseEnrollmentState.pending);
    expect(rows.every((r) => r.canDrop), isTrue);
  });

  test('筛除结果走专门接口：totalCount=0 仍解析 items，只读且错误可区分', () async {
    final c = await loggedIn();
    mock.debugAddRejectedCourse({
      'kch': 'K009',
      'kcmc': '大学体育',
      'jxbmc': '大学体育02班',
      'jsxx': '1009/周老师/讲师',
      'sksj': '星期三第3-4节',
      'jxdd': '东操场',
    });
    final rows = await c.screenedOutCourses();
    expect(mock.debugScreenedOutCalls, 1);
    expect(rows, hasLength(1));
    expect(rows.single.name, '大学体育');
    expect(rows.single.enrollmentState, CourseEnrollmentState.rejected);
    expect(rows.single.teacher, '周老师');
    expect(rows.single.canDrop, isFalse);
    expect(rows.single.raw.containsKey('do_jxb_id'), isFalse);

    mock.debugScreenedOutStatus = 502;
    await expectLater(
      c.screenedOutCourses(),
      throwsA(
        isA<ApiError>().having(
          (e) => e.message,
          'message',
          contains('筛除结果查询返回 HTTP 502'),
        ),
      ),
    );
    mock.debugScreenedOutStatus = null;
    mock.debugScreenedOutBody = '<html>维护页面</html>';
    await expectLater(
      c.screenedOutCourses(),
      throwsA(
        isA<ApiError>().having(
          (e) => e.message,
          'message',
          contains('筛除结果解析失败'),
        ),
      ),
    );
    mock.debugScreenedOutBody = null;
    mock.debugScreenedOutStatus = 401;
    await expectLater(
      c.screenedOutCourses(),
      throwsA(
        isA<ApiError>().having((e) => e.sessionLost, 'sessionLost', isTrue),
      ),
    );
    expect(c.loggedIn, isFalse);
  });

  test('选课轮次展示失败时筛除结果仍走专用查询，不依赖可选课程', () async {
    final c = await loggedIn();
    mock.debugAddRejectedCourse({
      'kch': 'K009',
      'kcmc': '大学体育',
      'jxbmc': '大学体育02班',
      'jsxx': '1009/周老师/讲师',
      'sksj': '星期三第3-4节',
      'jxdd': '东操场',
    });
    mock.debugCourseDisplayStatus = 502;
    await expectLater(c.courseScopes(), throwsA(isA<ApiError>()));
    final rows = await c.screenedOutCourses();
    expect(mock.debugCourseDisplayStatus, 502, reason: '轮次接口持续不可用');
    expect(mock.debugScreenedOutCalls, 1);
    expect(rows.single.name, '大学体育');
    expect(rows.single.enrollmentState, CourseEnrollmentState.rejected);
    expect(rows.single.canDrop, isFalse);
  });
}
