import 'package:campus_core/campus_core.dart';

import 'gpt_text.dart';

/// AI 提供商插件：GPT（OpenAI 官方）。
class GptProvider extends AiProviderPlugin {
  const GptProvider();

  static const pluginId = 'gpt';

  @override
  String get id => pluginId;
  @override
  String get label => gp('plugin.label');
  @override
  String get description => gp('plugin.description');
  @override
  String get baseUrl => 'https://api.openai.com/v1';
  @override
  List<String> get models =>
      const ['gpt-5', 'gpt-5-mini', 'gpt-5-nano', 'gpt-4.1', 'gpt-4.1-mini', 'gpt-4o'];
  @override
  String get defaultModel => 'gpt-5-mini';
  @override
  String get docs => 'https://platform.openai.com/api-keys';
  @override
  String get applyLabel => gp('plugin.apply');
  @override
  String get logo => 'packages/plugin_ai_gpt/assets/gpt.svg';

  /// 官方关思考用 `reasoning_effort: none`。
  @override
  Map<String, dynamic> thinkingOff(String model) => const {'reasoning_effort': 'none'};
}

/// 插件包入口：tool/gen_plugins.dart 按包名登记；--dart-define=EXCLUDE_AI_GPT=true 时整包被摇掉。
const PluginBundle pluginBundle = PluginBundle(providers: [GptProvider()]);
