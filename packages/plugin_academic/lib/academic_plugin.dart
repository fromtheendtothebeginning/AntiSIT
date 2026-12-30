import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'academic_page.dart';
import 'academic_text.dart';

/// 学业情况：学生学业情况查询（正方 N105515）——平均学分绩点、计划内外课程通过数、
/// 培养方案各类别学分要求与课程明细；直连 / 服务器（`/api/campus-open/academic`）两种模式。
class AcademicPlugin extends FeaturePlugin {
  const AcademicPlugin();

  static const pluginId = 'academic';

  @override
  Map<CampusQuery, CampusQueryHandler> get campusQueries => const {
    CampusQuery.academic: CampusToolReads.academic,
  };

  @override
  String get id => pluginId;
  @override
  String get name => '学业情况'; // 插件清单里的稳定名，不做 i18n
  @override
  String get description => ac('plugin.description');
  @override
  List<String> get dependencies => const [PluginIds.network, PluginIds.tools];

  @override
  Future<void> init() async {
    await Future.wait([
      PluginI18n.load(kAcademicTextId),
      PluginConfig.load('plugin_academic'),
    ]);
  }

  @override
  List<PluginTool> tools(PluginRegistry registry) => [
    PluginTool(
      icon: Icons.school_outlined,
      color: Colors.teal,
      title: ac('plugin.name'),
      subtitle: () => ac('plugin.description'),
      open: () => const AcademicPage(),
    ),
  ];
}

/// 插件包入口：tool/gen_plugins.dart 按包名登记；--dart-define=EXCLUDE_ACADEMIC=true 时整包被摇掉。
const PluginBundle pluginBundle = PluginBundle(features: [AcademicPlugin()]);
