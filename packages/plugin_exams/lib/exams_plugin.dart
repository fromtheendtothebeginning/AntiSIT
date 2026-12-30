import 'package:flutter/material.dart';

import 'exams_page.dart';
import 'exams_text.dart';
import 'package:campus_core/campus_core.dart';

/// 考试安排：期中 / 期末的时间、地点、座位。
class ExamsPlugin extends FeaturePlugin {
  const ExamsPlugin();

  static const pluginId = 'exams';

  @override
  Map<CampusQuery, CampusQueryHandler> get campusQueries => const {
    CampusQuery.exams: CampusToolReads.exams,
  };

  @override
  String get id => pluginId;
  @override
  String get name => '考试安排'; // 插件清单里的稳定名，不做 i18n
  @override
  String get description => ex('plugin.description');
  @override
  List<String> get dependencies => const [PluginIds.network, PluginIds.tools];

  @override
  Future<void> init() async {
    await Future.wait([
      PluginI18n.load(kExamsTextId),
      PluginConfig.load('plugin_exams'),
    ]);
  }

  @override
  List<PluginTool> tools(PluginRegistry registry) => [
    PluginTool(
      icon: Icons.event_note_outlined,
      color: Colors.orange,
      title: ex('plugin.name'),
      subtitle: () => ex('plugin.description'),
      open: () => const ExamsPage(),
    ),
  ];
}

/// 插件包入口：tool/gen_plugins.dart 按包名登记；--dart-define=EXCLUDE_EXAMS=true 时整包被摇掉。
const PluginBundle pluginBundle = PluginBundle(features: [ExamsPlugin()]);
