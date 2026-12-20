import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_course_select/course_select_page.dart';
import 'package:plugin_course_select/course_select_text.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String _javaHex = '5FFC37309753BE77E065E2219BB20201';
const String _otherHex = 'AABBCCDDEEFF00112233445566778899';

void main() {
  late HttpServer server;
  var selectedMode = 'ok';
  var pageMode = 'normal';
  var selectedCalls = 0;
  var offersCalls = 0;
  var sectionsCalls = 0;
  var lastKeyword = '';
  var lastOffersCount = 0;

  Map<String, Object?> selectedRow(
    String courseId,
    String name, {
    String? jxbId,
  }) => {
    'do_jxb_id': 'TOKEN-$courseId',
    'jxb_id':
        jxbId ??
        '5FFC${courseId.hashCode.toRadixString(16).padLeft(28, '0').substring(0, 28)}',
    'kch_id': courseId,
    'kcmc': name,
    'jxbmc': '',
    'jsxm': '王老师',
    'sksj': '周一1-2节',
    'jxdd': '一教A101',
  };

  Map<String, Object?> sectionRow(
    String jxbId,
    String token,
    String teacher, {
    String name = '',
    String time = '周一1-2节',
  }) => {
    'jxb_id': jxbId,
    'do_jxb_id': token,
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
      offersCalls++;
      lastKeyword = '${params['filter_list[0]'] ?? ''}';
      final start = int.tryParse('${params['kspage'] ?? ''}') ?? 1;
      final List<Map<String, Object?>> rows;
      if (pageMode == 'allSelected') {
        if (start > 1) {
          rows = [
            {
              'kch_id': 'K051',
              'kcmc': '未选新增课程',
              'jxbrl': 73,
              'yxzrs': 74,
              'sksj': '周五5-6节',
              'jxdd': '一教A101',
            },
          ];
        } else {
          rows = [
            for (var i = 1; i <= 50; i++)
              {
                'kch_id': 'K${i.toString().padLeft(3, '0')}',
                'kcmc': '课程${i.toString().padLeft(2, '0')}',
                'jxbrl': 73,
                'yxzrs': 74,
                'sksj': '周一1-2节',
                'jxdd': '一教A101',
              },
          ];
        }
      } else {
        final keyword = '${params['filter_list[0]'] ?? ''}';
        rows =
            [
                  {
                    'kch_id': 'K001',
                    'kcmc': 'JAVA程序设计',
                    'jxbrl': 73,
                    'yxzrs': 74,
                    'sksj': '周一1-2节',
                    'jxdd': '一教A101',
                  },
                  {
                    'kch_id': 'K002',
                    'kcmc': '大学英语',
                    'jxbrl': 40,
                    'yxzrs': 50,
                    'sksj': '周二3-4节',
                    'jxdd': '二教B202',
                  },
                  {
                    'kch_id': 'K003',
                    'kcmc': '数据结构',
                    'jxbrl': 30,
                    'yxzrs': 45,
                    'sksj': '周三5-6节',
                    'jxdd': '三教C303',
                  },
                ]
                .where(
                  (row) =>
                      keyword.isEmpty || '${row['kcmc']}'.contains(keyword),
                )
                .toList();
      }
      lastOffersCount = rows.length;
      req.response.write(
        jsonEncode({
          'ok': true,
          'data': {'tmpList': rows},
        }),
      );
    } else if (path == '/api/campus-open/course-select/sections') {
      sectionsCalls++;
      final courseId = '${params['kch_id'] ?? ''}';
      final rows = courseId == 'K001'
          ? [
              sectionRow(_javaHex, 'JAVA-SUBMIT-TOKEN', '王老师'),
              sectionRow(_otherHex, 'OTHER-SUBMIT-TOKEN', '王老师'),
            ]
          : [
              sectionRow(
                'ENGLISH-HEX-1234567890ABCDEF',
                'ENGLISH-SUBMIT-TOKEN',
                '赵老师',
                name: '大学英语01班',
              ),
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
        final List<Map<String, Object?>> rows;
        if (pageMode == 'allSelected') {
          rows = [
            for (var i = 1; i <= 50; i++)
              selectedRow(
                'K${i.toString().padLeft(3, '0')}',
                '课程${i.toString().padLeft(2, '0')}',
              ),
          ];
        } else {
          rows = [selectedRow('K001', 'JAVA程序设计', jxbId: _javaHex)];
        }
        req.response.write(
          jsonEncode({
            'ok': true,
            'data': {'tmpList': rows},
          }),
        );
      }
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
    selectedMode = 'ok';
    pageMode = 'normal';
    selectedCalls = 0;
    offersCalls = 0;
    sectionsCalls = 0;
    lastKeyword = '';
    lastOffersCount = 0;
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
    expect(
      done(),
      isTrue,
      reason:
          '等待超时 offersCalls=$offersCalls rows=$lastOffersCount keyword=$lastKeyword sections=$sectionsCalls',
    );
  }

  Future<void> useLargeWindow(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 1900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
  }

  Future<void> waitForSearchReady(WidgetTester tester) async {
    await waitFor(
      tester,
      () =>
          tester
              .widget<FilledButton>(find.widgetWithText(FilledButton, '搜索'))
              .onPressed !=
          null,
    );
  }

  Future<void> openCourse(WidgetTester tester, String title) async {
    final finder = find.text(title).last;
    await tester.ensureVisible(finder);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(finder);
    await tester.pump();
  }

  Future<void> finishPage(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
  }

  testWidgets('已选课程在收起与展开态可辨识，只看未选隐藏整门且筛选跨搜索保留', (tester) async {
    await useLargeWindow(tester);
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await waitFor(
      tester,
      () =>
          offersCalls == 1 &&
          selectedCalls == 1 &&
          find.text('已选').evaluate().isNotEmpty,
    );
    await waitForSearchReady(tester);
    expect(find.text('JAVA程序设计'), findsOneWidget);
    expect(find.text('大学英语'), findsOneWidget);
    expect(find.text('数据结构'), findsOneWidget);
    expect(find.text('已选'), findsOneWidget, reason: '仅已选课程卡片显示已选标记');

    await openCourse(tester, 'JAVA程序设计');
    await waitFor(
      tester,
      () => sectionsCalls == 1 && find.text('已选其他教学班').evaluate().isNotEmpty,
    );
    expect(find.textContaining('5FFC3730'), findsNothing);
    expect(find.textContaining('AABBCCDD'), findsNothing);
    expect(find.text('教学班'), findsNWidgets(2), reason: '内部 ID 没有可读编号时回退通用名称');
    expect(find.text('已选'), findsNWidgets(2), reason: '已选课程卡片 + 精确已选教学班');
    expect(find.text('已选其他教学班'), findsOneWidget);
    final grabs = tester
        .widgetList<FilledButton>(find.widgetWithText(FilledButton, '抢课'))
        .toList();
    expect(grabs, hasLength(2));
    expect(grabs.every((button) => button.onPressed == null), isTrue);

    final chip = find.widgetWithText(FilterChip, '只看未选');
    await tester.tap(chip);
    await tester.pump();
    expect(tester.widget<FilterChip>(chip).selected, isTrue);
    expect(find.text('JAVA程序设计'), findsNothing, reason: '整门已选课程从非抢课范围隐藏');
    expect(find.text('已选'), findsNothing);
    expect(find.text('已选其他教学班'), findsNothing);
    expect(find.text('大学英语'), findsOneWidget);
    expect(find.text('数据结构'), findsOneWidget);

    await tester.tap(chip);
    await tester.pump();
    expect(tester.widget<FilterChip>(chip).selected, isFalse);
    expect(find.text('JAVA程序设计'), findsOneWidget);
    expect(find.text('已选'), findsNWidgets(2));
    expect(find.text('已选其他教学班'), findsOneWidget, reason: '关筛选后已选课程仍应有明确标识');

    await tester.tap(chip);
    await tester.pump();
    expect(tester.widget<FilterChip>(chip).selected, isTrue);
    expect(find.text('JAVA程序设计'), findsNothing);

    await tester.enterText(find.byType(TextField), '大学');
    await tester.tap(find.widgetWithText(FilledButton, '搜索'));
    await tester.pump();
    await waitFor(
      tester,
      () => offersCalls == 2 && find.text('大学英语').evaluate().isNotEmpty,
    );
    await waitForSearchReady(tester);
    expect(
      tester.widget<FilterChip>(chip).selected,
      isTrue,
      reason: '搜索不重置只看未选',
    );
    expect(find.text('数据结构'), findsNothing);
    expect(find.text('JAVA程序设计'), findsNothing);

    await finishPage(tester);
  });

  testWidgets('已选读取不完整时不把课程当未选，重试成功后才隐藏并标记', (tester) async {
    selectedMode = 'fail';
    await useLargeWindow(tester);
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await waitFor(
      tester,
      () =>
          offersCalls == 1 &&
          selectedCalls == 1 &&
          find.textContaining('没有完整读到').evaluate().isNotEmpty,
    );
    await waitForSearchReady(tester);
    expect(find.text('JAVA程序设计'), findsOneWidget);
    expect(find.text('已选'), findsNothing);
    final chip = find.widgetWithText(FilterChip, '只看未选');
    await tester.tap(chip);
    await tester.pump();
    expect(find.text('JAVA程序设计'), findsOneWidget, reason: '未知已选不谎报为未选');
    expect(find.text('大学英语'), findsOneWidget);
    expect(find.textContaining('没有完整读到'), findsOneWidget);

    final retry = find.widgetWithText(TextButton, '重试');
    await waitFor(
      tester,
      () => tester.widget<TextButton>(retry).onPressed != null,
    );
    selectedMode = 'ok';
    await tester.tap(retry);
    await tester.pump();
    await waitFor(
      tester,
      () => selectedCalls == 2 && find.text('JAVA程序设计').evaluate().isEmpty,
    );
    expect(tester.widget<FilterChip>(chip).selected, isTrue);
    expect(find.text('大学英语'), findsOneWidget);
    expect(find.textContaining('没有完整读到'), findsNothing);

    await tester.tap(chip);
    await tester.pump();
    expect(find.text('JAVA程序设计'), findsOneWidget);
    expect(find.text('已选'), findsOneWidget);
    await finishPage(tester);
  });

  testWidgets('当前页全部已选时给出提示并保留加载更多，加载后显示未选新增', (tester) async {
    pageMode = 'allSelected';
    await useLargeWindow(tester);
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await waitFor(
      tester,
      () =>
          offersCalls == 1 &&
          selectedCalls == 1 &&
          find.text('已选').evaluate().isNotEmpty,
    );
    await waitForSearchReady(tester);
    final chip = find.widgetWithText(FilterChip, '只看未选');
    await tester.tap(chip);
    await tester.pump();
    await waitFor(tester, () => find.text('当前结果均已选').evaluate().isNotEmpty);
    expect(find.text('课程01'), findsNothing);
    expect(find.text('未选新增课程'), findsNothing);
    final loadMore = find.widgetWithText(TextButton, '加载更多');
    expect(loadMore, findsOneWidget);
    expect(tester.widget<TextButton>(loadMore).onPressed, isNotNull);

    await tester.ensureVisible(loadMore);
    await tester.tap(loadMore);
    await tester.pump();
    await waitFor(
      tester,
      () => offersCalls == 2 && find.text('未选新增课程').evaluate().isNotEmpty,
    );
    expect(tester.widget<FilterChip>(chip).selected, isTrue);
    expect(find.text('当前结果均已选'), findsNothing);
    expect(find.text('加载更多'), findsNothing);
    await finishPage(tester);
  });
}
