import 'dart:convert';
import 'dart:io';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_course_select/course_select_page.dart';
import 'package:plugin_course_select/course_select_text.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 抢课：课程类型展示、同课程冲突排序与「屏蔽冲突」开关。
void main() {
  late HttpServer server;
  var conflictOnly = false;

  Future<void> handle(HttpRequest req) async {
    final path = req.uri.path;
    await utf8.decoder.bind(req).join();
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
          'html': '<input type="hidden" name="kklxmc" value="通识选修课">',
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
                'kclbmc': '通识课',
                'kcxzmc': '必修',
                'kzmc': '通识课,人文精神与明德修养',
                'jsxm': '李老师',
                'sksj': '周一1-2节',
                'jxdd': 'A101',
                'jxbrl': 60,
                'yxzrs': 12,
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
                'do_jxb_id': 'T1',
                'jxbmc': '高等数学01班',
                'jsxm': '李老师',
                'sksj': '周一1-2节',
                'jxdd': 'A101',
                'jxbrl': '60',
                'yxzrs': '12',
              },
              if (!conflictOnly)
                {
                  'jxb_id': 'JXB2',
                  'do_jxb_id': 'T2',
                  'jxbmc': '高等数学02班',
                  'jsxm': '李老师',
                  'sksj': '周二3-4节',
                  'jxdd': 'A102',
                  'jxbrl': '60',
                  'yxzrs': '12',
                },
              {
                'jxb_id': 'JXB3',
                'do_jxb_id': 'T3',
                'jxbmc': '高等数学03班',
                'jsxm': '李老师',
                'sksj': '周一1-2节',
                'jxdd': 'A103',
                'jxbrl': '60',
                'yxzrs': '12',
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
                'kch_id': 'K900',
                'jxb_id': 'JXB9',
                'kcmc': '已选课程',
                'jsxm': '王老师',
                'sksj': '周一1-2节',
              },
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
    conflictOnly = false;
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

  testWidgets('显示课程类型，按冲突排序并可切换屏蔽冲突', (tester) async {
    tester.view.physicalSize = const Size(1080, 1900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await waitFor(tester, () => find.text('高等数学').evaluate().isNotEmpty);
    expect(find.text('人文精神与明德修养'), findsOneWidget);
    expect(find.text('屏蔽冲突'), findsOneWidget);

    final course = find.text('高等数学').last;
    await tester.ensureVisible(course);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(course);
    await tester.pump();
    await waitFor(tester, () => find.text('高等数学02班').evaluate().isNotEmpty);
    expect(find.text('高等数学02班'), findsOneWidget);
    expect(find.text('高等数学01班'), findsOneWidget);
    expect(find.text('高等数学03班'), findsOneWidget);
    final freeY = tester.getTopLeft(find.text('高等数学02班')).dy;
    final conflictY = tester.getTopLeft(find.text('高等数学01班')).dy;
    expect(freeY, lessThan(conflictY));
    expect(find.textContaining('时间冲突'), findsNWidgets(2));

    await tester.tap(find.text('屏蔽冲突'));
    await tester.pump();
    expect(find.text('高等数学02班'), findsOneWidget);
    expect(find.text('高等数学01班'), findsNothing);
    expect(find.text('高等数学03班'), findsNothing);
    expect(find.text('已屏蔽 2 个冲突教学班'), findsOneWidget);

    await tester.tap(find.text('屏蔽冲突'));
    await tester.pump();
    expect(find.text('高等数学01班'), findsOneWidget);
    expect(find.text('高等数学03班'), findsOneWidget);
    expect(find.text('已屏蔽 2 个冲突教学班'), findsNothing);
    final freeY2 = tester.getTopLeft(find.text('高等数学02班')).dy;
    final conflictY2 = tester.getTopLeft(find.text('高等数学01班')).dy;
    expect(freeY2, lessThan(conflictY2));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
  });

  testWidgets('全部冲突教学班被屏蔽时不显示暂无教学班数据', (tester) async {
    conflictOnly = true;
    tester.view.physicalSize = const Size(1080, 1900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await waitFor(tester, () => find.text('高等数学').evaluate().isNotEmpty);
    final course = find.text('高等数学').last;
    await tester.ensureVisible(course);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(course);
    await tester.pump();
    await waitFor(tester, () => find.text('高等数学01班').evaluate().isNotEmpty);
    await tester.tap(find.text('屏蔽冲突'));
    await tester.pump();
    expect(find.text('高等数学01班'), findsNothing);
    expect(find.text('高等数学03班'), findsNothing);
    expect(find.text('已屏蔽 2 个冲突教学班'), findsOneWidget);
    expect(find.text('暂无教学班数据'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
  });
}
