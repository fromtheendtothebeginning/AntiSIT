import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 工具页本地缓存：留住上一次成功拉到的接口原始 JSON，key 含查询参数。
class ToolPageCache {
  static const _prefix = 'tool_page_cache_v1_';
  static const androidPrefix = 'flutter.$_prefix';
  static const _channel = MethodChannel('antisit/tool_page_cache');
  static bool get _useFiles => !kIsWeb && Platform.isAndroid;

  /// 主页首帧后在 Android 工作线程逐条迁移，失败的条目保留到下次启动。
  static Future<void> migrateAfterFirstFrame() async {
    if (!_useFiles) return;
    try {
      await _channel.invokeMethod<void>('migrate');
    } catch (error) {
      debugPrint('[缓存] 工具页迁移未完成 ${error.runtimeType}');
    }
  }

  /// 读某页缓存；没有 / 损坏 / 格式变化都返回 null。
  static Future<Map<String, dynamic>?> read(String key) async {
    try {
      final raw = _useFiles
          ? await _channel.invokeMethod<String>('read', key)
          : (await SharedPreferences.getInstance()).getString('$_prefix$key');
      if (raw == null || raw.isEmpty) return null;
      final j = jsonDecode(raw);
      return j is Map ? j.cast<String, dynamic>() : null;
    } catch (_) {
      return null;
    }
  }

  /// 写某页缓存（失败静默：缓存只是体验优化）。
  static Future<void> write(String key, Map<String, dynamic> value) async {
    try {
      if (_useFiles) {
        await _channel.invokeMethod<void>('write', [key, jsonEncode(value)]);
        return;
      }
      final sp = await SharedPreferences.getInstance();
      await sp.setString('$_prefix$key', jsonEncode(value));
    } catch (_) {}
  }

  /// 清空所有工具页缓存（退出登录 / 换账号）。
  static Future<void> clearAll() async {
    try {
      if (_useFiles) {
        await _channel.invokeMethod<void>('clear');
        return;
      }
      final sp = await SharedPreferences.getInstance();
      final keys = sp.getKeys().where((k) => k.startsWith(_prefix)).toList();
      for (final k in keys) {
        await sp.remove(k);
      }
    } catch (_) {}
  }
}
