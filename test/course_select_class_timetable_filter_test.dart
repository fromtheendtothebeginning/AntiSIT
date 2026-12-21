import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_course_select/course_select_page.dart';
import 'package:plugin_course_select/course_select_text.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late HttpServer server;
  var offersCalls = 0;
  var classCalls = 0;
  var manyCourses = false;
  var classFailuresRemaining = 0;
  var unexpectedWrites = 0;
  Completer<void>? classGate;
  var classBhRequests = <String>[];
  var bh2RecommendedCode = 'C003';

  List<Map<String, Object?>> offerRows() => manyCourses
      ? [
          for (var i = 1; i <= 51; i++)
            {
              'kch_id': 'K${i.toString().padLeft(3, '0')}',
              'kch': 'CC${i.toString().padLeft(3, '0')}',
              'kcmc': '分页课程${i.toString().padLeft(3, '0')}',
              'sksj': '周一1-2节',
              'jxbrl': '60',
              'yxzrs': '20',
            },
        ]
      : [
          {
            'kch_id': 'K001',
            'kch': 'C001',
            'kcmc': '推荐课程甲',
            'sksj': '周一1-2节',
            'jxbrl': '60',
            'yxzrs': '20',
          },
          {
            'kch_id': 'K002',
            'kch': 'C002',
            'kcmc': '推荐课程乙',
            'sksj': '周二3-4节',
            'jxbrl': '60',
            'yxzrs': '25',
          },
          {
            'kch_id': 'K003',
            'kch': 'C003',
            'kcmc': '普通课程丙',
            'sksj': '周三5-6节',
            'jxbrl': '60',
            'yxzrs': '10',
          },
        ];

  Map<String, Object> classRow(String code, String name) => {
    'kch': code,
    'kcmc': name,
    'xm': '测试老师',
    'xqj': '1',
    'xqjmc': '星期一',
    'jcs': '1-2节',
    'zcd': '1-16周',
    'cdmc': '一教A101',
    'jxb_id': 'JX-$code',
    'jxbmc': '001',
    'kclbmc': '必修',
  };

  Future<void> handle(HttpRequest req) async {
    final path = req.uri.path;
    final raw = await utf8.decoder.bind(req).join();
    final decoded = raw.isEmpty
        ? const <String, dynamic>{}
        : jsonDecode(raw) as Map<String, dynamic>;
    final params =
        (decoded['params'] ?? const <String, dynamic>{})
            as Map<String, dynamic>;
    req.response.headers.contentType = ContentType.json;
    if (path == '/api/campus-open/course-select/scopes/index') {
      req.response.write(
        jsonEncode({
          'ok': true,
          'html':
              '<input type="hidden" name="xkxnm" value="2026">'
              '<input type="hidden" name="xkxqm" value="12">'
              '<a href="#" onclick="queryCourse(this, \'1\', \'KZ1\', \'2025\', \'ZY1\', \'XH1\')">主修课程</a>'
              '<a href="#" onclick="queryCourse(this, \'15\', \'KZ2\', \'2025\', \'ZY1\', \'XH2\')">非计划课程</a>',
          'status': 200,
        }),
      );
    } else if (path == '/api/campus-open/course-select/scopes/display') {
      final code = '${params['kklxdm'] ?? ''}';
      final bh = code == '15' ? 'BH2' : 'BH1';
      req.response.write(
        jsonEncode({
          'ok': true,
          'html':
              '<input type="hidden" name="kklxdm" value="$code">'
              '<input type="hidden" name="bh_id" value="$bh">',
          'status': 200,
        }),
      );
    } else if (path == '/api/campus-open/course-select/offers') {
      offersCalls++;
      final keyword = '${params['filter_list[0]'] ?? ''}';
      var rows = offerRows();
      if (keyword.isNotEmpty) {
        rows = rows.where((r) => '${r['kcmc']}'.contains(keyword)).toList();
      }
      final start = ((int.tryParse('${params['kspage'] ?? '1'}') ?? 1) - 1)
          .clamp(0, 999);
      final end = (start + 50).clamp(0, rows.length);
      final pageRows = start >= rows.length
          ? const <Map<String, Object?>>[]
          : rows.sublist(start, end);
      req.response.write(
        jsonEncode({
          'ok': true,
          'data': {'tmpList': pageRows},
        }),
      );
    } else if (path == '/api/campus-open/course-select/selected') {
      req.response.write(
        jsonEncode({
          'ok': true,
          'data': {
            'tmpList': [
              {
                'do_jxb_id': 'TOKEN-K002',
                'jxb_id': 'JX002',
                'kch_id': 'K002',
                'kcmc': '推荐课程乙',
                'jxbmc': '002',
                'sksj': '周二3-4节',
                'jxdd': '一教A102',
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
      classCalls++;
      final bh = '${params['bh_id'] ?? ''}';
      classBhRequests.add(bh);
      final gate = classGate;
      if (gate != null && classBhRequests.length == 1) await gate.future;
      if (classFailuresRemaining > 0) {
        classFailuresRemaining--;
        req.response.statusCode = 500;
        req.response.write(jsonEncode({'detail': '班级课表暂不可用'}));
      } else {
        final rows = <Map<String, Object>>[];
        if (manyCourses) {
          if (bh == 'BH1') rows.add(classRow('CC051', '分页课程051'));
        } else if (bh == 'BH1') {
          rows.add(classRow('C001', '推荐课程甲'));
          rows.add(classRow('C002', '推荐课程乙'));
        } else if (bh == 'BH2') {
          rows.add(
            bh2RecommendedCode == 'C001'
                ? classRow('C001', '推荐课程甲')
                : classRow('C003', '普通课程丙'),
          );
        }
        req.response.write(
          jsonEncode({
            'ok': true,
            'data': {'kbList': rows},
          }),
        );
      }
    } else {
      if (path.contains('/select-course') || path.contains('/drop-course')) {
        unexpectedWrites++;
      }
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
    classCalls = 0;
    manyCourses = false;
    classFailuresRemaining = 0;
    unexpectedWrites = 0;
    classGate = null;
    classBhRequests = [];
    bh2RecommendedCode = 'C003';
  });

  tearDown(() async {
    final gate = classGate;
    if (gate != null && !gate.isCompleted) gate.complete();
    classGate = null;
    CourseSelectCache.I.clear();
  });

  tearDownAll(() async {
    await server.close(force: true);
  });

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
      reason: '等待超时 offers=$offersCalls class=$classCalls bh=$classBhRequests',
    );
  }

  Future<void> useLargeWindow(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 1900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
  }

  bool searchReady(WidgetTester tester) {
    final button = find.widgetWithText(FilledButton, '搜索');
    return button.evaluate().isNotEmpty &&
        tester.widget<FilledButton>(button).onPressed != null;
  }

  Future<void> finishPage(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 75));
  }

  testWidgets('只看班级课表按需读取、失败可重试并与未选和搜索叠加', (tester) async {
    await useLargeWindow(tester);
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await waitFor(
      tester,
      () => find.text('推荐课程甲').evaluate().isNotEmpty && searchReady(tester),
    );
    expect(classCalls, 0, reason: '未开启筛选不请求班级推荐课表');
    expect(find.text('普通课程丙'), findsOneWidget);

    classGate = Completer<void>();
    classFailuresRemaining = 1;
    final chip = find.byKey(const ValueKey('only-class-timetable-filter'));
    await tester.tap(chip);
    await tester.pump();
    await waitFor(
      tester,
      () => classCalls == 1 && find.text('正在读取班级课表…').evaluate().isNotEmpty,
    );
    expect(find.text('推荐课程甲'), findsNothing);
    expect(find.text('普通课程丙'), findsNothing);

    classGate!.complete();
    classGate = null;
    await waitFor(
      tester,
      () => find.textContaining('班级课表读取失败').evaluate().isNotEmpty,
    );
    expect(classCalls, 1, reason: '失败不自动重试');
    expect(find.text('推荐课程甲'), findsNothing);
    await tester.tap(find.widgetWithText(TextButton, '重试'));
    await tester.pump();
    await waitFor(
      tester,
      () =>
          classCalls == 2 &&
          find.text('推荐课程甲').evaluate().isNotEmpty &&
          find.text('推荐课程乙').evaluate().isNotEmpty,
    );
    expect(find.text('普通课程丙'), findsNothing);

    final onlyUnselected = find.widgetWithText(FilterChip, '只看未选');
    await tester.tap(onlyUnselected);
    await tester.pump();
    expect(find.text('推荐课程甲'), findsOneWidget);
    expect(find.text('推荐课程乙'), findsNothing, reason: '与只看未选叠加');
    expect(find.text('普通课程丙'), findsNothing);

    final offersBeforeSearch = offersCalls;
    await tester.enterText(find.byType(TextField), '推荐');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '搜索'));
    await tester.pump();
    await waitFor(
      tester,
      () =>
          offersCalls > offersBeforeSearch &&
          searchReady(tester) &&
          find.text('推荐课程甲').evaluate().isNotEmpty,
    );
    expect(find.text('推荐课程乙'), findsNothing);
    expect(find.text('普通课程丙'), findsNothing);
    expect(classCalls, 2, reason: '搜索不重取班级课表');

    await tester.tap(onlyUnselected);
    await tester.pump();
    final clearButton = find.descendant(
      of: find.byType(TextField),
      matching: find.byType(IconButton),
    );
    expect(clearButton, findsOneWidget);
    tester.widget<IconButton>(clearButton).onPressed!.call();
    await tester.pump();
    await waitFor(
      tester,
      () => searchReady(tester) && find.text('推荐课程乙').evaluate().isNotEmpty,
    );
    expect(find.text('普通课程丙'), findsNothing);
    await tester.tap(chip);
    await tester.pump();
    expect(find.text('推荐课程甲'), findsOneWidget);
    expect(find.text('推荐课程乙'), findsOneWidget);
    expect(find.text('普通课程丙'), findsOneWidget, reason: '关闭筛选恢复全部课程');
    await tester.tap(chip);
    await tester.pump();
    expect(find.text('普通课程丙'), findsNothing);
    expect(classCalls, 2, reason: '同一作用域重复开启使用内存结果');
    expect(unexpectedWrites, 0);
    await finishPage(tester);
  });

  testWidgets('班级课表筛选遇到分页时提示可加载更多并在翻页后命中', (tester) async {
    manyCourses = true;
    await useLargeWindow(tester);
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await waitFor(
      tester,
      () => find.text('分页课程001').evaluate().isNotEmpty && searchReady(tester),
    );
    await tester.tap(find.byKey(const ValueKey('only-class-timetable-filter')));
    await tester.pump();
    await waitFor(
      tester,
      () =>
          classCalls == 1 &&
          find.text('当前已加载结果中没有班级课表课程，可加载更多继续查找').evaluate().isNotEmpty,
    );
    expect(find.text('分页课程001'), findsNothing);
    expect(find.text('分页课程051'), findsNothing);
    final more = find.widgetWithText(TextButton, '加载更多');
    await tester.ensureVisible(more);
    await tester.pump();
    final offersBeforeMore = offersCalls;
    await tester.tap(more);
    await tester.pump();
    await waitFor(
      tester,
      () =>
          offersCalls > offersBeforeMore &&
          find.text('分页课程051').evaluate().isNotEmpty,
    );
    expect(find.text('分页课程001'), findsNothing);
    expect(find.text('分页课程050'), findsNothing);
    expect(classCalls, 1, reason: '翻页只重算命中，不重取班级课表');
    await finishPage(tester);
  });

  testWidgets('切换轮次作废旧响应，刷新强制重取且仍保持筛选', (tester) async {
    await useLargeWindow(tester);
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await waitFor(
      tester,
      () => find.text('推荐课程甲').evaluate().isNotEmpty && searchReady(tester),
    );
    classGate = Completer<void>();
    await tester.tap(find.byKey(const ValueKey('only-class-timetable-filter')));
    await tester.pump();
    await waitFor(tester, () => classCalls == 1);
    expect(classBhRequests, ['BH1']);

    await tester.tap(find.widgetWithText(ChoiceChip, '非计划课程'));
    await tester.pump();
    await waitFor(
      tester,
      () =>
          classBhRequests.length == 2 &&
          find.text('普通课程丙').evaluate().isNotEmpty,
    );
    expect(classBhRequests, ['BH1', 'BH2']);
    expect(find.text('推荐课程甲'), findsNothing);

    classGate!.complete();
    classGate = null;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 120)),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('普通课程丙'), findsOneWidget);
    expect(find.text('推荐课程甲'), findsNothing, reason: '旧轮次慢响应不覆盖新结果');
    expect(classCalls, 2);

    bh2RecommendedCode = 'C001';
    await tester.tap(find.byIcon(Icons.refresh_rounded));
    await tester.pump();
    await waitFor(
      tester,
      () =>
          classCalls >= 3 &&
          classBhRequests.last == 'BH2' &&
          find.text('推荐课程甲').evaluate().isNotEmpty,
    );
    expect(classBhRequests.last, 'BH2');
    expect(find.text('普通课程丙'), findsNothing, reason: '刷新后按最新推荐结果重算');
    expect(unexpectedWrites, 0);
    await finishPage(tester);
  });

  testWidgets('窄屏下筛选区、课程卡片和展开区无布局溢出', (tester) async {
    tester.view.physicalSize = const Size(720, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await waitFor(tester, () => find.text('推荐课程甲').evaluate().isNotEmpty);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const ValueKey('only-class-timetable-filter')));
    await tester.pump();
    await waitFor(tester, () => find.text('推荐课程乙').evaluate().isNotEmpty);
    await tester.tap(find.text('推荐课程甲'));
    await tester.pump();
    await waitFor(tester, () => find.text('暂无教学班数据').evaluate().isNotEmpty);
    expect(tester.takeException(), isNull);
    await finishPage(tester);
  });
}
