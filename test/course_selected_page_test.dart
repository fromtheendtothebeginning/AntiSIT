import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_course_select/course_selected_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoIdleHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return super.createHttpClient(context)
      ..idleTimeout = const Duration(milliseconds: 200);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late HttpServer server;
  late String baseUrl;
  late List<Map<String, dynamic>> selectedRows;
  late List<Map<String, dynamic>> rejectedRows;
  Map<String, List<Map<String, dynamic>>>? selectedRowsByScope;
  late List<Map<String, dynamic>> dropBodies;
  late List<Map<String, dynamic>> selectedSubClassRows;
  late List<Map<String, dynamic>> selectedSubClassBodies;
  var selectedHits = 0;
  var rejectedHits = 0;
  int? rejectedFailStatus;
  int? rejectedFailFromHit;
  String? failSelectedXnm;
  Completer<void>? selectedResponseGate;
  Completer<void>? rejectedResponseGate;
  var dropHits = 0;
  var subClassHits = 0;
  var subClassFail = false;
  var dropBehavior = 'success';
  Completer<void>? dropGate;

  const scope = CourseScope(
    id: 's1',
    name: '主修选课',
    params: {'xkxnm': '2025', 'xkxqm': '12'},
  );
  const scope2 = CourseScope(
    id: 's2',
    name: '通识选课',
    params: {'xkxnm': '2026', 'xkxqm': '12'},
  );

  Map<String, dynamic> row(
    String token,
    String jxb,
    String kch,
    String name,
    String teacher,
  ) => {
    'do_jxb_id': token,
    'jxb_id': jxb,
    'kch_id': kch,
    'kcmc': name,
    'jsxm': teacher,
    'sksj': '周一1-2节{第1-16周}',
    'jxdd': 'A101',
    'xf': '3',
    'xkxnm': '2025',
    'xkxqm': '12',
    'txbsfrl': '1',
    'ztbj': '1',
    'ztmc': '已选上',
  };

  setUp(() async {
    HttpOverrides.global = _NoIdleHttpOverrides();
    ApiClient.I.resetForTest();
    SharedPreferences.setMockInitialValues({});
    SecureStore.I = MemorySecureStore();
    CourseSelectCache.I.clear();
    await AppState.I.load();
    AppState.I
      ..demo = false
      ..mode = AppMode.server
      ..token = 'server-token'
      ..serverUrl = ''
      ..creds = (CampusCreds()
        ..studentId = '25110001'
        ..password = 'unified-pw');
    selectedRows = [
      row('TOKEN-1', 'JXB-1', 'K001', '高等数学', '王老师'),
      row('TOKEN-2', 'JXB-2', 'K002', '大学英语', '李老师'),
    ];
    rejectedRows = [];
    selectedRowsByScope = null;
    dropBodies = [];
    selectedSubClassRows = [];
    selectedSubClassBodies = [];
    selectedHits = 0;
    rejectedHits = 0;
    rejectedFailStatus = null;
    rejectedFailFromHit = null;
    failSelectedXnm = null;
    selectedResponseGate = null;
    rejectedResponseGate = null;
    dropHits = 0;
    subClassHits = 0;
    subClassFail = false;
    dropBehavior = 'success';
    dropGate = null;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    baseUrl = 'http://127.0.0.1:${server.port}';
    AppState.I.serverUrl = baseUrl;
    server.listen((req) async {
      final text = await utf8.decoder.bind(req).join();
      final body = text.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(text) as Map<String, dynamic>;
      final path = req.uri.path;
      final params = (body['params'] as Map?)?.cast<String, dynamic>() ?? {};
      req.response.headers.contentType = ContentType.json;
      if (path == '/api/campus-open/course-select/selected') {
        selectedHits++;
        final gate = selectedResponseGate;
        if (gate != null) await gate.future;
        if (failSelectedXnm != null && params['xkxnm'] == failSelectedXnm) {
          req.response.statusCode = 500;
          req.response.write(jsonEncode({'detail': 'mock 轮次读取失败'}));
        } else {
          final rows = selectedRowsByScope?[params['xkxnm']] ?? selectedRows;
          req.response.write(
            jsonEncode({
              'ok': true,
              'data': {'tmpList': rows},
            }),
          );
        }
      } else if (path == '/api/campus-open/course-select/screened-out') {
        rejectedHits++;
        final gate = rejectedResponseGate;
        if (gate != null) await gate.future;
        if (rejectedFailStatus != null &&
            (rejectedFailFromHit == null ||
                rejectedHits >= rejectedFailFromHit!)) {
          req.response.statusCode = rejectedFailStatus!;
          req.response.write(jsonEncode({'detail': 'mock 筛除查询失败'}));
        } else {
          req.response.write(
            jsonEncode({
              'ok': true,
              'data': {'totalCount': 0, 'totalPage': 0, 'items': rejectedRows},
            }),
          );
        }
      } else if (path == '/api/campus-open/course-select/drop') {
        dropHits++;
        dropBodies.add(params);
        if (dropGate != null) await dropGate!.future;
        String payloadBody = '1';
        var payloadStatus = 200;
        if (dropBehavior == 'success' || dropBehavior == 'unknownRemoved') {
          selectedRows.removeWhere((r) => r['do_jxb_id'] == params['jxb_ids']);
        }
        if (dropBehavior == 'missing') {
          req.response.statusCode = 404;
          req.response.write(jsonEncode({'detail': 'Not Found'}));
        } else {
          if (dropBehavior == 'unknownRemoved' ||
              dropBehavior == 'unknownStill') {
            payloadBody = '';
            payloadStatus = 500;
          } else if (dropBehavior == 'rejected') {
            payloadBody = jsonEncode({'flag': '-1', 'msg': '警告:你正在非法操作！'});
          } else if (dropBehavior == 'session') {
            payloadBody = '';
            payloadStatus = 401;
          }
          req.response.write(
            jsonEncode({
              'ok': true,
              'body': payloadBody,
              'status': payloadStatus,
            }),
          );
        }
      } else if (path ==
          '/api/campus-open/course-select/selected-sub-classes') {
        subClassHits++;
        selectedSubClassBodies.add(params);
        if (subClassFail) {
          req.response.statusCode = 500;
          req.response.write(jsonEncode({'detail': '子教学班读取失败'}));
        } else {
          req.response.write(
            jsonEncode({'ok': true, 'data': selectedSubClassRows}),
          );
        }
      } else {
        req.response.statusCode = 404;
        req.response.write(jsonEncode({'detail': 'not found'}));
      }
      await req.response.close();
    });
  });

  tearDown(() async {
    ApiClient.I.resetForTest();
    await server.close(force: true);
    CourseSelectCache.I.clear();
  });

  Future<void> waitFor(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 160 && !done(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(done(), isTrue, reason: '等待超时');
  }

  Widget page() => const MaterialApp(home: CourseSelectedPage(scope: scope));

  testWidgets('展示已选课程，确认退课后提交一次并移除；取消不提交', (tester) async {
    tester.view.physicalSize = const Size(1080, 1900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    dropGate = Completer<void>();
    await tester.pumpWidget(page());
    await waitFor(tester, () => find.text('高等数学').evaluate().isNotEmpty);
    await waitFor(
      tester,
      () => find.widgetWithText(OutlinedButton, '退课').evaluate().length == 2,
    );
    expect(find.text('大学英语'), findsOneWidget);
    expect(find.textContaining('教师：王老师'), findsOneWidget);
    expect(find.textContaining('时间：周一1-2节'), findsWidgets);

    await tester.tap(find.widgetWithText(OutlinedButton, '退课').first);
    await tester.pumpAndSettle();
    expect(find.text('确认退课'), findsOneWidget);
    expect(find.textContaining('确定退掉《高等数学》'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '取消'));
    await tester.pumpAndSettle();
    expect(dropHits, 0);

    await tester.tap(find.widgetWithText(OutlinedButton, '退课').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '退课'));
    await tester.pump();
    await waitFor(tester, () => dropHits == 1);
    final buttons = tester.widgetList<OutlinedButton>(
      find.byType(OutlinedButton),
    );
    expect(
      buttons.every((b) => b.onPressed == null),
      isTrue,
      reason: '退课期间其他退课按钮禁用',
    );
    dropGate!.complete();
    await waitFor(tester, () => find.text('高等数学').evaluate().isEmpty);
    await waitFor(tester, () => dropHits == 1 && selectedHits >= 2);
    await waitFor(
      tester,
      () => find.widgetWithText(OutlinedButton, '退课').evaluate().length == 1,
    );
    expect(find.text('大学英语'), findsOneWidget);
    expect(dropHits, 1);
    expect(dropBodies.single, {
      'kch_id': 'K001',
      'jxb_ids': 'TOKEN-1',
      'xkxnm': '2025',
      'xkxqm': '12',
      'txbsfrl': '1',
    });
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('真实已选行没有 ztbj/ztmc 时按 sxbj 显示选上与待选，不再显示状态未知', (tester) async {
    tester.view.physicalSize = const Size(1080, 1900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    selectedRows = [
      row('TOKEN-1', 'JXB-1', 'K001', '高等数学', '王老师')
        ..remove('ztbj')
        ..remove('ztmc')
        ..['sxbj'] = '1',
      row('TOKEN-2', 'JXB-2', 'K002', '大学英语', '李老师')
        ..remove('ztbj')
        ..remove('ztmc')
        ..['sxbj'] = '0',
    ];
    await tester.pumpWidget(page());
    await waitFor(
      tester,
      () =>
          find.text('高等数学').evaluate().isNotEmpty &&
          find.text('大学英语').evaluate().isNotEmpty,
    );
    expect(find.text('选上'), findsOneWidget);
    expect(find.text('待选'), findsOneWidget);
    expect(find.text('状态未知'), findsNothing);
    await waitFor(
      tester,
      () => find.widgetWithText(OutlinedButton, '退课').evaluate().length == 2,
    );
    expect(
      find.widgetWithText(OutlinedButton, '退课'),
      findsNWidgets(2),
      reason: '已选上与待选且有凭证的课程均可退课',
    );
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('已选课程展示真实教学班名称或编号，不显示退课提交令牌', (tester) async {
    tester.view.physicalSize = const Size(1080, 1900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    selectedRows = [
      row('TOKEN-1', 'JXB-1', 'K001', '高等数学', '王老师'),
      {...row('TOKEN-2', 'JXB-2', 'K002', '大学英语', '李老师'), 'jxbmc': '大学英语01班'},
      {
        'do_jxb_id': 'TOKEN-NO-ID',
        'kch_id': 'K003',
        'kcmc': '无编号课程',
        'ztbj': '1',
      },
    ];
    await tester.pumpWidget(page());
    await waitFor(tester, () => find.text('高等数学').evaluate().isNotEmpty);
    await waitFor(
      tester,
      () => find.widgetWithText(OutlinedButton, '退课').evaluate().length == 3,
    );
    expect(find.text('教学班 JXB-1'), findsOneWidget);
    expect(find.text('大学英语01班'), findsOneWidget);
    expect(find.text('教学班'), findsOneWidget, reason: '缺名称与编号时用通用教学班兜底');
    expect(find.textContaining('TOKEN-'), findsNothing);
    expect(
      find.textContaining('JXB-2'),
      findsNothing,
      reason: '有原始名称时不再重复显示编号',
    );
    expect(find.text('退课'), findsNWidgets(3));
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('窄屏下已选课程的长教学班名称完整换行，不被省略', (tester) async {
    tester.view.physicalSize = const Size(700, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    const sectionName = '2026-2027学年秋季学期本科专业核心课程超长教学班名称示例';
    selectedRows = [
      {
        ...row('TOKEN-LONG', 'JXB-LONG', 'K009', '超长班课程', '周老师'),
        'jxbmc': sectionName,
      },
    ];
    await tester.pumpWidget(page());
    await waitFor(tester, () => find.text('超长班课程').evaluate().isNotEmpty);
    await waitFor(
      tester,
      () => find.widgetWithText(OutlinedButton, '退课').evaluate().isNotEmpty,
    );
    final label = find.text(sectionName);
    expect(label, findsOneWidget);
    final text = tester.widget<Text>(label);
    expect(text.maxLines, isNull);
    expect(text.overflow, isNot(TextOverflow.ellipsis));
    final paragraph = tester.renderObject<RenderParagraph>(label);
    expect(paragraph.didExceedMaxLines, isFalse);
    expect(paragraph.size.height, greaterThan(28), reason: '教学班名称应完整换行');
    expect(find.text('退课'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('结果未确认但重读后已消失：按退课成功处理', (tester) async {
    dropBehavior = 'unknownRemoved';
    await tester.pumpWidget(page());
    await waitFor(tester, () => find.text('高等数学').evaluate().isNotEmpty);
    await waitFor(
      tester,
      () => find.widgetWithText(OutlinedButton, '退课').evaluate().isNotEmpty,
    );
    await tester.tap(find.widgetWithText(OutlinedButton, '退课').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '退课'));
    await waitFor(
      tester,
      () => find.textContaining('退课成功').evaluate().isNotEmpty,
    );
    await waitFor(tester, () => find.text('高等数学').evaluate().isEmpty);
    expect(find.text('大学英语'), findsOneWidget);
    expect(dropHits, 1, reason: '结果不确定时绝不自动重试写请求');
    expect(selectedHits, greaterThanOrEqualTo(2));
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('结果未确认且课程仍在：保留该行并提示刷新核实', (tester) async {
    dropBehavior = 'unknownStill';
    await tester.pumpWidget(page());
    await waitFor(tester, () => find.text('高等数学').evaluate().isNotEmpty);
    await waitFor(
      tester,
      () => find.widgetWithText(OutlinedButton, '退课').evaluate().isNotEmpty,
    );
    await tester.tap(find.widgetWithText(OutlinedButton, '退课').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '退课'));
    await waitFor(
      tester,
      () => find.textContaining('退课结果仍未确认').evaluate().isNotEmpty,
    );
    expect(find.text('高等数学'), findsOneWidget);
    expect(dropHits, 1);
    expect(selectedHits, greaterThanOrEqualTo(2));
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('明确业务失败与会话失效保留课程并提示，不重试', (tester) async {
    dropBehavior = 'rejected';
    await tester.pumpWidget(page());
    await waitFor(tester, () => find.text('高等数学').evaluate().isNotEmpty);
    await waitFor(
      tester,
      () => find.widgetWithText(OutlinedButton, '退课').evaluate().isNotEmpty,
    );
    await tester.tap(find.widgetWithText(OutlinedButton, '退课').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '退课'));
    await waitFor(
      tester,
      () => find.textContaining('退课失败').evaluate().isNotEmpty,
    );
    expect(find.text('高等数学'), findsOneWidget);
    expect(dropHits, 1);

    dropBehavior = 'session';
    await tester.tap(find.widgetWithText(OutlinedButton, '退课').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '退课'));
    await waitFor(
      tester,
      () => find.textContaining('登录状态已失效').evaluate().isNotEmpty,
    );
    expect(find.text('高等数学'), findsOneWidget);
    expect(dropHits, 2);
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('当前行缺少退课凭证时不可退课也不提交', (tester) async {
    selectedRows = [
      {
        'kch_id': 'K003',
        'jxb_id': '',
        'kcmc': '缺凭证课程',
        'jsxm': '赵老师',
        'ztbj': '1',
      },
    ];
    rejectedRows = [
      {'kch': 'K099', 'kcmc': '大学体育', 'jxbmc': '大学体育02班'},
    ];
    await tester.pumpWidget(page());
    await waitFor(tester, () => find.text('缺凭证课程').evaluate().isNotEmpty);
    await waitFor(tester, () => find.text('大学体育').evaluate().isNotEmpty);
    expect(find.widgetWithText(OutlinedButton, '退课'), findsNothing);
    expect(dropHits, 0);
    expect(find.text('缺凭证课程'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('服务端退课接口 404 时明确失败，不误报未确认也不重读', (tester) async {
    dropBehavior = 'missing';
    await tester.pumpWidget(page());
    await waitFor(tester, () => find.text('高等数学').evaluate().isNotEmpty);
    await waitFor(
      tester,
      () => find.widgetWithText(OutlinedButton, '退课').evaluate().isNotEmpty,
    );
    await tester.tap(find.widgetWithText(OutlinedButton, '退课').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '退课'));
    await waitFor(
      tester,
      () => find.textContaining('退课失败：服务器尚未部署退课接口').evaluate().isNotEmpty,
    );
    expect(find.textContaining('结果未确认'), findsNothing);
    expect(dropHits, 1);
    expect(selectedHits, 1, reason: '明确失败不触发结果未确认重读');
    expect(find.text('高等数学'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('含子教学班退课先取子班并一次提交父+子令牌', (tester) async {
    selectedRows = [
      {...row('TOKEN-P', 'JXB-P', 'K010', '普通物理', '王老师'), 'jxbzls': '2'},
    ];
    selectedSubClassRows = [
      {
        'fjxb_id': 'JXB-P',
        'do_jxb_id': 'CHILD-TOKEN-A',
        'xsdm': '00',
        'xsmc': '理论',
        'sksj': '周一1-2节',
      },
      {
        'fjxb_id': 'JXB-P',
        'do_jxb_id': 'CHILD-TOKEN-B',
        'xsdm': '01',
        'xsmc': '实验',
        'sksj': '周三5-6节',
      },
    ];
    await tester.pumpWidget(page());
    await waitFor(tester, () => find.text('普通物理').evaluate().isNotEmpty);
    await waitFor(
      tester,
      () => find.widgetWithText(OutlinedButton, '退课').evaluate().isNotEmpty,
    );
    expect(find.textContaining('含子教学班'), findsOneWidget);
    await tester.tap(find.widgetWithText(OutlinedButton, '退课').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('会一并退掉已选子教学班'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '退课'));
    await waitFor(tester, () => dropHits == 1);
    expect(selectedSubClassBodies.single['jxb_ids'], 'JXB-P');
    expect(dropBodies.single['jxb_ids'], 'TOKEN-P,CHILD-TOKEN-A,CHILD-TOKEN-B');
    expect(dropHits, 1);
    expect(subClassHits, 1);
    await waitFor(
      tester,
      () => find.textContaining('退课成功').evaluate().isNotEmpty,
    );
    await waitFor(tester, () => selectedHits >= 2);
    await waitFor(
      tester,
      () => find.widgetWithText(OutlinedButton, '退课').evaluate().isNotEmpty,
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('读取子教学班失败时绝不发退课请求', (tester) async {
    selectedRows = [
      {...row('TOKEN-P', 'JXB-P', 'K010', '普通物理', '王老师'), 'jxbzls': '2'},
    ];
    subClassFail = true;
    await tester.pumpWidget(page());
    await waitFor(tester, () => find.text('普通物理').evaluate().isNotEmpty);
    await waitFor(
      tester,
      () => find.widgetWithText(OutlinedButton, '退课').evaluate().isNotEmpty,
    );
    await tester.tap(find.widgetWithText(OutlinedButton, '退课').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '退课'));
    await waitFor(
      tester,
      () => find.textContaining('退课失败：').evaluate().isNotEmpty,
    );
    expect(dropHits, 0);
    expect(subClassHits, 1);
    expect(find.textContaining('结果未确认'), findsNothing);
    expect(find.text('普通物理'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('跨轮次平铺选上、待选、被筛；被筛只读且无退课按钮', (tester) async {
    tester.view.physicalSize = const Size(1080, 2200);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    selectedRowsByScope = {
      '2025': [
        row('TOKEN-1', 'JXB-1', 'K001', '高等数学', '王老师'),
        {
          ...row('TOKEN-2', 'JXB-2', 'K002', '大学英语', '李老师'),
          'ztbj': '0',
          'ztmc': '待筛选',
        },
      ],
      '2026': [],
    };
    rejectedRows = [
      {
        'kch': 'K003',
        'kcmc': '大学体育',
        'jxbmc': '大学体育02班',
        'jsxx': '1003/周老师/讲师',
        'sksj': '星期三第3-4节',
        'jxdd': '东操场',
      },
    ];
    await tester.pumpWidget(
      const MaterialApp(home: CourseSelectedPage(scopes: [scope, scope2])),
    );
    await waitFor(tester, () => find.text('大学体育').evaluate().isNotEmpty);
    await waitFor(
      tester,
      () => find.widgetWithText(OutlinedButton, '退课').evaluate().length == 2,
    );
    expect(find.text('选上'), findsOneWidget);
    expect(find.text('待选'), findsOneWidget);
    expect(find.text('被筛'), findsOneWidget);
    expect(find.text('已选课程'), findsOneWidget);
    expect(find.textContaining('主修选课'), findsNothing);
    expect(find.textContaining('通识选课'), findsNothing);
    expect(find.text('大学体育02班'), findsOneWidget);
    expect(find.textContaining('教师：周老师'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, '退课'), findsNWidgets(2));
    final rejectedCard = find.ancestor(
      of: find.text('大学体育'),
      matching: find.byType(AppCard),
    );
    expect(
      find.descendant(
        of: rejectedCard,
        matching: find.widgetWithText(OutlinedButton, '退课'),
      ),
      findsNothing,
    );
    expect(selectedHits, 2);
    expect(rejectedHits, 1);
    expect(dropHits, 0);
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('被筛查询失败时保留已选与待选并暂停退课，重试恢复被筛列表', (tester) async {
    tester.view.physicalSize = const Size(1080, 1900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    rejectedFailStatus = 502;
    rejectedRows = [
      {'kch': 'K003', 'kcmc': '大学体育', 'jxbmc': '大学体育02班'},
    ];
    await tester.pumpWidget(page());
    await waitFor(tester, () => find.text('高等数学').evaluate().isNotEmpty);
    await waitFor(
      tester,
      () => find.textContaining('被筛课程读取失败').evaluate().isNotEmpty,
    );
    expect(find.text('大学英语'), findsOneWidget);
    expect(find.text('选上'), findsNWidgets(2));
    expect(find.text('大学体育'), findsNothing);
    expect(find.textContaining('当前仅展示已读到的课程并暂停退课'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, '退课'), findsNothing);
    expect(rejectedHits, 1);
    rejectedFailStatus = null;
    await tester.tap(find.widgetWithText(TextButton, '重试'));
    await waitFor(tester, () => find.text('大学体育').evaluate().isNotEmpty);
    // 重试同时重读被筛和已选，两者先后顺序不固定。
    await waitFor(tester, () => find.text('高等数学').evaluate().isNotEmpty);
    expect(find.text('被筛'), findsOneWidget);
    expect(find.text('选上'), findsNWidgets(2));
    expect(find.textContaining('被筛课程读取失败'), findsNothing);
    expect(find.widgetWithText(OutlinedButton, '退课'), findsNWidgets(2));
    expect(rejectedHits, 2);
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('没有选课轮次也能只靠筛除查询打开并展示被筛课程', (tester) async {
    tester.view.physicalSize = const Size(1080, 1900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    rejectedRows = [
      {
        'kch': 'K003',
        'kcmc': '大学体育',
        'jxbmc': '大学体育02班',
        'jsxx': '1003/周老师/讲师',
        'sksj': '星期三第3-4节',
        'jxdd': '东操场',
      },
    ];
    await tester.pumpWidget(const MaterialApp(home: CourseSelectedPage()));
    await waitFor(tester, () => find.text('大学体育').evaluate().isNotEmpty);
    expect(find.text('被筛'), findsOneWidget);
    expect(find.text('选上'), findsNothing);
    expect(find.text('大学体育02班'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, '退课'), findsNothing);
    expect(find.textContaining('读取失败'), findsNothing);
    expect(rejectedHits, 1);
    expect(selectedHits, 0);
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('已选请求仍挂起时先显示已返回的被筛课程，随后失败仍保留且保持只读', (tester) async {
    tester.view.physicalSize = const Size(1080, 1900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    selectedResponseGate = Completer<void>();
    failSelectedXnm = '2025';
    rejectedRows = [
      {'kch': 'K003', 'kcmc': '大学体育', 'jxbmc': '大学体育02班'},
    ];
    await tester.pumpWidget(page());
    await waitFor(tester, () => find.text('大学体育').evaluate().isNotEmpty);
    expect(find.text('被筛'), findsOneWidget);
    expect(find.text('高等数学'), findsNothing);
    expect(find.widgetWithText(OutlinedButton, '退课'), findsNothing);
    expect(selectedHits, lessThanOrEqualTo(1));
    expect(rejectedHits, 1);
    selectedResponseGate!.complete();
    await waitFor(
      tester,
      () => find.textContaining('部分选课轮次读取失败').evaluate().isNotEmpty,
    );
    expect(find.text('大学体育'), findsOneWidget);
    expect(find.text('高等数学'), findsNothing);
    expect(find.widgetWithText(OutlinedButton, '退课'), findsNothing);
    expect(find.textContaining('当前已暂停退课'), findsOneWidget);
    expect(selectedHits, 1);
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('结果未确认时任一来源核对不完整都不报退课成功，保留待核对课程', (tester) async {
    tester.view.physicalSize = const Size(1080, 1900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    dropBehavior = 'unknownRemoved';
    rejectedFailStatus = 502;
    rejectedFailFromHit = 2;
    await tester.pumpWidget(page());
    await waitFor(
      tester,
      () => find.widgetWithText(OutlinedButton, '退课').evaluate().isNotEmpty,
    );
    await tester.tap(find.widgetWithText(OutlinedButton, '退课').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '退课'));
    await waitFor(
      tester,
      () => find.textContaining('退课结果未确认，刷新已选列表失败').evaluate().isNotEmpty,
    );
    expect(find.textContaining('被筛课程'), findsWidgets);
    expect(find.textContaining('退课成功'), findsNothing);
    expect(find.text('高等数学'), findsOneWidget, reason: '核对快照不完整时保留待核对课程');
    expect(dropHits, 1, reason: '核对失败绝不重发退课写请求');
    expect(rejectedHits, 2);
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('部分轮次读取失败时展示成功轮次并整页只读降级', (tester) async {
    tester.view.physicalSize = const Size(1080, 1900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    selectedRowsByScope = {
      '2025': [row('TOKEN-1', 'JXB-1', 'K001', '高等数学', '王老师')],
      '2026': [],
    };
    failSelectedXnm = '2026';
    rejectedRows = [
      {'kch': 'K003', 'kcmc': '大学体育', 'jxbmc': '大学体育02班'},
    ];
    await tester.pumpWidget(
      const MaterialApp(home: CourseSelectedPage(scopes: [scope, scope2])),
    );
    await waitFor(tester, () => find.text('高等数学').evaluate().isNotEmpty);
    await waitFor(tester, () => find.text('大学体育').evaluate().isNotEmpty);
    await waitFor(
      tester,
      () => find.textContaining('部分选课轮次读取失败').evaluate().isNotEmpty,
    );
    expect(find.textContaining('当前已暂停退课'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, '退课'), findsNothing);
    expect(find.text('高等数学'), findsOneWidget);
    expect(find.text('大学体育'), findsOneWidget);
    expect(find.text('被筛'), findsOneWidget);
    expect(find.text('大学英语'), findsNothing);
    expect(selectedHits, 2);
    expect(rejectedHits, 1);
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('下拉刷新强刷已选和筛除状态，不复用旧列表', (tester) async {
    tester.view.physicalSize = const Size(1080, 1900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(page());
    await waitFor(tester, () => find.text('高等数学').evaluate().isNotEmpty);
    await waitFor(
      tester,
      () => find.widgetWithText(OutlinedButton, '退课').evaluate().length == 2,
    );
    expect(find.text('选上'), findsNWidgets(2));
    selectedRows = [
      {
        ...row('TOKEN-2', 'JXB-2', 'K002', '大学英语', '李老师'),
        'ztbj': '0',
        'ztmc': '待筛选',
      },
    ];
    rejectedRows = [
      {'kch': 'K001', 'kcmc': '高等数学', 'jxbmc': '高等数学01班'},
    ];
    final pull = tester
        .state<RefreshIndicatorState>(find.byType(RefreshIndicator))
        .show();
    await waitFor(tester, () => find.text('被筛').evaluate().isNotEmpty);
    await pull;
    await tester.pump();
    await waitFor(
      tester,
      () => find.widgetWithText(OutlinedButton, '退课').evaluate().isNotEmpty,
    );
    expect(find.text('高等数学'), findsOneWidget);
    expect(find.text('被筛'), findsOneWidget);
    expect(find.text('待选'), findsOneWidget);
    expect(find.text('选上'), findsNothing);
    expect(selectedHits, 2);
    expect(rejectedHits, 2);
    expect(find.widgetWithText(OutlinedButton, '退课'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('按最终合并状态筛选选上、待选、已筛除与未知，切回全部恢复且不重拉接口', (tester) async {
    tester.view.physicalSize = const Size(1080, 1900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    selectedRows = [
      row('TOKEN-1', 'JXB-1', 'K001', '高等数学', '王老师'),
      {
        ...row('TOKEN-2', 'JXB-2', 'K002', '大学英语', '李老师'),
        'ztbj': '0',
        'ztmc': '待筛选',
      },
      {...row('', 'JXB-3', 'K004', '大学物理', '赵老师'), 'ztbj': '', 'ztmc': ''},
    ];
    rejectedRows = [
      {'kch': 'K009', 'kcmc': '大学体育', 'jxbmc': '大学体育02班'},
    ];
    await tester.pumpWidget(page());
    await waitFor(
      tester,
      () =>
          find.text('高等数学').evaluate().isNotEmpty &&
          find.text('大学体育').evaluate().isNotEmpty,
    );
    Finder filter(String name) =>
        find.byKey(ValueKey('selected-status-filter-$name'));
    expect(filter('all'), findsOneWidget);
    for (final name in ['高等数学', '大学英语', '大学物理', '大学体育']) {
      expect(find.text(name), findsOneWidget);
    }

    await tester.tap(filter('pending'));
    await tester.pump();
    expect(find.text('大学英语'), findsOneWidget);
    expect(find.text('高等数学'), findsNothing);
    expect(find.text('大学物理'), findsNothing);
    expect(find.text('大学体育'), findsNothing);

    await tester.tap(filter('rejected'));
    await tester.pump();
    expect(find.text('大学体育'), findsOneWidget);
    expect(find.text('大学英语'), findsNothing);
    expect(find.textContaining('大学体育02班'), findsOneWidget);

    await tester.tap(filter('unknown'));
    await tester.pump();
    expect(find.text('大学物理'), findsOneWidget);
    expect(find.text('大学体育'), findsNothing);
    expect(find.widgetWithText(OutlinedButton, '退课'), findsNothing);

    await tester.tap(filter('accepted'));
    await tester.pump();
    expect(find.text('高等数学'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, '退课'), findsOneWidget);

    await tester.tap(filter('all'));
    await tester.pump();
    for (final name in ['高等数学', '大学英语', '大学物理', '大学体育']) {
      expect(find.text(name), findsOneWidget);
    }
    expect(selectedHits, 1);
    expect(rejectedHits, 1);
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('只读降级时仍可按已读到的状态筛选，空结果不冒充来源成功', (tester) async {
    tester.view.physicalSize = const Size(1080, 1900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    rejectedFailStatus = 502;
    await tester.pumpWidget(page());
    await waitFor(
      tester,
      () =>
          find.text('高等数学').evaluate().isNotEmpty &&
          find.textContaining('被筛课程读取失败').evaluate().isNotEmpty,
    );
    expect(find.widgetWithText(OutlinedButton, '退课'), findsNothing);
    await tester.tap(
      find.byKey(const ValueKey('selected-status-filter-rejected')),
    );
    await tester.pump();
    expect(find.text('高等数学'), findsNothing);
    expect(find.text('大学英语'), findsNothing);
    expect(find.text('已读到的课程中没有「已筛除」状态的课程'), findsOneWidget);
    expect(find.textContaining('被筛课程读取失败'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('selected-status-filter-all')));
    await tester.pump();
    expect(find.text('高等数学'), findsOneWidget);
    expect(find.text('大学英语'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, '退课'), findsNothing);
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('刷新期间保持状态筛选，刷新后按最新合并状态重算', (tester) async {
    tester.view.physicalSize = const Size(1080, 1900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(page());
    await waitFor(
      tester,
      () =>
          find.text('高等数学').evaluate().isNotEmpty &&
          find.widgetWithText(OutlinedButton, '退课').evaluate().length == 2,
    );
    await tester.tap(
      find.byKey(const ValueKey('selected-status-filter-pending')),
    );
    await tester.pump();
    expect(find.text('高等数学'), findsNothing);
    expect(find.text('大学英语'), findsNothing);
    expect(find.text('已读到的课程中没有「待筛选」状态的课程'), findsOneWidget);

    selectedRows = [
      {
        ...row('TOKEN-2', 'JXB-2', 'K002', '大学英语', '李老师'),
        'ztbj': '0',
        'ztmc': '待筛选',
      },
    ];
    rejectedRows = [
      {'kch': 'K001', 'kcmc': '高等数学', 'jxbmc': '高等数学01班'},
    ];
    final pull = tester
        .state<RefreshIndicatorState>(find.byType(RefreshIndicator))
        .show();
    await waitFor(
      tester,
      () =>
          selectedHits == 2 &&
          rejectedHits == 2 &&
          find.text('大学英语').evaluate().isNotEmpty,
    );
    await pull;
    await tester.pump();
    expect(
      tester
          .widget<ChoiceChip>(
            find.byKey(const ValueKey('selected-status-filter-pending')),
          )
          .selected,
      isTrue,
    );
    expect(find.text('高等数学'), findsNothing, reason: '刷新后已变为被筛，不属于待筛选');
    expect(find.text('大学英语'), findsOneWidget);
    expect(find.text('待选'), findsOneWidget);
    expect(find.textContaining('已读到的课程中没有'), findsNothing);
    expect(find.widgetWithText(OutlinedButton, '退课'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 300));
  });
}
