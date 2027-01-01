import 'dart:async';

import 'package:flutter/material.dart';

import 'activities_capability_impl.dart';
import 'activities_page.dart';
import 'activity_watch_settings_page.dart';
import 'package:campus_core/campus_core.dart';

import 'activities_mcp.dart';

import 'activities_text.dart';

/// 二课活动：报名状态看板、关键词搜索、排序。
class ActivitiesPlugin extends FeaturePlugin {
  const ActivitiesPlugin();

  static const pluginId = 'activities';

  @override
  Map<CampusWrite, CampusWriteHandler> get campusWrites => const {
    CampusWrite.activities: CampusWriteHandler(prepareActivitySignup),
  };

  @override
  Map<CampusQuery, CampusQueryHandler> get campusQueries => const {
    CampusQuery.activities: CampusToolReads.activities,
    CampusQuery.signed: CampusToolReads.signed,
  };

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
    ]);
    // 提醒偏好在真正展示铃铛 / 设置条目或检查前按需读回，不再阻塞插件启动。
  }

  /// 新活动提醒属于长期偏好，入口收在「我的 → 配置」页。
  ///
  /// 条目订阅 [ActivityWatchService]：从提醒设置页返回时，这条文案要立刻跟着变。
  @override
  List<Widget> configTiles(BuildContext context, PluginRegistry registry) => [
    ListenableBuilder(
      listenable: ActivityWatchService.I,
      builder: (context, _) {
        final svc = ActivityWatchService.I;
        if (!svc.loaded) unawaited(svc.ensureLoaded());
        return ListTile(
          leading: const Icon(Icons.notifications_active_outlined),
          title: Text(act('plugin.reminder')),
          subtitle: svc.loaded
              ? Text(
                  svc.enabled
                      ? act('plugin.reminderOn')
                      : act('plugin.reminderDesc'),
                  style: const TextStyle(fontSize: 12),
                )
              : null,
          trailing: svc.loaded
              ? const Icon(Icons.chevron_right)
              : const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
          onTap: svc.loaded
              ? () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const ActivityWatchSettingsPage(),
                  ),
                )
              : null,
        );
      },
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
