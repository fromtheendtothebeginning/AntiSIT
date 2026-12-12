import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// 把导出的 .ics 交给系统日历打开（Android 原生通道 `antisit/calendar`）。
///
/// 与"导出并分享"的区别只在最后一步：不走分享面板，直接唤起系统日历 App，
/// 由它解析这份 .ics 并弹自己的导入页。不申请日历权限，也不在应用里解析导入。
class SystemCalendarOpen {
  const SystemCalendarOpen._();

  static const _channel = MethodChannel('antisit/calendar');

  /// 只有 Android 侧注册了这条通道；其它平台回退到"导出并分享"。
  static bool get supported => !kIsWeb && Platform.isAndroid;

  /// 写临时 .ics 再交给系统；返回 true = 已唤起处理方。
  /// 返回 false 一般是这台设备没有能打开 text/calendar 的 App。
  static Future<bool> open(String text, String fileName) async {
    final dir = Directory('${(await getTemporaryDirectory()).path}/calendar');
    await dir.create(recursive: true);
    final file = File('${dir.path}/$fileName');
    await file.writeAsBytes(utf8.encode(text)); // .ics 用 UTF-8
    try {
      return await _channel.invokeMethod<bool>('open', {'path': file.path}) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}
