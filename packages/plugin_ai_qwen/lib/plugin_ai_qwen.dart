import 'package:campus_core/campus_core.dart';

import 'qwen_text.dart';

/// AI 提供商插件：Qwen（通义千问 / 阿里云百炼，走兼容模式端点）。
class QwenProvider extends AiProviderPlugin {
  const QwenProvider();

  static const pluginId = 'qwen';

  @override
  String get id => pluginId;
  @override
  String get label => qw('plugin.label');
  @override
  String get description => qw('plugin.description');
  @override
  String get baseUrl => 'https://dashscope.aliyuncs.com/compatible-mode/v1';
  @override
  List<String> get models => const [
        'qwen3.8-max', 'qwen3.7-max', 'qwen3.7-plus', 'qwen3.6-plus',
        'qwen-max', 'qwen-plus', 'qwen-turbo',
      ];
  @override
  String get defaultModel => 'qwen-max';
  @override
  String get docs => 'https://bailian.console.aliyun.com/?apiKey=1';
  @override
  String get applyLabel => qw('plugin.apply');
  @override
  String get logo => 'packages/plugin_ai_qwen/assets/qwen.svg';

  /// 兼容模式关思考用 `enable_thinking: false`。
  @override
  Map<String, dynamic> thinkingOff(String model) => const {'enable_thinking': false};

  /// 通义千问只有「开 / 关」两态，没有分档：选了档位就保持开启，不额外发字段。
  @override
  Map<String, dynamic> reasoningEffort(String model, String effort) =>
      effort == 'none' ? const {'enable_thinking': false} : const {};
}

/// 插件包入口：tool/gen_plugins.dart 按包名登记；--dart-define=EXCLUDE_AI_QWEN=true 时整包被摇掉。
const PluginBundle pluginBundle = PluginBundle(providers: [QwenProvider()]);
