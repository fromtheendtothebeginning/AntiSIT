import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'timetable_mcp.dart';

import 'timetable_config.dart';
import 'timetable_capability_impl.dart';
import 'timetable_text.dart';
import 'timetable_page.dart';
import 'timetable_settings_page.dart';

/// 课程表：周 / 日视图、教务与考试导入、调休规则、学期设置（底栏第 1 页）。
class TimetablePlugin extends FeaturePlugin {
  const TimetablePlugin();

  @override
  List<UsageTip> usageTips(PluginRegistry registry) => [
    UsageTip(
      'timetable.week',
      Icons.calendar_month_outlined,
      tts('tips.title'),
      tts('tips.detail'),
    ),
  ];

  static const pluginId = 'timetable';

  @override
  Map<CampusWrite, CampusWriteHandler> get campusWrites => const {
    CampusWrite.timetable: CampusWriteHandler(prepareTimetableChange),
  };

  @override
  Map<CampusQuery, CampusQueryHandler> get campusQueries => const {
    CampusQuery.timetable: TimetableSnapshot.snapshot,
  };

  @override
  String get id => pluginId;
  @override
  /// 插件清单里的稳定名：**不做 i18n**。改名会让「插件管理」页与依赖提示里
  /// 的条目跟着变语言，还会影响按名字比对的脚本与日志。
  String get name => '课程表';
  @override
  String get description => tts('plugin.description');
  @override
  List<String> get dependencies => const [PluginIds.network];

  /// 软依赖 = 可选增强：AI 只用来识别校历截图，上课提醒是课表页 AppBar 那颗铃铛；
  /// 都按 id 从注册表取能力（本包不 import 它们），没装 / 停用时对应入口自动消失。
  @override
  List<String> get optionalDependencies => const [
    PluginIds.ai,
    PluginIds.reminder,
  ];
  @override
  int get settingsOrder => 45;

  @override
  List<PluginNavItem> navItems(registry, tab) => [
    PluginNavItem(
      icon: Icons.calendar_month_outlined,
      activeIcon: Icons.calendar_month_outlined,
      // 底栏标签与插件名保持一致：插件名是清单里的稳定标识，不随语言变
      label: name,
      order: 10,
      // 课表页常驻不销毁，翻到哪周就停在哪周（切回本页不重置）
      build: (_) => const TimetablePage(),
    ),
  ];

  /// 「我的 → 配置」里只留一行入口：课表相关设置都收进「课程表设置」二级页。
  @override
  List<Widget> configTiles(BuildContext context, registry) => [
    ListTile(
      leading: const Icon(Icons.event_note_outlined),
      title: Text(tts('plugin.settings')),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const TimetableSettingsPage())),
    ),
  ];

  /// 启动时读两样随包走的东西：文案表（i18n/zh.json）与排版参数（config.json）。
  ///
  /// 都是「读失败就退回默认」的语义——少一份配置顶多是文案显示成 key / 排版用默认值，
  /// 不该让整页起不来。
  @override
  Future<void> init() async {
    await Future.wait([PluginI18n.load('plugin_timetable'), TtConfig.load()]);
  }

  /// 课表自己的设置条目放进那个二级页（提醒插件的条目也投在这里）。
  @override
  List<Widget> timetableSettingsTiles(BuildContext context, registry) => [
    SwitchListTile(
      secondary: const Icon(Icons.visibility_off_outlined),
      title: Text(tts('plugin.dimCompleted')),
      value: AppState.I.dimCompleted,
      onChanged: (v) => AppState.I.setDimCompleted(v),
    ),
  ];
}

/// 插件包入口：清单生成器（tool/gen_plugins.dart）按包名登记这个常量。
/// 保持 const：EXCLUDE 开关为真时整条连同包内代码一起被 AOT 摇树丢掉。
const PluginBundle pluginBundle = PluginBundle(
  features: [TimetablePlugin()],
  capabilities: {PluginIds.timetable: TimetableCapabilityImpl()},
);
