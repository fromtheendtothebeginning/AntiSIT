import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';
import 'ai_capability_impl.dart';
import 'ai_settings_page.dart';
import 'ai_text.dart';
import 'ai_vision.dart';

/// AI 设置：直连模式下自动识别验证码、识别校历截图里的调休，是课程表的软依赖。
class AiPlugin extends FeaturePlugin {
  const AiPlugin();

  static const pluginId = 'ai';

  @override
  String get id => pluginId;
  @override
  String get name => 'AI 设置'; // 插件清单里的稳定名，不做 i18n
  @override
  String get description => ait('plugin.description');
  @override
  List<String> get dependencies => const [PluginIds.network];
  @override
  int get settingsOrder => 60;

  @override
  Future<void> init() async {
    await Future.wait([
      PluginI18n.load(kAiTextId),
      PluginConfig.load('plugin_ai'),
    ]);
    // 配置含加密存储读取，改为摘要瓦片 / AI 设置页 / 各能力使用前按需读回。
  }

  /// AI 设置属于长期偏好，入口收在「我的 → 配置」页里。
  @override
  List<Widget> configTiles(BuildContext context, PluginRegistry registry) =>
      const [_AiSettingsTile()];
}

/// 状态摘要要在从设置页返回后刷新，所以自带一个 StatefulWidget。
class _AiSettingsTile extends StatefulWidget {
  const _AiSettingsTile();

  @override
  State<_AiSettingsTile> createState() => _AiSettingsTileState();
}

class _AiSettingsTileState extends State<_AiSettingsTile> {
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  Future<void> _prepare() async {
    try {
      await Future.wait([
        AiVision.I.ensureLoaded(),
        PluginRegistry.I.ensureAllPluginAssetsLoaded(),
      ]);
    } catch (e) {
      debugPrint('[AI] 读取配置摘要失败：$e');
    }
    if (mounted) setState(() => _ready = true);
  }

  @override
  Widget build(BuildContext context) {
    final vision = AiVision.I;
    return ListTile(
      leading: const Icon(Icons.auto_awesome_outlined),
      title: Text(ait('page.title')),
      subtitle: _ready
          ? Text(
              vision.available
                  ? ait('plugin.summaryOn', [vision.config.summary])
                  : ait('plugin.summaryOff'),
              style: const TextStyle(fontSize: 12),
            )
          : null,
      trailing: _ready
          ? const Icon(Icons.chevron_right)
          : const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
      onTap: _ready
          ? () async {
              await Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const AiSettingsPage()));
              if (mounted) setState(() {});
            }
          : null,
    );
  }
}

/// 内置的「自定义」提供商：任意 OpenAI 兼容服务，地址由用户自己填，不单独成包。
class CustomProvider extends AiProviderPlugin {
  const CustomProvider();

  @override
  String get id => 'custom';
  @override
  String get label => ait('provider.customLabel');
  @override
  String get description => ait('provider.customDescription');
  @override
  String get baseUrl => '';
  @override
  List<String> get models => const [];
  @override
  String get defaultModel => '';
  @override
  String get docs => '';
  @override
  String get applyLabel => ait('provider.applyKey');
  @override
  String get logo => 'packages/plugin_ai/assets/custom.svg';

  /// 地址与模型都由用户填，协议不确定，不加任何思考字段。
  @override
  Map<String, dynamic> thinkingOff(String model) => const {};
}

/// 插件包入口：清单生成器按包名登记；EXCLUDE_AI 开关为真时整包被摇树丢掉。
/// `capabilities` 的 key 就是本插件 id，消费方只按 [AiCapability] 接口取用，不 import 本包。
const PluginBundle pluginBundle = PluginBundle(
  features: [AiPlugin()],
  providers: [CustomProvider()],
  capabilities: {PluginIds.ai: AiCapabilityImpl()},
);
