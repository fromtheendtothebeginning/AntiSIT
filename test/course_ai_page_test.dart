import 'dart:async';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_course_select/course_ai_page.dart';
import 'package:plugin_course_select/course_ai_markdown.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _AiFeature extends FeaturePlugin {
  const _AiFeature();

  @override
  String get id => PluginIds.ai;

  @override
  String get name => 'AI';

  @override
  String get description => '测试用 AI 能力';
}

class _FakeAi implements AiCapability {
  _FakeAi({
    required this.reply,
    this.reasoningChunks = const [],
    this.textChunks = const [],
    this.gate,
    this.streamError,
    this.textBeforeGate = false,
  });

  final AiChatReply reply;
  final List<String> reasoningChunks;
  final List<String> textChunks;
  final Completer<void>? gate;
  final Object? streamError;
  final bool textBeforeGate;
  int streamCalls = 0;

  @override
  Future<void> load() async {}

  @override
  bool get available => true;

  @override
  Future<AiChatReply> chatWithTools(
    List<AiChatMessage> messages, {
    List<AiToolSpec> tools = const [],
    int? maxTokens,
  }) async => reply;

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
    streamCalls++;
    if (streamError != null) throw streamError!;
    for (final chunk in reasoningChunks) {
      onReasoning?.call(chunk);
    }
    if (gate != null) {
      if (textBeforeGate) {
        for (final chunk in textChunks) {
          onText?.call(chunk);
        }
      }
      await gate!.future;
      if (!textBeforeGate) {
        for (final chunk in textChunks) {
          onText?.call(chunk);
        }
      }
    } else {
      for (final chunk in textChunks) {
        onText?.call(chunk);
      }
    }
    return reply;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late PluginRegistry previous;

  setUp(() {
    previous = PluginRegistry.I;
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() {
    PluginRegistry.I = previous;
  });

  void useAi(_FakeAi ai) {
    PluginRegistry.I = PluginRegistry(
      features: const [_AiFeature()],
      capabilities: {PluginIds.ai: ai},
    );
  }

  Future<void> waitFor(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 120 && !done(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(done(), isTrue, reason: '等待超时');
  }

  Widget page() => const MaterialApp(
    home: CourseAiPage(
      scopes: [],
      selected: [],
      selectedComplete: true,
      selectedErr: null,
    ),
  );

  testWidgets('AI 回复 Markdown 流式显示，思考过程默认折叠可展开', (tester) async {
    tester.view.physicalSize = const Size(1080, 1900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final gate = Completer<void>();
    final ai = _FakeAi(
      reply: const AiChatReply(
        text: '**推荐**：先抢周三课程',
        reasoning: '先看时间冲突',
        usedTools: true,
      ),
      reasoningChunks: const ['先看', '时间冲突'],
      textChunks: const ['**推荐**', '：先抢周三课程'],
      gate: gate,
    );
    useAi(ai);
    await tester.pumpWidget(page());
    await tester.pump();
    await tester.enterText(find.byType(TextField), '**帮我抢课**');
    await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
    await tester.pump();

    expect(find.text('**帮我抢课**'), findsOneWidget);
    bool hasMarkdown(String fragment) => tester
        .widgetList<CourseAiMarkdown>(find.byType(CourseAiMarkdown))
        .any((w) => w.data.contains(fragment));
    expect(hasMarkdown('**帮我抢课**'), isFalse, reason: '用户消息不按 Markdown 渲染');

    await waitFor(tester, () => find.text('思考过程').evaluate().isNotEmpty);
    expect(ai.streamCalls, 1);
    expect(hasMarkdown('先看时间冲突'), isFalse, reason: '思考过程默认折叠');
    expect(
      tester.widget<TextField>(find.byType(TextField)).enabled,
      isFalse,
      reason: '流式期间输入框禁用',
    );

    await tester.tap(find.text('思考过程'));
    await tester.pump();
    expect(hasMarkdown('先看时间冲突'), isTrue);

    gate.complete();
    await tester.pump();
    await waitFor(tester, () => hasMarkdown('**推荐**'));
    await waitFor(
      tester,
      () => tester.widget<TextField>(find.byType(TextField)).enabled == true,
    );
    expect(find.text('**推荐**：先抢周三课程'), findsNothing);
    expect(hasMarkdown('**推荐**：先抢周三课程'), isTrue);
    expect(hasMarkdown('先看时间冲突'), isTrue, reason: '展开状态在流式结束后保留');

    await tester.tap(find.text('思考过程'));
    await tester.pump();
    expect(hasMarkdown('先看时间冲突'), isFalse);
  });

  testWidgets('AI 失败时结束转圈并显示错误，输入框恢复可用', (tester) async {
    tester.view.physicalSize = const Size(1080, 1900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    useAi(
      _FakeAi(
        reply: const AiChatReply(text: 'x', usedTools: true),
        streamError: Exception('模拟失败'),
      ),
    );
    await tester.pumpWidget(page());
    await tester.pump();
    await tester.enterText(find.byType(TextField), '帮我抢课');
    await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
    await tester.pump();
    await waitFor(
      tester,
      () => tester.widget<TextField>(find.byType(TextField)).enabled == true,
    );

    expect(find.textContaining('AI 这次没有完成分析'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('新开会话后可在历史会话里恢复旧会话', (tester) async {
    tester.view.physicalSize = const Size(1080, 1900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    bool hasMarkdown(String fragment) => tester
        .widgetList<CourseAiMarkdown>(find.byType(CourseAiMarkdown))
        .any((w) => w.data.contains(fragment));

    useAi(_FakeAi(reply: const AiChatReply(text: '第一次回答', usedTools: true)));
    await tester.pumpWidget(page());
    await tester.pump();
    await tester.enterText(find.byType(TextField), '第一个问题');
    await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
    await tester.pump();
    await waitFor(tester, () => hasMarkdown('第一次回答'));

    await tester.tap(find.byIcon(Icons.add_comment_outlined));
    await tester.pump();
    await waitFor(tester, () => find.text('第一个问题').evaluate().isEmpty);
    expect(find.textContaining('告诉我你想抢的课程'), findsOneWidget);

    useAi(_FakeAi(reply: const AiChatReply(text: '第二次回答', usedTools: true)));
    await tester.enterText(find.byType(TextField), '第二个问题');
    await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
    await tester.pump();
    await waitFor(tester, () => hasMarkdown('第二次回答'));

    await tester.tap(find.byIcon(Icons.history_rounded));
    await tester.pumpAndSettle();
    expect(find.text('第一个问题'), findsOneWidget);
    expect(find.text('第二个问题'), findsWidgets);
    await tester.tap(find.text('第一个问题'));
    await tester.pumpAndSettle();
    await waitFor(tester, () => hasMarkdown('第一次回答'));
    expect(find.text('第一个问题'), findsOneWidget);
    expect(find.text('第二个问题'), findsNothing);
  });

  testWidgets('停止生成立即恢复输入并显示已停止，不显示失败', (tester) async {
    tester.view.physicalSize = const Size(1080, 1900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final gate = Completer<void>();
    final ai = _FakeAi(
      reply: const AiChatReply(text: '最终回答', reasoning: '思考', usedTools: true),
      reasoningChunks: const ['思考中'],
      textChunks: const ['半截'],
      gate: gate,
    );
    useAi(ai);
    await tester.pumpWidget(page());
    await tester.pump();
    await tester.enterText(find.byType(TextField), '帮我抢课');
    await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
    await tester.pump();
    await waitFor(tester, () => find.text('思考过程').evaluate().isNotEmpty);
    expect(find.byIcon(Icons.stop_rounded), findsOneWidget);

    await tester.tap(find.byIcon(Icons.stop_rounded));
    await tester.pump();
    expect(find.byIcon(Icons.arrow_upward_rounded), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isTrue);
    expect(find.textContaining('已停止本次生成'), findsOneWidget);
    expect(find.textContaining('AI 这次没有完成分析'), findsNothing);

    gate.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('AI 这次没有完成分析'), findsNothing);
    expect(find.textContaining('已停止本次生成'), findsOneWidget);
  });

  testWidgets('用户向上滚动后，流式完成不再强制跳到底部', (tester) async {
    tester.view.physicalSize = const Size(1080, 1900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final gate = Completer<void>();
    final longText = List.generate(
      80,
      (i) => '第 $i 行内容，用来撑出可滚动的长回答',
    ).join('\n');
    useAi(
      _FakeAi(
        reply: AiChatReply(text: longText, usedTools: true),
        textChunks: [longText],
        gate: gate,
        textBeforeGate: true,
      ),
    );
    await tester.pumpWidget(page());
    await tester.pump();
    await tester.enterText(find.byType(TextField), '长回答');
    await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
    await tester.pump();
    await waitFor(
      tester,
      () => tester
          .widgetList<CourseAiMarkdown>(find.byType(CourseAiMarkdown))
          .any((w) => w.data.contains('第 79 行内容')),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    final scrollable = tester.state<ScrollableState>(
      find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(scrollable.position.maxScrollExtent, greaterThan(100));
    await tester.drag(find.byType(ListView), const Offset(0, 400));
    await tester.pump();
    final afterDrag = scrollable.position.pixels;
    expect(scrollable.position.maxScrollExtent - afterDrag, greaterThan(32));

    await tester.pump(const Duration(milliseconds: 100));
    expect(
      scrollable.position.maxScrollExtent - scrollable.position.pixels,
      greaterThan(32),
    );
    gate.complete();
    await tester.pump();
    await waitFor(
      tester,
      () => tester.widget<TextField>(find.byType(TextField)).enabled == true,
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      scrollable.position.maxScrollExtent - scrollable.position.pixels,
      greaterThan(32),
      reason: '跟随关闭后完成回答不应跳到底部',
    );
  });

  testWidgets('历史会话弹层与底部输入栏为不透明背景', (tester) async {
    tester.view.physicalSize = const Size(1080, 1900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    useAi(_FakeAi(reply: const AiChatReply(text: '回答', usedTools: true)));
    await tester.pumpWidget(page());
    await tester.pump();

    final bar = tester.widget<Container>(
      find.byKey(const ValueKey('course-ai-input-bar')),
    );
    final barColor = (bar.decoration as BoxDecoration).color!;
    expect(barColor.toARGB32() >> 24, 0xFF, reason: '输入栏不透底');

    await tester.tap(find.byIcon(Icons.history_rounded));
    await tester.pumpAndSettle();
    final sheet = tester.widget<BottomSheet>(find.byType(BottomSheet));
    expect(sheet.backgroundColor, isNotNull);
    expect(sheet.backgroundColor!.toARGB32() >> 24, 0xFF, reason: '历史会话弹层不透底');
  });
}
