import 'dart:async';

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
  final List<String> seenEfforts = [];
  final List<int?> seenMaxTokens = [];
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
    AiCancelToken? cancel,
    void Function(String delta)? onText,
    void Function(String delta)? onReasoning,
  }) async {
    streamCalls++;
    seenEfforts.add(reasoningEffort);
    seenMaxTokens.add(maxTokens);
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

class _StreamCancelAi implements AiCapability {
  final Completer<void> started = Completer<void>();

  @override
  Future<void> load() async {}

  @override
  bool get available => true;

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
    onText?.call('已经说了一半');
    started.complete();
    await cancel!.whenCancelled;
    throw const AiCancelledException();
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
      'get_screened_courses',
      'list_all_courses',
      'search_courses',
      'list_sections',
      'get_class_timetable',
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

  test('下一轮提问会带上上一轮 assistant、工具调用与工具结果', () async {
    final ai = _FakeAi([
      const AiChatReply(
        text: '先查看已选。',
        usedTools: true,
        toolCalls: [
          AiToolCall(
            id: 'call-1',
            name: 'get_selection_state',
            argumentsJson: '{}',
          ),
        ],
      ),
      const AiChatReply(text: '已选高数。', usedTools: true),
      const AiChatReply(text: '好的，继续抢周三通识。', usedTools: true),
    ]);
    final runner = CourseAiRunner(
      ai: ai,
      scopes: const [],
      selected: [selected],
      selectedComplete: true,
      selectedErr: null,
    );

    await runner.generate('我现在选了什么？');
    await runner.generate('那帮我推荐一门');

    final messages = ai.seenMessages.last;
    expect(messages.map((m) => m.role).toList(), [
      'system',
      'user',
      'assistant',
      'tool',
      'assistant',
      'user',
    ]);
    expect(messages[1].content, '我现在选了什么？');
    expect(messages[2].toolCalls.single.id, 'call-1');
    expect(messages[3].toolCallId, 'call-1');
    expect(messages[3].content, contains('高数'));
    expect(messages[4].content, '已选高数。');
    expect(messages[5].content, '那帮我推荐一门');
    expect(ai.seenMaxTokens, [8192, 8192, 8192]);
    expect(runner.history.map((m) => m.role).toList(), [
      'user',
      'assistant',
      'tool',
      'assistant',
      'user',
      'assistant',
    ]);
  });

  test('上下文按完整 user 轮次裁剪，保留最近轮次与工具配对', () async {
    final oldQuestion = '旧问题${List.filled(30000, '旧').join()}';
    final oldAnswer = '旧回答${List.filled(30000, '答').join()}';
    final ai = _FakeAi([const AiChatReply(text: '新回答', usedTools: true)]);
    final runner = CourseAiRunner(
      ai: ai,
      scopes: const [],
      selected: [selected],
      selectedComplete: true,
      selectedErr: null,
      history: [
        AiChatMessage.user(oldQuestion),
        AiChatMessage.assistant(oldAnswer),
        AiChatMessage.user('最近问题'),
        AiChatMessage.assistant(
          '查一下',
          toolCalls: const [
            AiToolCall(
              id: 'call-1',
              name: 'get_selection_state',
              argumentsJson: '{}',
            ),
          ],
        ),
        AiChatMessage.tool('call-1', '{"ok":true}'),
        AiChatMessage.assistant('最近回答'),
      ],
    );

    await runner.generate('新问题');

    final messages = ai.seenMessages.single;
    expect(messages.first.role, 'system');
    expect(messages.map((m) => m.content), isNot(contains(oldQuestion)));
    expect(messages.map((m) => m.content), isNot(contains(oldAnswer)));
    expect(messages.map((m) => m.role).toList(), [
      'system',
      'user',
      'assistant',
      'tool',
      'assistant',
      'user',
    ]);
    expect(messages[1].content, '最近问题');
    expect(messages[2].toolCalls.single.id, 'call-1');
    expect(messages[3].toolCallId, 'call-1');
    expect(messages[4].content, '最近回答');
    expect(messages[5].content, '新问题');
  });

  test('截断时清掉部分文本，关闭思考重试，且不执行截断轮工具调用', () async {
    final ai = _FakeAi([
      const AiChatReply(
        text: '半截回答',
        finishReason: 'length',
        usedTools: true,
        toolCalls: [
          AiToolCall(
            id: 'call-bad',
            name: 'get_selection_state',
            argumentsJson: '{}',
          ),
        ],
      ),
      const AiChatReply(text: '完整回答', usedTools: true),
    ]);
    final runner = CourseAiRunner(
      ai: ai,
      scopes: const [],
      selected: [selected],
      selectedComplete: true,
      selectedErr: null,
    );
    final texts = <String>[];
    final toolEvents = <CourseAiToolEvent>[];
    var resets = 0;

    final result = await runner.generate(
      '帮我',
      onText: texts.add,
      onTextReset: () {
        resets++;
        texts.clear();
      },
      onToolEvent: toolEvents.add,
    );

    expect(ai.seenEfforts, ['', 'none']);
    expect(resets, 1);
    expect(texts.join(), '完整回答');
    expect(toolEvents, isEmpty);
    expect(ai.seenMessages.length, 2);
    expect(ai.seenMessages.last.any((m) => m.role == 'tool'), isFalse);
    expect(result.text, '完整回答');
    expect(runner.history.any((m) => m.content.contains('半截回答')), isFalse);
    expect(runner.history.last.role, 'assistant');
    expect(runner.history.last.content, '完整回答');
  });

  test('关闭思考重试后仍截断，抛出明确截断异常且不污染历史', () async {
    final ai = _FakeAi([
      const AiChatReply(text: '半截一', finishReason: 'length', usedTools: true),
      const AiChatReply(text: '半截二', finishReason: 'length', usedTools: true),
    ]);
    final runner = CourseAiRunner(
      ai: ai,
      scopes: const [],
      selected: [selected],
      selectedComplete: true,
      selectedErr: null,
    );

    await expectLater(
      runner.generate('帮我', onTextReset: () {}),
      throwsA(isA<AiTruncatedException>()),
    );
    expect(ai.seenEfforts, ['', 'none']);
    expect(runner.history.map((m) => m.role).toList(), ['user']);
    expect(runner.history.any((m) => m.content.contains('半截')), isFalse);
  });

  test('流式生成被取消时保留已生成的部分文本', () async {
    final ai = _StreamCancelAi();
    final token = AiCancelToken();
    final runner = CourseAiRunner(
      ai: ai,
      scopes: const [],
      selected: [selected],
      selectedComplete: true,
      selectedErr: null,
    );

    final future = runner.generate('帮我', cancel: token);
    await ai.started.future;
    token.cancel();
    await expectLater(future, throwsA(isA<AiCancelledException>()));

    expect(runner.history.map((m) => m.role).toList(), ['user', 'assistant']);
    expect(runner.history.last.content, '已经说了一半');
  });

  test('工具执行中取消会给整批 tool_calls 补齐中断结果', () async {
    final ai = _FakeAi([
      const AiChatReply(
        usedTools: true,
        toolCalls: [
          AiToolCall(
            id: 'c1',
            name: 'get_selection_state',
            argumentsJson: '{}',
          ),
          AiToolCall(
            id: 'c2',
            name: 'get_selection_state',
            argumentsJson: '{}',
          ),
        ],
      ),
    ]);
    final token = AiCancelToken();
    final runner = CourseAiRunner(
      ai: ai,
      scopes: const [],
      selected: [selected],
      selectedComplete: true,
      selectedErr: null,
    );

    await expectLater(
      runner.generate(
        '中断',
        cancel: token,
        onToolEvent: (event) {
          if (event.phase == CourseAiToolPhase.start) token.cancel();
        },
      ),
      throwsA(isA<AiCancelledException>()),
    );

    final history = runner.history;
    expect(history.map((m) => m.role).toList(), [
      'user',
      'assistant',
      'tool',
      'tool',
    ]);
    expect(history[1].toolCalls.length, 2);
    expect(history[2].toolCallId, 'c1');
    expect(history[3].toolCallId, 'c2');
    expect(history[2].content, contains('用户已中断本次分析'));
    expect(history[3].content, contains('用户已中断本次分析'));
  });

  test('轮次耗尽后做结算回答并清理过程文字，内部指令不写入历史', () async {
    final ai = _FakeAi([
      for (var i = 0; i < 8; i++)
        AiChatReply(
          text: '过程${i + 1}',
          usedTools: true,
          toolCalls: [
            AiToolCall(
              id: 'c$i',
              name: 'get_selection_state',
              argumentsJson: '{}',
            ),
          ],
        ),
      const AiChatReply(text: '已确认部分课程，缺少时间条件，请补充想抢的课程名。', usedTools: true),
    ], emitChunks: true);
    final runner = CourseAiRunner(
      ai: ai,
      scopes: const [],
      selected: [selected],
      selectedComplete: true,
      selectedErr: null,
    );
    final texts = <String>[];
    var resets = 0;
    final result = await runner.generate(
      '帮我找通识课',
      onText: texts.add,
      onTextReset: () {
        resets++;
        texts.clear();
      },
    );

    expect(result.text, '已确认部分课程，缺少时间条件，请补充想抢的课程名。');
    expect(result.proposal, isNull);
    expect(resets, 8);
    expect(texts.join(), '已确认部分课程，缺少时间条件，请补充想抢的课程名。');
    expect(ai.seenTools.map((t) => t.name).toList(), ['propose_plan']);
    expect(ai.seenMessages.last.last.content, contains('查询预算已用完'));
    expect(runner.history.where((m) => m.role == 'user'), hasLength(1));
    expect(runner.history.any((m) => m.content.contains('查询预算已用完')), isFalse);
    expect(runner.history.last.content, result.text);
  });

  test('结算轮没有给出文字时使用面向用户的兜底说明', () async {
    final ai = _FakeAi([
      for (var i = 0; i < 8; i++)
        AiChatReply(
          usedTools: true,
          toolCalls: [
            AiToolCall(
              id: 'c$i',
              name: 'get_selection_state',
              argumentsJson: '{}',
            ),
          ],
        ),
      const AiChatReply(usedTools: true),
    ]);
    final runner = CourseAiRunner(
      ai: ai,
      scopes: const [],
      selected: [selected],
      selectedComplete: true,
      selectedErr: null,
    );

    final result = await runner.generate('帮我找课');
    expect(result.text, contains('查询预算内'));
    expect(result.text, isNot(contains('分析轮次已用完')));
    expect(result.text, contains('补充课程名'));
  });

  test('结算提案被拒后追加纯文本解释，不再调用查询工具', () async {
    final ai = _FakeAi([
      for (var i = 0; i < 8; i++)
        AiChatReply(
          usedTools: true,
          toolCalls: [
            AiToolCall(
              id: 'c$i',
              name: 'get_selection_state',
              argumentsJson: '{}',
            ),
          ],
        ),
      const AiChatReply(
        text: '尝试提交方案。',
        usedTools: true,
        toolCalls: [
          AiToolCall(
            id: 'p1',
            name: 'propose_plan',
            argumentsJson: '{"actions":[]}',
          ),
        ],
      ),
      const AiChatReply(text: '目前没有可提交的教学班，请补充课程名。', usedTools: true),
    ]);
    final runner = CourseAiRunner(
      ai: ai,
      scopes: const [],
      selected: [selected],
      selectedComplete: true,
      selectedErr: null,
    );
    final events = <CourseAiToolEvent>[];
    final result = await runner.generate('帮我找课', onToolEvent: events.add);

    expect(result.proposal, isNull);
    expect(result.text, '目前没有可提交的教学班，请补充课程名。');
    expect(ai.seenTools, isEmpty);
    expect(events.last.name, 'propose_plan');
    expect(events.last.ok, isFalse);
    expect(events.last.batchDone, isTrue);
  });

  test('思考深度使用白名单档位，非法值回退默认', () async {
    for (final effort in const ['', 'none', 'low', 'medium', 'high']) {
      final ai = _FakeAi([const AiChatReply(text: '好的', usedTools: true)]);
      final runner = CourseAiRunner(
        ai: ai,
        scopes: const [],
        selected: [selected],
        selectedComplete: true,
        selectedErr: null,
        reasoningEffort: effort,
      );
      await runner.generate('帮我');
      expect(ai.seenEfforts, [effort]);
    }
    final invalidAi = _FakeAi([const AiChatReply(text: '好的', usedTools: true)]);
    final invalid = CourseAiRunner(
      ai: invalidAi,
      scopes: const [],
      selected: [selected],
      selectedComplete: true,
      selectedErr: null,
      reasoningEffort: 'ultra',
    );
    await invalid.generate('帮我');
    expect(invalidAi.seenEfforts, ['']);
  });

  test('选择高思考后首次按档位发送，截断降级重试仍自动关闭思考', () async {
    final ai = _FakeAi([
      const AiChatReply(text: '半截', finishReason: 'length', usedTools: true),
      const AiChatReply(text: '完整回答', usedTools: true),
    ]);
    final runner = CourseAiRunner(
      ai: ai,
      scopes: const [],
      selected: [selected],
      selectedComplete: true,
      selectedErr: null,
      reasoningEffort: 'high',
    );
    final result = await runner.generate('帮我');
    expect(ai.seenEfforts, ['high', 'none']);
    expect(result.text, '完整回答');
  });

  test('结算轮沿用所选思考档位', () async {
    final ai = _FakeAi([
      for (var i = 0; i < 8; i++)
        AiChatReply(
          text: '过程${i + 1}',
          usedTools: true,
          toolCalls: [
            AiToolCall(
              id: 'c$i',
              name: 'get_selection_state',
              argumentsJson: '{}',
            ),
          ],
        ),
      const AiChatReply(text: '预算用完，先说明已确认结果。', usedTools: true),
    ]);
    final runner = CourseAiRunner(
      ai: ai,
      scopes: const [],
      selected: [selected],
      selectedComplete: true,
      selectedErr: null,
      reasoningEffort: 'medium',
    );
    final result = await runner.generate('帮我找课');
    expect(result.text, '预算用完，先说明已确认结果。');
    expect(ai.seenEfforts, hasLength(9));
    expect(ai.seenEfforts.every((e) => e == 'medium'), isTrue);
  });

  test('自定义规则附在内置规则之后，不改变只读安全约束且不进入历史', () async {
    final ai = _FakeAi([const AiChatReply(text: '好的', usedTools: true)]);
    final runner = CourseAiRunner(
      ai: ai,
      scopes: const [],
      selected: [selected],
      selectedComplete: true,
      selectedErr: null,
      customRules: '  优先周三晚上的课\n避开张老师  ',
    );
    await runner.generate('帮我');
    final system = ai.seenMessages.single.first;
    expect(system.role, 'system');
    final builtinAt = system.content.indexOf('规则：');
    final customAt = system.content.indexOf('用户自定义规则');
    expect(builtinAt, greaterThanOrEqualTo(0));
    expect(customAt, greaterThan(builtinAt));
    expect(system.content, contains('只能通过工具读取教务数据'));
    expect(system.content, contains('不要包含已经选上的课'));
    expect(system.content, endsWith('优先周三晚上的课\n避开张老师'));
    expect(runner.history.any((m) => m.content.contains('避开张老师')), isFalse);
    expect(ai.seenTools.any((t) => t.name == 'propose_plan'), isTrue);
  });

  test('空白自定义规则不追加区块', () async {
    final ai = _FakeAi([const AiChatReply(text: '好的', usedTools: true)]);
    final runner = CourseAiRunner(
      ai: ai,
      scopes: const [],
      selected: [selected],
      selectedComplete: true,
      selectedErr: null,
      customRules: '  \n  ',
    );
    await runner.generate('帮我');
    expect(ai.seenMessages.single.first.content, isNot(contains('用户自定义规则')));
  });
}
