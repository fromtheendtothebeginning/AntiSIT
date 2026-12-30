import 'package:flutter/material.dart';

import 'ecard_page.dart';
import 'ecard_text.dart';
import 'package:campus_core/campus_core.dart';

/// 校园码：动态付款码（默认 10 秒刷新，间隔可在「我的 → 配置」调整）+ 余额。
class EcardPlugin extends FeaturePlugin {
  const EcardPlugin();

  static const pluginId = 'ecard';

  @override
  Map<CampusQuery, CampusQueryHandler> get campusQueries => const {
    CampusQuery.bills: CampusToolReads.bills,
  };

  @override
  String get id => pluginId;
  @override
  String get name => '校园码'; // 插件清单里的稳定名，不做 i18n
  @override
  String get description => ec('plugin.description');
  @override
  List<String> get dependencies => const [PluginIds.network];

  /// 软依赖（不联动启停）：风险提醒开着时付款码被拦下，关掉立即恢复；
  /// 桌面卡片同理，装了就把余额同步过去。
  @override
  List<String> get optionalDependencies => const [
    PluginIds.risk,
    PluginIds.homeWidget,
    PluginIds.webview,
  ];

  /// 读随包走的文案表与配置（读不到就退回 key / 代码里的默认值）。
  @override
  Future<void> init() async {
    await Future.wait([
      PluginI18n.load(kEcardTextId),
      PluginConfig.load('plugin_ecard'),
    ]);
  }

  @override
  List<PluginNavItem> navItems(registry, tab) => [
    PluginNavItem(
      icon: Icons.qr_code_2_outlined,
      activeIcon: Icons.qr_code_2_outlined,
      label: ec('plugin.navLabel'),
      order: 20,
      // myTab 取底栏实时下标：前面有插件被停用时会前移，不能写死。
      build: (index) => EcardPage(activeTab: tab, myTab: index),
    ),
  ];
}

/// 插件包入口：tool/gen_plugins.dart 按包名登记；--dart-define=EXCLUDE_ECARD=true 时整包被摇掉。
const PluginBundle pluginBundle = PluginBundle(features: [EcardPlugin()]);
