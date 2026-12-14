import 'dart:io';

import 'package:flutter/services.dart';

import 'ext_text.dart';

/// 拓展拍照（`camera.capture`）：拉起系统相机拍一张，把**降采样压缩后**的 JPEG 交给拓展。
///
/// 为什么是「拍完就压」：手机原图动辄 4000px、8 MB 以上，base64 之后过 WebView 通道
/// 会把页面内存打满；压缩放在原生侧（[ExtCameraBridge]），拓展拿到的就是能直接
/// 画进 canvas 的尺寸（默认最长边 2000px、质量 85）。
///
/// 拍照不落盘、不进相册：临时文件在 cacheDir/capture/，回传后立即删除。
/// 只有 Android 有原生快门（iOS 走相册 / 网页 input 取图）。
class ExtCameraService {
  ExtCameraService._();

  static final ExtCameraService I = ExtCameraService._();

  static const MethodChannel _channel = MethodChannel('antisit/ext_camera');

  /// 这台设备能不能拍照（没有相机 App 的机型 / 非 Android 返回 false）。
  Future<bool> available() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('available') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// `camera.capture({maxSide?, quality?})` → `{base64, mime, width, height, size}`；
  /// 用户取消返回 **null**（不是异常，拓展据此静默收场）。
  Future<Map<String, Object?>?> capture(Object? args) async {
    if (!Platform.isAndroid) {
      throw ArgumentError(etx('ext.camera.unsupported'));
    }
    final a = args is Map ? args : const <String, Object?>{};
    final maxSide = _clampInt(a['maxSide'], 640, 4096, 2000);
    final quality = _clampInt(a['quality'], 40, 100, 85);
    final Map<Object?, Object?>? shot;
    try {
      shot = await _channel.invokeMethod<Map<Object?, Object?>>('capture', {
        'maxSide': maxSide,
        'quality': quality,
      });
    } on MissingPluginException {
      throw ArgumentError(etx('ext.camera.unsupported'));
    } on PlatformException catch (e) {
      // 原生侧已经把「没权限 / 没相机 App / 内存不足」翻成了人话，原样交给拓展。
      throw ArgumentError(e.message ?? etx('ext.camera.failed'));
    }
    if (shot == null) return null;
    final raw = '${shot['base64'] ?? ''}';
    if (raw.isEmpty) throw ArgumentError(etx('ext.camera.empty'));
    return {
      'base64': raw,
      'mime': '${shot['mime'] ?? 'image/jpeg'}',
      'width': _asInt(shot['width']),
      'height': _asInt(shot['height']),
      'size': _asInt(shot['size']),
    };
  }

  /// `camera.scan({maxSide?, quality?, guide?})`：原生**实时取景 + 取景框**的拍照页。
  ///
  /// 和 [capture] 的区别就是那个框：用户在取景时能看见纸张该放在哪，拍完还会把
  /// 框在照片里的位置（归一化 0..1 的矩形）带回来，拓展可以据此做裁边先验。
  /// 相机内核用不起来时原生侧会自己回落到系统相机——那就没有 `frame` 字段。
  /// 用户取消返回 **null**。
  Future<Map<String, Object?>?> scan(Object? args) async {
    if (!Platform.isAndroid) {
      throw ArgumentError(etx('ext.camera.unsupported'));
    }
    final a = args is Map ? args : const <String, Object?>{};
    final maxSide = _clampInt(a['maxSide'], 640, 4096, 2000);
    final quality = _clampInt(a['quality'], 40, 100, 85);
    final Map<Object?, Object?>? shot;
    try {
      shot = await _channel.invokeMethod<Map<Object?, Object?>>('scan', {
        'maxSide': maxSide,
        'quality': quality,
        // 目前只有 A4 一种取景框；参数位留着，将来加「整幅 / 名片」不用改接口。
        'guide': '${a['guide'] ?? 'a4'}',
      });
    } on MissingPluginException {
      throw ArgumentError(etx('ext.camera.unsupported'));
    } on PlatformException catch (e) {
      throw ArgumentError(e.message ?? etx('ext.camera.failed'));
    }
    if (shot == null) return null;
    final raw = '${shot['base64'] ?? ''}';
    if (raw.isEmpty) throw ArgumentError(etx('ext.camera.empty'));
    final result = <String, Object?>{
      'base64': raw,
      'mime': '${shot['mime'] ?? 'image/jpeg'}',
      'width': _asInt(shot['width']),
      'height': _asInt(shot['height']),
      'size': _asInt(shot['size']),
    };
    // 用户在取景页自由拖出来的四角（归一化 0..1，顺序 TL/TR/BR/BL）；
    // 比 frame 那个外接矩形准得多，拓展应优先用它当裁边先验。
    final quad = shot['quad'];
    if (quad is List && quad.length >= 4) {
      final points = <Map<String, double>>[];
      for (final raw in quad.take(4)) {
        if (raw is Map) {
          points.add({'x': _asDouble(raw['x']), 'y': _asDouble(raw['y'])});
        }
      }
      if (points.length == 4) result['quad'] = points;
    }
    final frame = shot['frame'];
    if (frame is Map) {
      result['frame'] = {
        'x': _asDouble(frame['x']),
        'y': _asDouble(frame['y']),
        'w': _asDouble(frame['w']),
        'h': _asDouble(frame['h']),
      };
    }
    return result;
  }

  /// 参数容错：网页给字符串 / 小数 / 越界值都不该让拍照整个失败。
  static int _clampInt(Object? raw, int min, int max, int fallback) {
    final value = raw is num
        ? raw.round()
        : int.tryParse('${raw ?? ''}'.trim()) ?? fallback;
    return value < min ? min : (value > max ? max : value);
  }

  static int _asInt(Object? raw) {
    if (raw is num) return raw.round();
    return int.tryParse('${raw ?? ''}'.trim()) ?? 0;
  }

  static double _asDouble(Object? raw) {
    if (raw is num) return raw.toDouble();
    return double.tryParse('${raw ?? ''}'.trim()) ?? 0;
  }
}
