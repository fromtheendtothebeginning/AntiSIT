import 'dart:io';

import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 直连模式拉一门课的分项成绩（平时 / 期中 / 期末的比例与得分）。
///
/// 走真实链路：登录 → 成绩列表 → 详情页。列表页带回来的 jxb_id / xh_id / xnm / xqm
/// 就是详情页的入参，所以这条同时验证「列表页有没有把四个字段留下来」。
void main() {
  final mock = MockCampusServer.instance;

  setUpAll(() async {
    HttpOverrides.global = null;
    await mock.start();
  });
  tearDownAll(() async => mock.stop());
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    mock.debugGradeDetailHtml = null;
    mock.debugLastGradeDetailQuery = null;
    await mock.stop();
    await mock.start();
  });

  Future<JwxtClient> loggedIn() async {
    final c = JwxtClient(mock.baseUrl);
    addTearDown(c.dispose);
    await c.prepareLogin(MockCampusServer.studentId, MockCampusServer.password);
    await c.completeLogin(mock.debugJwxtCaptcha!);
    return c;
  }

  test('列表页带回来的四个内部字段，够详情页直接查（不用再查一次列表）', () async {
    final c = await loggedIn();
    final all = await c.grades(MockCampusServer.studentId);
    final grades = (all['grades'] as List).cast<Map<String, dynamic>>();
    final g = grades.first;
    for (final k in ['jxb_id', 'xh_id', 'xnm', 'xqm']) {
      expect(
        '${g[k] ?? ''}'.trim(),
        isNotEmpty,
        reason: '成绩行缺 $k —— 详情页就查不了，只能退回总评',
      );
    }
  });

  test('列表页带回来的教师、课程号、班级号与开课学院可用于详情展示', () async {
    final c = await loggedIn();
    final all = await c.grades(MockCampusServer.studentId);
    final g = (all['grades'] as List).cast<Map<String, dynamic>>().first;
    expect('${g['jsxm'] ?? ''}'.trim(), isNotEmpty);
    expect('${g['jxbmc'] ?? ''}'.trim(), isNotEmpty);
    expect('${g['kkbmmc'] ?? ''}'.trim(), isNotEmpty);
    final kch = '${g['kch'] ?? ''}'.trim();
    expect(kch, isNotEmpty);
    expect(
      RegExp(r'^[0-9A-Fa-f]{32}$').hasMatch(kch),
      isFalse,
      reason: '课程号不能是老师内部 GUID',
    );
  });

  test('详情页：拿到平时 30% / 期中 20% / 期末 50% 与总评', () async {
    final c = await loggedIn();
    final all = await c.grades(MockCampusServer.studentId);
    final g = (all['grades'] as List).cast<Map<String, dynamic>>().first;
    final d = await c.gradeDetail(g);
    final items = (d['items'] as List).cast<Map<String, dynamic>>();
    expect(items.map((e) => e['name']), ['平时', '期中', '期末']);
    expect(items.map((e) => e['ratio']), [30.0, 20.0, 50.0]);
    expect('${d['total']}'.trim(), isNotEmpty, reason: '总评要取到（详情页的「总评」行）');
    // gnmkdm / layout 不能省：少了真实服务端会回 911，这里顺便钉住。
    expect(mock.debugLastGradeDetailQuery?['gnmkdm'], 'N305005');
    expect(mock.debugLastGradeDetailQuery?['layout'], 'default');
    expect(mock.debugLastGradeDetailQuery?['kcmc'], '${g['kcmc']}');
  });

  test('学校没公开分项（只剩总评）：返回空 items + 总评，不是抛错', () async {
    mock.debugGradeDetailHtml =
        '<html><body><table id="subtab"><tbody>'
        '<tr><td>总评</td><td></td><td>92</td></tr>'
        '</tbody></table></body></html>';
    final c = await loggedIn();
    final all = await c.grades(MockCampusServer.studentId);
    final g = (all['grades'] as List).cast<Map<String, dynamic>>().first;
    final d = await c.gradeDetail(g);
    expect((d['items'] as List), isEmpty);
    expect('${d['total']}'.trim(), '92');
  });

  test('详情页改版（没有 #subtab）：返回空 items，回落到列表页的总评', () async {
    mock.debugGradeDetailHtml = '<html><body>门户首页</body></html>';
    final c = await loggedIn();
    final all = await c.grades(MockCampusServer.studentId);
    final g = (all['grades'] as List).cast<Map<String, dynamic>>().first;
    final d = await c.gradeDetail(g);
    expect((d['items'] as List), isEmpty);
    expect('${d['total']}', '${g['cj']}', reason: '拿不到分项时总评要退回列表页那份');
  });
}
