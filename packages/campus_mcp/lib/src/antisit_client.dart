import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'config.dart';
import 'models.dart';

typedef Sleep = Future<void> Function(Duration duration);

/// AntiSIT 服务器模式的鉴权与课程 POST 适配器。
///
/// 凭据只在 Authorization/JSON body 里；异常不附响应正文、URL 查询或请求体。
/// 读请求可有限重试；写请求严格一次，超时/5xx/网关不确定永不重发。
class AntiSitClient {
  AntiSitClient(this.config, {http.Client? httpClient, Sleep? sleep})
    : _http = httpClient ?? http.Client(),
      _sleep = sleep ?? Future<void>.delayed;

  final McpConfig config;
  final http.Client _http;
  final Sleep _sleep;
  String? _token;
  bool _closed = false;

  void close() {
    if (!_closed) {
      _closed = true;
      _http.close();
    }
  }

  Uri _uri(String path) {
    final base = config.baseUrl.replaceAll(RegExp(r'/+$'), '');
    return Uri.parse('$base$path');
  }

  void _requireConfig() {
    if (!config.configured) {
      throw CampusException(
        'not_configured',
        'MCP 服务配置不完整，请检查缺少的环境变量：${config.missing.join('、')}。',
      );
    }
  }

  Future<String> _ensureToken({required bool read}) async {
    _requireConfig();
    if (config.hasAccessToken) return config.accessToken;
    final cached = _token;
    if (cached != null && cached.isNotEmpty) return cached;
    final response = await _sendRaw(
      'POST',
      _uri('/api/login'),
      headers: const {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      },
      body: jsonEncode({
        'username': config.accountUsername,
        'password': config.accountPassword,
      }),
      timeout: const Duration(seconds: 25),
      uncertainOnNetwork: false,
    );
    if (response.statusCode != 200) {
      if (response.statusCode == 401 || response.statusCode == 403) {
        throw const CampusException(
          'account_login_failed',
          'AntiSIT 服务账号登录被拒绝，请检查 MCP 宿主配置。',
        );
      }
      throw const CampusException(
        'upstream_unavailable',
        '暂时无法登录 AntiSIT 服务，请稍后再试。',
      );
    }
    try {
      final decoded = jsonDecode(response.body);
      final token = decoded is Map
          ? '${decoded['access_token'] ?? ''}'.trim()
          : '';
      if (token.isEmpty) throw const FormatException('missing token');
      _token = token;
      return token;
    } catch (_) {
      throw const CampusException('upstream_bad_response', 'AntiSIT 登录响应格式异常。');
    }
  }

  Future<http.Response> _sendRaw(
    String method,
    Uri uri, {
    required Map<String, String> headers,
    required String body,
    required Duration timeout,
    required bool uncertainOnNetwork,
  }) async {
    try {
      if (method == 'POST') {
        return await _http
            .post(uri, headers: headers, body: body)
            .timeout(timeout);
      }
      return await _http.get(uri, headers: headers).timeout(timeout);
    } catch (_) {
      if (uncertainOnNetwork) {
        throw const CampusException(
          'write_outcome_uncertain',
          '写请求已尝试发送，但连接中断或超时，结果不确定；请先只读核实。',
          uncertain: true,
        );
      }
      throw const CampusException(
        'upstream_unavailable',
        '连接 AntiSIT 服务失败或超时，尚未写入。',
      );
    }
  }

  Map<String, dynamic> _courseBody(Map<String, String>? params) => {
    'student_id': config.studentId,
    'password': config.campusPassword,
    if (params != null) 'params': params,
  };

  /// 读课程接口：只对读请求做登录失效后的重新登录与有限隧道等待/限流等待。
  Future<Map<String, dynamic>> readCourse(
    String path,
    Map<String, String>? params,
  ) async {
    var relogin = 0;
    var retries = 0;
    var waitedMs = 0;
    while (true) {
      final token = await _ensureToken(read: true);
      final response = await _sendRaw(
        'POST',
        _uri(path),
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode(_courseBody(params)),
        timeout: const Duration(seconds: 55),
        uncertainOnNetwork: false,
      );
      if (response.statusCode == 401 &&
          relogin == 0 &&
          config.hasAccountLogin &&
          !config.hasAccessToken) {
        relogin++;
        _token = null;
        continue;
      }
      if (response.statusCode == 401 || response.statusCode == 403) {
        throw const CampusException(
          'auth_required',
          'AntiSIT 服务鉴权失效，请重新配置账号或访问令牌。',
        );
      }
      if (response.statusCode == 202) {
        retries++;
        final delay =
            _waitFromBody(
              response.body,
              retryAfterHeader: response.headers['retry-after'],
            ) ??
            const Duration(seconds: 1);
        final ms = delay.inMilliseconds;
        if (retries > 8 || waitedMs + ms > 46000) {
          throw const CampusException('tunnel_unavailable', '校园隧道仍在准备，请稍后重试。');
        }
        waitedMs += ms;
        await _sleep(delay);
        continue;
      }
      if (response.statusCode == 429) {
        retries++;
        if (retries > 2) {
          throw const CampusException(
            'rate_limited',
            'AntiSIT 服务请求过于频繁，请稍后重试；尚未写入。',
          );
        }
        final delay =
            _waitFromBody(
              response.body,
              retryAfterHeader: response.headers['retry-after'],
            ) ??
            const Duration(seconds: 1);
        final ms = delay.inMilliseconds.clamp(0, 5000);
        if (waitedMs + ms > 10000) {
          throw const CampusException(
            'rate_limited',
            'AntiSIT 服务请求过于频繁，请稍后重试；尚未写入。',
          );
        }
        waitedMs += ms;
        await _sleep(Duration(milliseconds: ms));
        continue;
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw const CampusException('upstream_unavailable', '教务查询暂时不可用，尚未写入。');
      }
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is! Map) throw const FormatException('not object');
        final map = Map<String, dynamic>.from(decoded);
        if (map['ok'] == false) {
          throw const CampusException(
            'upstream_rejected',
            '教务查询未成功，请稍后重试；尚未写入。',
          );
        }
        return map;
      } catch (e) {
        if (e is CampusException) rethrow;
        throw const CampusException('upstream_bad_response', '教务响应格式异常，尚未写入。');
      }
    }
  }

  Duration? _waitFromBody(String body, {String? retryAfterHeader}) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) {
        for (final k in const [
          'retry_after',
          'retry_after_seconds',
          'wait_seconds',
        ]) {
          final v = decoded[k];
          final n = v is num ? v.toDouble() : double.tryParse('${v ?? ''}');
          if (n != null && n.isFinite) {
            return Duration(milliseconds: (n.clamp(0, 10) * 1000).round());
          }
        }
      }
    } catch (_) {}
    final header = double.tryParse((retryAfterHeader ?? '').trim());
    if (header != null && header.isFinite) {
      return Duration(milliseconds: (header.clamp(0, 10) * 1000).round());
    }
    return null;
  }

  /// 真实写入：不重登、不重试、不跟随任何应用层补偿。调用方必须在发送前消费一次性计划。
  Future<Map<String, dynamic>> writeCourseOnce(
    String path,
    Map<String, String> params,
  ) async {
    final token = await _ensureToken(read: false);
    final response = await _sendRaw(
      'POST',
      _uri(path),
      headers: {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode(_courseBody(params)),
      timeout: const Duration(seconds: 45),
      uncertainOnNetwork: true,
    );
    final status = response.statusCode;
    if (status == 401 || status == 403) {
      throw const CampusException(
        'auth_required',
        'AntiSIT 鉴权失效，写请求未发送到教务；请处理后重新预览。',
      );
    }
    if (status == 202 || status == 429 || status >= 500) {
      throw const CampusException(
        'write_outcome_uncertain',
        '服务端可能未完成或已转交教务；结果不确定，请先只读核实，不要直接重试。',
        uncertain: true,
      );
    }
    if (status < 200 || status >= 300) {
      throw const CampusException(
        'write_request_rejected',
        '写请求被服务端拒绝；尚无证据表明教务已执行，请只读核实。',
      );
    }
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is! Map) throw const FormatException('not object');
      return Map<String, dynamic>.from(decoded);
    } catch (_) {
      throw const CampusException(
        'write_outcome_uncertain',
        '写请求收到异常响应；结果不确定，请先只读核实。',
        uncertain: true,
      );
    }
  }
}
