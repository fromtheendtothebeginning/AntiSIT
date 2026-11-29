import 'package:campus_core/campus_core.dart';

import 'gemini_text.dart';

/// AI 提供商插件：Gemini（Google，官方 OpenAI 兼容层）。
class GeminiProvider extends AiProviderPlugin {
  const GeminiProvider();

  static const pluginId = 'gemini';

  @override
  String get id => pluginId;
  @override
  String get label => gem('plugin.label');
  @override
  String get description => gem('plugin.description');
  @override
  String get baseUrl => 'https://generativelanguage.googleapis.com/v1beta/openai';
  @override
  List<String> get models => const [
        'gemini-3.7-flash', 'gemini-3.5-flash-lite', 'gemini-3.1-pro-preview',
        'gemini-2.5-pro', 'gemini-2.5-flash',
      ];
  @override
  String get defaultModel => 'gemini-2.5-flash';
  @override
  String get docs => 'https://aistudio.google.com/app/apikey';
  @override
  String get applyLabel => gem('plugin.apply');
  @override
  String get logo => 'packages/plugin_ai_gemini/assets/gemini.svg';

  /// 兼容层关思考用 `reasoning_effort: none`。
  @override
  Map<String, dynamic> thinkingOff(String model) => const {'reasoning_effort': 'none'};
}

/// 插件包入口：tool/gen_plugins.dart 按包名登记；--dart-define=EXCLUDE_AI_GEMINI=true 时整包被摇掉。
const PluginBundle pluginBundle = PluginBundle(providers: [GeminiProvider()]);
