import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'course_select_page.dart';
import 'course_select_adapting_page.dart';
import 'course_select_text.dart';

/// 抢课：正方教务 9.0「学生选课」——选课轮次、课程余量、教学班展开与自动抢课。
/// 选课是写操作，只支持直连模式（设备在校园网 / 校内 VPN 内），服务器模式暂无选课端点。
class CourseSelectPlugin extends FeaturePlugin {
  const CourseSelectPlugin();

  static const pluginId = 'course_select';

  /// 选课接口适配完成前，工具入口一律先进入适配提示页。
  ///
  /// 原来的页面与服务全部保留；适配完成后把这里改成 `true` 即可恢复。
  static bool ready = false;

  @override
  String get id => pluginId;
  @override
  String get name => '抢课'; // 插件清单里的稳定名，不做 i18n
  @override
  String get description => crs('plugin.description');
  @override
  List<String> get dependencies => const [PluginIds.network, PluginIds.tools];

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
      open: () => CourseSelectPlugin.ready
          ? const CourseSelectPage()
          : const CourseSelectAdaptingPage(),
    ),
  ];
}

/// 插件包入口：tool/gen_plugins.dart 按包名登记；--dart-define=EXCLUDE_COURSE_SELECT=true 时整包被摇掉。
const PluginBundle pluginBundle = PluginBundle(
  features: [CourseSelectPlugin()],
);
