import 'dart:convert';
import 'dart:io';

import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_course_select/course_ai_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAi implements AiCapability {
  _FakeAi(this.replies);

  final List<AiChatReply> replies;
  final List<List<AiChatMessage>> seenMessages = [];
  List<AiToolSpec> seenTools = const [];
  int index = 0;

  @override
  Future<void> load() async {}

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
    seenMessages.add([...messages]);
    seenTools = tools;
    return replies[index++];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late HttpServer server;
  late String baseUrl;
  var scope1Count = 52;
  var scope2Count = 2;
  final requests = <Map<String, dynamic>>[];

  setUp(() async {
    HttpOverrides.global = null;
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
    scope1Count = 52;
    scope2Count = 2;
    requests.clear();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    baseUrl = 'http://127.0.0.1:${server.port}';
    AppState.I.serverUrl = baseUrl;
    server.listen((req) async {
      final text = await utf8.decoder.bind(req).join();
      final body = text.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(text) as Map<String, dynamic>;
      final params = (body['params'] as Map?)?.cast<String, dynamic>() ?? {};
      final path = req.uri.path;
      requests.add({'path': path, 'params': params});
      req.response.headers.contentType = ContentType.json;
      if (path == '/api/campus-open/course-select/offers') {
        final category = '${params['kklxdm'] ?? ''}';
        final total = category == '2' ? scope2Count : scope1Count;
        final keyword = '${params['filter_list[0]'] ?? ''}'.trim();
        final start = (int.tryParse('${params['kspage'] ?? '1'}') ?? 1) - 1;
        final end = (int.tryParse('${params['jspage'] ?? '50'}') ?? 50);
        final all = <Map<String, Object?>>[];
        for (var i = 1; i <= total; i++) {
          final name = category == '2'
              ? '通识课程${i.toString().padLeft(2, '0')}'
              : '课程${i.toString().padLeft(2, '0')}';
          if (keyword.isNotEmpty && !name.contains(keyword)) continue;
          all.add({
            'kch_id': category == '2'
                ? 'G00$i'
                : 'C${i.toString().padLeft(3, '0')}',
            'kcmc': name,
            'jsxm': '教师$i',
            'jxbrl': '100',
            'yxzrs': '${i % 100}',
          });
        }
        final from = start.clamp(0, all.length);
        final to = end.clamp(from, all.length);
        req.response.write(
          jsonEncode({
            'ok': true,
            'data': {'tmpList': all.sublist(from, to)},
          }),
        );
      } else if (path == '/api/campus-open/course-select/sections') {
        final kch = '${params['kch_id'] ?? ''}';
        req.response.write(
          jsonEncode({
            'ok': true,
            'data': {
              'tmpList': [
                {
                  'jxb_id': 'JXB-$kch',
                  'do_jxb_id': 'TOKEN-$kch',
                  'jxbmc': '01班',
                  'jsxm': '教师',
                  'sksj': '周一 1-2节',
                  'jxdd': 'A101',
                  'jxbrl': '100',
                  'yxzrs': '1',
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
    await server.close(force: true);
    CourseSelectCache.I.clear();
  });

  List<CourseScope> scopes() => const [
    CourseScope(
      id: 's1',
      name: '主修选课',
      params: {'kklxdm': '1', 'xkxnm': '2025', 'xkxqm': '12'},
    ),
    CourseScope(
      id: 's2',
      name: '通识选课',
      params: {'kklxdm': '2', 'xkxnm': '2025', 'xkxqm': '12'},
    ),
  ];

  Map<String, Object?> decodeToolResult(_FakeAi ai) {
    final msg = ai.seenMessages.last.where((m) => m.role == 'tool').single;
    return (jsonDecode(msg.content) as Map).cast<String, Object?>();
  }

  test('list_all_courses 自动遍历全部轮次与分页，并缓存课程供 list_sections 使用', () async {
    final ai = _FakeAi([
      const AiChatReply(
        usedTools: true,
        toolCalls: [
          AiToolCall(id: 'c1', name: 'list_all_courses', argumentsJson: '{}'),
        ],
      ),
      const AiChatReply(
        usedTools: true,
        toolCalls: [
          AiToolCall(
            id: 'c2',
            name: 'list_sections',
            argumentsJson: '{"scopeId":"s1","offerId":"C001"}',
          ),
        ],
      ),
      const AiChatReply(text: '已读取全部课程。', usedTools: true),
    ]);
    final events = <CourseAiToolEvent>[];
    final runner = CourseAiRunner(
      ai: ai,
      scopes: scopes(),
      selected: const [],
      selectedComplete: true,
      selectedErr: null,
    );

    final result = await runner.generate('看看所有可选课程', onToolEvent: events.add);

    expect(result.text, '已读取全部课程。');
    expect(result.proposal, isNull);
    expect(
      ai.seenTools.map((t) => t.name).toSet(),
      contains('list_all_courses'),
    );
    expect(
      ai.seenTools.any(
        (t) => t.name == 'select_course' || t.name == 'drop_course',
      ),
      isFalse,
    );
    final listMsg = ai.seenMessages[1].where((m) => m.role == 'tool').single;
    final listed = (jsonDecode(listMsg.content) as Map).cast<String, Object?>();
    expect(listed['ok'], isTrue);
    expect(listed['scopeCount'], 2);
    expect(listed['count'], 54);
    final courses = (listed['courses'] as List).cast<Map>();
    expect(courses.first.keys.toSet(), {
      'scopeId',
      'offerId',
      'name',
      'teacher',
      'remaining',
      'alreadyFull',
    });
    expect(courses.last['scopeId'], 's2');
    expect(
      requests.where((r) => r['path'].toString().endsWith('/offers')),
      hasLength(3),
    );

    final sectionMsg = ai.seenMessages[2].where((m) => m.role == 'tool').last;
    final sections = (jsonDecode(sectionMsg.content) as Map)
        .cast<String, Object?>();
    expect(sections['ok'], isTrue);
    expect(sections['courseName'], '课程01');
    expect((sections['sections'] as List).single['sectionId'], 'JXB-C001');

    expect(events.where((e) => e.name == 'list_all_courses'), hasLength(2));
    expect(events.first.phase, CourseAiToolPhase.start);
    expect(events.first.readOnly, isTrue);
    final listEnd = events.firstWhere(
      (e) => e.name == 'list_all_courses' && e.phase == CourseAiToolPhase.end,
    );
    expect(listEnd.ok, isTrue);
    expect(listEnd.batchDone, isTrue);
    final sectionEnd = events.last;
    expect(sectionEnd.name, 'list_sections');
    expect(sectionEnd.phase, CourseAiToolPhase.end);
    expect(sectionEnd.batchDone, isTrue);
  });

  test('list_all_courses 支持 keyword 与 scopeId 缩小范围', () async {
    final ai = _FakeAi([
      const AiChatReply(
        usedTools: true,
        toolCalls: [
          AiToolCall(
            id: 'c1',
            name: 'list_all_courses',
            argumentsJson: '{"scopeId":"s2","keyword":"课程02"}',
          ),
        ],
      ),
      const AiChatReply(text: '完成', usedTools: true),
    ]);
    final runner = CourseAiRunner(
      ai: ai,
      scopes: scopes(),
      selected: const [],
      selectedComplete: true,
      selectedErr: null,
    );
    await runner.generate('只读通识课');
    final out = decodeToolResult(ai);
    expect(out['ok'], isTrue);
    expect(out['scopeCount'], 1);
    expect(out['count'], 1);
    expect((out['courses'] as List).single['scopeId'], 's2');
    expect((out['courses'] as List).single['name'], '通识课程02');
  });

  test('list_all_courses 超过 500 门返回明确错误而非截断，事件标记失败', () async {
    scope1Count = 501;
    final ai = _FakeAi([
      const AiChatReply(
        usedTools: true,
        toolCalls: [
          AiToolCall(id: 'c1', name: 'list_all_courses', argumentsJson: '{}'),
        ],
      ),
      const AiChatReply(text: '课程太多，需要缩小范围。', usedTools: true),
    ]);
    final events = <CourseAiToolEvent>[];
    final runner = CourseAiRunner(
      ai: ai,
      scopes: scopes(),
      selected: const [],
      selectedComplete: true,
      selectedErr: null,
    );
    await runner.generate('读取全部课程', onToolEvent: events.add);
    final out = decodeToolResult(ai);
    expect(out['ok'], isFalse);
    expect('${out['error']}', contains('500'));
    expect(out['count'], 500);
    final end = events.firstWhere((e) => e.phase == CourseAiToolPhase.end);
    expect(end.ok, isFalse);
    expect(end.error, contains('500'));
    expect(end.batchDone, isTrue);
  });

  test('propose_plan 事件 readOnly=false，参数错误标为失败并结束批次', () async {
    final ai = _FakeAi([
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
      const AiChatReply(text: '没有方案', usedTools: true),
    ]);
    final events = <CourseAiToolEvent>[];
    final runner = CourseAiRunner(
      ai: ai,
      scopes: scopes(),
      selected: const [],
      selectedComplete: true,
      selectedErr: null,
    );
    await runner.generate('提案', onToolEvent: events.add);
    expect(events, hasLength(2));
    expect(events.first.phase, CourseAiToolPhase.start);
    expect(events.first.readOnly, isFalse);
    expect(events.last.phase, CourseAiToolPhase.end);
    expect(events.last.ok, isFalse);
    expect(events.last.error, contains('至少需要一个待抢教学班'));
    expect(events.last.batchDone, isTrue);
  });

  test('工具数超过 maxToolCalls 时最后一个实际执行调用带 batchDone', () async {
    final ai = _FakeAi([
      AiChatReply(
        usedTools: true,
        toolCalls: [
          for (var i = 0; i < 17; i++)
            AiToolCall(
              id: 't$i',
              name: 'get_selection_state',
              argumentsJson: '{}',
            ),
        ],
      ),
    ]);
    final events = <CourseAiToolEvent>[];
    final runner = CourseAiRunner(
      ai: ai,
      scopes: scopes(),
      selected: const [],
      selectedComplete: true,
      selectedErr: null,
    );
    await runner.generate('读取状态', onToolEvent: events.add);
    expect(
      events.where((e) => e.phase == CourseAiToolPhase.start),
      hasLength(16),
    );
    expect(
      events.where((e) => e.phase == CourseAiToolPhase.end),
      hasLength(16),
    );
    final lastEnd = events.where((e) => e.phase == CourseAiToolPhase.end).last;
    expect(lastEnd.callId, 't15');
    expect(lastEnd.batchDone, isTrue);
    expect(events.where((e) => e.callId == 't16'), isEmpty);
  });
}
