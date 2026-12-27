import 'package:campus_core/campus_core.dart';

import 'core_bundles.dart';
import 'manifest.g.dart';

/// 组装插件注册表：宿主自带的核心插件 + 各插件包（清单由 tool/gen_plugins.dart 生成）。
/// 换插件集合只改 pubspec.yaml 后重跑生成器，这里不出现具体插件包，删包也不会留下悬空引用。
PluginRegistry buildAppRegistry() {
  final bundles = <PluginBundle>[appCoreBundle, ...pluginBundles];
  return PluginRegistry(
    features: [for (final b in bundles) ...b.features],
    themes: [for (final b in bundles) ...b.themes],
    providers: [for (final b in bundles) ...b.providers],
    capabilities: {for (final b in bundles) ...b.capabilities},
    featurePackages: pluginFeaturePackages,
    providerPackages: pluginProviderPackages,
    themePackages: pluginThemePackages,
    packagesWithTexts: bundledTextPackages,
    packagesWithConfig: bundledConfigPackages,
  );
}
