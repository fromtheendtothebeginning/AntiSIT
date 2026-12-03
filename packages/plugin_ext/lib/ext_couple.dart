import 'package:campus_core/campus_core.dart';

import 'ext_text.dart';
import 'ext_timetable.dart';

/// 情侣课表配对（ctx.couple）：走 AntiSIT 站内接口，需要账号登录。
///
/// 只同步「课表快照」：双方各自上传自己的，配对后互相读取；不涉及成绩、
/// 学籍、校园凭据。配对码 / 邀请由服务端生成与校验，拓展页只负责展示与输入。
class ExtCoupleChannel {
  ExtCoupleChannel();

  static final RegExp codePattern = RegExp(r'^[23456789A-HJ-NP-Z]{6}$');

  /// 把用户输入 / 二维码里的码统一成 6 位大写码（去掉空格与横线）。
  static String normalizeCode(String raw) =>
      raw.toUpperCase().replaceAll(RegExp(r'[\s\-]'), '');

  /// 从 deep link / 扫码原文里提取配对码；提不出来返回 null。
  static String? extractCode(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return null;
    final direct = normalizeCode(text);
    if (codePattern.hasMatch(direct)) return direct;
    final uri = Uri.tryParse(text);
    if (uri != null) {
      final q = uri.queryParameters['code'];
      if (q != null) {
        final code = normalizeCode(q);
        if (codePattern.hasMatch(code)) return code;
      }
    }
    final m = RegExp(
      r'(?:^|[^A-Z0-9])([23456789A-HJ-NP-Z]{6})(?:[^A-Z0-9]|$)',
    ).firstMatch(text.toUpperCase());
    return m?.group(1);
  }

  Future<Object?> call(String method, Object? args) async {
    switch (method) {
      case 'couple.status':
        return _statusJson(await _guard(ApiClient.I.coupleStatus));
      case 'couple.invite':
        final r = await _guard(ApiClient.I.coupleInvite);
        return _inviteJson(r);
      case 'couple.join':
        final code = normalizeCode(args is Map ? '${args['code'] ?? ''}' : '');
        if (!codePattern.hasMatch(code)) {
          throw ArgumentError(etx('ext.bridge.coupleCodeBad'));
        }
        final r = await _guard(() => ApiClient.I.coupleJoin(code));
        return _statusJson(r);
      case 'couple.sync':
        final raw = args is Map ? args['data'] : null;
        final data = raw is Map
            ? Map<String, dynamic>.from(raw)
            : Map<String, dynamic>.from(await ExtTimetable.snapshot(null));
        return _guard(() => ApiClient.I.couplePushTimetable(data));
      case 'couple.leave':
        return _guard(ApiClient.I.coupleLeave);
      default:
        throw ArgumentError(etx('ext.bridge.unknownMethod', [method]));
    }
  }

  Future<Map<String, dynamic>> _guard(
    Future<Map<String, dynamic>> Function() run,
  ) async {
    if (AppState.I.token == null || AppState.I.serverUrl.isEmpty) {
      throw ArgumentError(etx('ext.bridge.loginRequired'));
    }
    try {
      return await run();
    } on ApiError catch (e) {
      if (e.code == 401) {
        throw ArgumentError(etx('ext.bridge.loginRequired'));
      }
      if (e.code == 404) {
        throw ArgumentError(etx('ext.bridge.coupleServerOld'));
      }
      throw ArgumentError(e.message);
    }
  }

  static Map<String, Object?> _statusJson(Map<String, dynamic> r) {
    final partner = r['partner'];
    final invite = r['invite'];
    final partnerTimetable = r['partner_timetable'];
    return {
      'paired': r['paired'] == true,
      'partner': partner is Map
          ? {'nickname': '${partner['nickname'] ?? '对方'}'}
          : null,
      'pairedAt': r['paired_at'],
      'invite': invite is Map
          ? _inviteJson(Map<String, dynamic>.from(invite))
          : null,
      'partner_timetable': partnerTimetable is Map
          ? {
              'updated_at': partnerTimetable['updated_at'],
              'data': partnerTimetable['data'],
            }
          : null,
    };
  }

  static Map<String, Object?> _inviteJson(Map<String, dynamic> r) {
    final code = '${r['code'] ?? ''}';
    return {
      'code': code,
      'expires_at': r['expires_at'],
      'expires_in': r['expires_in'],
      'deep_link': '${r['deep_link'] ?? 'antisit://couple?code=$code'}',
    };
  }
}
