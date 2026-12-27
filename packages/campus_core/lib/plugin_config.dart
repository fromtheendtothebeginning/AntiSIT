import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 插件的可调参数：`packages/<包名>/assets/config.json` 读进来，按 key 取值。
///
/// 为什么要有它：尺寸 / 上限 / 默认值这类「以后还会改」的数字本来散在源码里，
/// 调一个格子高矮要 grep 半天还得重编译；放进插件自己的 JSON 之后，改配置就是改数据。
///
/// **读不到 / 缺项 / 类型不对时返回调用方的 [fallback]**：配置坏掉顶多按默认排版，
/// 不该让页面起不来。测试里没 load 过也不影响（每次都落到 fallback）。
///
/// 用法：
/// ```dart
/// await PluginConfig.load('plugin_timetable');
/// final h = PluginConfig.doubleOf('plugin_timetable', 'slotHeight', 56);
/// ```
class PluginConfig {
  PluginConfig._();

  /// 「包名」→ 拍平后的 key/value（支持分层 JSON：`{"grid": {"slot": 56}}` → `grid.slot`）。
  static final Map<String, Map<String, Object?>> _tables = {};

  static final Map<String, Future<void>> _loading = {};

  /// 读一个插件的配置（重复调用不重复读盘）。
  ///
  /// [quiet] = true 时读失败不打印（启动期批量预加载用：没带配置表的包本来就会
  /// 落到这条分支，逐个 print 只是噪声）。
  static Future<void> load(String package, {bool quiet = false}) {
    if (_tables.containsKey(package)) return Future.value();
    final running = _loading[package];
    if (running != null) return running;
    return _loading[package] = _loadOnce(package, quiet);
  }

  static Future<void> _loadOnce(String package, bool quiet) async {
    try {
      final text = await rootBundle.loadString(
        'packages/$package/assets/config.json',
      );
      final raw = jsonDecode(text);
      _tables[package] = _flatten(raw, '');
    } catch (e) {
      if (!quiet) debugPrint('[config] $package/config.json 读取失败：$e');
      _tables.putIfAbsent(package, () => {});
    }
  }

  static Map<String, Object?> _flatten(Object? raw, String prefix) {
    final out = <String, Object?>{};
    if (raw is Map) {
      for (final e in raw.entries) {
        final k = '$prefix${e.key}';
        final v = e.value;
        if (v is Map) {
          out.addAll(_flatten(v, '$k.'));
        } else if (v != null) {
          out[k] = v;
        }
      }
    }
    return out;
  }

  /// 是否已经加载过。
  static bool loaded(String package) => _tables.containsKey(package);

  /// 一个小数；缺项 / 类型不对返回 [fallback]。
  static double doubleOf(String package, String key, double fallback) {
    final v = _tables[package]?[key];
    return v is num ? v.toDouble() : fallback;
  }

  /// 一个整数；缺项 / 类型不对返回 [fallback]。
  static int intOf(String package, String key, int fallback) {
    final v = _tables[package]?[key];
    return v is num ? v.toInt() : fallback;
  }

  /// 一个布尔；缺项 / 类型不对返回 [fallback]。
  static bool boolOf(String package, String key, bool fallback) {
    final v = _tables[package]?[key];
    return v is bool ? v : fallback;
  }

  /// 一个字符串；缺项返回 [fallback]。
  static String stringOf(String package, String key, String fallback) {
    final v = _tables[package]?[key];
    return v is String ? v : fallback;
  }

  /// 一个字符串列表；缺项 / 类型不对返回 [fallback]。
  static List<String> stringsOf(
    String package,
    String key,
    List<String> fallback,
  ) {
    final v = _tables[package]?[key];
    if (v is! List) return fallback;
    return [for (final e in v) '$e'];
  }

  /// 测试用：塞一份扁平表进来（不读盘）。
  @visibleForTesting
  static void install(String package, Map<String, Object?> table) {
    _tables[package] = Map<String, Object?>.from(table);
  }

  /// 测试用：清掉已加载的表。
  @visibleForTesting
  static void reset() {
    _tables.clear();
    _loading.clear();
  }
}
