import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'electricity_mcp.dart';
import 'electricity_page.dart';
import 'electricity_text.dart';

/// 宿舍电费：查余额、充值、历史余额曲线。
class ElectricityPlugin extends FeaturePlugin {
  const ElectricityPlugin();

  static const pluginId = 'electricity';

  @override
  Map<CampusWrite, CampusWriteHandler> get campusWrites => const {
    CampusWrite.electricity: CampusWriteHandler(prepareElectricityRecharge),
  };

  @override
  Map<CampusQuery, CampusQueryHandler> get campusQueries => const {
    CampusQuery.electricity: CampusToolReads.electricity,
    CampusQuery.history: CampusToolReads.history,
  };

  @override
  String get id => pluginId;
  @override
  String get name => '宿舍电费'; // 插件清单里的稳定名，不做 i18n
  @override
  String get description => el('plugin.description');
  @override
  List<String> get dependencies => const [PluginIds.network, PluginIds.tools];

  /// 软依赖（不联动启停）：风险提醒开着时充值入口被拦下，关掉立即恢复；没装则无此闸。
  @override
  List<String> get optionalDependencies => const [PluginIds.risk];

  @override
  Future<void> init() async {
    await Future.wait([
      PluginI18n.load(kElectricityTextId),
      PluginConfig.load('plugin_electricity'),
    ]);
    // 电费提醒偏好由电费页 / 提醒设置 / 评估任务使用前显式读回。
  }

  @override
  List<PluginTool> tools(PluginRegistry registry) => [
    PluginTool(
      icon: Icons.bolt_outlined,
      color: Colors.amber.shade700,
      title: el('plugin.name'),
      subtitle: _subtitle,
      open: () => const ElectricityPage(),
    ),
  ];

  /// 卡面副标题：有上次查询结果就显示余额。
  static String _subtitle() {
    final e = ToolCache.electricity;
    if (e == null) return el('plugin.balance');
    return el('plugin.balanceValue', [e.balance]);
  }

  /// 卡面速览与二级页共用同一份数据：落盘后进页面先显示上次余额。
  @override
  Future<void> prefetch() async {
    final data = await CampusToolData.electricity();
    ToolCache.electricity = ToolCache.electricityOf(data);
    await ToolPageCache.write('electricity', {'data': data});
  }
}

/// 插件包入口：tool/gen_plugins.dart 按包名登记；--dart-define=EXCLUDE_ELECTRICITY=true 时整包被摇掉。
const PluginBundle pluginBundle = PluginBundle(features: [ElectricityPlugin()]);
