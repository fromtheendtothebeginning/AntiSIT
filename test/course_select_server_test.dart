import 'dart:convert';
import 'dart:io';

import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 服务器模式抢课：App 把连接设置里填写的学号 / 统一身份认证密码随请求发给服务器，
/// 表单参数按直连同款规则构造；这里用本地假服务器核对请求与解析。
void main() {
  late HttpServer server;
  late List<String> paths;
  late List<Map<String, dynamic>> bodies;

  setUp(() async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({});
    SecureStore.I = MemorySecureStore();
    await AppState.I.load();
    AppState.I
      ..demo = false
      ..mode = AppMode.server
      ..token = 'server-token'
      ..serverUrl = ''
      ..creds = (CampusCreds()
        ..studentId = '25110001'
        ..password = 'unified-pw');
    paths = [];
    bodies = [];
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    AppState.I.serverUrl = 'http://127.0.0.1:${server.port}';
    server.listen((req) async {
      final path = req.uri.path;
      paths.add(path);
      final text = await utf8.decoder.bind(req).join();
      final body = text.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(text) as Map<String, dynamic>;
      bodies.add(body);
      req.response.headers.contentType = ContentType.json;
      if (path == '/api/campus-open/course-select/scopes/index') {
        req.response.write(
          jsonEncode({
            'ok': true,
            'html':
                '<input type="hidden" name="xkxnm" value="2025">'
                '<input type="hidden" name="xkxqm" value="12">'
                '<input type="hidden" name="xkkz_id" value="KZ1">'
                '<input type="hidden" name="kklxdm" value="1">'
                '<input type="hidden" name="njdm_id" value="2025">'
                '<input type="hidden" name="zyh_id" value="ZY1">',
            'status': 200,
          }),
        );
      } else if (path == '/api/campus-open/course-select/scopes/display') {
        req.response.write(
          jsonEncode({
            'ok': true,
            'html': '<input type="hidden" name="xkkz_xh" value="XH2">',
            'status': 200,
          }),
        );
      } else if (path == '/api/campus-open/course-select/offers') {
        req.response.write(
          jsonEncode({
            'ok': true,
            'data': {
              'tmpList': [
                {
                  'kch_id': 'K001',
                  'kcmc': '高等数学',
                  'jsxm': '王老师',
                  'sksj': '周一1-2节{第1-16周}',
                  'jxdd': 'A101',
                  'xf': '3',
                  'jxbrl': '60',
                  'yxzrs': '59',
                },
              ],
            },
          }),
        );
      } else if (path == '/api/campus-open/course-select/sections') {
        req.response.write(
          jsonEncode({
            'ok': true,
            'data': {
              'tmpList': [
                {
                  'jxb_id': 'JXB1',
                  'do_jxb_id': 'TOKEN1',
                  'jxbmc': '01 班',
                  'jsxm': '王老师',
                  'sksj': '周二3-4节{第1-16周}',
                  'jxdd': 'B202',
                  'jxbrl': '60',
                  'yxzrs': '59',
                },
              ],
            },
          }),
        );
      } else if (path == '/api/campus-open/course-select/selected') {
        req.response.write(
          jsonEncode({
            'ok': true,
            'data': {
              'tmpList': [
                {
                  'jxb_id': 'JXB0',
                  'kch_id': 'K000',
                  'kcmc': '大学英语',
                  'jsxm': '李老师',
                  'sksj': '周三1-2节{第1-16周}',
                  'jxdd': 'C303',
                  'xf': '2',
                },
              ],
            },
          }),
        );
      } else if (path == '/api/campus-open/course-select/select') {
        req.response.write(
          jsonEncode({'ok': true, 'body': '1', 'status': 200}),
        );
      } else {
        req.response.statusCode = 404;
        req.response.write(jsonEncode({'detail': 'not found'}));
      }
      await req.response.close();
    });
  });

  tearDown(() async {
    await server.close(force: true);
  });

  Map<String, dynamic> paramsAt(int index) =>
      bodies[index]['params'] as Map<String, dynamic>;

  test('服务器模式抢课请求携带填写凭据，轮次解析合并展示页控制值', () async {
    final scopes = await ApiClient.I.courseScopes();

    expect(scopes, hasLength(1));
    expect(scopes.single.id, 'zf-0-1');
    expect(scopes.single.params['xkkz_id'], 'KZ1');
    expect(scopes.single.params['xkkz_xh'], 'XH2');
    expect(paths, [
      '/api/campus-open/course-select/scopes/index',
      '/api/campus-open/course-select/scopes/display',
    ]);
    for (final b in bodies) {
      expect(b['student_id'], '25110001');
      expect(b['password'], 'unified-pw');
    }
    expect(paramsAt(1)['kklxdm'], '1');
    expect(paramsAt(1)['xkkz_id'], 'KZ1');
    expect(paramsAt(1)['xszxzt'], '1');
  });

  test('课程 / 教学班 / 已选 / 提交选课都走服务器代理并正确解析', () async {
    final scopes = await ApiClient.I.courseScopes();
    final scope = scopes.single;
    final offers = await ApiClient.I.courseOffers(scope, keyword: '数学');
    expect(offers, hasLength(1));
    expect(offers.single.name, '高等数学');
    expect(offers.single.time, '周一1-2节{第1-16周}');
    expect(paths.last, '/api/campus-open/course-select/offers');
    expect(paramsAt(bodies.length - 1)['kspage'], '1');
    expect(paramsAt(bodies.length - 1)['filter_list[0]'], '数学');

    final sections = await ApiClient.I.courseSections(offers.single);
    expect(sections, hasLength(1));
    expect(sections.single.selectionId, 'TOKEN1');
    expect(sections.single.time, '周二3-4节{第1-16周}');
    expect(paths.last, '/api/campus-open/course-select/sections');
    expect(paramsAt(bodies.length - 1)['kch_id'], 'K001');

    final selected = await ApiClient.I.selectedCourses(scope);
    expect(selected, hasLength(1));
    expect(selected.single.name, '大学英语');
    expect(selected.single.time, '周三1-2节{第1-16周}');
    expect(paths.last, '/api/campus-open/course-select/selected');
    expect(paramsAt(bodies.length - 1)['xkxnm'], '2025');

    final result = await ApiClient.I.selectCourse(
      offers.single,
      sections.single,
    );
    expect(result.status, CourseSelectStatus.success);
    expect(paths.last, '/api/campus-open/course-select/select');
    final selectParams = paramsAt(bodies.length - 1);
    expect(selectParams['jxb_ids'], 'TOKEN1');
    expect(selectParams['kch_id'], 'K001');
    expect(selectParams['kcmc'], '高等数学');
    for (final b in bodies) {
      expect(b['student_id'], '25110001');
      expect(b['password'], 'unified-pw');
    }
  });

  test('未填写学号或统一身份认证密码时不发请求并给出明确提示', () async {
    AppState.I.creds = CampusCreds()..studentId = '25110001';
    await expectLater(
      ApiClient.I.courseScopes(),
      throwsA(
        isA<ApiError>().having(
          (e) => e.message,
          'message',
          contains('统一身份认证密码'),
        ),
      ),
    );
    expect(paths, isEmpty);
  });

  test('服务器要求验证码时先提交验证码再重试原抢课请求', () async {
    var first = true;
    final local = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => local.close(force: true));
    AppState.I.serverUrl = 'http://127.0.0.1:${local.port}';
    final seen = <String>[];
    local.listen((req) async {
      final path = req.uri.path;
      seen.add(path);
      final text = await utf8.decoder.bind(req).join();
      req.response.headers.contentType = ContentType.json;
      if (path == '/api/campus-open/course-select/selected') {
        if (first) {
          first = false;
          req.response.write(
            jsonEncode({
              'need_captcha': true,
              'mode': 'jwxt',
              'captcha_base64': base64Encode([1, 2, 3]),
            }),
          );
        } else {
          final b = jsonDecode(text) as Map<String, dynamic>;
          expect(b['student_id'], '25110001');
          expect(b['password'], 'unified-pw');
          req.response.write(
            jsonEncode({
              'ok': true,
              'data': {'tmpList': []},
            }),
          );
        }
      } else if (path == '/api/campus-open/captcha') {
        final b = jsonDecode(text) as Map<String, dynamic>;
        expect(b['mode'], 'jwxt');
        expect(b['captcha'], '1234');
        req.response.write(jsonEncode({'ok': true}));
      } else {
        req.response.statusCode = 404;
        req.response.write(jsonEncode({'detail': 'not found'}));
      }
      await req.response.close();
    });
    ApiClient.I.captchaPrompt = (image, hint, refresh, {error}) async => '1234';

    final list = await ApiClient.I.selectedCourses(
      const CourseScope(
        id: 's1',
        name: '主修',
        params: {'xkxnm': '2025', 'xkxqm': '12'},
      ),
    );
    expect(list, isEmpty);
    expect(seen, [
      '/api/campus-open/course-select/selected',
      '/api/campus-open/captcha',
      '/api/campus-open/course-select/selected',
    ]);
    ApiClient.I.captchaPrompt = null;
  });
}
