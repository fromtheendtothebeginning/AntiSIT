import 'dart:convert';
import 'dart:io';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_course_select/course_select_page.dart';
import 'package:plugin_course_select/course_grab_manager.dart';
import 'package:plugin_course_select/course_select_text.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 抢课页真实调度回归：每次重试都必须先重新读教学班，并把最新的 do_jxb_id
/// 放进随后的选课 POST（不能复用满员前缓存的旧令牌）。
void main() {
  late HttpServer server;
  late int sectionCount;
  late int selectedCount;
  late final List<String> selectTokens = [];
  late final List<String> selectControls = [];

  Future<void> handle(HttpRequest req) async {
    final path = req.uri.path;
    final raw = await utf8.decoder.bind(req).join();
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
                'jsxm': '李老师',
                'sksj': '周一1-2节',
                'jxdd': 'A101',
                'xf': '4.0',
                'jxbrl': '60',
                'yxzrs': '0',
              },
            ],
          },
        }),
      );
    } else if (path == '/api/campus-open/course-select/sections') {
      sectionCount++;
      final token = 'TOKEN$sectionCount';
      req.response.write(
        jsonEncode({
          'ok': true,
          'data': {
            'xkkz_id': 'KZ-S$sectionCount',
            'tmpList': [
              {
                'jxb_id': 'JXB1',
                'do_jxb_id': token,
                'jxbmc': '高等数学01班',
                'jsxm': '李老师',
                'sksj': '周一1-2节',
                'jxdd': 'A101',
                'jxbrl': '60',
                'yxzrs': '0',
              },
            ],
          },
        }),
      );
    } else if (path == '/api/campus-open/course-select/selected') {
      selectedCount++;
      req.response.write(
        jsonEncode({
          'ok': true,
          'data': {'tmpList': []},
        }),
      );
    } else if (path == '/api/campus-open/course-select/select') {
      // App 把提交参数塞在 JSON 的 params 字段里。
      final parsed = jsonDecode(raw) as Map<String, dynamic>;
      final params = (parsed['params'] ?? const {}) as Map<String, dynamic>;
      selectTokens.add('${params['jxb_ids'] ?? ''}');
      selectControls.add('${params['xkkz_id'] ?? ''}');
      final first = selectTokens.length == 1;
      req.response.write(
        jsonEncode({
          'ok': true,
          'body': first ? '{"flag":"-1","msg":"60,TOKEN1,0,"}' : '1',
          'status': 200,
        }),
      );
    } else {
      req.response.statusCode = 404;
      req.response.write(jsonEncode({'detail': 'not found'}));
    }
    await req.response.close();
  }

  setUp(() async {
    HttpOverrides.global = null;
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
    sectionCount = 0;
    selectedCount = 0;
    selectTokens.clear();
    selectControls.clear();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    AppState.I.serverUrl = 'http://127.0.0.1:${server.port}';
    CourseGrabManager.resetForTest(CourseGrabManager());
    server.listen(handle);
  });

  tearDown(() async {
    CourseGrabManager.resetForTest(CourseGrabManager());
    await server.close(force: true);
    PluginConfig.reset();
    CourseSelectCache.I.clear();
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

  testWidgets('满员重试前重新拉教学班，并用新的 do_jxb_id 提交', (tester) async {
    tester.view.physicalSize = const Size(1080, 1900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await waitFor(tester, () => find.text('高等数学').evaluate().isNotEmpty);

    await tester.tap(find.text('高等数学').first);
    await waitFor(tester, () => find.text('高等数学01班').evaluate().isNotEmpty);
    expect(sectionCount, 1);

    await tester.tap(find.widgetWithText(FilledButton, '抢课'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '开始抢课'));
    await tester.pump();

    await waitFor(tester, () => selectTokens.length >= 2);
    await waitFor(
      tester,
      () => find.textContaining('选课成功').evaluate().isNotEmpty,
    );

    // 展开课程时读了一次教学班；首次提交与满员重试提交前各重新读一次。
    expect(sectionCount, 3);
    expect(selectTokens, ['TOKEN2', 'TOKEN3']);
    // 初始读取 + 首次提交前核对已选 + 成功后校验 + 页面收到成功通知刷新；满员重试不重读已选。
    expect(selectedCount, 4);
    expect(selectControls, [
      'KZ-S2',
      'KZ-S3',
    ], reason: '每次重试都要用最近一次教学班响应里的控制值，不能沿用展开时的 KZ-S1');

    // 真 HTTP 客户端会把回池的空闲连接留 15 秒；测试收尾时推进假时钟让它释放，
    // 否则 fake_async 的 pending timer 检查会报错（页面本身已经结束抢课）。
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
  });
}
