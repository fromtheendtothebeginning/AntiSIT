import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:campus_core/campus_core.dart';
import 'package:campus_service/phone_mcp.dart';
import 'package:campus_service/phone_mcp_writes.dart';
import 'package:campus_service/plugins/bootstrap.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_course_select/course_grab_manager.dart';
import 'package:plugin_course_select/course_select_models.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'package:mcp_dart/mcp_dart.dart' as mcp;
import 'package:plugin_ecard/plugin_ecard.dart' show EcardPlugin;
import 'package:plugin_ext/plugin_ext.dart' as workshop;

Future<(mcp.McpClient, mcp.StreamableHttpClientTransport)> _openClient(
  PhoneMcp service,
) async {
  final transport = mcp.StreamableHttpClientTransport(
    service.endpoint,
    opts: mcp.StreamableHttpClientTransportOptions(
      requestInit: {
        'headers': {'Authorization': 'Bearer ${service.token}'},
      },
    ),
  );
  final client = mcp.McpClient(
    const mcp.Implementation(name: 'phone-reconnect-test', version: '1'),
    options: const mcp.McpClientOptions(protocol: mcp.McpProtocol.legacy),
  );
  await client.connect(transport);
  return (client, transport);
}

class _WriteProbe extends FeaturePlugin {
  int calls = 0;
  @override
  String get id => 'write_probe';
  @override
  String get name => id;
  @override
  String get description => id;
  @override
  late final Map<CampusWrite, CampusWriteHandler> campusWrites = {
    CampusWrite.electricity: CampusWriteHandler(
      (args, refs) async => CampusWritePlan('本机私密详情', (_) async {
        calls++;
        throw ApiError('private response', 503);
      }),
    ),
  };
}

void main() {
  late PhoneMcp service;
  late CampusReadApi api;
  setUp(() async {
    AppState.I.demo = true;
    api = CampusReadApi(
      PluginRegistry(features: const [EcardPlugin()]),
      allowed: {CampusScope.bills},
    );
    service = await PhoneMcp.start(api, port: 0);
  });
  tearDown(() async {
    await service.close();
    AppState.I.demo = false;
  });

  test('五项写权限单独注册，查询助手不授予普通读权限，待抢计划必须手动启动', () async {
    final registry = buildAppRegistry();
    final read = CampusReadApi(registry, allowed: {});
    final approvals = <CampusWrite>[];
    final server = await PhoneMcp.start(
      read,
      port: 0,
      write: CampusWrite.values.toSet(),
      confirm: (action, summary) async {
        approvals.add(action);
        return true;
      },
    );
    addTearDown(server.close);
    final (client, _) = await _openClient(server);
    addTearDown(client.close);
    final tools = (await client.listTools()).tools;
    expect(
      tools.map((t) => t.name),
      unorderedEquals(PhoneWriteTool.values.map((t) => t.tool)),
    );
    final writes = tools.where((t) => t.annotations?.readOnlyHint == false);
    expect(writes, hasLength(5));
    expect(
      writes.every(
        (t) =>
            t.annotations?.destructiveHint == true &&
            t.annotations?.idempotentHint == false,
      ),
      isTrue,
    );
    expect(read.queries, isEmpty);
    const search = mcp.CallToolRequest(
      name: 'search_grab_sections',
      arguments: {'query': 'Python'},
    );
    final result = await client.callTool(search);
    expect(result.isError, isNot(true), reason: result.content.toString());
    expect(jsonEncode(result.toJson()), isNot(contains('do_jxb_id')));
    expect(approvals, isEmpty);
    final sections = result.structuredContent!['sections'] as List;
    final request = mcp.CallToolRequest(
      name: 'add_to_grab_plan',
      arguments: {'sectionRef': sections.first['sectionRef']},
    );
    final (other, _) = await _openClient(server);
    addTearDown(other.close);
    expect((await other.callTool(request)).isError, isTrue);
    expect(approvals, isEmpty);
    expect(
      (await client.callTool(request)).structuredContent?['started'],
      false,
    );
    expect(PendingCoursePlan.targets.single.entry.name, contains('Python'));
    expect(CourseGrabManager.instance.jobs, isEmpty);
    expect((await client.callTool(request)).isError, isTrue);
    expect(approvals, [CampusWrite.coursePlan]);
    AppState.I.sessionEpoch++;
    expect(PendingCoursePlan.targets, isEmpty);
  });

  test('拒绝未授权写入和非法金额，取消、失效和并发均不得提交，503 结果未确认且只提交一次', () async {
    final probe = _WriteProbe();
    final registry = PluginRegistry(features: [probe]);
    final refs = CampusWriteRefs();
    const args = {'amount': 5};
    var active = true;
    var approval = Completer<bool>();
    var pending = Completer<void>();
    final writes = PhoneMcpWrites(registry, {CampusWrite.electricity}, (
      action,
      summary,
    ) {
      expect(summary, '本机私密详情');
      pending.complete();
      return approval.future;
    });
    Future<CampusJson> call() =>
        writes.call(PhoneWriteTool.recharge, args, refs, () => active);
    Matcher error(String code) =>
        throwsA(isA<CampusReadError>().having((e) => e.code, 'code', code));
    expect(writes.tools, [PhoneWriteTool.recharge]);
    await expectLater(
      writes.call(PhoneWriteTool.signup, {}, refs, () => true),
      error('unavailable'),
    );
    for (final invalid in [
      0,
      -1,
      500.01,
      1.001,
      double.nan,
      double.infinity,
      '10',
    ]) {
      await expectLater(
        writes.call(
          PhoneWriteTool.recharge,
          {'amount': invalid},
          refs,
          () => true,
        ),
        error('invalid_arguments'),
      );
    }
    await expectLater(
      writes.call(
        PhoneWriteTool.recharge,
        {...args, 'confirm': true},
        refs,
        () => true,
      ),
      error('invalid_arguments'),
    );
    expect(pending.isCompleted, isFalse);
    final cancelled = call();
    await pending.future;
    await expectLater(call(), error('write_busy'));
    approval.complete(false);
    await expectLater(cancelled, error('cancelled'));
    approval = Completer<bool>();
    pending = Completer<void>();
    final stopped = call();
    await pending.future;
    active = false;
    approval.complete(true);
    await expectLater(stopped, error('unavailable'));
    expect(probe.calls, 0);
    final server = await PhoneMcp.start(
      CampusReadApi(registry, allowed: {}),
      port: 0,
      write: {CampusWrite.electricity},
      confirm: (_, _) async => true,
    );
    addTearDown(server.close);
    final (client, _) = await _openClient(server);
    addTearDown(client.close);
    final result = await client.callTool(
      const mcp.CallToolRequest(name: 'recharge_electricity', arguments: args),
    );
    expect(result.isError, isTrue);
    final text = jsonEncode(result.toJson());
    expect(text, contains('write_outcome_uncertain'));
    expect(text, isNot(contains('private response')));
    expect(text, isNot(contains('本机私密详情')));
    expect(probe.calls, 1);
  });

  test('调课只移动原课一次，越界、取消或旧课次不生效，支持从调整分组撤销', () async {
    SharedPreferences.setMockInitialValues({});
    final store = TimetableStore.instance..resetForImport();
    addTearDown(store.resetForImport);
    await store.load();
    final tt = SemesterTt(
      startDate: '2026-03-02',
      weekCount: 2,
      courses: [
        TtCourse(
          id: 'a',
          name: '测试课',
          day: 0,
          slotStart: 0,
          slotEnd: 1,
          weekType: 'all',
          weekStart: 1,
          weekEnd: 2,
        ),
      ],
    );
    store.active = 'demo';
    store.semesters['demo'] = tt;
    var approved = false;
    final writes = PhoneMcpWrites(buildAppRegistry(), {CampusWrite.timetable}, (
      action,
      summary,
    ) async {
      expect(summary, contains('测试课'));
      return approved;
    });
    final args = {
      'lessonKey': ttProjectLessons(tt).first.lessonKey,
      'targetDate': '2026-03-03',
      'startMin': 600,
      'endMin': 690,
      'place': 'B101',
    };
    Future<CampusJson> adjust(CampusJson args) =>
        writes.call(PhoneWriteTool.adjust, args, CampusWriteRefs(), () => true);
    await expectLater(
      adjust({...args, 'targetDate': '2026-03-30'}),
      throwsA(isA<CampusReadError>()),
    );
    await expectLater(adjust(args), throwsA(isA<CampusReadError>()));
    expect(tt.courseChanges, isEmpty);
    approved = true;
    expect((await adjust(args))['status'], 'adjusted');
    expect(ttProjectLessons(tt).first.place, 'B101');
    expect(ttProjectLessons(tt).last.dateISO, '2026-03-09');
    expect(tt.courseChangeGroups.single.id, tt.courseChanges.single.groupId);
    await expectLater(adjust(args), throwsA(isA<CampusReadError>()));
    expect(tt.courseChanges, hasLength(1));
    tt.courseChanges.clear();
    tt.courseChangeGroups.clear();
    expect(ttProjectLessons(tt).first.dateISO, '2026-03-02');
  });

  test('回环服务拒绝缺失令牌、网页、错误路径和过大请求，重启轮换令牌', () async {
    final uri = service.endpoint;
    expect(uri.host, '127.0.0.1');
    final headers = {'Authorization': 'Bearer ${service.token}'};
    expect((await http.post(uri)).statusCode, HttpStatus.unauthorized);
    expect(
      (await http.post(
        uri,
        headers: {...headers, 'Origin': 'https://example.org'},
      )).statusCode,
      403,
    );
    expect((await http.get(uri, headers: headers)).statusCode, 405);
    expect(
      (await http.post(uri.replace(path: '/'), headers: headers)).statusCode,
      404,
    );
    expect(
      (await http.post(uri, headers: headers, body: 'x' * 66000)).statusCode,
      413,
    );
    await service.close();
    final second = await PhoneMcp.start(api, port: 0);
    addTearDown(second.close);
    expect(
      (await http.post(second.endpoint, headers: headers)).statusCode,
      401,
    );
  });

  test('工坊 HTTP 客户端可以握手、发现并调用兼容的只读服务', () async {
    final client = workshop.McpClient(
      server: workshop.McpServer(
        id: 'local',
        name: 'test',
        url: service.endpoint.toString(),
        headers: {'Authorization': 'Bearer ${service.token}'},
      ),
    );
    addTearDown(client.close);
    await client.initialize();
    final tool = (await client.listTools()).single;
    expect(tool.name, 'get_ecard_bills');
    final data = jsonDecode(await client.callTool(tool.name, {'page': 1}));
    expect(data['entries'], hasLength(20));
    final previous = AppState.I.creds.studentId;
    addTearDown(() => AppState.I.creds.studentId = previous);
    AppState.I.creds.studentId = 'changed';
    expect(service.active, isFalse);
  });

  test('绝对有效期到期后拒绝请求，关闭后不再监听', () async {
    final short = await PhoneMcp.start(
      api,
      port: 0,
      ttl: const Duration(milliseconds: 250),
    );
    addTearDown(short.close);
    expect(short.active, isTrue);
    final uri = short.endpoint;
    expect(
      short.expiresAt.difference(DateTime.now()).inMilliseconds,
      lessThanOrEqualTo(250),
    );
    final headers = {'Authorization': 'Bearer ${short.token}'};
    await Future<void>.delayed(const Duration(milliseconds: 350));
    expect(short.active, isFalse);
    expect(
      (await http.post(uri, headers: headers)).statusCode,
      HttpStatus.notFound,
    );
    await short.close();
    await expectLater(
      http.post(uri, headers: headers),
      throwsA(isA<SocketException>()),
    );
  });

  test('非正数或超过 3 小时的有效期被拒绝，3 小时整可接受', () async {
    await expectLater(
      PhoneMcp.start(api, port: 0, ttl: Duration.zero),
      throwsArgumentError,
    );
    await expectLater(
      PhoneMcp.start(api, port: 0, ttl: const Duration(hours: 3, seconds: 1)),
      throwsArgumentError,
    );
    final longest = await PhoneMcp.start(api, port: 0, ttl: PhoneMcp.maxTtl);
    addTearDown(longest.close);
    expect(longest.active, isTrue);
    expect(
      longest.expiresAt.difference(DateTime.now()),
      lessThanOrEqualTo(const Duration(hours: 3)),
    );
  });

  test('SDK 通过 Streamable HTTP 握手、发现、读取分页账单，校验参数与会话失效', () async {
    final transport = mcp.StreamableHttpClientTransport(
      service.endpoint,
      opts: mcp.StreamableHttpClientTransportOptions(
        requestInit: {
          'headers': {'Authorization': 'Bearer ${service.token}'},
        },
      ),
    );
    final client = mcp.McpClient(
      const mcp.Implementation(name: 'phone-test', version: '1'),
      options: const mcp.McpClientOptions(protocol: mcp.McpProtocol.legacy),
    );
    addTearDown(client.close);
    await client.connect(transport);
    final tools = (await client.listTools()).tools;
    expect(tools.single.name, 'get_ecard_bills');
    expect(tools.single.annotations?.readOnlyHint, true);
    expect(tools.single.annotations?.destructiveHint, false);
    expect(tools.single.inputSchema.toJson()['additionalProperties'], false);
    final result = await client.callTool(
      const mcp.CallToolRequest(
        name: 'get_ecard_bills',
        arguments: {'month': '2025-01', 'page': 2},
      ),
    );
    expect(result.isError, isNot(true));
    expect(result.structuredContent?['month'], '2025-01');
    expect(result.structuredContent?['page'], 2);
    expect(result.structuredContent?['entries'], isNotEmpty);
    expect(jsonEncode(result.toJson()), isNot(contains('routeinfo')));
    final bad = await client.callTool(
      const mcp.CallToolRequest(
        name: 'get_ecard_bills',
        arguments: {'month': '2025-13'},
      ),
    );
    expect(bad.isError, isTrue);
    AppState.I.sessionEpoch++;
    expect(
      (await http.post(
        service.endpoint,
        headers: {'authorization': 'Bearer ${service.token}'},
      )).statusCode,
      404,
    );
  });

  test('断开后再次连接同一 MCP 服务可以重新握手、列工具并调用', () async {
    final first = await _openClient(service);
    final firstSession = first.$2.sessionId;
    expect(firstSession, isNotNull);
    expect((await first.$1.listTools()).tools.single.name, 'get_ecard_bills');
    await first.$2.terminateSession();
    await first.$1.close();

    final stale = await http.post(
      service.endpoint,
      headers: {
        'authorization': 'Bearer ${service.token}',
        'mcp-session-id': firstSession!,
        'content-type': 'application/json',
      },
      body: '{"jsonrpc":"2.0","id":1,"method":"ping"}',
    );
    expect(stale.statusCode, HttpStatus.notFound);

    final second = await _openClient(service);
    addTearDown(second.$1.close);
    expect(second.$2.sessionId, isNotNull);
    expect(second.$2.sessionId, isNot(firstSession));
    final tools = (await second.$1.listTools()).tools;
    expect(tools.single.name, 'get_ecard_bills');
    final result = await second.$1.callTool(
      const mcp.CallToolRequest(
        name: 'get_ecard_bills',
        arguments: {'page': 1},
      ),
    );
    expect(result.isError, isNot(true));
    expect(result.structuredContent?['entries'], hasLength(20));
    await second.$2.terminateSession();
  });

  test('旧客户端未断开也能建立新会话，迟到的 DELETE 不影响新会话', () async {
    final first = await _openClient(service);
    final firstSession = first.$2.sessionId;
    final second = await _openClient(service);
    addTearDown(second.$1.close);
    final secondSession = second.$2.sessionId;
    expect(firstSession, isNotNull);
    expect(secondSession, isNotNull);
    expect(secondSession, isNot(firstSession));

    await first.$2.terminateSession();
    await first.$1.close();

    expect(second.$2.sessionId, secondSession);
    expect((await second.$1.listTools()).tools.single.name, 'get_ecard_bills');
    final result = await second.$1.callTool(
      const mcp.CallToolRequest(
        name: 'get_ecard_bills',
        arguments: {'page': 1},
      ),
    );
    expect(result.isError, isNot(true));
    await second.$2.terminateSession();
  });

  test('DELETE 必须匹配会话：无会话和未知会话返回 4xx，GET 仍不支持', () async {
    final headers = {'Authorization': 'Bearer ${service.token}'};
    final get = await http.get(service.endpoint, headers: headers);
    expect(get.statusCode, HttpStatus.methodNotAllowed);
    expect(get.headers['allow'], contains('DELETE'));
    expect(
      (await http.delete(service.endpoint, headers: headers)).statusCode,
      400,
    );
    expect(
      (await http.delete(
        service.endpoint,
        headers: {...headers, 'mcp-session-id': 'missing-session'},
      )).statusCode,
      404,
    );
  });
}
