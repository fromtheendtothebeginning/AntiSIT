import 'package:flutter/material.dart';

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

/// 插件包入口：tool/gen_plugins.dart 按包名登记；--dart-define=EXCLUDE_GRADES=true 时整包被摇掉。
const PluginBundle pluginBundle = PluginBundle(features: [GradesPlugin()]);
