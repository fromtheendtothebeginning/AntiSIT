import 'package:flutter/widgets.dart';

import '../core_text.dart';
import '../widgets/common.dart';
import 'plugin.dart';

/// 一个主题包都没装时的兜底主题（见 `PluginRegistry.theme`）。
class FallbackTheme extends ThemePlugin {
  const FallbackTheme();

  @override
  String get id => 'theme.fallback';
  @override
  String get name => coreT('plugin.fallback.themeName');
  @override
  String get description => coreT('plugin.fallback.themeDesc');
  @override
  GlassPalette palette(Brightness brightness) =>
      brightness == Brightness.dark ? GlassPalette.dark : GlassPalette.light;
  @override
  List<GlassWell> wells(Brightness brightness) =>
      brightness == Brightness.dark ? kGlassWellsDark : kGlassWellsLight;
}

/// 一个提供商包都没装时的兜底（见 `PluginRegistry.resolveProvider`）。
/// 基址为空 → `AiConfig.ready` 为假，界面表现为「未配置」，不会崩。
class FallbackAiProvider extends AiProviderPlugin {
  const FallbackAiProvider();

  @override
  String get id => 'none';
  @override
  String get label => coreT('plugin.fallback.aiLabel');
  @override
  String get description => coreT('plugin.fallback.aiDesc');
  @override
  String get baseUrl => '';
  @override
  List<String> get models => const [];
  @override
  String get defaultModel => '';
  @override
  String get docs => '';
  @override
  String get applyLabel => coreT('plugin.fallback.aiApply');
  @override
  String get logo => '';
}
