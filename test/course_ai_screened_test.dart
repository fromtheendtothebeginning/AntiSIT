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
  final requests = <String>[];
  var screenedStatus = 200;
  var screenedRows = <Map<String, Object?>>[];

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
    requests.clear();
    screenedStatus = 200;
    screenedRows = [
      {
        'kch': 'K009',
        'kcmc': '大学体育',
        'jxbmc': '大学体育02班',
        'jsxx': '1009/周老师/讲师',
        'sksj': '星期三第3-4节',
        'jxdd': '东操场',
        'xf': '1',
        'do_jxb_id': 'SECRET-TOKEN',
        'secret': 'SHOULD-NOT-LEAK',
      },
      {
        'kch': 'K010',
        'kcmc': '大学英语',
        'jxbmc': '大学英语01班',
        'jsxx': '1001/李老师/讲师',
        'sksj': '星期二第1-2节',
        'jxdd': 'B201',
      },
      {
        'kch': 'K011',
        'kcmc': '网球',
        'jxbmc': '',
        'jsxx': '1002/王老师/讲师',
        'sksj': '星期四第5-6节',
        'jxdd': '东操场',
      },
    ];
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    AppState.I.serverUrl = 'http://127.0.0.1:${server.port}';
    server.listen((req) async {
      await utf8.decoder.bind(req).join();
      requests.add(req.uri.path);
      req.response.headers.contentType = ContentType.json;
      if (req.uri.path == '/api/campus-open/course-select/screened-out') {
        if (screenedStatus != 200) {
          req.response.statusCode = screenedStatus;
          req.response.write(jsonEncode({'detail': 'mock 筛除查询失败'}));
        } else {
          req.response.write(
            jsonEncode({
              'ok': true,
              'data': {'totalCount': 0, 'totalPage': 0, 'items': screenedRows},
            }),
          );
        }
      } else {
        req.response.statusCode = 404;
        req.response.write(jsonEncode({'detail': 'unused in this test'}));
      }
      await req.response.close();
    });
  });

  tearDown(() async {
    ApiClient.I.resetForTest();
    await server.close(force: true);
    CourseSelectCache.I.clear();
  });

  Map<String, Object?> decode(_FakeAi ai, [int index = 0]) {
    final msgs = ai.seenMessages.last.where((m) => m.role == 'tool').toList();
    return (jsonDecode(msgs[index].content) as Map).cast<String, Object?>();
  }

  test('非选课且已选状态不完整时，只读工具独立读取被筛课程且不泄露原始字段', () async {
    final ai = _FakeAi([
      const AiChatReply(
        usedTools: true,
        toolCalls: [
          AiToolCall(
            id: 's1',
            name: 'get_screened_courses',
            argumentsJson: '{}',
          ),
        ],
      ),
      const AiChatReply(text: '查到 3 门被筛课程。', usedTools: true),
    ]);
    final events = <CourseAiToolEvent>[];
    final runner = CourseAiRunner(
      ai: ai,
      scopes: const [],
      selected: const [],
      selectedComplete: false,
      selectedErr: '当前不在选课时段',
    );

    final result = await runner.generate('我被筛了哪些课？', onToolEvent: events.add);

    expect(result.text, '查到 3 门被筛课程。');
    expect(result.proposal, isNull);
    expect(ai.seenTools.map((t) => t.name), contains('get_screened_courses'));
    expect(requests, ['/api/campus-open/course-select/screened-out']);
    final out = decode(ai);
    expect(out['ok'], isTrue);
    expect(out['read_only'], isTrue);
    expect(out['total'], 3);
    expect(out['matched'], 3);
    expect(out['returned'], 3);
    expect(out['has_more'], isFalse);
    expect(out['next_offset'], isNull);
    final courses = (out['courses'] as List).cast<Map>();
    expect(courses, hasLength(3));
    expect(courses.first.keys.toSet(), {
      'name',
      'courseId',
      'section',
      'teacher',
      'time',
      'location',
      'credit',
      'status',
    });
    expect(courses[0]['name'], '大学体育');
    expect(courses[0]['section'], '大学体育02班');
    expect(courses[0]['teacher'], '周老师');
    expect(courses[0]['status'], 'rejected');
    expect(courses[2]['section'], '');
    final encoded = jsonEncode(out);
    expect(encoded, isNot(contains('SECRET-TOKEN')));
    expect(encoded, isNot(contains('SHOULD-NOT-LEAK')));
    expect(encoded, isNot(contains('do_jxb_id')));
    final start = events.firstWhere((e) => e.phase == CourseAiToolPhase.start);
    final end = events.firstWhere((e) => e.phase == CourseAiToolPhase.end);
    expect(start.name, 'get_screened_courses');
    expect(start.readOnly, isTrue);
    expect(end.ok, isTrue);
    expect(result.proposal, isNull);
  });

  test('关键词筛选与分页可连续读取；成功零条与空筛选都可区分', () async {
    final ai = _FakeAi([
      const AiChatReply(
        usedTools: true,
        toolCalls: [
          AiToolCall(
            id: 'a',
            name: 'get_screened_courses',
            argumentsJson: '{"keyword":"大学","limit":1}',
          ),
          AiToolCall(
            id: 'b',
            name: 'get_screened_courses',
            argumentsJson: '{"keyword":"大学","offset":1,"limit":1}',
          ),
          AiToolCall(
            id: 'c',
            name: 'get_screened_courses',
            argumentsJson: '{"keyword":"不存在"}',
          ),
          AiToolCall(
            id: 'd',
            name: 'get_screened_courses',
            argumentsJson: '{"limit":101}',
          ),
          AiToolCall(
            id: 'e',
            name: 'get_screened_courses',
            argumentsJson: '{"offset":-1}',
          ),
        ],
      ),
      const AiChatReply(text: '已按关键词分页读取。', usedTools: true),
    ]);
    final runner = CourseAiRunner(
      ai: ai,
      scopes: const [],
      selected: const [],
      selectedComplete: false,
      selectedErr: null,
    );
    await runner.generate('筛选被筛课程');
    final first = decode(ai, 0);
    expect(first['ok'], isTrue);
    expect(first['total'], 3);
    expect(first['matched'], 2);
    expect(first['returned'], 1);
    expect(first['has_more'], isTrue);
    expect(first['next_offset'], 1);
    expect((first['courses'] as List).single['name'], '大学体育');
    final second = decode(ai, 1);
    expect(second['ok'], isTrue);
    expect(second['offset'], 1);
    expect(second['has_more'], isFalse);
    expect(second['next_offset'], isNull);
    expect((second['courses'] as List).single['name'], '大学英语');
    final none = decode(ai, 2);
    expect(none['ok'], isTrue);
    expect(none['matched'], 0);
    expect(none['courses'], isEmpty);
    final tooMany = decode(ai, 3);
    expect(tooMany['ok'], isFalse);
    expect('${tooMany['error']}', contains('limit'));
    final negative = decode(ai, 4);
    expect(negative['ok'], isFalse);
    expect('${negative['error']}', contains('offset'));
  });

  test('筛除查询失败时工具明确失败，不伪造零条，也不影响模型继续回答', () async {
    screenedStatus = 502;
    final ai = _FakeAi([
      const AiChatReply(
        usedTools: true,
        toolCalls: [
          AiToolCall(
            id: 's1',
            name: 'get_screened_courses',
            argumentsJson: '{}',
          ),
        ],
      ),
      const AiChatReply(text: '被筛结果查询失败，暂时无法确认。', usedTools: true),
    ]);
    final events = <CourseAiToolEvent>[];
    final runner = CourseAiRunner(
      ai: ai,
      scopes: const [],
      selected: const [],
      selectedComplete: false,
      selectedErr: null,
    );
    final result = await runner.generate('看看被筛课程', onToolEvent: events.add);
    final out = decode(ai);
    expect(out['ok'], isFalse);
    expect(out['courses'], isNull);
    expect('${out['error']}', contains('mock 筛除查询失败'));
    expect(result.text, '被筛结果查询失败，暂时无法确认。');
    expect(result.proposal, isNull);
    expect(requests, ['/api/campus-open/course-select/screened-out']);
    final end = events.firstWhere((e) => e.phase == CourseAiToolPhase.end);
    expect(end.ok, isFalse);
  });

  test('成功但零条被筛课程返回成功空列表', () async {
    screenedRows = [];
    final ai = _FakeAi([
      const AiChatReply(
        usedTools: true,
        toolCalls: [
          AiToolCall(
            id: 's1',
            name: 'get_screened_courses',
            argumentsJson: '{}',
          ),
        ],
      ),
      const AiChatReply(text: '目前没有被筛课程。', usedTools: true),
    ]);
    final runner = CourseAiRunner(
      ai: ai,
      scopes: const [],
      selected: const [],
      selectedComplete: false,
      selectedErr: null,
    );
    await runner.generate('看看被筛课程');
    final out = decode(ai);
    expect(out['ok'], isTrue);
    expect(out['total'], 0);
    expect(out['courses'], isEmpty);
  });

  test('取消后不发出筛除查询', () async {
    final ai = _FakeAi([
      const AiChatReply(
        usedTools: true,
        toolCalls: [
          AiToolCall(
            id: 's1',
            name: 'get_screened_courses',
            argumentsJson: '{}',
          ),
        ],
      ),
    ]);
    final token = AiCancelToken();
    final runner = CourseAiRunner(
      ai: ai,
      scopes: const [],
      selected: const [],
      selectedComplete: false,
      selectedErr: null,
    );
    await expectLater(
      runner.generate(
        '看看被筛课程',
        cancel: token,
        onToolEvent: (event) {
          if (event.phase == CourseAiToolPhase.start) token.cancel();
        },
      ),
      throwsA(isA<AiCancelledException>()),
    );
    expect(requests, isEmpty);
  });
}
