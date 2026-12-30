import 'package:flutter/material.dart';

import 'grades_page.dart';
import 'grades_text.dart';
import 'package:campus_core/campus_core.dart';

/// 成绩单：全部学期 / 按学期查询，平均绩点与学分绩点一览。
class GradesPlugin extends FeaturePlugin {
  const GradesPlugin();

  static const pluginId = 'grades';

  @override
  Map<CampusQuery, CampusQueryHandler> get campusQueries => const {
    CampusQuery.grades: CampusToolReads.grades,
  };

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

/// 绩点计算器：**依附于成绩单**的插件，入口只有成绩单页右上角那一个图标。
///
/// 不是工具卡片的子组件（工具页宫格不出现它），也不是独立入口：
/// 想在工具页算绩点，应该先从成绩单进去——计算器算的就是成绩单那批课，
/// 拆成两张卡片会让人以为两者数据不是一回事。
///
/// 依赖里写 [PluginIds.grades]：成绩单被停用时它跟着停用，
/// 成绩单页上的入口也只在它启用时才出现。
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
  List<String> get dependencies => const [PluginIds.network, PluginIds.grades];

  @override
  Future<void> init() async {
    await Future.wait([
      PluginI18n.load(kGradesTextId),
      PluginConfig.load('plugin_grades'),
    ]);
  }

  // 没有 tools()：入口只有成绩单页右上角，工具宫格里不出现它。
}

/// 插件包入口：tool/gen_plugins.dart 按包名登记；--dart-define=EXCLUDE_GRADES=true 时整包被摇掉。
///
/// 一个文件夹贡献两个 id：成绩单（grades）与绩点计算器（gpa_calculator）。
const PluginBundle pluginBundle = PluginBundle(
  features: [GradesPlugin(), GpaCalculatorPlugin()],
);
