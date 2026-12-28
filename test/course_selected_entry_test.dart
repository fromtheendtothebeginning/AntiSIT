import 'dart:convert';
import 'dart:io';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_course_select/course_select_page.dart';
import 'package:plugin_course_select/course_select_text.dart';
import 'package:plugin_timetable/timetable_plugin.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoIdleHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return super.createHttpClient(context)
      ..idleTimeout = const Duration(milliseconds: 200);
  }
}

class _RecordingTimetableCapability extends TimetableCapability {
  TimetablePreviewData? data;
  Future<TimetablePreviewData> Function()? refresh;

  @override
  Future<void> openAdjustment(
    BuildContext context, {
    TimetableIntake? intake,
  }) async {}

  @override
  Future<void> openPreview(
    BuildContext context,
    TimetablePreviewData data, {
    Future<TimetablePreviewData> Function()? refresh,
    bool fromCache = false,
  }) async {
    this.data = data;
    this.refresh = refresh;
  }
}

void main() {
  late HttpServer server;
  late PluginRegistry previousRegistry;
  late _RecordingTimetableCapability timetable;
  var scopesHits = 0;
  var selectedHits = 0;
  var screenedHits = 0;
  final timetableWeeks = <String>[];

  setUp(() async {
    HttpOverrides.global = _NoIdleHttpOverrides();
    ApiClient.I.resetForTest();
    SharedPreferences.setMockInitialValues({});
    SecureStore.I = MemorySecureStore();
    CourseSelectCache.I.clear();
    await AppState.I.load();
    await PluginI18n.load(kCourseSelectTextId);
    previousRegistry = PluginRegistry.I;
    timetable = _RecordingTimetableCapability();
    PluginRegistry.I = PluginRegistry(
      features: const [TimetablePlugin()],
      capabilities: {PluginIds.timetable: timetable},
    );
    scopesHits = 0;
    timetableWeeks.clear();
    selectedHits = 0;
    screenedHits = 0;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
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
    server.listen((req) async {
      final text = await utf8.decoder.bind(req).join();
      final body = text.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(text) as Map<String, dynamic>;
      final path = req.uri.path;
      req.response.headers.contentType = ContentType.json;
      if (path == '/api/campus-open/course-select/scopes/index') {
        scopesHits++;
        req.response.statusCode = 502;
        req.response.write(jsonEncode({'detail': '当前不在选课时段'}));
      } else if (path == '/api/campus-open/course-select/screened-out') {
        screenedHits++;
        req.response.write(
          jsonEncode({
            'ok': true,
            'data': {
              'totalCount': 0,
              'totalPage': 0,
              'items': [
                {
                  'kch': 'K009',
                  'kcmc': '大学体育',
                  'jxbmc': '大学体育02班',
                  'jsxx': '1009/周老师/讲师',
                  'sksj': '星期三第3-4节',
                  'jxdd': '东操场',
                },
              ],
            },
          }),
        );
      } else if (path == '/api/campus-open/timetable/week') {
        final zs = '${body['zs'] ?? ''}';
        timetableWeeks.add('${body['xnm']}-${body['xqm']}-$zs');
        if (zs == '1') {
          req.response.write(
            jsonEncode({
              'ok': true,
              'zs': 1,
              'courses': [
                {
                  'name': '高等数学',
                  'place': 'A101',
                  'teachers': '王老师',
                  'code': 'K001',
                  'clazz': '01班',
                  'day': 0,
                  'slotStart': 0,
                  'slotEnd': 1,
                },
              ],
            }),
          );
        } else {
          req.response.statusCode = 404;
          req.response.write(jsonEncode({'detail': '这周没有课表'}));
        }
      } else if (path == '/api/campus-open/course-select/selected') {
        selectedHits++;
        req.response.write(
          jsonEncode({
            'ok': true,
            'data': {'tmpList': <Object?>[]},
          }),
        );
      } else {
        req.response.statusCode = 404;
        req.response.write(jsonEncode({'detail': 'not found'}));
      }
      await req.response.close();
    });
  });

  tearDown(() async {
    PluginRegistry.I = previousRegistry;
    ApiClient.I.resetForTest();
    CourseSelectCache.I.clear();
    await server.close(force: true);
  });

  Future<void> waitFor(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 200 && !done(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(done(), isTrue, reason: '等待超时');
  }

  testWidgets('选课轮次读取失败的非选课状态仍可进入已选页查看被筛课程', (tester) async {
    tester.view.physicalSize = const Size(1080, 1900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await waitFor(tester, () => scopesHits >= 1);
    await waitFor(tester, () => find.text('重试').evaluate().isNotEmpty);
    final icon = find.byIcon(Icons.playlist_add_check_rounded);
    expect(icon, findsOneWidget);
    final button = tester.widget<IconButton>(
      find.ancestor(of: icon, matching: find.byType(IconButton)),
    );
    expect(button.onPressed, isNotNull, reason: '有查询凭据时不应因轮次为空而禁用入口');
    await tester.tap(icon);
    await waitFor(tester, () => find.text('大学体育').evaluate().isNotEmpty);
    expect(find.text('被筛'), findsOneWidget);
    expect(find.text('已选课程'), findsOneWidget);
    expect(screenedHits, 1);
    expect(selectedHits, 0);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('非选课时段从计划页预览下学期已发布的教务课表', (tester) async {
    tester.view.physicalSize = const Size(1080, 1900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await waitFor(tester, () => scopesHits >= 1);
    await waitFor(tester, () => find.text('重试').evaluate().isNotEmpty);
    await tester.tap(find.byIcon(Icons.checklist_rounded));
    await tester.pumpAndSettle();
    await waitFor(tester, () => find.text('课表预览').evaluate().isNotEmpty);
    await tester.tap(find.text('课表预览'));
    await waitFor(tester, () => timetable.data != null);
    final data = timetable.data!;
    expect(data.title, contains('学年'));
    expect(data.title, contains('课表'));
    expect(data.weekCount, 1);
    expect(data.courses.single.name, '高等数学');
    expect(data.courses.single.kind, 'official');
    expect(data.courses.single.weeks, {1});
    expect(timetableWeeks, hasLength(2));
    expect(timetableWeeks.first, endsWith('-1'));
    expect(timetableWeeks.last, endsWith('-2'));
    expect(timetable.refresh, isNotNull);
    expect(selectedHits, 0, reason: '只读取已发布个人课表，不依赖已选接口');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });
}
