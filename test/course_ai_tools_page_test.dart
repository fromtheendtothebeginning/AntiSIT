import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_course_select/course_ai_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoIdleHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return super.createHttpClient(context)
      ..idleTimeout = const Duration(milliseconds: 200);
  }
}

class _AiFeature extends FeaturePlugin {
  const _AiFeature();

  @override
  String get id => PluginIds.ai;

  @override
  String get name => 'AI';

  @override
  String get description => '测试用 AI 能力';
}

class _QueuedAi implements AiCapability {
  _QueuedAi(this.replies);

  final List<AiChatReply> replies;
  int index = 0;

  @override
  Future<void> load() async {}

  @override
  bool get available => true;

  @override
  Future<AiChatReply> chatWithTools(
    List<AiChatMessage> messages, {
    List<AiToolSpec> tools = const [],
    int? maxTokens,
  }) async => replies[index++];

  @override
  Future<AiChatReply> chatWithToolsStream(
    List<AiChatMessage> messages, {
    List<AiToolSpec> tools = const [],
    int? maxTokens,
    String reasoningEffort = '',
    AiCancelToken? cancel,
    void Function(String delta)? onText,
    void Function(String delta)? onReasoning,
  }) async {
    final reply = replies[index++];
    if (reply.reasoning.isNotEmpty) onReasoning?.call(reply.reasoning);
    if (reply.text.isNotEmpty) onText?.call(reply.text);
    return reply;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late HttpServer server;
  late String baseUrl;
  late PluginRegistry previous;
  var offerHits = 0;
  Completer<void>? offerGate;

  const scope = CourseScope(
    id: 's1',
    name: '主修选课',
    params: {'kklxdm': '1', 'xkxnm': '2025', 'xkxqm': '12'},
  );

  setUp(() async {
    previous = PluginRegistry.I;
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
    offerHits = 0;
    offerGate = null;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    baseUrl = 'http://127.0.0.1:${server.port}';
    AppState.I.serverUrl = baseUrl;
    server.listen((req) async {
      final text = await utf8.decoder.bind(req).join();
      if (text.isNotEmpty) jsonDecode(text);
      req.response.headers.contentType = ContentType.json;
      if (req.uri.path == '/api/campus-open/course-select/offers') {
        offerHits++;
        if (offerGate != null) await offerGate!.future;
        req.response.write(
          jsonEncode({
            'ok': true,
            'data': {
              'tmpList': [
                {
                  'kch_id': 'K001',
                  'kcmc': '高等数学',
                  'jsxm': '王老师',
                  'sksj': '周一1-2节{第1-16周}',
                  'jxdd': 'A101',
                  'xf': '3',
                  'jxbrl': '60',
                  'yxzrs': '59',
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
    });
  });

  tearDown(() async {
    PluginRegistry.I = previous;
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

  Widget page() => const MaterialApp(
    home: CourseAiPage(
      scopes: [scope],
      selected: [],
      selectedComplete: true,
      selectedErr: null,
    ),
  );

  testWidgets('工具调用运行中自动展开，批次结束自动收起，可再展开看参数与结果', (tester) async {
    tester.view.physicalSize = const Size(1080, 1900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    offerGate = Completer<void>();
    PluginRegistry.I = PluginRegistry(
      features: const [_AiFeature()],
      capabilities: {
        PluginIds.ai: _QueuedAi([
          const AiChatReply(
            usedTools: true,
            toolCalls: [
              AiToolCall(
                id: 'c1',
                name: 'list_all_courses',
                argumentsJson: '{}',
              ),
            ],
          ),
          const AiChatReply(text: '已找到课程。', usedTools: true),
        ]),
      },
    );
    await tester.pumpWidget(page());
    await tester.pump();
    await tester.enterText(find.byType(TextField), '有哪些课');
    await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
    await waitFor(tester, () => find.text('正在执行 1 个操作').evaluate().isNotEmpty);
    expect(find.textContaining('读取全部可选课程'), findsOneWidget);
    await waitFor(tester, () => offerHits == 1);
    expect(offerHits, 1);

    offerGate!.complete();
    await waitFor(tester, () => find.text('已执行 1 个操作').evaluate().isNotEmpty);
    await waitFor(
      tester,
      () => tester.widget<TextField>(find.byType(TextField)).enabled == true,
    );
    expect(find.text('已找到课程。'), findsOneWidget);
    expect(find.textContaining('读取全部可选课程'), findsNothing, reason: '批次结束自动收起');

    await tester.tap(find.text('已执行 1 个操作'));
    await tester.pump();
    expect(find.textContaining('读取全部可选课程'), findsOneWidget);
    await tester.tap(find.textContaining('读取全部可选课程'));
    await tester.pump();
    expect(find.text('参数'), findsOneWidget);
    expect(find.text('结果'), findsOneWidget);
    expect(find.textContaining('高等数学'), findsWidgets);
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('失败的工具调用在结束后收起，点开可看错误信息', (tester) async {
    tester.view.physicalSize = const Size(1080, 1900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    PluginRegistry.I = PluginRegistry(
      features: const [_AiFeature()],
      capabilities: {
        PluginIds.ai: _QueuedAi([
          const AiChatReply(
            usedTools: true,
            toolCalls: [
              AiToolCall(
                id: 'p1',
                name: 'propose_plan',
                argumentsJson: '{"actions":[]}',
              ),
            ],
          ),
          const AiChatReply(text: '没有合适方案。', usedTools: true),
        ]),
      },
    );
    await tester.pumpWidget(
      const MaterialApp(
        home: CourseAiPage(
          scopes: [],
          selected: [],
          selectedComplete: true,
          selectedErr: null,
        ),
      ),
    );
    await tester.pump();
    await tester.enterText(find.byType(TextField), '给个方案');
    await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
    await waitFor(
      tester,
      () => find.text('已执行 1 个操作 · 1 个失败').evaluate().isNotEmpty,
    );
    expect(find.textContaining('提交抢课方案'), findsNothing);
    await tester.tap(find.text('已执行 1 个操作 · 1 个失败'));
    await tester.pump();
    await tester.tap(find.textContaining('提交抢课方案'));
    await tester.pump();
    expect(find.text('结果'), findsOneWidget);
    expect(find.textContaining('至少需要一个待抢教学班'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 300));
  });
}
