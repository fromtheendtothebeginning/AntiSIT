import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'appearance_settings_page.dart';
import 'appearance_text.dart';

/// 外观设置：主题、夜间模式、界面跟手切换、预测式返回动画等二级页入口。
/// 取值本身存在 core 的 [AppState] 里（壳层行为要读到它们）。
class AppearancePlugin extends FeaturePlugin {
  const AppearancePlugin();

  static const pluginId = 'appearance';

  @override
  String get id => pluginId;
  @override
  String get name => '外观设置'; // 插件清单里的稳定名，不做 i18n
  @override
  String get description => at('plugin.description');
  @override
  int get settingsOrder => 20; // 「我的」设置卡：连接设置之后、配置之前。

  /// 启动时读随包走的文案表与配置（都按「读不到就用默认」处理）。
  @override
  Future<void> init() async {
    await Future.wait([
      PluginI18n.load(kAppearanceTextId),
      PluginConfig.load('plugin_appearance'),
    ]);
  }

  @override
  List<Widget> settingsTiles(BuildContext context, PluginRegistry registry) {
    final mode = at(switch (AppState.I.themeMode) {
      ThemeMode.light => 'mode.light',
      ThemeMode.dark => 'mode.dark',
      _ => 'mode.system',
    });
    return [_AppearanceTile(registry: registry, mode: mode)];
  }
}

/// 外观入口的摘要要显示当前主题名；主题文案按需读取，读完前不拿 key 或裸 ID 冒充名字。
class _AppearanceTile extends StatefulWidget {
  const _AppearanceTile({required this.registry, required this.mode});

  final PluginRegistry registry;
  final String mode;

  @override
  State<_AppearanceTile> createState() => _AppearanceTileState();
}

class _AppearanceTileState extends State<_AppearanceTile> {
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  Future<void> _prepare() async {
    try {
      await widget.registry.ensureAllPluginAssetsLoaded();
    } catch (e) {
      debugPrint('[外观] 读取主题资源失败：$e');
    }
    if (mounted) setState(() => _ready = true);
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: const Icon(Icons.brightness_6_outlined),
      title: Text(at('plugin.tileTitle')),
      subtitle: _ready
          ? Text(
              '${widget.registry.theme.name} · ${widget.mode}',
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
          ? () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const AppearanceSettingsPage()),
            )
          : null,
    );
  }
}

/// 插件包入口：tool/gen_plugins.dart 按包名登记；--dart-define=EXCLUDE_APPEARANCE=true 时整包被摇掉。
const PluginBundle pluginBundle = PluginBundle(features: [AppearancePlugin()]);
