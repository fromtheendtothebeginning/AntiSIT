import 'package:flutter/material.dart';

import 'activities_capability_impl.dart';
import 'activities_page.dart';
import 'activity_watch_settings_page.dart';
import 'package:campus_core/campus_core.dart';

import 'activities_text.dart';

/// 二课活动：报名状态看板、关键词搜索、排序。
class ActivitiesPlugin extends FeaturePlugin {
  const ActivitiesPlugin();

  static const pluginId = 'activities';

  @override
  String get id => pluginId;
  @override
  String get name => '二课活动'; // 插件清单里的稳定名，不做 i18n
  @override
  String get description => act('plugin.description');
  @override
  List<String> get dependencies => const [PluginIds.network, PluginIds.tools];

  /// 扫一扫是软依赖：活动页右上角的扫码入口有就用、没有就不显示。
  @override
  List<String> get optionalDependencies => const [PluginIds.scan];

  @override
  int get settingsOrder => 52;

  /// 启动时读随包走的文案表与配置（都按「读不到就用默认」处理）。
  @override
  Future<void> init() async {
    await Future.wait([
      PluginI18n.load(kActivitiesTextId),
      PluginConfig.load('plugin_activities'),
      // 提醒规则是长期偏好：启动时就读回来，冷启动后配置页条目 / 活动页铃铛
      // 才不会先显示成「未开启」，等手动点一次检查才恢复。
      ActivityWatchService.I.load(),
    ]);
  }

  /// 新活动提醒属于长期偏好，入口收在「我的 → 配置」页。
  ///
  /// 条目订阅 [ActivityWatchService]：从提醒设置页返回时，这条文案要立刻跟着变。
  @override
  List<Widget> configTiles(BuildContext context, PluginRegistry registry) => [
    ListenableBuilder(
      listenable: ActivityWatchService.I,
      builder: (context, _) => ListTile(
        leading: const Icon(Icons.notifications_active_outlined),
        title: Text(act('plugin.reminder')),
        subtitle: Text(
          ActivityWatchService.I.enabled
              ? act('plugin.reminderOn')
              : act('plugin.reminderDesc'),
          style: const TextStyle(fontSize: 12),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const ActivityWatchSettingsPage()),
        ),
      ),
    ),
  ];

  @override
  List<PluginTool> tools(PluginRegistry registry) => [
    PluginTool(
      icon: Icons.local_activity_outlined,
      color: Colors.purple,
      title: act('plugin.name'),
      subtitle: () => act('plugin.description'),
      open: () => const ActivitiesPage(),
    ),
  ];
}

/// 插件包入口：清单生成器按包名登记；EXCLUDE_ACTIVITIES 开关为真时整包被摇树丢掉。
const PluginBundle pluginBundle = PluginBundle(
  features: [ActivitiesPlugin()],
  // 活动详情页也对外：扫码插件扫到活动码时按能力取用，不 import 本包
  capabilities: {PluginIds.activities: ActivitiesCapabilityImpl()},
);
