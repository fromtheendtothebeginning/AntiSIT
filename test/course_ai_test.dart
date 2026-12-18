import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_course_select/course_ai_service.dart';

class _FakeAi implements AiCapability {
  _FakeAi(this.replies, {this.emitChunks = false, this.emitCallbacks = true});

  final List<AiChatReply> replies;
  final bool emitChunks;
  final bool emitCallbacks;
  final List<List<AiChatMessage>> seenMessages = [];
  List<AiToolSpec> seenTools = const [];
  int index = 0;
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
  }) async {
    seenMessages.add([...messages]);
    seenTools = tools;
    return replies[index++];
  }

  void _emit(String value, void Function(String)? callback) {
    if (callback == null || value.isEmpty) return;
    if (!emitChunks || value.length < 2) {
      callback(value);
      return;
    }
    final mid = value.length ~/ 2;
    callback(value.substring(0, mid));
    callback(value.substring(mid));
  }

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
    seenMessages.add([...messages]);
    seenTools = tools;
    final reply = replies[index++];
    if (emitCallbacks) {
      _emit(reply.reasoning, onReasoning);
      _emit(reply.text, onText);
    }
    return reply;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final selected = CoursePlanEntry(
    key: 'selected:s1|sec1|高数',
    scopeId: 's1',
    offerId: 'o1',
    sectionId: 'sec1',
    name: '高数',
    kind: CoursePlanKind.selected,
    rawTime: '周一1-2节{第1-16周}',
    meetings: parseCourseMeetings('周一1-2节{第1-16周}'),
  );

  test('工具循环只暴露只读与提方案工具，并回填工具结果', () async {
    final ai = _FakeAi([
      const AiChatReply(
        usedTools: true,
        toolCalls: [
          AiToolCall(
            id: 'call-1',
            name: 'get_selection_state',
            argumentsJson: '{}',
          ),
        ],
      ),
      const AiChatReply(text: '已选高数，没有其他建议。', usedTools: true),
    ]);
    final runner = CourseAiRunner(
      ai: ai,
      scopes: const [],
      selected: [selected],
      selectedComplete: true,
      selectedErr: null,
    );

    final result = await runner.generate('帮我看看已选');

    expect(result.proposal, isNull);
    expect(result.text, '已选高数，没有其他建议。');
    expect(ai.seenTools.map((t) => t.name).toSet(), {
      'get_selection_state',
      'list_all_courses',
      'search_courses',
      'list_sections',
      'propose_plan',
    });
    expect(
      ai.seenTools.where(
        (t) => t.name == 'select_course' || t.name == 'drop_course',
      ),
      isEmpty,
    );
    final toolMsg = ai.seenMessages.last.where((m) => m.role == 'tool').single;
    expect(toolMsg.toolCallId, 'call-1');
    expect(toolMsg.content, contains('高数'));
    expect(toolMsg.content, contains('"selected_complete":true'));
  });

  test('拒绝未查询过的课程 id，不生成可执行方案', () async {
    final ai = _FakeAi([
      const AiChatReply(
        usedTools: true,
        toolCalls: [
          AiToolCall(
            id: 'call-1',
            name: 'propose_plan',
            argumentsJson:
                '{"summary":"x","actions":[{"offerId":"fake","sectionId":"fake-sec"}]}',
          ),
        ],
      ),
      const AiChatReply(text: '找不到这门课。', usedTools: true),
    ]);
    final runner = CourseAiRunner(
      ai: ai,
      scopes: const [],
      selected: [selected],
      selectedComplete: true,
      selectedErr: null,
    );

    final result = await runner.generate('抢假课');

    expect(result.proposal, isNull);
    expect(result.text, '找不到这门课。');
    final toolMsg = ai.seenMessages.last.where((m) => m.role == 'tool').single;
    expect(toolMsg.content, contains('不在已查询结果里'));
  });

  test('AI 提供商不支持工具时降级为纯文本且不给方案', () async {
    final ai = _FakeAi([const AiChatReply(text: '我无法使用工具。', usedTools: false)]);
    final runner = CourseAiRunner(
      ai: ai,
      scopes: const [],
      selected: [selected],
      selectedComplete: true,
      selectedErr: null,
    );

    final result = await runner.generate('帮我选课');
    expect(result.proposal, isNull);
    expect(result.text, '我无法使用工具。');
  });

  test('流式输出：文本增量按轮重置，思考过程跨轮累积', () async {
    final ai = _FakeAi([
      const AiChatReply(
        text: '先查一下。',
        reasoning: '第一轮思考',
        usedTools: true,
        toolCalls: [
          AiToolCall(
            id: 'call-1',
            name: 'get_selection_state',
            argumentsJson: '{}',
          ),
        ],
      ),
      const AiChatReply(
        text: '建议先抢周三晚上的通识课。',
        reasoning: '第二轮思考',
        usedTools: true,
      ),
    ], emitChunks: true);
    final runner = CourseAiRunner(
      ai: ai,
      scopes: const [],
      selected: [selected],
      selectedComplete: true,
      selectedErr: null,
    );

    final events = <String>[];
    final result = await runner.generate(
      '帮我抢课',
      onText: (delta) => events.add('T:$delta'),
      onReasoning: (delta) => events.add('R:$delta'),
      onTextReset: () => events.add('RESET'),
    );

    expect(ai.streamCalls, 2);
    expect(result.text, '建议先抢周三晚上的通识课。');
    expect(result.reasoning, '第一轮思考第二轮思考');
    final reset = events.indexOf('RESET');
    expect(reset, greaterThan(0));
    final firstRoundText = events
        .sublist(0, reset)
        .where((e) => e.startsWith('T:'));
    final secondRoundText = events
        .sublist(reset + 1)
        .where((e) => e.startsWith('T:'));
    expect(firstRoundText, isNotEmpty);
    expect(firstRoundText.join().replaceAll('T:', ''), contains('先查一下。'));
    expect(
      secondRoundText.join().replaceAll('T:', ''),
      contains('建议先抢周三晚上的通识课。'),
    );
    expect(
      events.where((e) => e.startsWith('R:')).join().replaceAll('R:', ''),
      '第一轮思考第二轮思考',
    );
  });

  test('端点不回调增量时补发完整文本与思考，且不重复', () async {
    final ai = _FakeAi([
      const AiChatReply(text: '完整回答', reasoning: '完整思考', usedTools: true),
    ], emitCallbacks: false);
    final runner = CourseAiRunner(
      ai: ai,
      scopes: const [],
      selected: [selected],
      selectedComplete: true,
      selectedErr: null,
    );
    final texts = <String>[];
    final reasonings = <String>[];

    final result = await runner.generate(
      '帮我看看',
      onText: texts.add,
      onReasoning: reasonings.add,
    );

    expect(texts, ['完整回答']);
    expect(reasonings, ['完整思考']);
    expect(result.text, '完整回答');
    expect(result.reasoning, '完整思考');
  });
}
