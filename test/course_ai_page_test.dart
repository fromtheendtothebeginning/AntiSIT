import 'dart:async';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_course_select/course_ai_page.dart';
import 'package:plugin_course_select/course_ai_markdown.dart';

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
  });

  final AiChatReply reply;
  final List<String> reasoningChunks;
  final List<String> textChunks;
  final Completer<void>? gate;
  final Object? streamError;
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
    void Function(String delta)? onText,
    void Function(String delta)? onReasoning,
  }) async {
    streamCalls++;
    if (streamError != null) throw streamError!;
    for (final chunk in reasoningChunks) {
      onReasoning?.call(chunk);
    }
    if (gate != null) await gate!.future;
    for (final chunk in textChunks) {
      onText?.call(chunk);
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
}
