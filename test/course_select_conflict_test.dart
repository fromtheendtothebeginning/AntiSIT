import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_course_select/course_grab_manager.dart';
import 'package:plugin_course_select/course_select_models.dart';
import 'package:plugin_course_select/course_select_page.dart';
import 'package:plugin_course_select/course_select_text.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 后台任务在首次准备阶段一直等待，保证测试期间任务保持在活动状态。
class _PendingGrabGateway implements CourseGrabGateway {
  @override
  Future<SelectionSnapshot> selected(List<CourseScope> scopes) =>
      Completer<SelectionSnapshot>().future;

  @override
  Future<List<CourseSection>> sections(CourseOffer offer) =>
      Completer<List<CourseSection>>().future;

  @override
  Future<List<CourseSubClassGroup>> subClassGroups(
    CourseOffer offer,
    CourseSection section,
  ) => Completer<List<CourseSubClassGroup>>().future;

  @override
  Future<CourseSelectResult> submit(
    CourseOffer offer,
    CourseSection section, {
    required List<String> subClassTokens,
  }) => Completer<CourseSelectResult>().future;
}

CourseGrabTarget _backgroundTarget(String time) {
  const scope = CourseScope(id: 'bg-scope', name: '后台任务轮次', params: {});
  final offer = CourseOffer(
    id: 'BG001',
    name: '后台待抢课程',
    teacher: '测试教师',
    time: time,
    location: '',
    credit: '',
    capacity: 60,
    selected: 0,
    scopeId: scope.id,
    raw: const {},
  );
  final section = CourseSection(
    id: 'BG-JXB1',
    courseId: offer.id,
    name: '后台待抢课程01班',
    teacher: offer.teacher,
    time: time,
    location: '',
    capacity: 60,
    selected: 0,
    raw: const {},
  );
  return CourseGrabTarget(
    scope: scope,
    offer: offer,
    section: section,
    entry: targetPlanEntry(scope, offer, section),
  );
}

/// 抢课：课程类型展示、同课程冲突排序与「屏蔽冲突」开关。
void main() {
  late HttpServer server;
  var conflictOnly = false;
  var twoCourses = false;
  var selectedConflicts = true;
  var failSectionsFor = '';
  var sectionCalls = <String>[];
  var activeHandlers = 0;

  Future<void> handleRequest(HttpRequest req) async {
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
              if (twoCourses)
                {
                  'kch_id': 'K002',
                  'kcmc': '大学物理',
                  'kclbmc': '通识课',
                  'kcxzmc': '必修',
                  'kzmc': '通识课,科学素养',
                  'jsxm': '李老师',
                  'sksj': '周一1-2节',
                  'jxdd': 'A201',
                  'jxbrl': 60,
                  'yxzrs': 12,
                },
            ],
          },
        }),
      );
    } else if (path == '/api/campus-open/course-select/sections') {
      final courseId = '${params['kch_id'] ?? ''}';
      sectionCalls.add(courseId);
      if (failSectionsFor == courseId) {
        req.response.statusCode = 500;
        req.response.write(jsonEncode({'detail': '教学班读取失败'}));
      } else {
        final rows = courseId == 'K002'
            ? [
                {
                  'jxb_id': 'JXB21',
                  'do_jxb_id': 'T21',
                  'jxbmc': '大学物理01班',
                  'jsxm': '李老师',
                  'sksj': '周一1-2节',
                  'jxdd': 'A201',
                  'jxbrl': '60',
                  'yxzrs': '12',
                },
                {
                  'jxb_id': 'JXB23',
                  'do_jxb_id': 'T23',
                  'jxbmc': '大学物理02班',
                  'jsxm': '李老师',
                  'sksj': '周一1-2节',
                  'jxdd': 'A202',
                  'jxbrl': '60',
                  'yxzrs': '12',
                },
              ]
            : [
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
              ];
        req.response.write(
          jsonEncode({
            'ok': true,
            'data': {'tmpList': rows},
          }),
        );
      }
    } else if (path == '/api/campus-open/course-select/selected') {
      req.response.write(
        jsonEncode({
          'ok': true,
          'data': {
            'tmpList': [
              if (selectedConflicts)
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

  Future<void> handle(HttpRequest req) async {
    activeHandlers++;
    try {
      await handleRequest(req);
    } finally {
      activeHandlers--;
    }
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
    twoCourses = false;
    selectedConflicts = true;
    failSectionsFor = '';
    sectionCalls = [];
    activeHandlers = 0;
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
    CourseGrabManager.resetForTest(
      CourseGrabManager(gateway: _PendingGrabGateway()),
    );
  });

  tearDown(() async {
    CourseGrabManager.resetForTest(CourseGrabManager());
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

  testWidgets('全部教学班冲突时课程卡片隐藏并显示明确空状态', (tester) async {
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
    expect(find.text('高等数学'), findsNothing);
    expect(find.text('高等数学01班'), findsNothing);
    expect(find.text('高等数学03班'), findsNothing);
    expect(find.text('已屏蔽 2 个冲突教学班'), findsNothing);
    expect(find.text('暂无教学班数据'), findsNothing);
    expect(find.text('当前结果的教学班都与已有安排冲突'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
  });

  testWidgets('开启屏蔽冲突会读取未展开课程教学班并隐藏全冲突课程', (tester) async {
    twoCourses = true;
    tester.view.physicalSize = const Size(1080, 1900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await waitFor(tester, () => find.text('大学物理').evaluate().isNotEmpty);
    expect(find.text('高等数学'), findsOneWidget);
    expect(sectionCalls, isEmpty);

    await tester.tap(find.text('屏蔽冲突'));
    await tester.pump();
    await waitFor(
      tester,
      () =>
          find.text('大学物理').evaluate().isEmpty &&
          find.text('高等数学').evaluate().isNotEmpty,
    );
    expect(sectionCalls.toSet(), {'K001', 'K002'});
    expect(find.text('高等数学'), findsOneWidget);

    await tester.tap(find.text('屏蔽冲突'));
    await tester.pump();
    expect(find.text('大学物理'), findsOneWidget);
    await tester.tap(find.text('屏蔽冲突'));
    await tester.pump();
    await waitFor(tester, () => find.text('大学物理').evaluate().isEmpty);
    expect(sectionCalls.toSet(), {'K001', 'K002'});
    expect(sectionCalls, hasLength(2), reason: '缓存已有教学班不应重复请求');

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
  });

  testWidgets('教学班读取失败的课程暂保留，重试成功后按全冲突隐藏', (tester) async {
    twoCourses = true;
    failSectionsFor = 'K002';
    tester.view.physicalSize = const Size(1080, 1900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await waitFor(tester, () => find.text('大学物理').evaluate().isNotEmpty);
    await tester.tap(find.text('屏蔽冲突'));
    await tester.pump();
    await waitFor(
      tester,
      () => find.text('有 1 门课程教学班读取失败，已暂保留显示').evaluate().isNotEmpty,
    );
    expect(find.text('大学物理'), findsOneWidget);
    expect(find.text('高等数学'), findsOneWidget);

    failSectionsFor = '';
    await tester.tap(find.text('重试'));
    await tester.pump();
    await waitFor(tester, () => find.text('大学物理').evaluate().isEmpty);
    expect(find.text('高等数学'), findsOneWidget);
    expect(find.text('有 1 门课程教学班读取失败，已暂保留显示'), findsNothing);
    expect(sectionCalls.where((id) => id == 'K002'), hasLength(2));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
  });

  testWidgets('后台活动任务与部分教学班冲突时保留卡片，屏蔽后只显示空闲班', (tester) async {
    selectedConflicts = false;
    tester.view.physicalSize = const Size(1080, 1900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await waitFor(tester, () => find.text('高等数学').evaluate().isNotEmpty);
    final job = CourseGrabManager.instance.enqueue(
      _backgroundTarget('周一1-2节'),
      const [CourseScope(id: 'bg-scope', name: '后台任务轮次', params: {})],
    );
    expect(job, isNotNull);
    expect(job!.isActive, isTrue);
    await tester.pump();

    await tester.tap(find.text('屏蔽冲突'));
    await tester.pump();
    await waitFor(tester, () => sectionCalls.isNotEmpty);
    await tester.pump();
    expect(find.text('高等数学'), findsOneWidget, reason: '还有空闲教学班时不能隐藏整张课程卡片');
    final course = find.text('高等数学').last;
    await tester.ensureVisible(course);
    await tester.pump(const Duration(milliseconds: 100));
    final callsBeforeExpand = sectionCalls.length;
    await tester.tap(course);
    await tester.pump();
    await waitFor(tester, () => sectionCalls.length > callsBeforeExpand);
    await tester.pump();
    await waitFor(tester, () => find.text('高等数学02班').evaluate().isNotEmpty);
    expect(find.text('高等数学02班'), findsOneWidget);
    expect(find.text('高等数学01班'), findsNothing);
    expect(find.text('高等数学03班'), findsNothing);
    expect(find.text('已屏蔽 2 个冲突教学班'), findsOneWidget);

    CourseGrabManager.instance.stopAll();
    await tester.pump();
    await waitFor(tester, () => activeHandlers <= 0);
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
  });

  testWidgets('后台活动任务与全部教学班冲突时隐藏整卡并显示空状态', (tester) async {
    selectedConflicts = false;
    conflictOnly = true;
    tester.view.physicalSize = const Size(1080, 1900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await waitFor(tester, () => find.text('高等数学').evaluate().isNotEmpty);
    final job = CourseGrabManager.instance.enqueue(
      _backgroundTarget('周一1-2节'),
      const [CourseScope(id: 'bg-scope', name: '后台任务轮次', params: {})],
    );
    expect(job, isNotNull);
    await tester.pump();

    await tester.tap(find.text('屏蔽冲突'));
    await tester.pump();
    await waitFor(
      tester,
      () =>
          sectionCalls.isNotEmpty &&
          find.text('高等数学').evaluate().isEmpty &&
          find.text('当前结果的教学班都与已有安排冲突').evaluate().isNotEmpty,
    );
    expect(find.text('高等数学01班'), findsNothing);
    expect(find.text('高等数学03班'), findsNothing);

    CourseGrabManager.instance.stopAll();
    await tester.pump();
    await waitFor(tester, () => activeHandlers <= 0);
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
  });
}
