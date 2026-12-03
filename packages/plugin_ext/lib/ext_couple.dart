import 'couple_p2p.dart';
import 'ext_text.dart';

/// 情侣课表配对（ctx.couple）：局域网设备直连，不经过 AntiSIT 服务器。
///
/// 配对码 / 二维码只是「怎么找到对方」的线索；课表在两台设备之间直接 HTTP 传输，
/// 数据不离开局域网。配对记录存在本机（按拓展 id 隔离），卸载拓展后一起清掉。
class ExtCoupleChannel {
  ExtCoupleChannel({required this.extId});

  final String extId;
  late final CoupleP2PService _service = CoupleP2PService(extId: extId);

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
        return _service.status();
      case 'couple.invite':
        return _service.invite(
          name: args is Map ? '${args['name'] ?? ''}' : '',
        );
      case 'couple.join':
        final raw = args is Map ? '${args['code'] ?? ''}' : '${args ?? ''}';
        if (raw.trim().isEmpty) {
          throw ArgumentError(etx('ext.bridge.coupleCodeBad'));
        }
        return _service.join(raw);
      case 'couple.sync':
        return _service.sync(args);
      case 'couple.leave':
        return _service.leave();
      default:
        throw ArgumentError(etx('ext.bridge.unknownMethod', [method]));
    }
  }

  void dispose() => _service.dispose();
}
