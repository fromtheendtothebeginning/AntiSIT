import 'package:campus_core/campus_core.dart';

import 'glm_text.dart';

/// AI 提供商插件：GLM（智谱 AI）。
class GlmProvider extends AiProviderPlugin {
  const GlmProvider();

  static const pluginId = 'glm';

  @override
  String get id => pluginId;
  @override
  String get label => glx('plugin.label');
  @override
  String get description => glx('plugin.description');
  @override
  String get baseUrl => 'https://open.bigmodel.cn/api/paas/v4';
  @override
  List<String> get models => const [
        'glm-5.3', 'glm-5.2', 'glm-5.1', 'glm-4.7', 'glm-4.7-flash', 'glm-4.6', 'glm-4.5-air',
      ];
  @override
  String get defaultModel => 'glm-4.6';
  @override
  String get docs => 'https://open.bigmodel.cn/usercenter/apikeys';
  @override
  String get applyLabel => glx('plugin.apply');
  @override
  String get logo => 'packages/plugin_ai_glm/assets/glm.svg';

  /// 不关思考：思考字段格式不确定，硬加可能 400，交给模型默认。
  @override
  Map<String, dynamic> thinkingOff(String model) => const {};

  /// 智谱的档位字段是 `thinking.type`（enabled/disabled），没有分档；
  /// 要「低 / 高」只能靠提示词，这里不硬加字段（发错了整条请求 400）。
  @override
  Map<String, dynamic> reasoningEffort(String model, String effort) => const {};
}

/// 插件包入口：tool/gen_plugins.dart 按包名登记；--dart-define=EXCLUDE_AI_GLM=true 时整包被摇掉。
const PluginBundle pluginBundle = PluginBundle(providers: [GlmProvider()]);
