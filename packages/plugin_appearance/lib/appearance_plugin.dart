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
    return [
      ListTile(
        leading: const Icon(Icons.brightness_6_outlined),
        title: Text(at('plugin.tileTitle')),
        subtitle: Text('${registry.theme.name} · $mode',
            style: const TextStyle(fontSize: 12)),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const AppearanceSettingsPage())),
      ),
    ];
  }
}

/// 插件包入口：tool/gen_plugins.dart 按包名登记；--dart-define=EXCLUDE_APPEARANCE=true 时整包被摇掉。
const PluginBundle pluginBundle = PluginBundle(features: [AppearancePlugin()]);
