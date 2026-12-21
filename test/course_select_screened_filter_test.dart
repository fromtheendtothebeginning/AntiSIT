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
  var screenedCalls = 0;
  var selectedCalls = 0;
  var classCalls = 0;
  var unexpectedWrites = 0;
  var manyCourses = false;
  var selectedFail = false;
  var screenedFailuresRemaining = 0;
  var classCodes = <String>['C003', 'C004'];
  var selectedRows = <Map<String, Object?>>[];
  var screenedRows = <Map<String, Object?>>[];
  Completer<void>? screenedGate;

  Map<String, Object?> offerRow(String code, String name) => {
    'kch_id': 'K${code.substring(1)}',
    'kch': code,
    'kcmc': name,
    'sksj': '周一1-2节',
    'jxbrl': '60',
    'yxzrs': '20',
  };

  List<Map<String, Object?>> offerRows() => manyCourses
      ? [
          for (var i = 1; i <= 51; i++)
            offerRow(
              'CC${i.toString().padLeft(3, '0')}',
              '分页课程${i.toString().padLeft(3, '0')}',
            ),
        ]
      : [
          offerRow('C001', '高等数学'),
          offerRow('C002', '大学英语'),
          offerRow('C003', '大学体育'),
          offerRow('C004', '大学物理'),
          offerRow('C005', '音乐鉴赏'),
        ];

  Map<String, Object?> selectedRow(
    String token,
    String code,
    String name, {
    String? ztmc,
  }) => {
    'do_jxb_id': token,
    'jxb_id': 'JX-$code',
    'kch_id': 'K${code.substring(1)}',
    'kcmc': name,
    'jxbmc': '${name}01班',
    'sksj': '周一1-2节',
    'jxdd': '一教A101',
    'ztbj': ztmc == '已选上' ? '1' : '0',
    'ztmc': ztmc ?? '已选上',
  };

  Map<String, Object?> classRow(String code) => {
    'kch': code,
    'kcmc': '推荐课程',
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
              '<a href="#" onclick="queryCourse(this, \'1\', \'KZ1\', \'2026\', \'ZY1\', \'XH1\')">主修课程</a>'
              '<a href="#" onclick="queryCourse(this, \'15\', \'KZ2\', \'2026\', \'ZY1\', \'XH2\')">非计划课程</a>',
          'status': 200,
        }),
      );
    } else if (path == '/api/campus-open/course-select/scopes/display') {
      final code = '${params['kklxdm'] ?? ''}';
      req.response.write(
        jsonEncode({
          'ok': true,
          'html':
              '<input type="hidden" name="kklxdm" value="$code">'
              '<input type="hidden" name="bh_id" value="BH1">',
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
      selectedCalls++;
      if (selectedFail) {
        req.response.statusCode = 502;
        req.response.write(jsonEncode({'detail': 'mock 已选暂不可用'}));
      } else {
        req.response.write(
          jsonEncode({
            'ok': true,
            'data': {'tmpList': selectedRows},
          }),
        );
      }
    } else if (path == '/api/campus-open/course-select/screened-out') {
      screenedCalls++;
      final gate = screenedGate;
      if (gate != null && screenedCalls == 1) await gate.future;
      if (screenedFailuresRemaining > 0) {
        screenedFailuresRemaining--;
        req.response.statusCode = 500;
        req.response.write(jsonEncode({'detail': 'mock 筛除历史不可用'}));
      } else {
        req.response.write(
          jsonEncode({
            'ok': true,
            'data': {'totalCount': 0, 'items': screenedRows},
          }),
        );
      }
    } else if (path == '/api/campus-open/course-select/class-timetable') {
      classCalls++;
      req.response.write(
        jsonEncode({
          'ok': true,
          'data': {
            'kbList': [for (final code in classCodes) classRow(code)],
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
    screenedCalls = 0;
    selectedCalls = 0;
    classCalls = 0;
    unexpectedWrites = 0;
    manyCourses = false;
    selectedFail = false;
    screenedFailuresRemaining = 0;
    classCodes = ['C003', 'C004'];
    selectedRows = [
      selectedRow('TOKEN-K001', 'C001', '高等数学'),
      selectedRow('TOKEN-K002', 'C002', '大学英语', ztmc: '待筛选'),
    ];
    screenedRows = [
      {'kch': 'C003', 'kcmc': '大学体育', 'jxbmc': '大学体育02班'},
    ];
    screenedGate = null;
  });

  tearDown(() async {
    final gate = screenedGate;
    if (gate != null && !gate.isCompleted) gate.complete();
    screenedGate = null;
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
      reason:
          '等待超时 screenedCalls=$screenedCalls selectedCalls=$selectedCalls offersCalls=$offersCalls classCalls=$classCalls',
    );
  }

  Future<void> useLargeWindow(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 3000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
  }

  bool searchReady(WidgetTester tester) {
    final button = find.widgetWithText(FilledButton, '搜索');
    return button.evaluate().isNotEmpty &&
        tester.widget<FilledButton>(button).onPressed != null;
  }

  Future<void> finishPage(WidgetTester tester) async {
    final gate = screenedGate;
    if (gate != null && !gate.isCompleted) gate.complete();
    screenedGate = null;
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 75));
  }

  Finder chip() =>
      find.byKey(const ValueKey('only-previously-screened-filter'));

  testWidgets('默认不请求；开启只显示前轮被筛且未选的课程，关闭恢复、复用并按轮次生效', (tester) async {
    await useLargeWindow(tester);
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await waitFor(
      tester,
      () =>
          find.text('高等数学').evaluate().isNotEmpty &&
          searchReady(tester) &&
          selectedCalls >= 2,
    );
    expect(screenedCalls, 0, reason: '未开启筛选不读取筛除历史');
    expect(find.text('大学体育'), findsOneWidget);
    expect(find.text('音乐鉴赏'), findsOneWidget);

    final selectedBefore = selectedCalls;
    screenedGate = Completer<void>();
    await tester.tap(chip());
    await tester.pump();
    await waitFor(
      tester,
      () =>
          screenedCalls == 1 && find.text('正在读取前轮被筛记录…').evaluate().isNotEmpty,
    );
    for (final name in ['高等数学', '大学英语', '大学体育', '大学物理', '音乐鉴赏']) {
      expect(find.text(name), findsNothing, reason: '读取中不能提前展示或当作空结果');
    }
    expect(find.textContaining('前轮被筛且未选的课程'), findsNothing);
    screenedGate!.complete();
    screenedGate = null;
    await waitFor(
      tester,
      () =>
          find.text('大学体育').evaluate().isNotEmpty &&
          find.text('正在读取前轮被筛记录…').evaluate().isEmpty,
    );
    expect(find.text('大学体育'), findsOneWidget);
    for (final name in ['高等数学', '大学英语', '大学物理', '音乐鉴赏']) {
      expect(find.text(name), findsNothing);
    }
    expect(selectedCalls, selectedBefore, reason: '新鲜已选状态无需重复读取');
    expect(unexpectedWrites, 0);

    await tester.tap(chip());
    await tester.pump();
    for (final name in ['高等数学', '大学英语', '大学体育', '大学物理', '音乐鉴赏']) {
      expect(find.text(name), findsOneWidget);
    }
    await tester.tap(chip());
    await tester.pump();
    await waitFor(tester, () => find.text('大学体育').evaluate().isNotEmpty);
    expect(screenedCalls, 1, reason: '关闭再开启复用页面内存历史');
    expect(find.text('高等数学'), findsNothing);

    final offersBeforeSwitch = offersCalls;
    await tester.tap(find.widgetWithText(ChoiceChip, '非计划课程'));
    await tester.pump();
    await waitFor(
      tester,
      () =>
          offersCalls > offersBeforeSwitch &&
          searchReady(tester) &&
          find.text('大学体育').evaluate().isNotEmpty,
    );
    expect(screenedCalls, 1, reason: '切换轮次复用筛除历史');
    expect(find.text('高等数学'), findsNothing);
    await finishPage(tester);
  });

  testWidgets('筛除历史读取失败可重试，不抹掉原列表也不冒充没有候选', (tester) async {
    await useLargeWindow(tester);
    screenedFailuresRemaining = 1;
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await waitFor(
      tester,
      () =>
          find.text('高等数学').evaluate().isNotEmpty &&
          searchReady(tester) &&
          selectedCalls >= 2,
    );
    await tester.tap(chip());
    await tester.pump();
    await waitFor(
      tester,
      () =>
          screenedCalls == 1 &&
          find.textContaining('读取前轮被筛记录失败').evaluate().isNotEmpty,
    );
    expect(find.textContaining('mock 筛除历史不可用'), findsOneWidget);
    for (final name in ['高等数学', '大学英语', '大学体育', '大学物理', '音乐鉴赏']) {
      expect(find.text(name), findsNothing);
    }
    expect(find.textContaining('前轮被筛且未选的课程'), findsNothing);
    await tester.tap(find.widgetWithText(TextButton, '重试'));
    await tester.pump();
    await waitFor(
      tester,
      () => screenedCalls == 2 && find.text('大学体育').evaluate().isNotEmpty,
    );
    expect(find.textContaining('读取前轮被筛记录失败'), findsNothing);
    expect(find.text('高等数学'), findsNothing);

    await tester.tap(chip());
    await tester.pump();
    expect(find.text('高等数学'), findsOneWidget);
    expect(find.text('大学体育'), findsOneWidget);
    expect(unexpectedWrites, 0);
    await finishPage(tester);
  });

  testWidgets('已选状态不完整时读取筛除历史也不展示候选，恢复完整后只排除已选课程', (tester) async {
    await useLargeWindow(tester);
    selectedFail = true;
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await waitFor(
      tester,
      () =>
          find.text('高等数学').evaluate().isNotEmpty &&
          searchReady(tester) &&
          find.textContaining('已选课程没有完整读到').evaluate().isNotEmpty,
    );
    final selectedBefore = selectedCalls;
    await tester.tap(chip());
    await tester.pump();
    await waitFor(
      tester,
      () =>
          screenedCalls == 1 &&
          selectedCalls > selectedBefore &&
          find.textContaining('已选课程没有完整读到').evaluate().isNotEmpty,
    );
    expect(find.textContaining('正在读取前轮被筛记录'), findsNothing);
    for (final name in ['高等数学', '大学英语', '大学体育', '大学物理', '音乐鉴赏']) {
      expect(find.text(name), findsNothing);
    }
    expect(find.textContaining('前轮被筛且未选的课程'), findsNothing);

    selectedFail = false;
    await tester.tap(find.widgetWithText(TextButton, '重试'));
    await tester.pump();
    await waitFor(
      tester,
      () =>
          find.text('大学体育').evaluate().isNotEmpty &&
          find.textContaining('已选课程没有完整读到').evaluate().isEmpty,
    );
    expect(find.text('大学体育'), findsOneWidget);
    for (final name in ['高等数学', '大学英语', '大学物理', '音乐鉴赏']) {
      expect(find.text(name), findsNothing);
    }
    await finishPage(tester);
  });

  testWidgets('开启筛选时强制刷新会重取筛除历史与已选，新候选出现、新选上的候选被排除', (tester) async {
    await useLargeWindow(tester);
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await waitFor(
      tester,
      () =>
          find.text('高等数学').evaluate().isNotEmpty &&
          searchReady(tester) &&
          selectedCalls >= 2,
    );
    await tester.tap(chip());
    await tester.pump();
    await waitFor(
      tester,
      () => screenedCalls == 1 && find.text('大学体育').evaluate().isNotEmpty,
    );
    final selectedBefore = selectedCalls;
    screenedRows = [
      {'kch': 'C003', 'kcmc': '大学体育'},
      {'kch': 'C004', 'kcmc': '大学物理'},
    ];
    selectedRows = [...selectedRows, selectedRow('TOKEN-K003', 'C003', '大学体育')];
    final pull = tester
        .state<RefreshIndicatorState>(find.byType(RefreshIndicator))
        .show();
    await waitFor(
      tester,
      () =>
          screenedCalls == 2 &&
          selectedCalls > selectedBefore &&
          find.text('大学物理').evaluate().isNotEmpty,
    );
    await pull;
    await tester.pump();
    expect(find.text('大学物理'), findsOneWidget);
    expect(find.text('大学体育'), findsNothing, reason: '新选上的课程不再视为未选');
    expect(find.text('高等数学'), findsNothing);
    await finishPage(tester);
  });

  testWidgets('与搜索、只看未选、班级课表叠加；零结果区分加载更多与当前无命中', (tester) async {
    await useLargeWindow(tester);
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await waitFor(
      tester,
      () =>
          find.text('高等数学').evaluate().isNotEmpty &&
          searchReady(tester) &&
          selectedCalls >= 2,
    );
    await tester.tap(chip());
    await tester.pump();
    await waitFor(
      tester,
      () => screenedCalls == 1 && find.text('大学体育').evaluate().isNotEmpty,
    );

    await tester.tap(find.byKey(const ValueKey('only-unselected-filter')));
    await tester.pump();
    expect(find.text('大学体育'), findsOneWidget);
    expect(find.text('大学物理'), findsNothing);

    final offersBeforeSearch = offersCalls;
    await tester.enterText(find.byType(TextField), '大学物理');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '搜索'));
    await tester.pump();
    await waitFor(
      tester,
      () =>
          offersCalls > offersBeforeSearch &&
          searchReady(tester) &&
          find.text('当前结果中没有前轮被筛且未选的课程').evaluate().isNotEmpty,
    );
    expect(find.text('大学体育'), findsNothing);
    expect(find.text('大学物理'), findsOneWidget, reason: '只剩搜索输入框里的关键词，没有课程卡片');
    expect(find.text('高等数学'), findsNothing);

    await tester.enterText(find.byType(TextField), '');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '搜索'));
    await tester.pump();
    await waitFor(
      tester,
      () => searchReady(tester) && find.text('大学体育').evaluate().isNotEmpty,
    );
    classCodes = ['C004'];
    await tester.tap(find.byKey(const ValueKey('only-class-timetable-filter')));
    await tester.pump();
    await waitFor(
      tester,
      () =>
          classCalls == 1 &&
          find.text('当前结果中没有前轮被筛且未选的课程').evaluate().isNotEmpty,
    );
    expect(find.text('大学体育'), findsNothing);
    expect(find.text('大学物理'), findsNothing);
    expect(selectedCalls, greaterThanOrEqualTo(2));
    expect(unexpectedWrites, 0);
    await finishPage(tester);
  });

  testWidgets('分页时提示可加载更多，翻页后命中前轮被筛课程', (tester) async {
    await useLargeWindow(tester);
    manyCourses = true;
    screenedRows = [
      {'kch': 'CC051', 'kcmc': '分页课程051'},
    ];
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await waitFor(
      tester,
      () =>
          find.text('分页课程001').evaluate().isNotEmpty &&
          searchReady(tester) &&
          selectedCalls >= 2,
    );
    await tester.tap(chip());
    await tester.pump();
    await waitFor(
      tester,
      () =>
          screenedCalls == 1 &&
          find.text('当前已加载结果中没有前轮被筛且未选的课程，可加载更多继续查找').evaluate().isNotEmpty,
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
    expect(screenedCalls, 1, reason: '翻页只重算命中，不重取筛除历史');
    expect(unexpectedWrites, 0);
    await finishPage(tester);
  });
}
