import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:campus_core/campus_core.dart';

/// 全部测试的统一前置：把每个插件自带的文案表（assets/i18n/zh.json）装进来。
///
/// 为什么要它：插件文案已经挪到 `packages/<包>/assets/i18n/zh.json`，界面按 key 取。
/// 测试里没有启动流程（`PluginRegistry.initAll()` 不会跑），不预加载的话
/// 每个用例看到的都是 key 本身，断言全挂——那是测试环境的问题，不是产品坏了。
///
/// **直接从源码目录读文件，不走 rootBundle**：一旦在测试里初始化
/// `TestWidgetsFlutterBinding`，所有 HTTP 请求都会被拦成 400
/// （flutter_test 的沙箱行为），纯网络的用例（如 Cookie 会话）就全挂了。
/// 读盘 + [PluginI18n.install] 不需要 binding，行为跟 App 里一致。
///
/// Flutter 会自动识别 test/ 下的这个文件，每个测试文件执行一次
/// `testExecutable(main)`。
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  final packages = Directory('packages')
      .listSync()
      .whereType<Directory>()
      .map((d) => d.path.split(Platform.pathSeparator).last)
      .where((p) => File('packages/$p/assets/i18n/zh.json').existsSync());
  // 宿主自己也算一个「包」：它的文案表在 assets/i18n/zh.json（包名 campus_service）。
  const hostPackage = 'campus_service';
  final tables = <String, File>{
    for (final p in packages) p: File('packages/$p/assets/i18n/zh.json'),
    if (File('assets/i18n/zh.json').existsSync())
      hostPackage: File('assets/i18n/zh.json'),
  };
  for (final e in tables.entries) {
    final raw = jsonDecode(e.value.readAsStringSync());
    PluginI18n.install(e.key, _flatten(raw, ''));
  }
  if (File('assets/config.json').existsSync()) {
    final raw = jsonDecode(File('assets/config.json').readAsStringSync());
    PluginConfig.install(hostPackage, _flattenConfig(raw, ''));
  }
  // 可调参数同理：插件用 assets/config.json 里的值，测试里也得先装进来。
  for (final p in packages) {
    final cfg = File('packages/$p/assets/config.json');
    if (!cfg.existsSync()) continue;
    final raw = jsonDecode(cfg.readAsStringSync());
    PluginConfig.install(p, _flattenConfig(raw, ''));
  }
  await testMain();
}

/// 配置表：分层的 JSON 拍平成 `navOpacity.min` 这种 key（与 [PluginConfig] 内部一致）。
Map<String, Object?> _flattenConfig(Object? raw, String prefix) {
  final out = <String, Object?>{};
  if (raw is! Map) return out;
  for (final e in raw.entries) {
    final k = '$prefix${e.key}';
    final v = e.value;
    if (v is Map) {
      out.addAll(_flattenConfig(v, '$k.'));
    } else if (v != null) {
      out[k] = v;
    }
  }
  return out;
}

/// 与 [PluginI18n] 内部一样：分层的 JSON 拍平成 `form.save` 这种 key。
Map<String, String> _flatten(Object? raw, String prefix) {
  final out = <String, String>{};
  if (raw is! Map) return out;
  for (final e in raw.entries) {
    final k = '$prefix${e.key}';
    final v = e.value;
    if (v is Map) {
      out.addAll(_flatten(v, '$k.'));
    } else if (v != null) {
      out[k] = '$v';
    }
  }
  return out;
}
