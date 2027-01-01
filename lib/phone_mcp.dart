import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:campus_core/campus_core.dart';
import 'package:mcp_dart/mcp_dart.dart' as mcp;

/// 一个前台页面拥有一个只读 MCP 服务。令牌仅对此次开启有效，永不落盘。
class PhoneMcp {
  PhoneMcp._(this._http, this._api, this.token, this._session, this._expiresAt);

  static const defaultPort = 17653;
  static const defaultTtl = Duration(minutes: 15);

  /// 单次连接允许的最长有效期；后台模式可在 UI 中选择，最高 3 小时。
  static const maxTtl = Duration(hours: 3);
  final HttpServer _http;
  final CampusReadApi _api;
  final String token;
  final CampusReadSession _session;
  final DateTime _expiresAt;
  final _server = mcp.McpServer(
    const mcp.Implementation(name: 'antisit-phone', version: '1.0.0'),
  );
  final _transport = mcp.StreamableHTTPServerTransport(
    options: mcp.StreamableHTTPServerTransportOptions(enableJsonResponse: true),
  );
  bool _closed = false;
  int _pending = 0;

  Uri get endpoint => Uri.http('127.0.0.1:${_http.port}', '/mcp');

  /// 本次会话的绝对到期时间；到期后即使计时器尚未触发，请求也会被拒绝。
  DateTime get expiresAt => _expiresAt;

  static Future<PhoneMcp> start(
    CampusReadApi api, {
    int port = defaultPort,
    Duration ttl = defaultTtl,
  }) async {
    if (api.queries.isEmpty) throw const CampusReadError('unavailable');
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
    final service = PhoneMcp._(http, api, token, session, expiresAt);
    try {
      for (final query in api.queries) {
        service._server.registerTool(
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
          callback: (args, _) => service._call(query, args),
        );
      }
      await service._server.connect(service._transport);
      http.listen(service._handle, onError: (Object _) {});
      return service;
    } catch (_) {
      await service.close();
      rethrow;
    }
  }

  bool get active =>
      !_closed && _session.isCurrent && DateTime.now().isBefore(_expiresAt);

  Future<mcp.CallToolResult> _call(CampusQuery query, CampusJson args) async {
    try {
      if (!active) throw const CampusReadError('unavailable');
      final value = await _api.call(query.tool, args);
      if (!active) throw const CampusReadError('unavailable');
      return mcp.CallToolResult(
        content: [mcp.TextContent(text: jsonEncode(value))],
        structuredContent: value,
      );
    } on CampusReadError catch (error) {
      return mcp.CallToolResult(
        isError: true,
        content: [mcp.TextContent(text: error.code)],
      );
    }
  }

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    Future<void> reject(int code) async {
      response.statusCode = code;
      await response.close();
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
      if (request.method != 'POST') {
        response.headers.set(HttpHeaders.allowHeader, 'POST');
        return await reject(HttpStatus.methodNotAllowed);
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
        await _transport.handleRequest(request, message);
      } finally {
        _pending--;
      }
    } catch (_) {
      // 客户端断开或手动停止时响应可能已经关闭。
      try {
        await reject(HttpStatus.badRequest);
      } catch (_) {}
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _http.close(force: true);
    await _server.close();
  }
}
