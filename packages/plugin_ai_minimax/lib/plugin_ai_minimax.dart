import 'package:campus_core/campus_core.dart';

import 'minimax_text.dart';

/// AI 提供商插件：MiniMax（国内站 api.minimax.cn，OpenAI 兼容端点）。
/// 模型 id 首字母大写；只有 M3 系列支持识图，M2.x 纯文本，故内置列表只列 M3。
class MiniMaxProvider extends AiProviderPlugin {
  const MiniMaxProvider();

  static const pluginId = 'minimax';

  @override
  String get id => pluginId;
  @override
  String get label => mmx('plugin.label');
  @override
  String get description => mmx('plugin.description');
  @override
  String get baseUrl => 'https://api.minimax.cn/v1';
  @override
  List<String> get models => const ['MiniMax-M3'];
  @override
  String get defaultModel => 'MiniMax-M3';
  @override
  String get docs => 'https://platform.minimax.cn/user-center/basic-information/interface-key';
  @override
  String get applyLabel => mmx('plugin.apply');
  @override
  String get logo => 'packages/plugin_ai_minimax/assets/minimax.svg';

  @override
  Map<String, dynamic> thinkingOff(String model) =>
      MiniMaxThinking.off(model);

  @override
  Map<String, dynamic> reasoningEffort(String model, String effort) =>
      MiniMaxThinking.effort(model, effort);
}

/// M Plan（原 Token Plan）订阅：与按量付费同域名，靠 `sk-cp-` 前缀 Key 区分，两边不可互换。
/// 订阅 Key 只能调套餐内模型，要用 M3 得换按量付费 Key，所以这里只列套餐模型。
class MiniMaxTokenPlanProvider extends AiProviderPlugin {
  const MiniMaxTokenPlanProvider();

  static const pluginId = 'minimaxtokenplan';

  @override
  String get id => pluginId;
  @override
  String get label => mmx('plan.label');
  @override
  String get description => mmx('plan.description');
  @override
  String get baseUrl => 'https://api.minimax.cn/v1';
  @override
  List<String> get models => const ['MiniMax-M3.1-Flash-Preview'];
  @override
  String get defaultModel => 'MiniMax-M3.1-Flash-Preview';
  @override
  String get docs => 'https://platform.minimax.cn/console/plan';
  @override
  String get applyLabel => mmx('plan.apply');
  @override
  String get logo => 'packages/plugin_ai_minimax/assets/minimax.svg';

  @override
  Map<String, dynamic> thinkingOff(String model) =>
      MiniMaxThinking.off(model);

  @override
  Map<String, dynamic> reasoningEffort(String model, String effort) =>
      MiniMaxThinking.effort(model, effort);
}

/// 两家共用的关思考写法：M3 用 `thinking: {type: disabled}`（M2.x 忽略）；
/// M3.1 只支持 adaptive 思考，发 disabled 直接 400，改用最浅档 `reasoning_effort: low`。
abstract final class MiniMaxThinking {
  static Map<String, dynamic> off(String model) => model.startsWith('MiniMax-M3.1')
      ? const {'reasoning_effort': 'low'}
      : const {
          'thinking': {'type': 'disabled'}
        };

  /// 档位：M3.1 认 reasoning_effort（low / medium / high）；M3 只有 thinking.type 两态，
  /// 选了档位就当开启思考（具体深浅交给模型），'none' 才关。
  static Map<String, dynamic> effort(String model, String effort) {
    if (effort == 'none') return off(model);
    if (model.startsWith('MiniMax-M3.1')) return {'reasoning_effort': effort};
    return const {'thinking': {'type': 'enabled'}};
  }
}

/// 插件包入口：tool/gen_plugins.dart 按包名登记；--dart-define=EXCLUDE_AI_MINIMAX=true 时整包被摇掉。
const PluginBundle pluginBundle =
    PluginBundle(providers: [MiniMaxProvider(), MiniMaxTokenPlanProvider()]);
