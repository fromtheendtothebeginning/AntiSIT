import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 插件文案表：从 `packages/<包名>/assets/i18n/<语言>.json` 读，按 key 取中文。
///
/// 为什么不用 Flutter 的 intl / ARB：这个 App 的插件是「一个文件夹一个包」，
/// 每个插件自己带文案、自己加载，宿主不掺和；插件被删掉，它的文案也跟着没了，
/// 不会在宿主里留一堆用不上的 key。
///
/// 用法：
/// ```dart
/// await PluginI18n.load('plugin_timetable');      // 启动时一次
/// Text(PluginI18n.t('plugin_timetable', 'form.save'));
/// Text(PluginI18n.t('plugin_timetable', 'week.count', ['3']));
/// ```
///
/// **没加载 / 没有这个 key 时返回 key 本身**（而不是抛异常）：文案缺失只该显示出
/// 一个可疑的 key，不该让整个页面白屏。测试里忘了先 load 就能一眼看出来。
class PluginI18n {
  PluginI18n._();

  /// 已加载的文案表：「包名/语言」→ key → 文本。
  static final Map<String, Map<String, String>> _tables = {};

  /// 正在加载的：同一张表并发调用只读一次盘。
  static final Map<String, Future<void>> _loading = {};

  /// 「包名/语言」→ 实际读的那个资产路径（诊断与测试用）。
  ///
  /// 存在的理由：宿主的表不在插件那套 `packages/<包名>/` 下，路径写错就会整屏
  /// 露出 key；测试环境偏偏两条路径都能读通，光看「有没有读到」抓不住。
  /// 有了它就能断言「真的是从约定的那个文件读的」。
  static final Map<String, String> _paths = {};

  /// 默认语言：目前只有中文，以后加英文就是多读一份 en.json。
  static const String defaultLocale = 'zh';

  /// 文案表在工程里的路径。
  ///
  /// 默认是「插件包」的约定：`packages/<包名>/assets/i18n/<语言>.json`。
  /// 宿主（根工程）不是 packages/ 下的包，它的表在 `assets/i18n/`，所以调用方
  /// 必须把 [assetPath] 传进来——用默认路径读宿主会读不到，界面会整屏露出
  /// `profile.title` 这种 key（曾经真的这样发出去过一次内测版）。
  static String assetFor(
    String package, {
    String locale = defaultLocale,
    String? assetPath,
  }) => assetPath ?? 'packages/$package/assets/i18n/$locale.json';

  /// 读一个插件的文案表（重复调用不重复读盘）。[locale] 缺省 = 中文。
  ///
  /// [quiet] = true 时读失败不打印（启动期批量预加载用：没带文案表的包本来就会
  /// 落到这条分支，逐个 print 只是噪声）。
  /// [assetPath] 只有宿主用（见 [assetFor]）。
  static Future<void> load(
    String package, {
    String locale = defaultLocale,
    bool quiet = false,
    String? assetPath,
  }) {
    final path = assetFor(package, locale: locale, assetPath: assetPath);
    // 同一份表可能被两种写法加载（显式路径 / 默认路径），按「包名/语言」去重。
    final id = '$package/$locale';
    if (_tables.containsKey(id)) return Future.value();
    final running = _loading[id];
    if (running != null) return running;
    return _loading[id] = _loadOnce(id, path, package, locale, quiet);
  }

  static Future<void> _loadOnce(
    String id,
    String path,
    String package,
    String locale,
    bool quiet,
  ) async {
    try {
      final text = await rootBundle.loadString(path);
      _tables[id] = _flatten(jsonDecode(text), '');
      _paths[id] = path;
    } catch (e) {
      // 插件没带文案表 / 表坏了：留空，t() 回落成 key，界面不至于崩。
      if (!quiet) debugPrint('[i18n] $package/$locale 读取失败：$e');
      _tables.putIfAbsent(id, () => {});
    }
  }

  /// JSON 允许分层（`{"form": {"save": "保存"}}`），拍平成 `form.save`。
  static Map<String, String> _flatten(Object? raw, String prefix) {
    final out = <String, String>{};
    if (raw is Map) {
      for (final e in raw.entries) {
        final k = '$prefix${e.key}';
        final v = e.value;
        if (v is Map) {
          out.addAll(_flatten(v, '$k.'));
        } else if (v != null) {
          out[k] = '$v';
        }
      }
    }
    return out;
  }

  /// 这张表实际是从哪个资产路径读进来的（没读过返回 null）。
  ///
  /// 断言「路径没写错」用它：只判断 loaded() 不够——测试环境里几条错误路径
  /// 也读得通（真实安装包读不到），结果就是测试全绿、装机整屏露 key。
  static String? loadedPath(String package, {String locale = defaultLocale}) =>
      _paths['$package/$locale'];

  /// 是否已经加载过（页面可以先判断，避免一帧显示出 key）。
  static bool loaded(String package, {String locale = defaultLocale}) =>
      _tables.containsKey('$package/$locale');

  /// 取一条文案；[args] 依次替换 `{0}`、`{1}`…；缺 key 返回 key 本身。
  static String t(
    String package,
    String key, [
    List<Object?> args = const [],
    String locale = defaultLocale,
  ]) {
    final raw = _tables['$package/$locale']?[key] ?? key;
    if (args.isEmpty || !raw.contains('{')) return raw;
    var out = raw;
    for (var i = 0; i < args.length; i++) {
      out = out.replaceAll('{$i}', '${args[i]}');
    }
    return out;
  }

  /// 测试用：塞一张现成的表进来（不读盘）。
  @visibleForTesting
  static void install(
    String package,
    Map<String, String> table, {
    String locale = defaultLocale,
  }) {
    _tables['$package/$locale'] = Map<String, String>.from(table);
  }

  /// 测试用：清掉已加载的表。
  @visibleForTesting
  static void reset() {
    _tables.clear();
    _paths.clear();
    _loading.clear();
  }
}
