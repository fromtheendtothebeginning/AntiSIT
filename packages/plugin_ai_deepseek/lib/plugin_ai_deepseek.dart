import 'package:campus_core/campus_core.dart';

import 'deepseek_text.dart';

/// AI 提供商插件：DeepSeek（深度求索官方），走 OpenAI 兼容端点。
class DeepSeekProvider extends AiProviderPlugin {
  const DeepSeekProvider();

  static const pluginId = 'deepseek';

  @override
  String get id => pluginId;
  @override
  String get label => dsx('plugin.label');
  @override
  String get description => dsx('plugin.description');
  @override
  String get baseUrl => 'https://api.deepseek.com';
  @override
  List<String> get models => const ['deepseek-flash', 'deepseek-v4-pro'];
  @override
  String get defaultModel => 'deepseek-flash';
  @override
  String get docs => 'https://platform.deepseek.com/api_keys';
  @override
  String get applyLabel => dsx('plugin.apply');
  @override
  String get logo => 'packages/plugin_ai_deepseek/assets/deepseek.svg';

  /// 关思考固定发 `thinking: {type: disabled}`，与官方 index 一致。
  @override
  Map<String, dynamic> thinkingOff(String model) => const {
    'thinking': {'type': 'disabled'},
  };

  /// DeepSeek 的思考档位走 `thinking.budget_tokens`（官方 index 的写法），
  /// 不是 OpenAI 的 reasoning_effort：乱发后者会被当成未知字段。
  @override
  Map<String, dynamic> reasoningEffort(String model, String effort) => {
    'thinking': {
      'type': 'enabled',
      'budget_tokens': switch (effort) {
        'low' => 2048,
        'high' => 16384,
        _ => 8192,
      },
    },
  };
}

/// 插件包入口：tool/gen_plugins.dart 按包名登记；--dart-define=EXCLUDE_AI_DEEPSEEK=true 时整包被摇掉。
const PluginBundle pluginBundle = PluginBundle(providers: [DeepSeekProvider()]);
