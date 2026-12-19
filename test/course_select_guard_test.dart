import 'dart:convert';
import 'dart:io';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_course_select/course_select_page.dart';
import 'package:plugin_course_select/course_select_text.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 已选/同课程门禁与写入结果处理的真实页面回归。
void main() {
  late HttpServer server;
  var selectedMode = 'empty';
  var selectMode = 'success';
  var selectedCalls = 0;
  var selectCalls = 0;
  var sectionCalls = 0;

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
                'kch_id': 'K001',
                'kcmc': '高等数学',
                'sksj': '周一1-2节',
                'jxdd': 'A101',
              },
              {
                'kch_id': 'K002',
                'kcmc': '大学英语',
                'sksj': '周二3-4节',
                'jxdd': 'B202',
              },
            ],
          },
        }),
      );
    } else if (path == '/api/campus-open/course-select/sections') {
      sectionCalls++;
      final courseId = '${params['kch_id'] ?? ''}';
      final rows = courseId == 'K002'
          ? [
              {
                'jxb_id': 'JXB3',
                'do_jxb_id': 'T3',
                'jxbmc': '大学英语01班',
                'jsxm': '赵老师',
              },
            ]
          : [
              {
                'jxb_id': 'JXB1',
                'do_jxb_id': 'T1',
                'jxbmc': '高等数学01班',
                'jsxm': '李老师',
              },
              {
                'jxb_id': 'JXB2',
                'do_jxb_id': 'T2',
                'jxbmc': '高等数学02班',
                'jsxm': '王老师',
              },
            ];
      req.response.write(
        jsonEncode({
          'ok': true,
          'data': {'tmpList': rows},
        }),
      );
    } else if (path == '/api/campus-open/course-select/selected') {
      selectedCalls++;
      if (selectedMode == 'fail') {
        req.response.statusCode = 500;
        req.response.write(jsonEncode({'detail': 'selected unavailable'}));
      } else {
        final selected =
            selectedMode == 'always' ||
            (selectedMode == 'afterFirst' && selectedCalls > 1);
        req.response.write(
          jsonEncode({
            'ok': true,
            'data': {
              'tmpList': selected
                  ? [
                      {
                        'kch_id': 'K001',
                        'jxb_id': 'JXB1',
                        'kcmc': '高等数学',
                        'jsxm': '李老师',
                      },
                    ]
                  : [],
            },
          }),
        );
      }
    } else if (path == '/api/campus-open/course-select/select') {
      selectCalls++;
      req.response.write(
        jsonEncode({
          'ok': true,
          'body': selectMode == 'reject'
              ? '{"flag":"0","msg":"警告:你正在非法操作！"}'
              : selectMode == 'childClass'
              ? '{"flag":"-1","msg":"该教学班有子教学班未选，请刷新页面重新选择！"}'
              : '1',
          'status': 200,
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
    selectedMode = 'empty';
    selectMode = 'success';
    selectedCalls = 0;
    selectCalls = 0;
    sectionCalls = 0;
    AppState.I.serverUrl = 'http://127.0.0.1:${server.port}';
  });

  tearDown(() async {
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

  Future<void> useLargeWindow(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 1900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
  }

  Future<void> openCourse(WidgetTester tester, String name) async {
    final finder = find.text(name).last;
    await tester.ensureVisible(finder);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(finder);
    await tester.pump();
  }

  bool allGrabDisabled(WidgetTester tester) {
    final buttons = tester
        .widgetList<FilledButton>(find.widgetWithText(FilledButton, '抢课'))
        .toList();
    return buttons.isNotEmpty && buttons.every((b) => b.onPressed == null);
  }

  bool anyGrabEnabled(WidgetTester tester) {
    final buttons = tester
        .widgetList<FilledButton>(find.widgetWithText(FilledButton, '抢课'))
        .toList();
    return buttons.any((b) => b.onPressed != null);
  }

  testWidgets('已选课程与同课程其他教学班置灰，不同课程仍可抢', (tester) async {
    selectedMode = 'always';
    await useLargeWindow(tester);
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await waitFor(tester, () => find.text('高等数学').evaluate().isNotEmpty);
    await openCourse(tester, '高等数学');
    await waitFor(tester, () => find.text('高等数学01班').evaluate().isNotEmpty);
    await waitFor(tester, () => allGrabDisabled(tester));
    expect(find.text('高等数学02班'), findsOneWidget);

    await openCourse(tester, '大学英语');
    await waitFor(tester, () => find.text('大学英语01班').evaluate().isNotEmpty);
    await waitFor(tester, () => anyGrabEnabled(tester));
    expect(find.widgetWithText(FilledButton, '抢课'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
  });

  testWidgets('已选读取不完整时抢课按钮保持关闭', (tester) async {
    selectedMode = 'fail';
    await useLargeWindow(tester);
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await waitFor(tester, () => find.text('高等数学').evaluate().isNotEmpty);
    await openCourse(tester, '高等数学');
    await waitFor(tester, () => find.text('高等数学01班').evaluate().isNotEmpty);
    await waitFor(tester, () => allGrabDisabled(tester));
    expect(find.textContaining('没有完整读到'), findsWidgets);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
  });

  testWidgets('确认后强制刷新发现已选时零提交', (tester) async {
    selectedMode = 'afterFirst';
    await useLargeWindow(tester);
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await waitFor(tester, () => find.text('高等数学').evaluate().isNotEmpty);
    await openCourse(tester, '高等数学');
    await waitFor(tester, () => find.text('高等数学01班').evaluate().isNotEmpty);
    await waitFor(tester, () => anyGrabEnabled(tester));
    await tester.tap(find.widgetWithText(FilledButton, '抢课').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '开始抢课'));
    await tester.pump();
    await waitFor(
      tester,
      () => find.textContaining('已经选上了').evaluate().isNotEmpty,
    );
    expect(selectedCalls, greaterThanOrEqualTo(2));
    expect(selectCalls, 0);
    await waitFor(tester, () => allGrabDisabled(tester));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
  });

  testWidgets('非法操作作为学校拒绝停止且不重试', (tester) async {
    selectedMode = 'empty';
    selectMode = 'reject';
    await useLargeWindow(tester);
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await waitFor(tester, () => find.text('高等数学').evaluate().isNotEmpty);
    await openCourse(tester, '高等数学');
    await waitFor(tester, () => find.text('高等数学01班').evaluate().isNotEmpty);
    await waitFor(tester, () => anyGrabEnabled(tester));
    await tester.tap(find.widgetWithText(FilledButton, '抢课').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '开始抢课'));
    await tester.pump();
    await waitFor(
      tester,
      () => find.textContaining('学校拒绝了本次选课').evaluate().isNotEmpty,
    );
    await waitFor(tester, () => anyGrabEnabled(tester));
    await waitFor(tester, () => find.textContaining('正在刷新').evaluate().isEmpty);
    expect(selectCalls, 1);
    expect(find.textContaining('结果不确定'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
  });

  testWidgets('子教学班未选作为学校拒绝显示并刷新，不再误报结果不确定', (tester) async {
    selectedMode = 'empty';
    selectMode = 'childClass';
    await useLargeWindow(tester);
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await waitFor(tester, () => find.text('高等数学').evaluate().isNotEmpty);
    await openCourse(tester, '高等数学');
    await waitFor(tester, () => find.text('高等数学01班').evaluate().isNotEmpty);
    await waitFor(tester, () => anyGrabEnabled(tester));
    final sectionsBefore = sectionCalls;
    await tester.tap(find.widgetWithText(FilledButton, '抢课').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '开始抢课'));
    await tester.pump();
    await waitFor(
      tester,
      () => find.textContaining('学校拒绝了本次选课').evaluate().isNotEmpty,
    );
    expect(find.textContaining('子教学班未选'), findsWidgets);
    expect(find.textContaining('结果不确定'), findsNothing);
    await waitFor(tester, () => anyGrabEnabled(tester));
    await waitFor(tester, () => find.textContaining('正在刷新').evaluate().isEmpty);
    expect(selectCalls, 1);
    expect(sectionCalls, greaterThan(sectionsBefore));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
  });
}
