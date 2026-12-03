import 'dart:convert';

import 'package:qr/qr.dart';

import 'ext_text.dart';

/// 拓展页里画二维码（ctx.ui.qr）：返回内联 SVG，不引外部图片、不联网。
///
/// 只给拓展用的小工具（配对码 / 分享链接），所以直接用 String 编码字节，
/// 不做纠错等级选择：M 级在屏幕近距离扫描下已经够用。
class ExtQr {
  ExtQr._();

  /// 文本上限：M 级 version 40 的容量约 2331 字节；按 UTF-8 截到 1200 字符
  /// 仍可能超（中文 3 字节），编码失败时统一报「内容太长」。
  static int get maxChars => 1200;

  /// {text, margin?, scale?} → {svg, modules}。
  static Map<String, Object?> render(Object? args) {
    if (args is! Map) throw ArgumentError(etx('ext.bridge.qrArgs'));
    final text = '${args['text'] ?? ''}';
    if (text.trim().isEmpty) throw ArgumentError(etx('ext.bridge.qrEmpty'));
    if (text.length > maxChars) {
      throw ArgumentError(etx('ext.bridge.qrTooLong', [maxChars]));
    }
    final marginRaw = args['margin'];
    final margin = ((marginRaw is num ? marginRaw.toInt() : 4).clamp(0, 16));
    final QrImage image;
    final QrCode code;
    try {
      code = QrCode.fromData(
        data: text,
        errorCorrectLevel: QrErrorCorrectLevel.M,
      );
      image = QrImage(code);
    } catch (_) {
      throw ArgumentError(etx('ext.bridge.qrTooLong', [maxChars]));
    }
    final modules = code.moduleCount;
    final side = modules + margin * 2;
    final path = StringBuffer();
    for (var row = 0; row < modules; row++) {
      for (var col = 0; col < modules; col++) {
        if (!image.isDark(row, col)) continue;
        path.write('M${col + margin} ${row + margin}h1v1h-1z');
      }
    }
    final svg =
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 $side $side" '
        'width="$side" height="$side" shape-rendering="crispEdges" '
        'role="img" aria-label="QR">'
        '<rect width="$side" height="$side" fill="#fff"/>'
        '<path d="$path" fill="#000"/></svg>';
    return {
      'svg': svg,
      'modules': modules,
      'dataUrl': 'data:image/svg+xml;base64,${base64Encode(utf8.encode(svg))}',
    };
  }
}
