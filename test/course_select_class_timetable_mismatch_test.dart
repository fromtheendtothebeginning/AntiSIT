import 'dart:convert';
import 'dart:io';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_course_select/course_select_page.dart';
import 'package:plugin_course_select/course_select_text.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 班级课表与选课列表的课程号字段不一致时，同名课程仍必须进入筛选。
void main() {
  late HttpServer server;

  Future<void> handle(HttpRequest req) async {
    final path = req.uri.path;
    final raw = await utf8.decoder.bind(req).join();
    final decoded = raw.isEmpty
        ? const <String, dynamic>{}
        : jsonDecode(raw) as Map<String, dynamic>;
    final params = decoded['params'] as Map<String, dynamic>? ?? const {};
    req.response.headers.contentType = ContentType.json;
    if (path == '/api/campus-open/course-select/scopes/index') {
      req.response.write(
        jsonEncode({
          'ok': true,
          'html':
              '<input type="hidden" name="xkxnm" value="2026">'
              '<input type="hidden" name="xkxqm" value="12">'
              '<a href="#" onclick="queryCourse(this, \'1\', \'KZ1\', \'2025\', \'ZY1\', \'XH1\')">主修课程</a>',
          'status': 200,
        }),
      );
    } else if (path == '/api/campus-open/course-select/scopes/display') {
      req.response.write(
        jsonEncode({
          'ok': true,
          'html':
              '<input type="hidden" name="kklxdm" value="1">'
              '<input type="hidden" name="bh_id" value="BH1">',
          'status': 200,
        }),
      );
    } else if (path == '/api/campus-open/course-select/offers') {
      req.response.write(
        jsonEncode({
          'ok': true,
          'data': {
            'tmpList': [
              {'kch_id': 'K001', 'kcmc': '计算机组成原理', 'sksj': '周一1-2节'},
              {
                'kch_id': 'K002',
                'kch': 'OLD-002',
                'kcmc': '计算方法',
                'sksj': '周二3-4节',
              },
              {
                'kch_id': 'K003',
                'kch': 'OLD-003',
                'kcmc': '不在班级课表的课程',
                'sksj': '周三5-6节',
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
                'kch_id': 'K002',
                'jxb_id': 'JX002',
                'kcmc': '计算方法',
                'sksj': '周二3-4节',
              },
            ],
          },
        }),
      );
    } else if (path == '/api/campus-open/course-select/sections') {
      req.response.write(
        jsonEncode({
          'ok': true,
          'data': {'tmpList': []},
        }),
      );
    } else if (path == '/api/campus-open/course-select/class-timetable') {
      expect(params['bh_id'], 'BH1');
      req.response.write(
        jsonEncode({
          'ok': true,
          'data': {
            'kbList': [
              {'kch': 'COMP-101', 'kcmc': '计算机组成原理', 'jxb_id': 'J1'},
              {'kch': 'MATH-002', 'kcmc': '计算方法', 'jxb_id': 'J2'},
              {'kch': 'OTHER-9', 'kcmc': '班级其他推荐课', 'jxb_id': 'J3'},
            ],
          },
        }),
      );
    } else {
      req.response.statusCode = 404;
      req.response.write(jsonEncode({'detail': 'not found'}));
    }
    await req.response.close();
  }

  setUpAll(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen(handle);
  });

  setUp(() async {
    HttpOverrides.global = null;
    ApiClient.I.resetForTest();
    SharedPreferences.setMockInitialValues({});
    SecureStore.I = MemorySecureStore();
    CourseSelectCache.I.clear();
    await AppState.I.load();
    await PluginI18n.load(kCourseSelectTextId);
    AppState.I
      ..demo = false
      ..mode = AppMode.server
      ..token = 'test-token'
      ..username = '25110001'
      ..creds = (CampusCreds()
        ..studentId = '25110001'
        ..password = 'unified-pw')
      ..serverUrl = 'http://127.0.0.1:${server.port}'
      ..autoRefreshTools = false;
  });

  tearDown(() async {
    CourseSelectCache.I.clear();
  });

  tearDownAll(() async {
    await server.close(force: true);
  });

  Future<void> waitFor(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 300 && !done(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(done(), isTrue, reason: '等待超时');
  }

  testWidgets('代码字段缺失或不同但同名，只看班级课表仍全部显示并可叠加只看未选', (tester) async {
    tester.view.physicalSize = const Size(1080, 1900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await waitFor(tester, () => find.text('计算机组成原理').evaluate().isNotEmpty);
    expect(find.text('计算方法'), findsOneWidget);
    expect(find.text('不在班级课表的课程'), findsOneWidget);
    await tester.tap(find.text('只看班级课表'));
    await tester.pump();
    await waitFor(tester, () => find.text('计算机组成原理').evaluate().isNotEmpty);
    expect(find.text('计算机组成原理'), findsOneWidget);
    expect(find.text('计算方法'), findsOneWidget);
    await tester.tap(find.text('只看未选'));
    await tester.pump();
    expect(find.text('计算机组成原理'), findsOneWidget);
    expect(find.text('计算方法'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
  });
}
