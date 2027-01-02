import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'course_select_mcp.dart';

import 'course_select_page.dart';
import 'course_select_text.dart';

/// 抢课：正方教务 9.0「学生选课」——选课轮次、课程余量、教学班展开与自动抢课。
/// 选课是写操作，只支持直连模式（设备在校园网 / 校内 VPN 内），服务器模式暂无选课端点。
class CourseSelectPlugin extends FeaturePlugin {
  const CourseSelectPlugin();

  @override
  List<UsageTip> usageTips(PluginRegistry registry) => [
    if (registry.isEnabled(PluginIds.ai))
      UsageTip(
        'course_select.ai',
        Icons.auto_awesome_outlined,
        crs('tips.title'),
        crs('tips.detail'),
        page: (_) => const CourseSelectPage(),
      ),
  ];

  static const pluginId = 'course_select';

  @override
  Map<CampusWrite, CampusWriteHandler> get campusWrites => const {
    CampusWrite.coursePlan: CampusWriteHandler(
      prepareGrabPlan,
      lookup: searchGrabSections,
    ),
  };

  @override
  Map<CampusQuery, CampusQueryHandler> get campusQueries => const {
    CampusQuery.courses: CampusToolReads.courses,
  };

  @override
  String get id => pluginId;
  @override
  String get name => '抢课'; // 插件清单里的稳定名，不做 i18n
  @override
  String get description => crs('plugin.description');
  @override
  List<String> get dependencies => const [
    PluginIds.network,
    PluginIds.tools,
    PluginIds.timetable,
  ];
  @override
  List<String> get optionalDependencies => const [PluginIds.ai];

  @override
  Future<void> init() async {
    await Future.wait([
      PluginI18n.load(kCourseSelectTextId),
      PluginConfig.load('plugin_course_select'),
    ]);
  }

  @override
  List<PluginTool> tools(PluginRegistry registry) => [
    PluginTool(
      icon: Icons.bolt_outlined,
      color: Colors.orange,
      title: crs('tool.title'),
      subtitle: () => crs('tool.subtitle'),
      open: () => const CourseSelectPage(),
    ),
  ];
}

/// 插件包入口：tool/gen_plugins.dart 按包名登记；--dart-define=EXCLUDE_COURSE_SELECT=true 时整包被摇掉。
const PluginBundle pluginBundle = PluginBundle(
  features: [CourseSelectPlugin()],
);
