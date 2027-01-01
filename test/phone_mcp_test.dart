import 'dart:convert';
import 'dart:io';

import 'package:campus_core/campus_core.dart';
import 'package:campus_service/phone_mcp.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mcp_dart/mcp_dart.dart' as mcp;
import 'package:plugin_ecard/plugin_ecard.dart' show EcardPlugin;
import 'package:plugin_ext/plugin_ext.dart' as workshop;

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
}
