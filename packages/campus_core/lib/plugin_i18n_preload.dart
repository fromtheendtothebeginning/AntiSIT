import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';

import 'core_text.dart';
import 'plugin_config.dart';
import 'plugin_i18n.dart';

/// 宿主随包发布的「插件文件夹清单」（生成物，见 tool/gen_plugins.dart）。
const String kPluginFoldersAsset = 'assets/plugin_folders.json';

/// 契约层自己的包名：它的文案表也要在最早的时机装上。
const String _corePackage = kCoreTextId;

/// 读生成物拿全部插件包名；读不到（测试环境 / 清单缺失）返回空表，不抛异常。
Future<List<String>> pluginPackagesWithTexts() async {
  try {
    final text = await rootBundle.loadString(kPluginFoldersAsset);
    final raw = jsonDecode(text);
    final folders = raw is Map ? raw['folders'] : null;
    if (folders is! List) return const [];
    final out = <String>[];
    for (final f in folders) {
      final name = f is Map ? '${f['package'] ?? ''}'.trim() : '';
      if (name.isNotEmpty) out.add(name);
    }
    return out;
  } catch (_) {
    // 测试环境不一定有宿主资产；缺清单 → 只是少装几份文案，界面退回 key，不崩。
    return const [];
  }
}

/// 启动期一次性预加载：**全部**插件包（含被停用的）的文案表与参数表。
///
/// 为什么要它：
/// * 主题插件 / AI 提供商插件没有 `init()` 调用点——[PluginRegistry.initAll] 只遍历
///   启用的 [FeaturePlugin]，它们把文案搬进 `assets/i18n/zh.json` 后没人读；
/// * 被停用的功能插件不 init，但插件管理页仍要显示它的名称 / 介绍；
/// 所以这里按**包名清单**加载，而不是按启用列表。
///
/// 每个包各自 try/catch：读不到文案 / 配置顶多界面上露出 key、排版用默认值，
/// 绝不能把启动流程卡住（boot_page 的 step() 只是兜底，别让它真被触发）。
Future<void> loadAllPluginTexts() async {
  Future<void> one(String pkg) async {
    try {
      await PluginI18n.load(pkg, quiet: true);
    } catch (_) {}
    try {
      await PluginConfig.load(pkg, quiet: true);
    } catch (_) {}
  }

  final jobs = <Future<void>>[one(_corePackage)];
  for (final pkg in await pluginPackagesWithTexts()) {
    if (pkg == _corePackage) continue;
    jobs.add(one(pkg));
  }
  await Future.wait(jobs);
}

/// 只加载指定插件包的文案与已有参数表（核心包由调用方显式放进 [packages]）。
///
/// 启动时用它代替全量预载；参数表只对真实存在的包发起请求，避免必然失败的资源读取。
Future<void> loadPluginPackageAssets(
  Iterable<String> packages, {
  Set<String> configPackages = const {},
}) async {
  Future<void> one(String pkg) async {
    try {
      await PluginI18n.load(pkg, quiet: true);
    } catch (_) {}
    if (!configPackages.contains(pkg)) return;
    try {
      await PluginConfig.load(pkg, quiet: true);
    } catch (_) {}
  }

  final names = packages.where((p) => p.trim().isNotEmpty).toSet();
  await Future.wait([for (final pkg in names) one(pkg)]);
}
