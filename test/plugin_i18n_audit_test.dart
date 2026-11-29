import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 插件文案表的体检：每个包的 `assets/i18n/zh.json` 与代码里实际用到的 key 必须对得上。
///
/// 为什么要有它：文案搬进 json 之后，「代码里写了 key、json 里没有」不会报错——
/// [PluginI18n.t] 缺 key 时返回 key 本身，界面上就显示成 `form.save` 这种字样。
/// 这种错只有真机划到那一页才看得见，CI 全绿。这里把它变成一条必挂的测试。
///
/// **只认文案 helper 的调用，不认所有 `a.b` 字面量**：仓库里有大量 `storage.get`、
/// `edu.cn`、`market.json.sig`、`theme.ink` 这类扩展运行时 API 名 / 域名 / id，
/// 它们不是文案 key。所以这里先找出各包真正的 helper（函数体里调 [PluginI18n.t]），
/// 再只统计 `helper('...')`。
void main() {
  final packages = Directory('packages');

  /// 带文案表的包：包名 → 拍平后的 key 集合。
  Map<String, Set<String>> loadTables() {
    final out = <String, Set<String>>{};
    // 宿主自己也算一个包：文案表在 assets/i18n/zh.json。
    if (File('assets/i18n/zh.json').existsSync()) {
      final keys = <String>{};
      _collect(jsonDecode(File('assets/i18n/zh.json').readAsStringSync()), '', keys);
      out['campus_service'] = keys;
    }
    for (final e in packages.listSync()) {
      if (e is! Directory) continue;
      final pkg = e.path.split(Platform.pathSeparator).last;
      final zh = File('${e.path}/assets/i18n/zh.json');
      if (!zh.existsSync()) continue;
      final keys = <String>{};
      _collect(jsonDecode(zh.readAsStringSync()), '', keys);
      out[pkg] = keys;
    }
    return out;
  }

  /// 某个包 lib/ 下所有 dart 源码拼起来。
  String sourceOf(String pkg) {
    if (pkg == 'campus_service') {
      final buf = StringBuffer();
      final root = Directory('lib');
      if (root.existsSync()) {
        for (final f in root.listSync(recursive: true)) {
          if (f is File && f.path.endsWith('.dart')) {
            buf.writeAll(f.readAsLinesSync(), '\n');
          }
        }
      }
      return buf.toString();
    }
    final dir = Directory('packages/$pkg/lib');
    if (!dir.existsSync()) return '';
    final buf = StringBuffer();
    for (final f in dir.listSync(recursive: true)) {
      if (f is File && f.path.endsWith('.dart')) {
        buf.writeAll(f.readAsLinesSync(), '\n');
      }
    }
    return buf.toString();
  }

  /// 真正的文案 helper：函数体里出现 `PluginI18n.t(` 的 `String x(String key…)`。
  ///
  /// 不能只看形状：plugin_ext 里还有 `String s(String key) => json[key]` 这种
  /// JSON 取值器，名字与签名都像 helper，认错了就会把运行时数据键当成文案键。
  List<String> helpersOf(String src) {
    final out = <String>[];
    for (final m in RegExp(r'String (\w+)\(String key').allMatches(src)) {
      final end = m.end + 400;
      final tail = src.substring(m.end, end < src.length ? end : src.length);
      if (tail.contains('PluginI18n.t(')) out.add(m.group(1)!);
    }
    return out;
  }

  test('每个包里 helper 用到的 key，文案表里都有', () {
    final tables = loadTables();
    expect(
      tables,
      isNotEmpty,
      reason: '一个文案表都没找到，检查 packages/*/assets/i18n/zh.json',
    );
    final missing = <String>[];
    final noHelper = <String>[];
    for (final entry in tables.entries) {
      final src = sourceOf(entry.key);
      final helpers = helpersOf(src);
      if (helpers.isEmpty) {
        noHelper.add(entry.key);
        continue;
      }
      for (final helper in helpers) {
        for (final key in _helperCalls(helper, src)) {
          // 只认分层 key；单段字面量多半不是文案键。
          if (!key.contains('.')) continue;
          // 拼接出来的动态 key（terms.c$i / weekTypeLabel.$t）没法逐条对上，跳过。
          if (key.contains('\u0024') || key.contains('+')) continue;
          if (!entry.value.contains(key)) {
            missing.add('${entry.key}: $key');
          }
        }
      }
    }
    expect(
      noHelper,
      isEmpty,
      reason: '这些包有文案表但代码里找不到 helper（json 没接进代码）：\n${noHelper.join('\n')}',
    );
    expect(
      missing,
      isEmpty,
      reason: '这些 key 代码里在用但文案表里没有（界面上会显示成 key 本身）：\n${missing.join('\n')}',
    );
  });

  test('每个带文案表的包都在 pubspec 里声明了 assets/i18n/', () {
    final bad = <String>[];
    for (final e in packages.listSync()) {
      if (e is! Directory) continue;
      final pkg = e.path.split(Platform.pathSeparator).last;
      if (!File('${e.path}/assets/i18n/zh.json').existsSync()) continue;
      final pub = File('${e.path}/pubspec.yaml');
      if (!pub.existsSync() ||
          !pub.readAsStringSync().contains('assets/i18n/')) {
        bad.add(pkg);
      }
    }
    expect(
      bad,
      isEmpty,
      reason: '这些包有文案表却没声明资产，运行时读不到（会退回 key）：\n${bad.join('\n')}',
    );
  });


  test('每个有文案表的包都有加载时机（自己 init，或被启动期预加载覆盖）', () {
    // 文案表躺在包里不等于界面上读得到：要么插件自己在 init() 里 load，
    // 要么被 PluginRegistry 的启动期预加载按 plugin_folders.json 的清单覆盖。
    // 主题 / AI 提供商插件没有 init() 调用点，只能走后一条——漏了就是界面露 key。
    final listed = <String>{};
    final folders = File('assets/plugin_folders.json');
    if (folders.existsSync()) {
      final raw = jsonDecode(folders.readAsStringSync());
      final fs = raw is Map ? raw['folders'] : null;
      if (fs is List) {
        for (final f in fs) {
          if (f is Map) listed.add('${f['package']}');
        }
      }
    }
    final orphans = <String>[];
    for (final e in packages.listSync()) {
      if (e is! Directory) continue;
      final pkg = e.path.split(Platform.pathSeparator).last;
      if (!File('${e.path}/assets/i18n/zh.json').existsSync()) continue;
      if (listed.contains(pkg)) continue;
      if (sourceOf(pkg).contains('PluginI18n.load(')) continue;
      orphans.add(pkg);
    }
    expect(
      orphans,
      isEmpty,
      reason: '这些包有文案表却没人读（既不在 plugin_folders.json 里、init() 也没 load）：\n${orphans.join('\n')}',
    );
  });
}

/// 找出 `helper('...')` / `helper("...")` 里的字面量。
///
/// 前面不能紧贴字母 / 数字 / 下划线 / 点 / 美元符：helper 叫 `rt` 时 import 语句里也含
/// `rt`，不排除就会被当成一次调用，把文件名误判成缺 key。
Iterable<String> _helperCalls(String helper, String src) sync* {
  final escaped = RegExp.escape(helper);
  final prefix = r'(?:^|[^A-Za-z0-9_.$])';
  for (final quoted in [r"'([^']+)'", r'"([^"]+)"']) {
    final re = RegExp(prefix + escaped + r'\s*\(\s*' + quoted);
    for (final m in re.allMatches(src)) {
      yield m.group(1)!;
    }
  }
}

/// 分层 JSON 拍平成 `form.save` 这种 key（与 PluginI18n 内部一致）。
void _collect(Object? raw, String prefix, Set<String> out) {
  if (raw is! Map) return;
  for (final e in raw.entries) {
    final k = '$prefix${e.key}';
    final v = e.value;
    if (v is Map) {
      _collect(v, '$k.', out);
    } else if (v != null) {
      out.add(k);
    }
  }
}
