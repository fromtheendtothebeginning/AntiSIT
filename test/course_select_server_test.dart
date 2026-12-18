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
    CourseSelectCache.I.clear();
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
            // 展示页必须回当前类别的 xkkz_id 与 xkkz_xh；只回一个对不上的 xh 不能借来拼控制对。
            'html':
                '<input type="hidden" name="xkkz_id" value="KZ1">'
                '<input type="hidden" name="xkkz_xh" value="XH2">',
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
                  'do_jxb_id': 'DROP-TOKEN-0',
                  'kch_id': 'K000',
                  'kcmc': '大学英语',
                  'jsxm': '李老师',
                  'sksj': '周三1-2节{第1-16周}',
                  'jxdd': 'C303',
                  'xf': '2',
                  'xkxnm': '2025',
                  'xkxqm': '12',
                  'txbsfrl': 'TX0',
                },
              ],
            },
          }),
        );
      } else if (path == '/api/campus-open/course-select/select') {
        req.response.write(
          jsonEncode({'ok': true, 'body': '1', 'status': 200}),
        );
      } else if (path == '/api/campus-open/course-select/drop') {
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
    CourseSelectCache.I.clear();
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
    expect(selectParams['kcmc'], '(K001)高等数学 - 3 学分');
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

  test('退课走服务器 drop 代理：携带当前已选行字段，提交后读缓存失效', () async {
    final scopes = await ApiClient.I.courseScopes();
    final selected = await ApiClient.I.selectedCourses(scopes.single);
    final result = await ApiClient.I.dropCourse(scopes.single, selected.single);
    expect(result.status, CourseSelectStatus.success);
    expect(paths.last, '/api/campus-open/course-select/drop');
    final dropParams = paramsAt(bodies.length - 1);
    expect(dropParams, {
      'kch_id': 'K000',
      'jxb_ids': 'DROP-TOKEN-0',
      'xkxnm': '2025',
      'xkxqm': '12',
      'txbsfrl': 'TX0',
    });
    expect(bodies.last['student_id'], '25110001');
    expect(bodies.last['password'], 'unified-pw');
    final before = paths.length;
    await ApiClient.I.selectedCourses(scopes.single);
    expect(paths.length, before + 1, reason: '退课提交后读缓存应已失效');
  });

  test('退课提交遇到 202/401：只发一次，不自动重连或重放', () async {
    const scope = CourseScope(
      id: 's',
      name: '主修',
      params: {'xkxnm': '2025', 'xkxqm': '12'},
    );
    const course = SelectedCourse(
      id: 'DROP-TOKEN',
      name: '高等数学',
      teacher: '',
      courseId: 'K001',
      sectionId: 'JXB1',
      raw: {'jxb_id': 'JXB1', 'do_jxb_id': 'DROP-TOKEN'},
    );
    for (final status in const [202, 401]) {
      final local = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => local.close(force: true));
      AppState.I.serverUrl = 'http://127.0.0.1:${local.port}';
      var hits = 0;
      local.listen((req) async {
        hits++;
        await utf8.decoder.bind(req).join();
        req.response.statusCode = status;
        req.response.headers.contentType = ContentType.json;
        req.response.write(
          jsonEncode(
            status == 202
                ? {'vpn_connecting': true, 'retry_after': 1}
                : {'detail': '登录已过期'},
          ),
        );
        await req.response.close();
      });

      await expectLater(
        ApiClient.I.dropCourse(scope, course),
        throwsA(isA<ApiError>()),
        reason: 'HTTP $status',
      );
      expect(hits, 1, reason: 'HTTP $status 下退课写请求不能重放');
    }
  });

  test('选课提交遇到 202/401：只发一次，不自动重连或重放', () async {
    final locals = <HttpServer>[];
    addTearDown(() async {
      for (final s in locals) {
        await s.close(force: true);
      }
    });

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
      raw: {'xkkz_id': 'KZ1', 'kklxdm': '1'},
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

    for (final status in const [202, 401]) {
      final local = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      locals.add(local);
      AppState.I.serverUrl = 'http://127.0.0.1:${local.port}';
      var hits = 0;
      local.listen((req) async {
        hits++;
        await utf8.decoder.bind(req).join();
        req.response.statusCode = status;
        req.response.headers.contentType = ContentType.json;
        req.response.write(
          jsonEncode(
            status == 202
                ? {'vpn_connecting': true, 'retry_after': 1}
                : {'detail': '登录已过期'},
          ),
        );
        await req.response.close();
      });

      await expectLater(
        ApiClient.I.selectCourse(offer, section),
        throwsA(isA<ApiError>()),
        reason: 'HTTP $status',
      );
      expect(hits, 1, reason: 'HTTP $status 下选课写请求不能重放');
    }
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

  test('读缓存命中、force 刷新、提交后失效', () async {
    final scopes = await ApiClient.I.courseScopes();
    final scope = scopes.single;
    final offers = await ApiClient.I.courseOffers(scope, keyword: '数学');
    final sections = await ApiClient.I.courseSections(offers.single);
    await ApiClient.I.selectedCourses(scope);
    final baseline = paths.length;

    expect(await ApiClient.I.courseScopes(), hasLength(1));
    expect(await ApiClient.I.courseOffers(scope, keyword: '数学'), hasLength(1));
    expect(await ApiClient.I.courseSections(offers.single), hasLength(1));
    expect(await ApiClient.I.selectedCourses(scope), hasLength(1));
    expect(paths.length, baseline, reason: 'TTL 内重复读取应命中缓存');

    await ApiClient.I.courseOffers(scope, keyword: '数学', force: true);
    expect(paths.length, baseline + 1);
    await ApiClient.I.courseSections(offers.single, force: true);
    expect(paths.length, baseline + 2);
    await ApiClient.I.selectedCourses(scope, force: true);
    expect(paths.length, baseline + 3);
    await ApiClient.I.courseScopes(force: true);
    expect(paths.length, baseline + 5, reason: '轮次 force 需要 index + display');

    final beforeSelect = paths.length;
    final result = await ApiClient.I.selectCourse(
      offers.single,
      sections.single,
    );
    expect(result.status, CourseSelectStatus.success);
    expect(paths.length, beforeSelect + 1);
    await ApiClient.I.selectedCourses(scope);
    expect(paths.length, beforeSelect + 2, reason: '提交后读缓存应已失效');
    await ApiClient.I.courseScopes();
    expect(paths.length, beforeSelect + 4);
  });

  test('服务器模式 scopes 对 index/display 非 2xx 内层状态抛错', () async {
    final local = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => local.close(force: true));
    AppState.I.serverUrl = 'http://127.0.0.1:${local.port}';
    var failDisplay = false;
    local.listen((req) async {
      final path = req.uri.path;
      await utf8.decoder.bind(req).join();
      req.response.headers.contentType = ContentType.json;
      if (path.endsWith('/scopes/index')) {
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
            'status': failDisplay ? 200 : 500,
          }),
        );
      } else if (path.endsWith('/scopes/display')) {
        req.response.write(
          jsonEncode({
            'ok': true,
            'html': '<input type="hidden" name="xkkz_id" value="KZ1">',
            'status': failDisplay ? 502 : 200,
          }),
        );
      } else {
        req.response.statusCode = 404;
        req.response.write(jsonEncode({'detail': 'not found'}));
      }
      await req.response.close();
    });

    await expectLater(
      ApiClient.I.courseScopes(force: true),
      throwsA(
        isA<ApiError>().having(
          (e) => e.message,
          'message',
          contains('选课首页加载失败（HTTP 500）'),
        ),
      ),
    );
    failDisplay = true;
    await expectLater(
      ApiClient.I.courseScopes(force: true),
      throwsA(
        isA<ApiError>().having((e) => e.message, 'message', contains('选课轮次')),
      ),
    );
  });
}
