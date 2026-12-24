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
        final wednesday = kch == 'C002';
        final many = kch == 'C003';
        req.response.write(
          jsonEncode({
            'ok': true,
            'data': {
              'tmpList': [
                if (many)
                  for (var i = 0; i < 25; i++)
                    {
                      'jxb_id': 'JXB-C003-$i',
                      'do_jxb_id': 'TOKEN-C003-$i',
                      'jxbmc': '${i + 1}班',
                      'jsxm': '教师',
                      'sksj': '周一 1-2节',
                      'jxdd': 'A101',
                      'jxbrl': '100',
                      'yxzrs': '1',
                    },
                if (!many)
                  {
                    'jxb_id': 'JXB-$kch',
                    'do_jxb_id': 'TOKEN-$kch',
                    'jxbmc': '01班',
                    'jsxm': '教师',
                    'sksj': wednesday ? '周三 5-6节' : '周一 1-2节',
                    'jxdd': wednesday ? 'B202' : 'A101',
                    'jxbrl': wednesday ? '1' : '100',
                    'yxzrs': '1',
                  },
              ],
            },
          }),
        );
      } else if (path == '/api/campus-open/course-select/class-timetable') {
        req.response.write(
          jsonEncode({
            'ok': true,
            'data': {
              'kbList': [
                {
                  'kcmc': 'JAVA程序设计',
                  'kch': 'B3180012',
                  'jxbmc': '2650889',
                  'jxb_id': '60128FFD4569160AE065E2219BB20201',
                  'xm': '孙怀英',
                  'xqj': '2',
                  'xqjmc': '星期二',
                  'jcs': '5-6',
                  'zcd': '1-10周',
                  'cdmc': '二教I104',
                  'kclbmc': '专业必修',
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
      params: {
        'kklxdm': '1',
        'xkxnm': '2025',
        'xkxqm': '12',
        'njdm_id': '2025',
        'zyh_id': 'ZY-GUID',
        'bh_id': 'BH-GUID',
      },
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

  test('list_all_courses 自动遍历全部轮次并一次取全，缓存课程供 list_sections 使用', () async {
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
    final offerRequests = requests
        .where((r) => r['path'].toString().endsWith('/offers'))
        .toList();
    expect(offerRequests, hasLength(2));
    for (final req in offerRequests) {
      final params = (req['params'] as Map).cast<String, Object?>();
      expect(params['kspage'], '1');
      expect(params['jspage'], '$zfCourseListAllPages');
    }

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
          for (var i = 0; i < 25; i++)
            AiToolCall(
              id: 't$i',
              name: 'get_selection_state',
              argumentsJson: '{}',
            ),
        ],
      ),
      const AiChatReply(text: '查询预算用完了，先说明目前结果。', usedTools: true),
    ]);
    final events = <CourseAiToolEvent>[];
    final runner = CourseAiRunner(
      ai: ai,
      scopes: scopes(),
      selected: const [],
      selectedComplete: true,
      selectedErr: null,
    );
    final result = await runner.generate('读取状态', onToolEvent: events.add);
    expect(result.text, '查询预算用完了，先说明目前结果。');
    expect(
      events.where((e) => e.phase == CourseAiToolPhase.start),
      hasLength(24),
    );
    expect(
      events.where((e) => e.phase == CourseAiToolPhase.end),
      hasLength(24),
    );
    final lastEnd = events.where((e) => e.phase == CourseAiToolPhase.end).last;
    expect(lastEnd.callId, 't23');
    expect(lastEnd.batchDone, isTrue);
    expect(events.where((e) => e.callId == 't24'), isEmpty);
    expect(ai.seenTools.map((t) => t.name).toList(), ['propose_plan']);
  });

  test('list_sections 支持批量查询、过滤、单条错误隔离与上限校验', () async {
    final ai = _FakeAi([
      const AiChatReply(
        usedTools: true,
        toolCalls: [
          AiToolCall(
            id: 's1',
            name: 'search_courses',
            argumentsJson: '{"scopeId":"s1","keyword":"课程"}',
          ),
        ],
      ),
      AiChatReply(
        usedTools: true,
        toolCalls: [
          const AiToolCall(
            id: 'f1',
            name: 'list_sections',
            argumentsJson:
                '{"scopeId":"s1","offerIds":["C001","C002"],"weekday":0,"minStartPeriod":1,"maxEndPeriod":2}',
          ),
          const AiToolCall(
            id: 'f2',
            name: 'list_sections',
            argumentsJson:
                '{"scopeId":"s1","offerIds":["C001","C002"],"weekday":0,"minStartPeriod":1,"maxEndPeriod":2,"conflictFree":true}',
          ),
          const AiToolCall(
            id: 'f3',
            name: 'list_sections',
            argumentsJson:
                '{"scopeId":"s1","offerIds":["C001","C002"],"weekday":2,"minStartPeriod":5,"maxEndPeriod":6,"conflictFree":true}',
          ),
          const AiToolCall(
            id: 'f4',
            name: 'list_sections',
            argumentsJson:
                '{"scopeId":"s1","offerIds":["C001","C002","C003","C004","C005","C006","C007","C008","C009"]}',
          ),
        ],
      ),
      const AiChatReply(text: '批量查询完成。', usedTools: true),
    ]);
    final runner = CourseAiRunner(
      ai: ai,
      scopes: scopes(),
      selected: [
        CoursePlanEntry(
          key: 'selected:s1|sec|已选冲突课',
          scopeId: 's1',
          offerId: 'selected-offer',
          sectionId: 'selected-sec',
          name: '已选冲突课',
          rawTime: '周一1-2节{第1-16周}',
          meetings: parseCourseMeetings('周一1-2节{第1-16周}'),
        ),
      ],
      selectedComplete: true,
      selectedErr: null,
    );
    await runner.generate('找课', onToolEvent: (_) {});
    final toolMsgs = ai.seenMessages.last
        .where((m) => m.role == 'tool')
        .toList();
    Map<String, Object?> resultOf(String id) =>
        (jsonDecode(toolMsgs.firstWhere((m) => m.toolCallId == id).content)
                as Map)
            .cast<String, Object?>();

    final f1 = resultOf('f1');
    final f1Items = (f1['items'] as List).cast<Map>();
    expect(f1['ok'], isTrue);
    expect(f1Items, hasLength(2));
    expect(f1Items[0]['matched'], 1);
    expect(f1Items[1]['matched'], 0);

    final f2 = resultOf('f2');
    final f2Items = (f2['items'] as List).cast<Map>();
    expect(f2Items[0]['matched'], 0, reason: '与已选周一 1-2 节冲突');

    final f3 = resultOf('f3');
    final f3Items = (f3['items'] as List).cast<Map>();
    expect(f3Items[0]['matched'], 0);
    expect(f3Items[1]['matched'], 1);
    expect(f3Items[1]['sections'][0]['sectionId'], 'JXB-C002');
    expect(f3Items[1]['sections'][0]['location'], 'B202');
    final f3Meetings = f3Items[1]['sections'][0]['meetings'] as List;
    expect(f3Meetings.single['day'], 2);
    expect(f3Meetings.single['startPeriod'], 5);

    final f4 = resultOf('f4');
    expect(f4['ok'], isFalse);
    expect('${f4['error']}', contains('8'));
    expect(
      requests.where((r) => r['path'].toString().endsWith('/sections')),
      hasLength(2),
      reason: '同批多次查询命中缓存，不为 C001/C002 重复请求',
    );
  });

  test('list_sections 批量中未知课程只影响该条', () async {
    final ai = _FakeAi([
      const AiChatReply(
        usedTools: true,
        toolCalls: [
          AiToolCall(
            id: 's1',
            name: 'search_courses',
            argumentsJson: '{"scopeId":"s1","keyword":"课程"}',
          ),
        ],
      ),
      const AiChatReply(
        usedTools: true,
        toolCalls: [
          AiToolCall(
            id: 'b1',
            name: 'list_sections',
            argumentsJson: '{"scopeId":"s1","offerIds":["C001","missing"]}',
          ),
        ],
      ),
      const AiChatReply(text: '完成。', usedTools: true),
    ]);
    final runner = CourseAiRunner(
      ai: ai,
      scopes: scopes(),
      selected: const [],
      selectedComplete: true,
      selectedErr: null,
    );
    await runner.generate('查课', onToolEvent: (_) {});
    final toolMsgs = ai.seenMessages.last
        .where((m) => m.role == 'tool')
        .toList();
    final out = (jsonDecode(toolMsgs.last.content) as Map)
        .cast<String, Object?>();
    final items = (out['items'] as List).cast<Map>();
    expect(items[0]['ok'], isTrue);
    expect(items[0]['sections'][0]['sectionId'], 'JXB-C001');
    expect(items[1]['ok'], isFalse);
    expect('${items[1]['error']}', contains('search_courses'));
  });

  test('list_sections 每门最多返回 20 个教学班并标明截断', () async {
    final ai = _FakeAi([
      const AiChatReply(
        usedTools: true,
        toolCalls: [
          AiToolCall(
            id: 's1',
            name: 'search_courses',
            argumentsJson: '{"scopeId":"s1","keyword":"课程"}',
          ),
        ],
      ),
      const AiChatReply(
        usedTools: true,
        toolCalls: [
          AiToolCall(
            id: 'l1',
            name: 'list_sections',
            argumentsJson: '{"scopeId":"s1","offerId":"C003"}',
          ),
        ],
      ),
      const AiChatReply(text: '完成。', usedTools: true),
    ]);
    final runner = CourseAiRunner(
      ai: ai,
      scopes: scopes(),
      selected: const [],
      selectedComplete: true,
      selectedErr: null,
    );
    await runner.generate('查教学班', onToolEvent: (_) {});
    final toolMsgs = ai.seenMessages.last
        .where((m) => m.role == 'tool')
        .toList();
    final out = (jsonDecode(toolMsgs.last.content) as Map)
        .cast<String, Object?>();
    expect(out['ok'], isTrue);
    expect(out['total'], 25);
    expect(out['matched'], 25);
    expect(out['count'], 20);
    expect(out['truncated'], isTrue);
    expect(out['sections'] as List, hasLength(20));
  });

  test('调用预算耗尽后结算轮可提交已查询教学班的方案', () async {
    final ai = _FakeAi([
      AiChatReply(
        usedTools: true,
        toolCalls: [
          const AiToolCall(
            id: 'search',
            name: 'search_courses',
            argumentsJson: '{"scopeId":"s1","keyword":"课程"}',
          ),
          const AiToolCall(
            id: 'sections',
            name: 'list_sections',
            argumentsJson: '{"scopeId":"s1","offerId":"C001"}',
          ),
          for (var i = 0; i < 22; i++)
            AiToolCall(
              id: 'state$i',
              name: 'get_selection_state',
              argumentsJson: '{}',
            ),
        ],
      ),
      const AiChatReply(
        text: '已生成抢课方案。',
        usedTools: true,
        toolCalls: [
          AiToolCall(
            id: 'propose',
            name: 'propose_plan',
            argumentsJson:
                '{"summary":"抢 C001","actions":[{"scopeId":"s1","offerId":"C001","sectionId":"JXB-C001"}]}',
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
    final result = await runner.generate('抢 C001', onToolEvent: events.add);

    expect(result.text, '已生成抢课方案。');
    expect(result.proposal?.targets.single.section.id, 'JXB-C001');
    expect(ai.seenTools.map((t) => t.name).toList(), ['propose_plan']);
    final settle = events.where((e) => e.name == 'propose_plan').toList();
    expect(settle, hasLength(2));
    expect(settle.first.phase, CourseAiToolPhase.start);
    expect(settle.first.readOnly, isFalse);
    expect(settle.last.phase, CourseAiToolPhase.end);
    expect(settle.last.ok, isTrue);
    expect(settle.last.batchDone, isTrue);
    expect(runner.history.where((m) => m.role == 'user'), hasLength(1));
    expect(runner.history.any((m) => m.content.contains('查询预算已用完')), isFalse);
  });

  test('get_class_timetable 读取班级推荐课表并返回教学班序号与上课安排', () async {
    final ai = _FakeAi([
      const AiChatReply(
        usedTools: true,
        toolCalls: [
          AiToolCall(
            id: 'class',
            name: 'get_class_timetable',
            argumentsJson: '{"scopeId":"s1"}',
          ),
        ],
      ),
      const AiChatReply(text: '已读取班级推荐课表。', usedTools: true),
    ]);
    final events = <CourseAiToolEvent>[];
    final runner = CourseAiRunner(
      ai: ai,
      scopes: scopes(),
      selected: const [],
      selectedComplete: true,
      selectedErr: null,
    );
    final result = await runner.generate('看看我们班的推荐课表', onToolEvent: events.add);
    expect(result.text, '已读取班级推荐课表。');
    expect(result.proposal, isNull);
    expect(ai.seenTools.map((t) => t.name), contains('get_class_timetable'));
    final callEvent = events.singleWhere(
      (e) =>
          e.name == 'get_class_timetable' && e.phase == CourseAiToolPhase.end,
    );
    expect(callEvent.readOnly, isTrue);
    expect(callEvent.ok, isTrue);
    final req = requests.singleWhere(
      (r) => r['path'] == '/api/campus-open/course-select/class-timetable',
    );
    expect(req['params'], {
      'xnm': '2025',
      'xqm': '12',
      'njdm_id': '2025',
      'zyh_id': 'ZY-GUID',
      'bh_id': 'BH-GUID',
      'tjkbzdm': '1',
      'tjkbzxsdm': '0',
    });
    final out = decodeToolResult(ai);
    expect(out['ok'], isTrue);
    expect(out['kind'], contains('班级推荐课表'));
    expect(out['count'], 1);
    final course = (out['courses'] as List).single as Map;
    expect(course['name'], 'JAVA程序设计');
    expect(course['teacher'], '孙怀英');
    expect(course['weekday'], 2);
    expect(course['weekdayName'], '星期二');
    expect(course['periods'], '5-6');
    expect(course['weeks'], '1-10周');
    expect(course['location'], '二教I104');
    expect(course['teachingClassNumber'], '2650889');
    expect(course['category'], '专业必修');
  });

  test('班级控制参数缺失时 get_class_timetable 明确报错且不发教务请求', () async {
    final ai = _FakeAi([
      const AiChatReply(
        usedTools: true,
        toolCalls: [
          AiToolCall(
            id: 'class',
            name: 'get_class_timetable',
            argumentsJson: '{}',
          ),
        ],
      ),
      const AiChatReply(text: '缺少班级信息。', usedTools: true),
    ]);
    final runner = CourseAiRunner(
      ai: ai,
      scopes: const [
        CourseScope(
          id: 'no-class',
          name: '测试轮次',
          params: {'xkxnm': '2026', 'xkxqm': '12'},
        ),
      ],
      selected: const [],
      selectedComplete: true,
      selectedErr: null,
    );
    await runner.generate('查班级课表', onToolEvent: (_) {});
    expect(requests, isEmpty);
    final out = decodeToolResult(ai);
    expect(out['ok'], isFalse);
    expect('${out['error']}', contains('班级信息'));
  });
}
