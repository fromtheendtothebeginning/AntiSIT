import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_course_select/course_select_page.dart';
import 'package:plugin_course_select/course_select_page_cache.dart';
import 'package:plugin_course_select/course_select_text.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 抢课页持久缓存：先显示缓存，再自动刷新 / 手动刷新 / 失败保留。
void main() {
  late HttpServer server;
  var scopesCalls = 0;
  var offersCalls = 0;
  var selectedCalls = 0;
  var sectionsCalls = 0;
  var offersVersion = 1;
  var failOffers = false;
  var failSelected = false;
  Completer<void>? offersGate;

  Future<void> handle(HttpRequest req) async {
    final path = req.uri.path;
    await utf8.decoder.bind(req).join();
    req.response.headers.contentType = ContentType.json;
    if (path == '/api/campus-open/course-select/scopes/index') {
      scopesCalls++;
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
      offersCalls++;
      final gate = offersGate;
      if (gate != null) await gate.future;
      if (failOffers) {
        req.response.statusCode = 500;
        req.response.write(jsonEncode({'detail': 'offers down'}));
      } else {
        final name = offersVersion == 1 ? '高等数学' : '高等数学（新）';
        final selectedCount = offersVersion == 1 ? 60 : 12;
        req.response.write(
          jsonEncode({
            'ok': true,
            'data': {
              'tmpList': [
                {
                  'kch_id': 'K001',
                  'kcmc': name,
                  'jxbrl': 60,
                  'yxzrs': selectedCount,
                  'sksj': '周一1-2节',
                  'jxdd': 'A101',
                },
              ],
            },
          }),
        );
      }
    } else if (path == '/api/campus-open/course-select/sections') {
      sectionsCalls++;
      req.response.write(
        jsonEncode({
          'ok': true,
          'data': {
            'tmpList': [
              {
                'jxb_id': 'JXB1',
                'do_jxb_id': 'T1',
                'jxbmc': '高等数学01班',
                'jsxm': '李老师',
              },
            ],
          },
        }),
      );
    } else if (path == '/api/campus-open/course-select/selected') {
      selectedCalls++;
      if (failSelected) {
        req.response.statusCode = 500;
        req.response.write(jsonEncode({'detail': 'selected down'}));
      } else {
        req.response.write(
          jsonEncode({
            'ok': true,
            'data': {
              'tmpList': [
                {
                  'kch_id': 'K001',
                  'jxb_id': 'JXB1',
                  'kcmc': '高等数学',
                  'jsxm': '李老师',
                },
              ],
            },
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
      ..username = '25110001'
      ..creds = (CampusCreds()
        ..studentId = '25110001'
        ..password = 'unified-pw')
      ..serverUrl = 'http://127.0.0.1:${server.port}'
      ..autoRefreshTools = true;
    scopesCalls = 0;
    offersCalls = 0;
    selectedCalls = 0;
    sectionsCalls = 0;
    offersVersion = 1;
    failOffers = false;
    failSelected = false;
    offersGate = null;
  });

  tearDown(() async {
    offersGate?.complete();
    offersGate = null;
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

  Future<void> waitForCache(WidgetTester tester) async {
    for (var i = 0; i < 300; i++) {
      final ok = await tester.runAsync(() async {
        final scopes = await CourseSelectPageCache.readScopes();
        final selected = await CourseSelectPageCache.readSelected();
        if (scopes == null || scopes.scopes.isEmpty || selected == null) {
          return false;
        }
        final view = await CourseSelectPageCache.readScopeView(
          scopes.scopes.first,
        );
        return view != null &&
            view.offers.isNotEmpty &&
            view.expanded != null &&
            view.sections != null &&
            view.sections!.isNotEmpty &&
            selected.values.any((list) => list.isNotEmpty);
      });
      if (ok == true) return;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(false, isTrue, reason: '缓存写入超时');
  }

  Future<void> useLargeWindow(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 1900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
  }

  Future<void> openCourse(WidgetTester tester, String name) async {
    final finder = find.text(name).last;
    await tester.ensureVisible(finder);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(finder);
    await tester.pump();
  }

  bool allGrabDisabled(WidgetTester tester) {
    final buttons = tester
        .widgetList<FilledButton>(find.widgetWithText(FilledButton, '抢课'))
        .toList();
    return buttons.isNotEmpty && buttons.every((b) => b.onPressed == null);
  }

  Future<void> loadFirstCache(WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await waitFor(tester, () => find.text('高等数学').evaluate().isNotEmpty);
    await openCourse(tester, '高等数学');
    await waitFor(tester, () => find.text('高等数学01班').evaluate().isNotEmpty);
    await waitForCache(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
  }

  test('页面缓存保留教学班真实编号', () {
    const offer = CourseOffer(
      id: 'K001',
      name: '形势与政策（2）',
      teacher: '',
      time: '',
      location: '',
      credit: '',
      capacity: null,
      selected: null,
      scopeId: 'zf-0-01',
      raw: {},
    );
    const sections = [
      CourseSection(
        id: '2650889',
        courseId: 'K001',
        name: '',
        teacher: '李华',
        time: '周三',
        location: 'A101',
        capacity: 40,
        selected: 20,
        raw: {'jxb_id': '2650889', 'do_jxb_id': 'TOKEN-2'},
      ),
      CourseSection(
        id: '2650890',
        courseId: 'K001',
        name: '',
        teacher: '张明',
        time: '周四',
        location: 'A102',
        capacity: 50,
        selected: 30,
        raw: {'jxb_id': '2650890', 'do_jxb_id': 'TOKEN-5'},
      ),
    ];
    const view = CachedScopeView(
      offers: [offer],
      expanded: 'zf-0-01|K001',
      sections: sections,
    );
    final restored = CachedScopeView.fromJson(
      jsonDecode(jsonEncode(view.toJson())),
    );
    expect(restored!.sections!.map((s) => s.id), ['2650889', '2650890']);
    expect(restored.sections!.map((s) => s.teachingClassNumber), [
      '2650889',
      '2650890',
    ]);
    expect(restored.sections!.first.toJson().containsKey('ordinal'), isFalse);
  });

  test('旧缓存 hasMore=true 视为不完整不恢复，完整旧缓存仍兼容', () {
    const offer = CourseOffer(
      id: 'K001',
      name: '高等数学',
      teacher: '',
      time: '',
      location: '',
      credit: '',
      capacity: null,
      selected: null,
      scopeId: 'zf-0-01',
      raw: {},
    );
    final legacy = <String, dynamic>{
      'offers': [offer.toJson()],
      'hasMore': true,
      'expanded': null,
      'sections': null,
    };
    expect(CachedScopeView.fromJson(legacy), isNull);
    final complete = <String, dynamic>{...legacy, 'hasMore': false};
    final restored = CachedScopeView.fromJson(complete);
    expect(restored, isNotNull);
    expect(restored!.offers.single.name, '高等数学');
    expect(restored.toJson().containsKey('hasMore'), isFalse);
  });

  testWidgets('重开页面先显示轮次课程已选和展开教学班，再自动刷新', (tester) async {
    await useLargeWindow(tester);
    await loadFirstCache(tester);

    offersVersion = 2;
    offersGate = Completer<void>();
    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await waitFor(tester, () => offersCalls >= 2);
    expect(find.text('高等数学'), findsOneWidget);
    expect(find.text('高等数学01班'), findsOneWidget);
    expect(find.text('已满 60/60'), findsOneWidget);
    expect(allGrabDisabled(tester), isTrue);

    offersGate!.complete();
    offersGate = null;
    await waitFor(tester, () => find.text('高等数学（新）').evaluate().isNotEmpty);
    expect(find.text('高等数学'), findsNothing);
    expect(find.text('已选 12/60'), findsOneWidget);
    await waitFor(
      tester,
      () => find.byIcon(Icons.schedule_rounded).evaluate().isNotEmpty,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
  });

  testWidgets('缓存完整且关闭自动刷新时不发请求，手动刷新才联网', (tester) async {
    await useLargeWindow(tester);
    AppState.I.autoRefreshTools = false;
    await loadFirstCache(tester);
    final baseScopes = scopesCalls;
    final baseOffers = offersCalls;
    final baseSelected = selectedCalls;
    final baseSections = sectionsCalls;

    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await waitFor(tester, () => find.text('高等数学').evaluate().isNotEmpty);
    await waitFor(tester, () => find.text('高等数学01班').evaluate().isNotEmpty);
    await tester.pump(const Duration(milliseconds: 500));
    expect(scopesCalls, baseScopes);
    expect(offersCalls, baseOffers);
    expect(selectedCalls, baseSelected);
    expect(sectionsCalls, baseSections);
    expect(find.byIcon(Icons.schedule_rounded), findsOneWidget);
    expect(allGrabDisabled(tester), isTrue);

    offersVersion = 2;
    await tester.tap(find.byIcon(Icons.refresh_rounded));
    await tester.pump();
    await waitFor(tester, () => find.text('高等数学（新）').evaluate().isNotEmpty);
    await waitFor(tester, () => selectedCalls > baseSelected);
    await waitFor(tester, () => sectionsCalls > baseSections);
    expect(scopesCalls, greaterThan(baseScopes));
    expect(offersCalls, greaterThan(baseOffers));
    expect(selectedCalls, greaterThan(baseSelected));
    expect(sectionsCalls, greaterThan(baseSections));
    await waitFor(
      tester,
      () => find.byIcon(Icons.schedule_rounded).evaluate().isNotEmpty,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
  });

  testWidgets('刷新失败时保留缓存课程和已选并显示失败状态', (tester) async {
    await useLargeWindow(tester);
    AppState.I.autoRefreshTools = false;
    await loadFirstCache(tester);
    final baseOffers = offersCalls;

    await tester.pumpWidget(const MaterialApp(home: CourseSelectPage()));
    await waitFor(tester, () => find.text('高等数学').evaluate().isNotEmpty);
    await waitFor(tester, () => find.text('高等数学01班').evaluate().isNotEmpty);
    failOffers = true;
    failSelected = true;
    await tester.tap(find.byIcon(Icons.refresh_rounded));
    await tester.pump();
    await waitFor(
      tester,
      () => find.byIcon(Icons.cloud_off_outlined).evaluate().isNotEmpty,
    );
    await waitFor(
      tester,
      () => find.textContaining('没有完整读到').evaluate().isNotEmpty,
    );
    expect(offersCalls, greaterThan(baseOffers));
    expect(find.text('高等数学'), findsOneWidget);
    expect(find.text('高等数学01班'), findsOneWidget);
    expect(allGrabDisabled(tester), isTrue);
    expect(find.textContaining('没有完整读到'), findsWidgets);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
  });
}
