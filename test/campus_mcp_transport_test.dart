import 'dart:convert';
import 'dart:io';

import 'package:campus_mcp/campus_mcp.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mcp_dart/mcp_dart.dart' as mcp;

const _secrets = [
  'transport-fake-token-xyz',
  'transport-fake-campus-password',
  'transport-fake-account-pw',
];

McpConfig _httpConfig({bool writes = false}) => McpConfig.fromEnvironment({
  'ANTISIT_MCP_BASE_URL': 'https://mcp-http.invalid',
  'ANTISIT_MCP_ACCESS_TOKEN': _secrets[0],
  'ANTISIT_MCP_STUDENT_ID': 'fake-student-id',
  'ANTISIT_MCP_CAMPUS_PASSWORD': _secrets[1],
  if (writes) 'ANTISIT_MCP_ENABLE_WRITES': '1',
});

Future<CampusException> _caught(Future<Object?> Function() action) async {
  try {
    await action();
  } on CampusException catch (e) {
    return e;
  }
  fail('expected CampusException');
}

String _dartExecutable() {
  final exe = Platform.isWindows ? 'dart.exe' : 'dart';
  var dir = File(Platform.resolvedExecutable).parent;
  for (var i = 0; i < 12; i++) {
    for (final candidate in [
      '${dir.path}${Platform.pathSeparator}dart-sdk${Platform.pathSeparator}bin${Platform.pathSeparator}$exe',
      '${dir.path}${Platform.pathSeparator}bin${Platform.pathSeparator}cache${Platform.pathSeparator}dart-sdk${Platform.pathSeparator}bin${Platform.pathSeparator}$exe',
    ]) {
      if (File(candidate).existsSync()) return candidate;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  return 'dart';
}

void main() {
  group('AntiSitClient HTTP boundary', () {
    test(
      'missing configuration names only env vars, sends no request and never echoes a partial secret',
      () async {
        var calls = 0;
        final client = AntiSitClient(
          McpConfig.fromEnvironment({'ANTISIT_MCP_ACCESS_TOKEN': _secrets[0]}),
          httpClient: MockClient((_) async {
            calls++;
            return http.Response('{}', 200);
          }),
        );
        final e = await _caught(
          () =>
              client.readCourse('/api/campus-open/course-select/selected', {}),
        );
        expect(e.code, 'not_configured');
        expect(e.message, contains('ANTISIT_MCP_BASE_URL'));
        expect(e.message, contains('ANTISIT_MCP_STUDENT_ID'));
        expect(e.message, contains('ANTISIT_MCP_CAMPUS_PASSWORD'));
        expect(e.message.contains(_secrets[0]), isFalse);
        expect(calls, 0);
        client.close();
      },
    );

    test(
      'reads use Bearer access token and campus credential body, recover after bounded 202 wait without logging',
      () async {
        final delays = <Duration>[];
        var calls = 0;
        final responses = <http.Response>[];
        final client = AntiSitClient(
          _httpConfig(),
          sleep: (d) async => delays.add(d),
          httpClient: MockClient((req) async {
            calls++;
            expect(req.method, 'POST');
            expect(req.url.path, '/api/campus-open/course-select/selected');
            expect(req.headers['authorization'], 'Bearer ${_secrets[0]}');
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            expect(body['student_id'], 'fake-student-id');
            expect(body['password'], _secrets[1]);
            expect(body['params'], {'xkkz_id': 'ctl'});
            final response = calls == 1
                ? http.Response(jsonEncode({'retry_after': 2}), 202)
                : http.Response(jsonEncode({'ok': true, 'data': []}), 200);
            responses.add(response);
            return response;
          }),
        );
        final map = await client.readCourse(
          '/api/campus-open/course-select/selected',
          {'xkkz_id': 'ctl'},
        );
        expect(map['ok'], true);
        expect(calls, 2);
        expect(delays, [const Duration(seconds: 2)]);
        expect(responses, hasLength(2));
        client.close();
      },
    );

    test('read retries are bounded for non-ready campus tunnel', () async {
      final delays = <Duration>[];
      var calls = 0;
      final client = AntiSitClient(
        _httpConfig(),
        sleep: (d) async => delays.add(d),
        httpClient: MockClient((_) async {
          calls++;
          return http.Response(jsonEncode({'retry_after': 1}), 202);
        }),
      );
      final e = await _caught(() => client.readCourse('/anything', {}));
      expect(e.code, 'tunnel_unavailable');
      expect(calls, 9);
      expect(delays, hasLength(8));
      client.close();
    });

    test(
      'write network failure and 2xx malformed body: exactly one POST, outcome uncertain, no retry, no secret leak',
      () async {
        var calls = 0;
        final client = AntiSitClient(
          _httpConfig(writes: true),
          httpClient: MockClient((_) async {
            calls++;
            throw http.ClientException(
              'socket reset containing ${_secrets[0]}',
            );
          }),
        );
        final e = await _caught(
          () => client.writeCourseOnce('/drop', {
            'token': 'secret-token-must-not-leak',
          }),
        );
        expect(e.code, 'write_outcome_uncertain');
        expect(e.uncertain, true);
        expect(calls, 1);
        expect(e.toString().contains(_secrets[0]), isFalse);
        expect(e.toString().contains('secret-token-must-not-leak'), isFalse);
        client.close();

        calls = 0;
        final bad = AntiSitClient(
          _httpConfig(writes: true),
          httpClient: MockClient((_) async {
            calls++;
            return http.Response('<html>bad gateway</html>', 200);
          }),
        );
        final e2 = await _caught(
          () => bad.writeCourseOnce('/select', {'a': 'b'}),
        );
        expect(e2.code, 'write_outcome_uncertain');
        expect(e2.uncertain, true);
        expect(calls, 1);
        bad.close();
      },
    );

    test(
      'write 202/429/5xx are uncertain single-shot; 401/403 and other 4xx are definite non-success single-shot',
      () async {
        for (final status in [202, 429, 500, 502, 503]) {
          var calls = 0;
          final client = AntiSitClient(
            _httpConfig(writes: true),
            httpClient: MockClient((_) async {
              calls++;
              return http.Response('{}', status);
            }),
          );
          final e = await _caught(() => client.writeCourseOnce('/select', {}));
          expect(e.code, 'write_outcome_uncertain', reason: 'HTTP $status');
          expect(e.uncertain, true, reason: 'HTTP $status');
          expect(calls, 1, reason: 'HTTP $status');
          client.close();
        }
        for (final status in [400, 401, 403, 404, 409, 422]) {
          var calls = 0;
          final client = AntiSitClient(
            _httpConfig(writes: true),
            httpClient: MockClient((req) async {
              calls++;
              expect(req.headers['authorization'], 'Bearer ${_secrets[0]}');
              return http.Response('{"error":"no retry"}', status);
            }),
          );
          final e = await _caught(() => client.writeCourseOnce('/select', {}));
          expect(e.uncertain, false, reason: 'HTTP $status');
          expect(
            e.code,
            status == 401 || status == 403
                ? 'auth_required'
                : 'write_request_rejected',
            reason: 'HTTP $status',
          );
          expect(calls, 1, reason: 'HTTP $status');
          client.close();
        }
      },
    );

    test(
      'server-mode write success returns server body once; gateway parses it as write result only from body, not HTTP 200 itself',
      () async {
        var calls = 0;
        final httpClient = MockClient((_) async {
          calls++;
          return http.Response(jsonEncode({'status': 200, 'body': '0'}), 200);
        });
        final client = AntiSitClient(
          _httpConfig(writes: true),
          httpClient: httpClient,
        );
        final r = await client.writeCourseOnce(
          '/api/campus-open/course-select/select',
          {'jxb_ids': 'token'},
        );
        expect(calls, 1);
        expect(r['body'], '0');
        final parsed = parseSelectResponse('${r['body']}', 200);
        expect(parsed.ok, false);
        expect(parsed.status, WriteStatus.unknown);
        client.close();
      },
    );
  });

  group('real stdio MCP process', () {
    test(
      'opt-in tools list, annotations, JSON-RPC calls and read-only errors stay on clean stdio with no config echo',
      () async {
        final transport = mcp.StdioClientTransport(
          mcp.StdioServerParameters(
            command: _dartExecutable(),
            args: ['run', 'packages/campus_mcp/bin/antisit_campus_mcp.dart'],
            environment: {
              'ANTISIT_MCP_BASE_URL': 'http://127.0.0.1:1',
              'ANTISIT_MCP_ACCESS_TOKEN': _secrets[0],
              'ANTISIT_MCP_STUDENT_ID': 'fake-student',
              'ANTISIT_MCP_CAMPUS_PASSWORD': _secrets[1],
              'ANTISIT_MCP_ENABLE_WRITES': '1',
            },
            workingDirectory: Directory.current.path,
            restartOnUnexpectedExit: false,
            stderrMode: ProcessStartMode.normal,
          ),
        );
        final client = mcp.McpClient(
          const mcp.Implementation(
            name: 'campus-mcp-test-client',
            version: '1.0.0',
          ),
          options: const mcp.McpClientOptions(protocol: mcp.McpProtocol.legacy),
        );
        try {
          await client.connect(transport).timeout(const Duration(seconds: 90));
          final listed = await client.listTools().timeout(
            const Duration(seconds: 20),
          );
          expect(listed.tools.map((t) => t.name), [
            'get_course_details',
            'preview_teaching_section_change',
            'apply_teaching_section_change',
          ]);
          final read = listed.tools.firstWhere(
            (t) => t.name == 'get_course_details',
          );
          expect(read.annotations?.readOnlyHint, true);
          expect(read.annotations?.destructiveHint, false);
          final preview = listed.tools.firstWhere(
            (t) => t.name == 'preview_teaching_section_change',
          );
          expect(preview.annotations?.readOnlyHint, true);
          expect(preview.annotations?.destructiveHint, false);
          final apply = listed.tools.firstWhere(
            (t) => t.name == 'apply_teaching_section_change',
          );
          expect(apply.annotations?.readOnlyHint, false);
          expect(apply.annotations?.destructiveHint, true);
          expect(apply.annotations?.idempotentHint, false);
          expect(
            ((apply.inputSchema.toJsonValue() as Map)['properties'] as Map).keys
                .toSet(),
            {'planId', 'planDigest'},
          );
          expect(
            ((read.inputSchema.toJsonValue() as Map)['properties'] as Map).keys
                .toSet(),
            {'query', 'courseRef', 'sectionRef', 'includeSections', 'page'},
          );

          final invalid = await client
              .callTool(
                const mcp.CallToolRequest(
                  name: 'apply_teaching_section_change',
                  arguments: {'planId': 1},
                ),
              )
              .timeout(const Duration(seconds: 20));
          final invalidText = jsonEncode(invalid.toJson());
          expect(invalid.isError, true);
          expect(invalidText.contains(_secrets[0]), isFalse);
          // SDK 可能先在输入 schema 层拒绝错误类型；这仍是 MCP isError，且不泄配置。
          expect(invalidText, isNotEmpty);

          final result = await client
              .callTool(
                const mcp.CallToolRequest(
                  name: 'get_course_details',
                  arguments: {},
                ),
              )
              .timeout(const Duration(seconds: 50));
          expect(result.isError, true);
          final text = (result.content.single as mcp.TextContent).text;
          final map = jsonDecode(text) as Map<String, dynamic>;
          expect(map['code'], 'upstream_unavailable');
          expect(text.contains(_secrets[0]), false);
          expect(text.contains(_secrets[1]), false);
        } finally {
          await client.close();
        }
      },
      timeout: const Timeout(Duration(seconds: 120)),
    );

    test(
      'default stdio process exposes only get_course_details; writes mode is off without explicit env=1',
      () async {
        final transport = mcp.StdioClientTransport(
          mcp.StdioServerParameters(
            command: _dartExecutable(),
            args: ['run', 'packages/campus_mcp/bin/antisit_campus_mcp.dart'],
            environment: {'ANTISIT_MCP_ENABLE_WRITES': 'true'},
            workingDirectory: Directory.current.path,
            restartOnUnexpectedExit: false,
            stderrMode: ProcessStartMode.normal,
          ),
        );
        final client = mcp.McpClient(
          const mcp.Implementation(
            name: 'campus-mcp-readonly-test',
            version: '1.0.0',
          ),
          options: const mcp.McpClientOptions(protocol: mcp.McpProtocol.legacy),
        );
        try {
          await client.connect(transport).timeout(const Duration(seconds: 90));
          final listed = await client.listTools().timeout(
            const Duration(seconds: 20),
          );
          expect(listed.tools.map((t) => t.name), ['get_course_details']);
        } finally {
          await client.close();
        }
      },
      timeout: const Timeout(Duration(seconds: 120)),
    );
  });
}
