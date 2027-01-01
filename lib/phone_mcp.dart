import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:campus_core/campus_core.dart';
import 'package:mcp_dart/mcp_dart.dart' as mcp;

import 'phone_mcp_writes.dart';

class _PhoneMcpSession {
  _PhoneMcpSession({required this.server, required this.transport});

  final mcp.McpServer server;
  final mcp.StreamableHTTPServerTransport transport;
}

/// 一个前台页面拥有一个 MCP 服务。令牌仅对此次开启有效，永不落盘。
class PhoneMcp {
  PhoneMcp._(
    this._http,
    this._api,
    this._tools,
    this._writes,
    this.token,
    this._session,
    this._expiresAt,
  );

  static const defaultPort = 17653;
  static const defaultTtl = Duration(minutes: 15);

  /// 单次连接允许的最长有效期；后台模式可在 UI 中选择，最高 3 小时。
  static const maxTtl = Duration(hours: 3);

  /// 同一令牌下允许同时保留的 MCP 会话上限；旧客户端异常消失时不会无限占资源。
  static const _maxSessions = 8;

  final HttpServer _http;
  final CampusReadApi _api;
  final List<CampusQuery> _tools;
  final PhoneMcpWrites? _writes;
  final String token;
  final CampusReadSession _session;
  final DateTime _expiresAt;
  final _sessions = <String, _PhoneMcpSession>{};
  bool _closed = false;
  int _pending = 0;

  Uri get endpoint => Uri.http('127.0.0.1:${_http.port}', '/mcp');

  /// 本次会话的绝对到期时间；到期后即使计时器尚未触发，请求也会被拒绝。
  DateTime get expiresAt => _expiresAt;

  static Future<PhoneMcp> start(
    CampusReadApi api, {
    int port = defaultPort,
    Duration ttl = defaultTtl,
    Set<CampusWrite> write = const {},
    ConfirmMcpWrite? confirm,
  }) async {
    final tools = api.queries;
    final writes = confirm == null
        ? null
        : PhoneMcpWrites(api.registry, write, confirm);
    if (tools.isEmpty && (writes == null || writes.tools.isEmpty)) {
      throw const CampusReadError('unavailable');
    }
    if (ttl <= Duration.zero || ttl > maxTtl) {
      throw ArgumentError.value(
        ttl,
        'ttl',
        'must be positive and at most 3 hours',
      );
    }
    final session = CampusReadSession();
    final expiresAt = DateTime.now().add(ttl);
    final random = Random.secure();
    final token = base64UrlEncode(
      List.generate(24, (_) => random.nextInt(256)),
    );
    final http = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    final service = PhoneMcp._(
      http,
      api,
      tools,
      writes,
      token,
      session,
      expiresAt,
    );
    try {
      http.listen(service._handle, onError: (Object _) {});
      return service;
    } catch (_) {
      await service.close();
      rethrow;
    }
  }

  bool get active =>
      !_closed && _session.isCurrent && DateTime.now().isBefore(_expiresAt);

  Future<mcp.CallToolResult> _call(
    Future<Map<String, Object?>> Function() invoke,
  ) async {
    try {
      if (!active) throw const CampusReadError('unavailable');
      final value = await invoke();
      if (!active) throw const CampusReadError('unavailable');
      return mcp.CallToolResult(
        content: [mcp.TextContent(text: jsonEncode(value))],
        structuredContent: value,
      );
    } on CampusReadError catch (error) {
      return mcp.CallToolResult(
        isError: true,
        content: [
          mcp.TextContent(
            text: error.code == 'write_outcome_uncertain'
                ? 'write_outcome_uncertain 结果未确认，请先在手机或学校系统核实，禁止自动重试。'
                : error.code,
          ),
        ],
      );
    }
  }

  void _registerTools(mcp.McpServer server) {
    for (final query in _tools) {
      server.registerTool(
        query.tool,
        description: query.description,
        inputSchema:
            mcp.JsonSchema.fromJson(query.schema) as mcp.ToolInputSchema,
        annotations: mcp.ToolAnnotations(
          readOnlyHint: true,
          destructiveHint: false,
          idempotentHint: true,
          openWorldHint: query.scope != CampusScope.timetable,
        ),
        callback: (args, _) => _call(() => _api.call(query.tool, args)),
      );
    }
    final writes = _writes;
    if (writes == null) return;
    final refs = CampusWriteRefs();
    for (final tool in writes.tools) {
      server.registerTool(
        tool.tool,
        description: tool.lookup
            ? tool.description
            : '${tool.description} 需在手机逐次确认，禁止自动重试。',
        inputSchema:
            mcp.JsonSchema.fromJson(tool.schema) as mcp.ToolInputSchema,
        annotations: mcp.ToolAnnotations(
          readOnlyHint: tool.lookup,
          destructiveHint: !tool.lookup,
          idempotentHint: tool.lookup,
          openWorldHint: true,
        ),
        callback: (args, extra) => _call(
          () => writes.call(
            tool,
            args,
            refs,
            () =>
                active &&
                !extra.signal.aborted &&
                _sessions.values.any((s) => identical(s.server, server)),
          ),
        ),
      );
    }
  }

  String _newSessionId() {
    final random = Random.secure();
    return base64UrlEncode(
      List.generate(18, (_) => random.nextInt(256)),
    ).replaceAll('=', '');
  }

  /// 每个客户端会话都有独立的 MCP 生命周期，断开后再次 initialize 不会被当成重复握手。
  Future<_PhoneMcpSession> _createSession() async {
    final server = mcp.McpServer(
      const mcp.Implementation(name: 'antisit-phone', version: '1.0.0'),
    );
    _registerTools(server);
    late final _PhoneMcpSession session;
    final transport = mcp.StreamableHTTPServerTransport(
      options: mcp.StreamableHTTPServerTransportOptions(
        sessionIdGenerator: _newSessionId,
        enableJsonResponse: true,
        onsessioninitialized: (sessionId) {
          _sessions[sessionId] = session;
        },
      ),
    );
    session = _PhoneMcpSession(server: server, transport: transport);
    transport.onclose = () {
      final sessionId = transport.sessionId;
      if (sessionId != null && identical(_sessions[sessionId], session)) {
        _sessions.remove(sessionId);
      }
    };
    await server.connect(transport);
    return session;
  }

  Future<void> _disposeSession(_PhoneMcpSession session) async {
    final sessionId = session.transport.sessionId;
    if (sessionId != null && identical(_sessions[sessionId], session)) {
      _sessions.remove(sessionId);
    }
    try {
      await session.server.close();
    } catch (_) {}
    try {
      await session.transport.close();
    } catch (_) {}
  }

  Future<void> _trimSessions({required _PhoneMcpSession keep}) async {
    while (_sessions.length > _maxSessions) {
      String? victimId;
      for (final entry in _sessions.entries) {
        if (!identical(entry.value, keep)) {
          victimId = entry.key;
          break;
        }
      }
      if (victimId == null) break;
      final victim = _sessions.remove(victimId)!;
      await _disposeSession(victim);
    }
  }

  bool _isInitialize(Object? message) =>
      message is Map && message['method'] == 'initialize';

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    Future<void> reject(int code, {String? allow}) async {
      response.statusCode = code;
      if (allow != null) response.headers.set(HttpHeaders.allowHeader, allow);
      try {
        await response.close();
      } catch (_) {}
    }

    try {
      response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
      if (!active || request.uri.path != '/mcp' || request.uri.hasQuery) {
        return await reject(HttpStatus.notFound);
      }
      // 只面向本机原生客户端，拒绝网页 Origin 和非回环 Host。
      if (request.headers['origin'] != null ||
          !const {'localhost', '127.0.0.1'}.contains(request.headers.host)) {
        return await reject(HttpStatus.forbidden);
      }
      if (request.headers.value(HttpHeaders.authorizationHeader) !=
          'Bearer $token') {
        response.headers.set(HttpHeaders.wwwAuthenticateHeader, 'Bearer');
        return await reject(HttpStatus.unauthorized);
      }

      final sessionId = request.headers.value('mcp-session-id');
      if (request.method == 'DELETE') {
        final session = sessionId == null ? null : _sessions[sessionId];
        if (session == null) {
          return await reject(
            sessionId == null ? HttpStatus.badRequest : HttpStatus.notFound,
          );
        }
        try {
          await session.transport.handleRequest(request);
        } finally {
          await _disposeSession(session);
        }
        return;
      }
      if (request.method != 'POST') {
        return await reject(HttpStatus.methodNotAllowed, allow: 'POST, DELETE');
      }
      if (_pending >= 8) return await reject(HttpStatus.tooManyRequests);

      _pending++;
      try {
        final bytes = <int>[];
        await for (final chunk in request.timeout(const Duration(seconds: 5))) {
          if (bytes.length + chunk.length > 65536) {
            return await reject(HttpStatus.requestEntityTooLarge);
          }
          bytes.addAll(chunk);
        }
        final message = jsonDecode(utf8.decode(bytes));
        if (message is! Map<String, dynamic> || !active) {
          return await reject(HttpStatus.badRequest);
        }

        if (sessionId != null) {
          final session = _sessions[sessionId];
          if (session == null) return await reject(HttpStatus.notFound);
          await session.transport.handleRequest(request, message);
          return;
        }
        if (!_isInitialize(message)) {
          return await reject(HttpStatus.badRequest);
        }

        while (_sessions.length >= _maxSessions) {
          final oldestId = _sessions.keys.first;
          final oldest = _sessions.remove(oldestId)!;
          await _disposeSession(oldest);
        }
        final session = await _createSession();
        try {
          await session.transport.handleRequest(request, message);
        } finally {
          if (session.transport.sessionId == null) {
            await _disposeSession(session);
          } else {
            await _trimSessions(keep: session);
          }
        }
      } finally {
        _pending--;
      }
    } catch (_) {
      // 客户端断开、手动停止或响应已经关闭时，尽量返回 400 即可。
      try {
        await reject(HttpStatus.badRequest);
      } catch (_) {}
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _http.close(force: true);
    final sessions = _sessions.values.toList();
    _sessions.clear();
    for (final session in sessions) {
      await _disposeSession(session);
    }
  }
}
