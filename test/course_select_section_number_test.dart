import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_course_select/course_grab_manager.dart';
import 'package:plugin_course_select/course_select_models.dart';
import 'package:plugin_course_select/course_select_page.dart';
import 'package:plugin_course_select/course_select_text.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 真机响应没有 jxbmc：教学班显示教务真实 jxb_id，收起不显示，展开读取最新。
void main() {
  late HttpServer server;
  var sectionsCalls = 0;
  var activeSections = 0;
  var lastKeyword = '';
  var sectionMode = 'numbered';
  Completer<void>? refreshGate;
  Completer<void>? staleGate;

  Map<String, Object?> row(
    String id,
    String teacher,
    String time, {
    String name = '',
  }) => {
    'jxb_id': id,
    'do_jxb_id': 'TOKEN-$id',
    'jxbmc': name,
    'jsxx': '1001/$teacher/讲师',
    'sksj': time,
    'jxdd': '一教A101',
    'jxbrl': '60',
    'yxzrs': '18',
  };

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
          'html': '<input type="hidden" name="kklxmc" value="主修课程">',
          'status': 200,
        }),
      );
    } else if (path == '/api/campus-open/course-select/offers') {
      lastKeyword = '${params['filter_list[0]'] ?? ''}';
      final offerRow = <String, Object?>{
        'kch_id': 'K001',
        'kcmc': '形势与政策（2）',
        'jxbrl': 73,
        'yxzrs': 74,
        'sksj': '周一1-2节',
        'jxdd': '一教A101',
        if (sectionMode == 'realNumber') ...{
          'jxb_id': '60128FFD4569160AE065E2219BB20201',
          'do_jxb_id': 'TOKEN-OFFER',
          'jxbmc': '2650889',
          'jxbrl': 79,
          'yxzrs': 75,
          'jxbzls': '2',
        },
      };
      req.response.write(
        jsonEncode({
          'ok': true,
          'data': {
            'tmpList': [offerRow],
          },
        }),
      );
    } else if (path == '/api/campus-open/course-select/sections') {
      sectionsCalls++;
      final call = sectionsCalls;
      activeSections++;
      try {
        late List<Map<String, Object?>> rows;
        if (sectionMode == 'realNumber') {
          rows = [
            row('60128FFD4569160AE065E2219BB20201', '孙怀英', '周二第5-6节{1-10周}'),
          ];
        } else if (sectionMode == 'long') {
          rows = [row('5FFC37309753BE77E065E2219BB20201', '张明', '周一1-2节')];
        } else if (sectionMode == 'longName') {
          rows = [
            row(
              '5FFC37309753BE77E065E2219BB20201',
              '张明',
              '周一1-2节',
              name: '2026-2027学年秋季学期本科专业核心课程超长教学班名称示例',
            ),
          ];
        } else if (sectionMode == 'numbered') {
          rows = [
            row('2650889', '张明', '周一1-2节'),
            row('2650890', '李华', '周三3-4节'),
            row('2650891', '张明', '周四5-6节'),
          ];
        } else if (sectionMode == 'refresh') {
          if (call == 1) {
            rows = [
              row('2650889', '张明', '周二1-2节'),
              row('2650890', '李华', '周三3-4节'),
            ];
          } else {
            final gate = refreshGate;
            if (gate != null) await gate.future;
            rows = [
              row('2650889', '张明', '周二1-2节'),
              row('2650890', '李华', '周三3-4节'),
              row('2650891', '王敏', '周五5-6节'),
            ];
          }
        } else {
          if (call == 1) {
            final gate = staleGate;
            if (gate != null) await gate.future;
            rows = [
              row('OLD1', '甲', '周二1-2节', name: '旧教学班A'),
              row('OLD2', '乙', '周三3-4节', name: '旧教学班B'),
            ];
          } else {
            rows = [row('2650889', '丙', '周四5-6节')];
          }
        }
        req.response.write(
          jsonEncode({
            'ok': true,
            'data': {'tmpList': rows},
          }),
        );
      } finally {
        activeSections--;
      }
    } else if (path == '/api/campus-open/course-select/selected') {
      req.response.write(
        jsonEncode({
          'ok': true,
          'data': {
            'tmpList': [
              {
                'kch_id': 'K900',
                'jxb_id': 'SEL9',
                'kcmc': '已选冲突课',
                'jsxm': '王老师',
                'sksj': '周一1-2节',
                'jxdd': '二教B202',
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
    sectionsCalls = 0;
    activeSections = 0;
    lastKeyword = '';
    sectionMode = 'numbered';
    refreshGate = null;
    staleGate = null;
  });

  tearDown(() async {
    if (refreshGate != null && !refreshGate!.isCompleted) {
      refreshGate!.complete();
    }
    if (staleGate != null && !staleGate!.isCompleted) {
      staleGate!.complete();
    }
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

  Future<void> loadFirstPage(WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await waitFor(tester, () => find.text('形势与政策（2）').evaluate().isNotEmpty);
    await waitFor(
      tester,
      () =>
          tester
              .widget<FilledButton>(find.widgetWithText(FilledButton, '搜索'))
              .onPressed !=
          null,
    );
  }

  Future<void> openCourse(WidgetTester tester) async {
    final finder = find.text('形势与政策（2）').last;
    await tester.ensureVisible(finder);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(finder);
    await tester.pump();
  }

  Future<void> search(WidgetTester tester, String keyword) async {
    await tester.enterText(find.byType(TextField), keyword);
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '搜索'));
    await tester.pump();
    await waitFor(
      tester,
      () =>
          lastKeyword == keyword &&
          tester
                  .widget<FilledButton>(find.widgetWithText(FilledButton, '搜索'))
                  .onPressed !=
              null,
    );
  }

  Future<void> finishPage(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
  }

  test('无名教学班统一显示教务编号，并进入计划和抢课后缀', () async {
    const section = CourseSection(
      id: '2650889',
      courseId: 'K001',
      name: '',
      teacher: '张明',
      time: '周一1-2节',
      location: '一教A101',
      capacity: 60,
      selected: 18,
      raw: {'jxb_id': '2650889', 'do_jxb_id': 'SUBMIT-TOKEN'},
    );
    const scope = CourseScope(id: 's1', name: '主修', params: {});
    const offer = CourseOffer(
      id: 'K001',
      name: '形势与政策（2）',
      teacher: '',
      time: '',
      location: '',
      credit: '',
      capacity: null,
      selected: null,
      scopeId: 's1',
      raw: {},
    );
    final entry = targetPlanEntry(scope, offer, section);
    expect(entry.sectionName, '教学班 2650889');
    final job = CourseGrabJob(
      id: 'job-1',
      target: CourseGrabTarget(
        scope: scope,
        offer: offer,
        section: section,
        entry: entry,
      ),
      scopes: const [scope],
      accountKey: 'account',
    );
    expect(job.sectionLabel, '教学班 2650889');
    expect(job.sectionSuffix, ' · 教学班 2650889');
  });

  test('内部长 ID 与退课令牌不展示，数字 jxbmc 格式化为教学班短号', () {
    const jxbHex = '5FFC37309753BE77E065E2219BB20201';
    const opaque = CourseSection(
      id: jxbHex,
      courseId: 'K001',
      name: '',
      teacher: '张明',
      time: '周一1-2节',
      location: 'A101',
      capacity: 60,
      selected: 18,
      raw: {'jxb_id': jxbHex, 'do_jxb_id': 'SUBMIT-TOKEN-HEX'},
    );
    expect(opaque.teachingClassName, isEmpty);
    expect(opaque.teachingClassNumber, isEmpty);
    expect(courseSectionLabel(opaque), '教学班');
    expect(opaque.selectionId, 'SUBMIT-TOKEN-HEX');

    const numericName = CourseSection(
      id: jxbHex,
      courseId: 'K001',
      name: '',
      teacher: '张明',
      time: '周一1-2节',
      location: 'A101',
      capacity: 60,
      selected: 18,
      raw: {'jxb_id': jxbHex, 'do_jxb_id': 'SUBMIT', 'jxbmc': '2650889'},
    );
    expect(numericName.teachingClassName, isEmpty);
    expect(numericName.teachingClassNumber, '2650889');
    expect(courseSectionLabel(numericName), '教学班 2650889');

    const selectedOpaque = SelectedCourse(
      id: 'SEL-TOKEN',
      name: 'JAVA程序设计',
      teacher: '王老师',
      courseId: 'K001',
      sectionId: jxbHex,
      raw: {'jxb_id': jxbHex, 'do_jxb_id': 'SEL-TOKEN'},
    );
    expect(selectedCourseSectionLabel(selectedOpaque), '教学班');
    expect(selectedOpaque.sectionJxbId, jxbHex);
    const selectedNumeric = SelectedCourse(
      id: 'TOKEN',
      name: '数据结构',
      teacher: '李老师',
      courseId: 'K002',
      sectionId: jxbHex,
      raw: {'jxb_id': jxbHex, 'do_jxb_id': 'TOKEN', 'jxbmc': '2650889'},
    );
    expect(selectedCourseSectionLabel(selectedNumeric), '教学班 2650889');
  });

  testWidgets('收起无教学班胶囊，展开按真实编号显示并保留筛选与冲突屏蔽编号', (tester) async {
    await useLargeWindow(tester);
    await loadFirstPage(tester);
    expect(sectionsCalls, 0);
    expect(find.textContaining('教学班'), findsNothing);
    expect(find.byType(Capsule), findsNWidgets(2), reason: '收起只留容量与课程类型');

    await openCourse(tester);
    await waitFor(
      tester,
      () =>
          sectionsCalls == 1 &&
          activeSections == 0 &&
          find.text('教学班 2650889').evaluate().isNotEmpty,
    );
    expect(find.text('教学班 2650889'), findsOneWidget);
    expect(find.text('教学班 2650890'), findsOneWidget);
    expect(find.text('教学班 2650891'), findsOneWidget);
    expect(find.text('教学班'), findsNothing);
    expect(find.text('默认教学班'), findsNothing);
    final y2 = tester.getTopLeft(find.text('教学班 2650890')).dy;
    final y3 = tester.getTopLeft(find.text('教学班 2650891')).dy;
    final y1 = tester.getTopLeft(find.text('教学班 2650889')).dy;
    expect(y2 < y3 && y3 < y1, isTrue, reason: '无冲突在前，真实编号不随排序重排');

    await tester.tap(find.widgetWithText(ChoiceChip, '张明'));
    await tester.pump();
    expect(find.text('教学班 2650889'), findsOneWidget);
    expect(find.text('教学班 2650891'), findsOneWidget);
    expect(find.text('教学班 2650890'), findsNothing);
    expect(
      tester.getTopLeft(find.text('教学班 2650891')).dy <
          tester.getTopLeft(find.text('教学班 2650889')).dy,
      isTrue,
    );

    await tester.tap(find.text('屏蔽冲突'));
    await tester.pump();
    expect(find.text('教学班 2650891'), findsOneWidget);
    expect(find.text('教学班 2650889'), findsNothing);
    expect(find.text('教学班 2650890'), findsNothing);
    expect(find.text('已屏蔽 1 个冲突教学班'), findsOneWidget);
    await finishPage(tester);
  });

  testWidgets('实网结构：课程行带数字 jxbmc、教学班行只有 GUID 时卡片仍显示真实序号', (tester) async {
    sectionMode = 'realNumber';
    await useLargeWindow(tester);
    await loadFirstPage(tester);
    await openCourse(tester);
    await waitFor(
      tester,
      () =>
          sectionsCalls == 1 &&
          activeSections == 0 &&
          find.text('教学班 2650889').evaluate().isNotEmpty,
    );
    expect(find.text('教学班 2650889'), findsOneWidget);
    expect(find.text('教学班'), findsNothing);
    expect(find.textContaining('60128FFD'), findsNothing);
    await finishPage(tester);
  });

  testWidgets('再次展开先保留旧列表，强制刷新返回后整体替换为最新教学班', (tester) async {
    sectionMode = 'refresh';
    await useLargeWindow(tester);
    await loadFirstPage(tester);
    await openCourse(tester);
    await waitFor(
      tester,
      () =>
          sectionsCalls == 1 &&
          activeSections == 0 &&
          find.text('教学班 2650890').evaluate().isNotEmpty,
    );
    expect(find.text('教学班 2650889'), findsOneWidget);
    await openCourse(tester);
    expect(find.text('教学班 2650889'), findsNothing);

    refreshGate = Completer<void>();
    await openCourse(tester);
    await waitFor(tester, () => sectionsCalls == 2 && activeSections == 1);
    expect(find.text('教学班 2650889'), findsOneWidget, reason: '请求期间继续展示旧列表');
    expect(find.text('教学班 2650890'), findsOneWidget);
    expect(find.text('教学班 2650891'), findsNothing);

    refreshGate!.complete();
    refreshGate = null;
    await waitFor(
      tester,
      () =>
          activeSections == 0 && find.text('教学班 2650891').evaluate().isNotEmpty,
    );
    expect(sectionsCalls, 2);
    expect(find.text('教学班 2650889'), findsOneWidget);
    expect(find.text('教学班 2650890'), findsOneWidget);
    expect(find.text('教学班 2650891'), findsOneWidget);
    await finishPage(tester);
  });

  testWidgets('旧搜索的迟到响应不会覆盖新轮次展开的教学班', (tester) async {
    sectionMode = 'stale';
    staleGate = Completer<void>();
    await useLargeWindow(tester);
    await loadFirstPage(tester);
    await openCourse(tester);
    await waitFor(tester, () => sectionsCalls == 1 && activeSections == 1);
    await search(tester, '新轮次');
    await openCourse(tester);
    await waitFor(
      tester,
      () =>
          sectionsCalls == 2 && find.text('教学班 2650889').evaluate().isNotEmpty,
    );
    expect(activeSections, 1, reason: '第一轮旧请求仍在途');

    staleGate!.complete();
    staleGate = null;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
    await waitFor(tester, () => activeSections == 0);
    await tester.pump();
    expect(find.text('教学班 2650889'), findsOneWidget);
    expect(find.text('旧教学班A'), findsNothing);
    expect(find.text('旧教学班B'), findsNothing);
    // 测试替身不响应已过期的连接；让客户端超时计时器收尾，避免遗留假时钟。
    await tester.pump(const Duration(seconds: 61));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await finishPage(tester);
  });

  testWidgets('超长内部教学班 ID 不作为展示编号，回退通用教学班', (tester) async {
    sectionMode = 'long';
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await loadFirstPage(tester);
    await openCourse(tester);
    await waitFor(
      tester,
      () =>
          sectionsCalls == 1 &&
          activeSections == 0 &&
          find.text('教学班').evaluate().isNotEmpty,
    );
    expect(find.text('教学班'), findsOneWidget);
    expect(find.textContaining('5FFC37'), findsNothing);
    expect(find.textContaining('E065E2219BB20201'), findsNothing);
    expect(find.text('已选 18/60'), findsOneWidget);
    await finishPage(tester);
  });

  testWidgets('窄屏下长教学班原始名称完整换行且不显示内部 ID', (tester) async {
    sectionMode = 'longName';
    const longName = '2026-2027学年秋季学期本科专业核心课程超长教学班名称示例';
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await loadFirstPage(tester);
    await openCourse(tester);
    await waitFor(
      tester,
      () =>
          sectionsCalls == 1 &&
          activeSections == 0 &&
          find.text(longName).evaluate().isNotEmpty,
    );
    final label = find.text(longName);
    final title = tester.widget<Text>(label);
    expect(title.maxLines, isNull);
    expect(title.overflow, isNot(TextOverflow.ellipsis));
    final paragraph = tester.renderObject<RenderParagraph>(label);
    expect(paragraph.didExceedMaxLines, isFalse);
    expect(paragraph.size.height, greaterThan(30), reason: '长名称应完整换行');
    expect(find.textContaining('5FFC37'), findsNothing);
    expect(find.text('已选 18/60'), findsOneWidget);
    await finishPage(tester);
  });
}
