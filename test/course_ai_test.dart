import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_course_select/course_ai_service.dart';

class _FakeAi implements AiCapability {
  _FakeAi(this.replies);

  final List<AiChatReply> replies;
  final List<List<AiChatMessage>> seenMessages = [];
  List<AiToolSpec> seenTools = const [];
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
  }) async {
    seenMessages.add([...messages]);
    seenTools = tools;
    return replies[index++];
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
}
