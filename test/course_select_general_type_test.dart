import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_course_select/course_select_page.dart';
import 'package:plugin_course_select/course_select_text.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 通识类型目录、类型关键词搜索、结构化筛选与既有教师搜索的页面回归。
void main() {
  late HttpServer server;
  var offersCalls = 0;
  var sectionsCalls = 0;
  var successSecondPages = 0;
  var lastKeyword = '';
  var failSecondPage = false;
  var manyCourses = false;
  Completer<void>? secondPageGate;
  Completer<void>? secondPageArrived;

  List<Map<String, Object?>> generalRows() => [
    for (var i = 1; i <= (manyCourses ? 250 : 52); i++)
      {
        'kch_id': 'K${i.toString().padLeft(3, '0')}',
        'kcmc': manyCourses
            ? '批量课程${i.toString().padLeft(3, '0')}'
            : '通识课程${i.toString().padLeft(2, '0')}',
        'kklxdm': '10',
        'kzmc': manyCourses
            ? (i == 1
                  ? '通识课,企业文化与职业素养'
                  : i == 201
                  ? '通识课,未扫描到的类型'
                  : '通识课,常见通识类型')
            : i == 1 || i == 2
            ? (i == 1 ? '通识课,企业文化与职业素养' : '通识课,历史文化与公民素养、企业文化与职业素养')
            : i == 3
            ? '通识课,人文精神与明德修养'
            : i >= 51
            ? '通识课,数智时代与信息技术'
            : '通识课,科学探索与创新思维',
        'sksj': '周一1-2节',
        'jxdd': '一教A101',
        'jxbrl': '60',
        'yxzrs': '20',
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
              '<a href="#" onclick="queryCourse(this, \'10\', \'KZGEN\', \'2025\', \'ZY1\', \'XHGEN\')">通识选修课</a>'
              '<a href="#" onclick="queryCourse(this, \'01\', \'KZMAIN\', \'2025\', \'ZY1\', \'XHMAIN\')">主修课程</a>',
          'status': 200,
        }),
      );
    } else if (path == '/api/campus-open/course-select/scopes/display') {
      final code = '${params['kklxdm'] ?? ''}';
      req.response.write(
        jsonEncode({
          'ok': true,
          'html': '<input type="hidden" name="kklxdm" value="$code">',
          'status': 200,
        }),
      );
    } else if (path == '/api/campus-open/course-select/offers') {
      offersCalls++;
      final keyword = '${params['filter_list[0]'] ?? ''}';
      final general = '${params['kklxdm'] ?? ''}' == '10';
      final start = int.tryParse('${params['kspage'] ?? '1'}') ?? 1;
      lastKeyword = keyword;
      if (keyword.isNotEmpty) {
        final rows = keyword == '文化' && general
            ? [
                {
                  'kch_id': 'K004',
                  'kcmc': '通识课程04',
                  'kklxdm': '10',
                  'kzmc': '通识课,实践服务与社会责任',
                  'sksj': '周二1-2节',
                  'jxdd': '二教B202',
                },
              ]
            : <Map<String, Object?>>[];
        req.response.write(
          jsonEncode({
            'ok': true,
            'data': {'tmpList': rows},
          }),
        );
      } else if (!general) {
        req.response.write(
          jsonEncode({
            'ok': true,
            'data': {
              'tmpList': [
                {'kch_id': 'M001', 'kcmc': '普通课程A', 'sksj': '周三1-2节'},
                {'kch_id': 'M002', 'kcmc': '普通课程B', 'sksj': '周四3-4节'},
              ],
            },
          }),
        );
      } else {
        final allRows = generalRows();
        final fullRange =
            (int.tryParse('${params['jspage'] ?? ''}') ?? 0) >=
            zfCourseListAllPages;
        final List<Map<String, Object?>> tabRows;
        if (fullRange) {
          final gate = secondPageGate;
          final oldGated = gate != null;
          if (gate != null) {
            final arrived = secondPageArrived;
            if (arrived != null && !arrived.isCompleted) arrived.complete();
            await gate.future;
          }
          if (oldGated || failSecondPage) {
            req.response.statusCode = 500;
            req.response.write(
              jsonEncode({'detail': 'type catalog unavailable'}),
            );
            await req.response.close();
            return;
          }
          successSecondPages++;
          tabRows = allRows;
        } else {
          final from = (start - 1).clamp(0, allRows.length);
          final to = (from + 50).clamp(0, allRows.length);
          tabRows = allRows.sublist(from, to);
        }
        req.response.write(
          jsonEncode({
            'ok': true,
            'data': {'tmpList': tabRows},
          }),
        );
      }
    } else if (path == '/api/campus-open/course-select/sections') {
      sectionsCalls++;
      final courseId = '${params['kch_id'] ?? ''}';
      final rows = courseId == 'K004'
          ? [
              {
                'jxb_id': 'JX004A',
                'jxbmc': '实践班A',
                'jsxx': '1/文化导师/讲师',
                'sksj': '周二1-2节',
                'jxdd': '二教B202',
              },
              {
                'jxb_id': 'JX004B',
                'jxbmc': '实践班B',
                'jsxx': '2/李华/讲师',
                'sksj': '周二3-4节',
                'jxdd': '二教B203',
              },
            ]
          : courseId == 'K001'
          ? [
              {
                'jxb_id': 'JX001A',
                'jxbmc': '企业文化01班',
                'jsxx': '3/王老师/讲师',
                'sksj': '周一1-2节',
                'jxdd': '一教A101',
              },
              {
                'jxb_id': 'JX001B',
                'jxbmc': '企业文化02班',
                'jsxx': '4/李老师/讲师',
                'sksj': '周一3-4节',
                'jxdd': '一教A102',
              },
            ]
          : [
              {
                'jxb_id': 'JX-$courseId',
                'jxbmc': '教学班$courseId',
                'jsxx': '9/测试老师/讲师',
                'sksj': '周五5-6节',
                'jxdd': '一教A101',
              },
            ];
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
          'data': {
            'tmpList': [
              {
                'do_jxb_id': 'TOKEN-K003',
                'jxb_id': 'JX003',
                'kch_id': 'K003',
                'kcmc': '通识课程03',
                'kzmc': '通识课,人文精神与明德修养',
                'jxbmc': '',
                'jsxx': '8/已选老师/讲师',
                'sksj': '周五5-6节',
                'jxdd': '一教A101',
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
    server.listen((req) {
      unawaited(handle(req).catchError((Object _) {}));
    });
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
        ..password = 'unified-pw')
      ..serverUrl = 'http://127.0.0.1:${server.port}';
    offersCalls = 0;
    sectionsCalls = 0;
    successSecondPages = 0;
    lastKeyword = '';
    failSecondPage = false;
    manyCourses = false;
    secondPageGate = null;
    secondPageArrived = null;
  });

  tearDown(() async {
    final gate = secondPageGate;
    if (gate != null && !gate.isCompleted) gate.complete();
    CourseSelectCache.I.clear();
  });

  tearDownAll(() async {
    await server.close(force: true);
  });

  bool searchReady(WidgetTester tester) {
    final button = find.widgetWithText(FilledButton, '搜索');
    return button.evaluate().isNotEmpty &&
        tester.widget<FilledButton>(button).onPressed != null;
  }

  Future<void> waitFor(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 400 && !done(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(
      done(),
      isTrue,
      reason:
          '等待超时 offers=$offersCalls sections=$sectionsCalls second=$successSecondPages keyword=$lastKeyword',
    );
  }

  Future<void> useLargeWindow(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 1900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
  }

  Future<void> loadGeneral(
    WidgetTester tester, {
    bool requireSecond = true,
    String firstCourse = '通识课程01',
  }) async {
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await waitFor(
      tester,
      () =>
          searchReady(tester) &&
          find.text(firstCourse).evaluate().isNotEmpty &&
          find
              .byKey(const ValueKey('general-type-filter'))
              .evaluate()
              .isNotEmpty &&
          (!requireSecond || successSecondPages >= 1),
    );
  }

  Future<void> search(WidgetTester tester, String keyword) async {
    await tester.enterText(find.byType(TextField), keyword);
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '搜索'));
    await tester.pump();
  }

  Future<void> chooseType(WidgetTester tester, String label) async {
    await tester.tap(find.byKey(const ValueKey('general-type-filter')));
    await tester.pumpAndSettle();
    expect(find.text('筛选通识类型'), findsOneWidget);
    await tester.tap(find.widgetWithText(ListTile, label).last);
    await tester.pumpAndSettle();
  }

  Future<void> finishPage(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
  }

  testWidgets('通识目录一次取全建立类型选项，精确类型筛选可叠加只看未选且清除恢复', (tester) async {
    await useLargeWindow(tester);
    await loadGeneral(tester);
    await waitFor(tester, () => find.text('已选').evaluate().isNotEmpty);
    expect(find.text('通识类型：全部'), findsOneWidget);
    expect(sectionsCalls, 0, reason: '建立通识目录和按类型筛选不读取教学班');

    await chooseType(tester, '数智时代与信息技术');
    expect(find.text('通识类型：数智时代与信息技术'), findsOneWidget);
    expect(find.text('通识课程51'), findsOneWidget, reason: '完整目录中的后续课程仅靠类型筛选也应展示');
    expect(find.text('通识课程52'), findsOneWidget);
    expect(find.text('通识课程01'), findsNothing);

    await chooseType(tester, '企业文化与职业素养');
    expect(find.text('通识课程01'), findsOneWidget);
    expect(find.text('通识课程02'), findsOneWidget, reason: '多类型课程任一具体类型命中即展示');
    expect(find.text('通识课程03'), findsNothing);

    await chooseType(tester, '人文精神与明德修养');
    expect(find.text('通识课程03'), findsOneWidget);
    expect(find.text('已选'), findsOneWidget);
    final onlyUnselected = find.widgetWithText(FilterChip, '只看未选');
    await tester.tap(onlyUnselected);
    await tester.pump();
    expect(find.text('通识课程03'), findsNothing);
    expect(find.text('已选'), findsNothing);
    expect(find.text('当前结果均已选'), findsOneWidget);
    await tester.tap(onlyUnselected);
    await tester.pump();
    expect(find.text('通识课程03'), findsOneWidget);
    expect(find.text('已选'), findsOneWidget);

    await chooseType(tester, '全部类型');
    expect(find.text('通识类型：全部'), findsOneWidget);
    expect(find.text('通识课程01'), findsOneWidget);
    expect(find.text('加载更多'), findsNothing);
    expect(find.textContaining('可加载更多'), findsNothing);
    for (var i = 0; i < 10 && find.text('通识课程52').evaluate().isEmpty; i++) {
      await tester.drag(find.byType(ListView).first, const Offset(0, -700));
      await tester.pump();
    }
    expect(find.text('通识课程52'), findsOneWidget, reason: '清除类型筛选后仍是完整列表');
    expect(find.text('通识课程51'), findsOneWidget);
    expect(sectionsCalls, 0);
    await finishPage(tester);
  });

  testWidgets('通识轮次按类型关键字搜索并与通用词、类型筛选组合，清除不丢筛选', (tester) async {
    await useLargeWindow(tester);
    await loadGeneral(tester);
    await search(tester, '职业素养');
    await waitFor(
      tester,
      () =>
          lastKeyword == '职业素养' &&
          searchReady(tester) &&
          find.text('通识课程01').evaluate().isNotEmpty,
    );
    expect(find.text('通识课程02'), findsOneWidget);
    expect(find.text('通识课程03'), findsNothing);
    expect(find.textContaining('已锁定教师'), findsNothing);
    expect(sectionsCalls, 0, reason: '类别命中无需读取教学班');

    await search(tester, '通识课');
    await waitFor(
      tester,
      () =>
          lastKeyword == '通识课' &&
          searchReady(tester) &&
          find.text('通识课程01').evaluate().isNotEmpty,
    );
    await chooseType(tester, '数智时代与信息技术');
    expect(find.text('通识课程51'), findsOneWidget);
    expect(find.text('通识课程52'), findsOneWidget);
    expect(find.text('通识课程01'), findsNothing);

    await search(tester, '职业素养');
    await waitFor(
      tester,
      () => searchReady(tester) && find.text('没有匹配的课程').evaluate().isNotEmpty,
    );
    expect(find.text('通识类型：数智时代与信息技术'), findsOneWidget);
    await chooseType(tester, '全部类型');
    expect(find.text('通识课程01'), findsOneWidget);
    expect(find.text('通识课程02'), findsOneWidget);
    expect(find.text('没有匹配的课程'), findsNothing);
    expect(sectionsCalls, 0);
    await finishPage(tester);
  });

  testWidgets('同一搜索同时命中教师与类型时，教师锁只作用于教师命中的课程', (tester) async {
    await useLargeWindow(tester);
    await loadGeneral(tester);
    await search(tester, '文化');
    await waitFor(
      tester,
      () =>
          lastKeyword == '文化' &&
          searchReady(tester) &&
          find.textContaining('已锁定教师：文化导师').evaluate().isNotEmpty,
    );
    expect(find.text('通识课程04'), findsOneWidget);
    expect(find.text('通识课程01'), findsOneWidget, reason: '课程名/类型命中也应保留');
    expect(find.text('通识课程02'), findsOneWidget);
    await tester.tap(find.text('通识课程04'));
    await tester.pump();
    await waitFor(tester, () => find.text('教师：文化导师').evaluate().isNotEmpty);
    await waitFor(tester, () => sectionsCalls >= 2);
    expect(find.textContaining('李华'), findsNothing, reason: '教师命中的课程只保留命中教师');
    expect(sectionsCalls, 2, reason: '预加载教师候选后，展开只刷新该课程');

    final typeOnly = find.text('通识课程01');
    await tester.ensureVisible(typeOnly);
    await tester.tap(typeOnly);
    await tester.pump();
    await waitFor(
      tester,
      () =>
          sectionsCalls == 3 &&
          find.text('王老师').evaluate().isNotEmpty &&
          find.text('李老师').evaluate().isNotEmpty,
    );
    expect(find.textContaining('李华'), findsNothing);
    expect(find.text('企业文化与职业素养'), findsOneWidget);
    await finishPage(tester);
  });

  testWidgets('通识列表与类型目录一次取全，超过旧 200 门上限仍可筛选', (tester) async {
    manyCourses = true;
    await useLargeWindow(tester);
    await loadGeneral(tester, firstCourse: '批量课程001');
    await waitFor(
      tester,
      () =>
          offersCalls >= 1 &&
          successSecondPages >= 1 &&
          searchReady(tester) &&
          find.textContaining('正在读取通识类型').evaluate().isEmpty &&
          find.textContaining('通识类型目录未完整读取').evaluate().isEmpty,
    );
    expect(find.text('批量课程001'), findsOneWidget);
    expect(find.textContaining('已读取前 200 门通识课程'), findsNothing);
    expect(find.text('加载更多'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('general-type-filter')));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ListTile, '常见通识类型'), findsOneWidget);
    expect(find.widgetWithText(ListTile, '未扫描到的类型'), findsOneWidget);
    await tester.tap(find.widgetWithText(ListTile, '未扫描到的类型').last);
    await tester.pumpAndSettle();
    expect(find.text('批量课程201'), findsOneWidget, reason: '旧上限之后的课程类型也能筛出');
    expect(find.text('批量课程001'), findsNothing);
    expect(find.textContaining('已读取前 200 门通识课程'), findsNothing);
    await finishPage(tester);
  });

  testWidgets('类型目录读取失败时提示不误报无匹配，重试后重算当前搜索', (tester) async {
    failSecondPage = true;
    await useLargeWindow(tester);
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await waitFor(
      tester,
      () =>
          offersCalls >= 1 &&
          searchReady(tester) &&
          find.textContaining('通识类型目录未完整读取').evaluate().isNotEmpty &&
          find.byIcon(Icons.cloud_off_outlined).evaluate().isNotEmpty,
    );
    expect(find.text('通识课程01'), findsNothing, reason: '完整目录读取失败不能发布半截结果');
    expect(find.text('没有匹配的课程'), findsNothing);
    await search(tester, '数智时代');
    await waitFor(
      tester,
      () =>
          lastKeyword == '数智时代' &&
          searchReady(tester) &&
          find.textContaining('通识类型目录未完整读取').evaluate().isNotEmpty,
    );
    expect(find.text('没有匹配的课程'), findsNothing);
    failSecondPage = false;
    await tester.tap(find.text('重新读取'));
    await tester.pump();
    await waitFor(
      tester,
      () =>
          successSecondPages >= 1 &&
          searchReady(tester) &&
          find.text('通识课程51').evaluate().isNotEmpty,
    );
    expect(find.text('通识课程52'), findsOneWidget);
    expect(find.textContaining('通识类型目录未完整读取'), findsNothing);
    expect(find.byIcon(Icons.cloud_off_outlined), findsNothing);
    expect(find.text('没有匹配的课程'), findsNothing);
    await finishPage(tester);
  });

  testWidgets('切换轮次清理类型控件与旧目录，过期失败响应不能污染新目录', (tester) async {
    final oldGate = Completer<void>();
    final oldArrived = Completer<void>();
    secondPageGate = oldGate;
    secondPageArrived = oldArrived;
    await useLargeWindow(tester);
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await waitFor(
      tester,
      () =>
          oldArrived.isCompleted && find.text('通识类型：全部').evaluate().isNotEmpty,
    );
    await tester.tap(find.text('主修课程'));
    await tester.pump();
    await waitFor(
      tester,
      () =>
          lastKeyword.isEmpty &&
          find.text('普通课程A').evaluate().isNotEmpty &&
          searchReady(tester),
    );
    expect(find.byKey(const ValueKey('general-type-filter')), findsNothing);
    expect(find.text('正在读取通识类型…'), findsNothing);

    secondPageGate = null;
    secondPageArrived = null;
    successSecondPages = 0;
    await tester.tap(find.text('通识选修课'));
    await tester.pump();
    await waitFor(
      tester,
      () =>
          successSecondPages >= 1 &&
          find.text('通识课程01').evaluate().isNotEmpty &&
          find
              .byKey(const ValueKey('general-type-filter'))
              .evaluate()
              .isNotEmpty &&
          find.text('正在读取通识类型…').evaluate().isEmpty,
    );
    oldGate.complete();
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('通识类型目录未完整读取'), findsNothing);
    await chooseType(tester, '数智时代与信息技术');
    expect(find.text('通识课程51'), findsOneWidget);
    expect(find.text('通识课程52'), findsOneWidget);
    await finishPage(tester);
  });
}
