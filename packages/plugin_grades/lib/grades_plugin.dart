import 'package:flutter/material.dart';

import 'gpa_calculator_page.dart';
import 'grades_page.dart';
import 'grades_text.dart';
import 'package:campus_core/campus_core.dart';

/// 成绩单：全部学期 / 按学期查询，平均绩点与学分绩点一览。
class GradesPlugin extends FeaturePlugin {
  const GradesPlugin();

  static const pluginId = 'grades';

  @override
  String get id => pluginId;
  @override
  String get name => '成绩单'; // 插件清单里的稳定名，不做 i18n
  @override
  String get description => gr('plugin.description');
  @override
  List<String> get dependencies => const [PluginIds.network, PluginIds.tools];

  @override
  Future<void> init() async {
    await Future.wait([
      PluginI18n.load(kGradesTextId),
      PluginConfig.load('plugin_grades'),
    ]);
  }

  @override
  List<PluginTool> tools(PluginRegistry registry) => [
    PluginTool(
      icon: Icons.fact_check_outlined,
      color: Colors.blue,
      title: gr('plugin.name'),
      subtitle: () => gr('plugin.description'),
      open: () => const GradesPage(),
    ),
  ];
}

/// 绩点计算器：单独一张工具卡片，插件管理里能单独启停。
///
/// 与成绩单**拆开**而不是塞进同一个工具列表，是因为它不只算成绩页那一批：
/// 独立插件打开时自己拉「全部学期」成绩（见 [GpaCalculatorPage]），
/// 从成绩单页右上角进来时才带上当前那批。
class GpaCalculatorPlugin extends FeaturePlugin {
  const GpaCalculatorPlugin();

  static const pluginId = 'gpa_calculator';

  @override
  String get id => pluginId;
  @override
  String get name => '绩点计算器'; // 插件清单里的稳定名，不做 i18n
  @override
  String get description => gr('plugin.calcDescription');
  @override
  List<String> get dependencies => const [PluginIds.network, PluginIds.tools];

  @override
  Future<void> init() async {
    await Future.wait([
      PluginI18n.load(kGradesTextId),
      PluginConfig.load('plugin_grades'),
    ]);
  }

  @override
  List<PluginTool> tools(PluginRegistry registry) => [
    PluginTool(
      icon: Icons.calculate_outlined,
      color: Colors.teal,
      title: gr('calc.toolTitle'),
      subtitle: () => gr('calc.toolSubtitle'),
      open: () => const GpaCalculatorPage(),
    ),
  ];
}

/// 插件包入口：tool/gen_plugins.dart 按包名登记；--dart-define=EXCLUDE_GRADES=true 时整包被摇掉。
///
/// 一个文件夹贡献两个 id：成绩单（grades）与绩点计算器（gpa_calculator）。
const PluginBundle pluginBundle = PluginBundle(
  features: [GradesPlugin(), GpaCalculatorPlugin()],
);
