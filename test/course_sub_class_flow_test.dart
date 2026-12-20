import 'dart:convert';
import 'dart:io';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_course_select/course_grab_manager.dart';
import 'package:plugin_course_select/course_select_page.dart';
import 'package:plugin_course_select/course_select_text.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late HttpServer server;
  var dialogCalls = 0;
  var displayCalls = 0;
  var selectCalls = 0;
  final selectBodies = <Map<String, dynamic>>[];
  var selectBody = '1';

  List<Map<String, dynamic>> displayRows(bool fresh) => [
    {
      'rwn1': '1',
      'rwn2': '1',
      'xsdm': '00',
      'xsmc': '理论',
      'jxb_id': 'JXB-P',
      'do_jxb_id': 'DOES-P-1234567890',
    },
    {
      'rwn1': '2',
      'rwn2': '1',
      'xsdm': '00',
      'xsmc': '理论',
      'jxb_id': 'JXB-THEORY',
      'do_jxb_id': fresh ? 'DO_A_FRESH_1234567890' : 'DO_A_OLD_1234567890',
      'jsxx': '1/王老师/讲师',
      'sksj': '周一第1-2节',
      'jxdd': 'A101',
    },
    {
      'rwn1': '2',
      'rwn2': '1',
      'xsdm': '00',
      'xsmc': '理论',
      'jxb_id': 'JXB-THEORY2',
      'do_jxb_id': fresh ? 'DO_A2_FRESH_1234567890' : 'DO_A2_OLD_1234567890',
      'jsxx': '2/孙老师/讲师',
      'sksj': '周二第1-2节',
      'jxdd': 'A102',
    },
    {
      'rwn1': '2',
      'rwn2': '1',
      'xsdm': '01',
      'xsmc': '实验',
      'jxb_id': 'JXB-LAB',
      'do_jxb_id': fresh ? 'DO_B_FRESH_1234567890' : 'DO_B_OLD_1234567890',
      'jsxx': '3/赵老师/讲师',
      'sksj': '周三第5-6节',
      'jxdd': 'C303',
    },
  ];

  Future<void> handle(HttpRequest req) async {
    final path = req.uri.path;
    final raw = await utf8.decoder.bind(req).join();
    final parsed = raw.isEmpty
        ? const <String, dynamic>{}
        : jsonDecode(raw) as Map<String, dynamic>;
    final params =
        (parsed['params'] ?? const <String, dynamic>{}) as Map<String, dynamic>;
    req.response.headers.contentType = ContentType.json;
    if (path == '/api/campus-open/course-select/scopes/index') {
      req.response.write(
        jsonEncode({
          'ok': true,
          'html':
              '<input type="hidden" name="xkxnm" value="2026">'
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
          'html': '<input type="hidden" name="kklxmc" value="主修选课">',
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
                'kch_id': 'K100',
                'kcmc': '大学物理',
                'sksj': '周一第1-2节',
                'jxdd': 'A101',
                'jxbzls': '2',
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
                'jxb_id': 'JXB-P',
                'do_jxb_id': 'DOES-P-1234567890',
                'jxbmc': '大学物理01班',
                'jsxm': '李老师',
                'sksj': '周一第1-2节',
                'jxdd': 'A101',
              },
            ],
          },
        }),
      );
    } else if (path == '/api/campus-open/course-select/sub-classes') {
      dialogCalls++;
      req.response.write(
        jsonEncode({
          'ok': true,
          'body': '<form id="ajaxForm"><div id="sub-panel-zzxk"></div></form>',
          'status': 200,
        }),
      );
    } else if (path == '/api/campus-open/course-select/sub-class-display') {
      displayCalls++;
      req.response.write(
        jsonEncode({'ok': true, 'data': displayRows(displayCalls > 1)}),
      );
    } else if (path == '/api/campus-open/course-select/selected') {
      req.response.write(
        jsonEncode({
          'ok': true,
          'data': {'tmpList': []},
        }),
      );
    } else if (path == '/api/campus-open/course-select/select') {
      selectCalls++;
      selectBodies.add(params);
      req.response.write(
        jsonEncode({'ok': true, 'body': selectBody, 'status': 200}),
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
    PluginConfig.reset();
    PluginConfig.install(kCourseSelectTextId, {
      'grab.intervalMs': 80,
      'grab.maxAttempts': 5,
    });
    AppState.I
      ..demo = false
      ..mode = AppMode.server
      ..token = 'test-token'
      ..creds = (CampusCreds()
        ..studentId = '25110001'
        ..password = 'unified-pw');
    AppState.I.serverUrl = 'http://127.0.0.1:${server.port}';
    dialogCalls = 0;
    displayCalls = 0;
    selectCalls = 0;
    selectBodies.clear();
    selectBody = '1';
    CourseGrabManager.resetForTest(CourseGrabManager());
  });

  tearDown(() async {
    CourseGrabManager.resetForTest(CourseGrabManager());
    PluginConfig.reset();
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

  testWidgets('含子教学班需逐类选择，提交前重新取令牌且只提交一次', (tester) async {
    tester.view.physicalSize = const Size(1080, 1900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await waitFor(tester, () => find.text('大学物理').evaluate().isNotEmpty);
    await tester.tap(find.text('大学物理').last);
    await tester.pump();
    await waitFor(tester, () => find.text('大学物理01班').evaluate().isNotEmpty);
    expect(find.text('含子教学班'), findsWidgets);
    await waitFor(
      tester,
      () => find.widgetWithText(FilledButton, '抢课').evaluate().isNotEmpty,
    );
    await tester.tap(find.widgetWithText(FilledButton, '抢课').first);
    await tester.pump();
    await waitFor(tester, () => find.text('选择子教学班').evaluate().isNotEmpty);
    await waitFor(tester, () => find.text('王老师').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    var confirm = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '确定'),
    );
    expect(confirm.onPressed, isNull, reason: '没选完所有类别不能确认');
    await tester.tap(find.text('王老师'));
    await tester.pump();
    confirm = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '确定'),
    );
    expect(confirm.onPressed, isNull);
    await tester.tap(find.text('赵老师'));
    await tester.pump();
    confirm = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '确定'),
    );
    expect(confirm.onPressed, isNotNull);
    await tester.tap(find.widgetWithText(FilledButton, '确定'));
    await tester.pumpAndSettle();
    expect(find.textContaining('子教学班：'), findsOneWidget);
    expect(find.textContaining('理论：王老师'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '开始抢课'));
    await waitFor(tester, () => selectCalls == 1);
    expect(
      selectBodies.single['jxb_ids'],
      'DOES-P-1234567890,DO_A_FRESH_1234567890,DO_B_FRESH_1234567890',
    );
    expect(dialogCalls, greaterThanOrEqualTo(2));
    expect(displayCalls, greaterThanOrEqualTo(2));
    await waitFor(
      tester,
      () => find.textContaining('选课成功').evaluate().isNotEmpty,
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
  });
}
