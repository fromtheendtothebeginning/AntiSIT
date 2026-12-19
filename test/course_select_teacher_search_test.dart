import 'dart:convert';
import 'dart:io';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_course_select/course_select_page.dart';
import 'package:plugin_course_select/course_select_text.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 教师关键词搜索、教学班教师锁定与零结果兜底扫描的页面回归。
void main() {
  late HttpServer server;
  var lastKeyword = '';
  var sectionsCalls = 0;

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
      final keyword = '${params['filter_list[0]'] ?? ''}';
      lastKeyword = keyword;
      final all = [
        {'kch_id': 'K001', 'kcmc': '高等数学', 'sksj': '周一第1-2节', 'xf': '4.0'},
        {'kch_id': 'K002', 'kcmc': '大学英语'},
        {'kch_id': 'K003', 'kcmc': '大学语文'},
      ];
      final rows = switch (keyword) {
        '张明' => [all[0], all[1]],
        '高等数学' => [all[0]],
        '王老师' => <Map<String, String>>[],
        _ => all,
      };
      req.response.write(
        jsonEncode({
          'ok': true,
          'data': {'tmpList': rows},
        }),
      );
    } else if (path == '/api/campus-open/course-select/sections') {
      sectionsCalls++;
      final courseId = '${params['kch_id'] ?? ''}';
      final rows = switch (courseId) {
        'K001' => [
          {'jxb_id': 'JXB1', 'jxbmc': '高等数学01班', 'jsxm': '张明'},
          {'jxb_id': 'JXB2', 'jxbmc': '高等数学02班', 'jsxm': '李华'},
        ],
        'K002' => [
          {'jxb_id': 'JXB3', 'jxbmc': '大学英语01班', 'jsxm': '李华'},
        ],
        _ => [
          {'jxb_id': 'JXB4', 'jxbmc': '大学语文01班', 'jsxm': '王老师'},
        ],
      };
      req.response.write(
        jsonEncode({
          'ok': true,
          'data': {'tmpList': rows},
        }),
      );
    } else if (path == '/api/campus-open/course-select/selected') {
      req.response.write(
        jsonEncode({
          'ok': true,
          'data': {'tmpList': []},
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
      ..creds = (CampusCreds()
        ..studentId = '25110001'
        ..password = 'unified-pw');
    lastKeyword = '';
    sectionsCalls = 0;
    AppState.I.serverUrl = 'http://127.0.0.1:${server.port}';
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

  Future<void> useLargeWindow(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 1900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
  }

  bool searchEnabled(WidgetTester tester) {
    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '搜索'),
    );
    return button.onPressed != null;
  }

  Future<void> search(WidgetTester tester, String keyword) async {
    await tester.enterText(find.byType(TextField), keyword);
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '搜索'));
    await tester.pump();
    await waitFor(
      tester,
      () => lastKeyword == keyword && searchEnabled(tester),
    );
  }

  Future<void> openCourse(WidgetTester tester, String name) async {
    final finder = find.text(name).last;
    await tester.ensureVisible(finder);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(finder);
    await tester.pump();
  }

  testWidgets('教师关键词只保留该教师的课程和教学班并锁定', (tester) async {
    await useLargeWindow(tester);
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await waitFor(tester, () => find.text('高等数学').evaluate().isNotEmpty);
    await waitFor(tester, () => searchEnabled(tester));
    await search(tester, '张明');
    await waitFor(
      tester,
      () => find.textContaining('已锁定教师：张明').evaluate().isNotEmpty,
    );
    expect(find.text('大学英语'), findsNothing);
    expect(sectionsCalls, 2);
    await openCourse(tester, '高等数学');
    await waitFor(tester, () => find.text('高等数学01班').evaluate().isNotEmpty);
    expect(find.text('高等数学02班'), findsNothing);
    expect(find.text('全部'), findsNothing);
    expect(sectionsCalls, 2);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
  });

  testWidgets('普通课程搜索不预加载教学班，展开后可按教学班教师切换', (tester) async {
    await useLargeWindow(tester);
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await waitFor(tester, () => find.text('高等数学').evaluate().isNotEmpty);
    await waitFor(tester, () => searchEnabled(tester));
    await search(tester, '高等数学');
    expect(lastKeyword, '高等数学');
    expect(sectionsCalls, 0);
    await openCourse(tester, '高等数学');
    await waitFor(tester, () => find.text('高等数学01班').evaluate().isNotEmpty);
    expect(sectionsCalls, 1);
    expect(find.widgetWithText(ChoiceChip, '全部'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, '李华'));
    await tester.pumpAndSettle();
    expect(find.text('高等数学01班'), findsNothing);
    expect(find.text('高等数学02班'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, '全部'));
    await tester.pumpAndSettle();
    expect(find.text('高等数学01班'), findsOneWidget);
    expect(find.text('高等数学02班'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
  });

  testWidgets('课程卡片收起时隐藏教师选择与时间地点学分，展开后才显示', (tester) async {
    await useLargeWindow(tester);
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await waitFor(tester, () => find.text('高等数学').evaluate().isNotEmpty);
    await waitFor(tester, () => searchEnabled(tester));
    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.textContaining('时间：'), findsNothing);
    expect(find.textContaining('学分：'), findsNothing);
    await openCourse(tester, '高等数学');
    await waitFor(tester, () => find.text('高等数学01班').evaluate().isNotEmpty);
    expect(find.widgetWithText(ChoiceChip, '全部'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, '张明'), findsOneWidget);
    expect(find.textContaining('时间：'), findsOneWidget);
    expect(find.textContaining('学分：'), findsOneWidget);
    await openCourse(tester, '高等数学');
    await tester.pumpAndSettle();
    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.textContaining('时间：'), findsNothing);
    expect(find.textContaining('学分：'), findsNothing);
    expect(find.text('高等数学01班'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
  });

  testWidgets('教务搜索零结果时可点击兜底，在全部课程里找到教师', (tester) async {
    await useLargeWindow(tester);
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await waitFor(tester, () => find.text('高等数学').evaluate().isNotEmpty);
    await waitFor(tester, () => searchEnabled(tester));
    await search(tester, '王老师');
    expect(sectionsCalls, 0);
    await waitFor(
      tester,
      () => find.text('在当前轮次全部课程中查找该教师').evaluate().isNotEmpty,
    );
    await tester.tap(find.text('在当前轮次全部课程中查找该教师'));
    await tester.pump();
    await waitFor(
      tester,
      () => find.textContaining('已锁定教师：王老师').evaluate().isNotEmpty,
    );
    expect(sectionsCalls, 3);
    expect(find.text('高等数学'), findsNothing);
    expect(find.text('大学英语'), findsNothing);
    expect(find.text('大学语文'), findsOneWidget);
    await openCourse(tester, '大学语文');
    await waitFor(tester, () => find.text('大学语文01班').evaluate().isNotEmpty);
    expect(find.text('大学语文01班'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
  });
}
