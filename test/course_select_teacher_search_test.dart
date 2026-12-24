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
  var failCourse = '';
  var sectionsDelay = Duration.zero;
  var activeSections = 0;
  var maxActiveSections = 0;
  var irregularCatalog = false;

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
      final many = [
        for (var i = 1; i <= 8; i++) {'kch_id': 'K10$i', 'kcmc': '并发课程$i'},
      ];
      final List<Map<String, String>> rows;
      if (irregularCatalog) {
        final catalog = [
          for (var i = 1; i <= 120; i++)
            {
              'kch_id': 'T${i.toString().padLeft(3, '0')}',
              'kcmc': i == 60 ? '尾部课程' : '批量课程$i',
            },
        ];
        final fullRange =
            (int.tryParse('${params['jspage'] ?? ''}') ?? 0) >=
            zfCourseListAllPages;
        // 模拟实网：小的 jspage 只返回不足一页的片段，只有完整页码上界才返回全部。
        rows = keyword.isNotEmpty
            ? const []
            : fullRange
            ? catalog
            : catalog.take(7).toList();
      } else {
        rows = switch (keyword) {
          '张明' => [all[0], all[1]],
          '高等数学' => [all[0]],
          '王老师' => <Map<String, String>>[],
          '并发' => many,
          _ => all,
        };
      }
      req.response.write(
        jsonEncode({
          'ok': true,
          'data': {'tmpList': rows},
        }),
      );
    } else if (path == '/api/campus-open/course-select/sections') {
      sectionsCalls++;
      activeSections++;
      if (activeSections > maxActiveSections) {
        maxActiveSections = activeSections;
      }
      final courseId = '${params['kch_id'] ?? ''}';
      try {
        if (sectionsDelay > Duration.zero) {
          await Future<void>.delayed(sectionsDelay);
        }
        if (courseId == failCourse) {
          req.response.statusCode = 500;
          req.response.write(jsonEncode({'detail': 'sections unavailable'}));
        } else {
          final rows = switch (courseId) {
            'T060' => [
              {'jxb_id': 'JXB-T060', 'jxbmc': '尾部课程01班', 'jsxm': '尾部教师'},
            ],
            'K001' => [
              {'jxb_id': 'JXB1', 'jxbmc': '高等数学01班', 'jsxm': '张明'},
              {'jxb_id': 'JXB2', 'jxbmc': '高等数学02班', 'jsxm': '李华'},
            ],
            'K002' => [
              {'jxb_id': 'JXB3', 'jxbmc': '大学英语01班', 'jsxm': '李华'},
            ],
            'K003' => [
              {'jxb_id': 'JXB4', 'jxbmc': '大学语文01班', 'jsxm': '王老师'},
            ],
            _ => [
              {
                'jxb_id': 'JXB-$courseId',
                'jxbmc': '$courseId班',
                'jsxm': '测试教师',
              },
            ],
          };
          req.response.write(
            jsonEncode({
              'ok': true,
              'data': {'tmpList': rows},
            }),
          );
        }
      } finally {
        activeSections--;
      }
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
    failCourse = '';
    sectionsDelay = Duration.zero;
    activeSections = 0;
    maxActiveSections = 0;
    irregularCatalog = false;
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

  Future<void> loadFirstPage(WidgetTester tester) async {
    await waitFor(tester, () => find.text('高等数学').evaluate().isNotEmpty);
    await waitFor(tester, () => searchEnabled(tester));
  }

  testWidgets('教师关键词只保留该教师的课程和教学班并锁定', (tester) async {
    await useLargeWindow(tester);
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await loadFirstPage(tester);
    expect(sectionsCalls, 0, reason: '普通列表收起时不读取教学班');
    await search(tester, '张明');
    await waitFor(
      tester,
      () => find.textContaining('已锁定教师：张明').evaluate().isNotEmpty,
    );
    expect(find.text('大学英语'), findsNothing);
    expect(sectionsCalls, 2, reason: '教师关键词只读取候选课程以匹配教师');
    await openCourse(tester, '高等数学');
    await waitFor(
      tester,
      () =>
          find.text('教师：张明').evaluate().isNotEmpty &&
          sectionsCalls == 3 &&
          activeSections == 0,
    );
    expect(find.text('高等数学01班'), findsOneWidget);
    expect(find.text('高等数学02班'), findsNothing);
    expect(find.text('全部'), findsNothing);
    expect(sectionsCalls, 3, reason: '展开时强制刷新一次最新教学班');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
  });

  testWidgets('普通搜索不预读教学班，展开读取后可切换教师', (tester) async {
    await useLargeWindow(tester);
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await loadFirstPage(tester);
    expect(sectionsCalls, 0);
    await search(tester, '高等数学');
    expect(lastKeyword, '高等数学');
    expect(sectionsCalls, 0, reason: '普通搜索不预取收起卡片');
    expect(find.text('高等数学01班'), findsNothing);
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

  testWidgets('收起只保留课程信息，展开后才读取教学班并显示详情', (tester) async {
    await useLargeWindow(tester);
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await loadFirstPage(tester);
    expect(sectionsCalls, 0);
    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.textContaining('时间：'), findsNothing);
    expect(find.textContaining('学分：'), findsNothing);
    expect(find.text('高等数学01班'), findsNothing);
    expect(find.text('教学班'), findsNothing);
    await openCourse(tester, '高等数学');
    await waitFor(tester, () => find.text('高等数学01班').evaluate().isNotEmpty);
    await waitFor(tester, () => find.text('全部').evaluate().isNotEmpty);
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
    await loadFirstPage(tester);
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
    expect(sectionsCalls, 3, reason: '兜底扫描逐一读取全部课程的教学班');
    expect(find.text('高等数学'), findsNothing);
    expect(find.text('大学英语'), findsNothing);
    expect(find.text('大学语文'), findsOneWidget);
    await openCourse(tester, '大学语文');
    await waitFor(
      tester,
      () =>
          find.text('大学语文01班').evaluate().isNotEmpty &&
          sectionsCalls == 4 &&
          activeSections == 0,
    );
    expect(sectionsCalls, 4, reason: '展开的课程再刷新一次最新教学班');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
  });

  testWidgets('单门课读取失败只在展开时显示，收起重开可重试', (tester) async {
    await useLargeWindow(tester);
    failCourse = 'K002';
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await loadFirstPage(tester);
    expect(find.text('教学班读取失败，点开重试'), findsNothing);
    await openCourse(tester, '高等数学');
    await waitFor(tester, () => find.text('高等数学01班').evaluate().isNotEmpty);
    await waitFor(tester, () => activeSections == 0);
    expect(sectionsCalls, 1);
    await openCourse(tester, '大学英语');
    await waitFor(
      tester,
      () =>
          sectionsCalls == 2 &&
          activeSections == 0 &&
          find.textContaining('sections unavailable').evaluate().isNotEmpty,
    );
    expect(sectionsCalls, 2);
    expect(find.textContaining('sections unavailable'), findsOneWidget);
    failCourse = '';
    await openCourse(tester, '大学英语');
    await openCourse(tester, '大学英语');
    await waitFor(
      tester,
      () =>
          find.text('教师：李华').evaluate().isNotEmpty &&
          sectionsCalls == 3 &&
          activeSections == 0,
    );
    expect(find.text('大学英语01班'), findsOneWidget);
    expect(find.textContaining('sections unavailable'), findsNothing);
    expect(sectionsCalls, 3);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
  });

  testWidgets('同一教学班刷新在途时重复展开只发一次请求', (tester) async {
    await useLargeWindow(tester);
    sectionsDelay = const Duration(milliseconds: 30);
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await loadFirstPage(tester);
    expect(sectionsCalls, 0);
    sectionsCalls = 0;
    maxActiveSections = 0;
    await openCourse(tester, '高等数学');
    await waitFor(tester, () => sectionsCalls == 1);
    await openCourse(tester, '高等数学');
    await openCourse(tester, '高等数学');
    await waitFor(tester, () => find.text('高等数学01班').evaluate().isNotEmpty);
    await waitFor(tester, () => activeSections == 0);
    expect(sectionsCalls, 1, reason: '在途刷新必须去重');
    expect(maxActiveSections, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
  });

  testWidgets('不规则短页下仍取全目录，教师兜底能命中首个短块之后的课程', (tester) async {
    irregularCatalog = true;
    await useLargeWindow(tester);
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await waitFor(
      tester,
      () => find.text('批量课程1').evaluate().isNotEmpty && searchEnabled(tester),
    );
    await search(tester, '尾部教师');
    expect(sectionsCalls, 0);
    await waitFor(
      tester,
      () => find.text('在当前轮次全部课程中查找该教师').evaluate().isNotEmpty,
    );
    await tester.tap(find.text('在当前轮次全部课程中查找该教师'));
    await tester.pump();
    await waitFor(
      tester,
      () =>
          find.textContaining('已锁定教师：尾部教师').evaluate().isNotEmpty &&
          find.text('尾部课程').evaluate().isNotEmpty,
    );
    expect(sectionsCalls, 120, reason: '一次取全后扫描到完整目录末尾，不再把不足一页当作结束');
    expect(find.text('批量课程1'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
  });
}
