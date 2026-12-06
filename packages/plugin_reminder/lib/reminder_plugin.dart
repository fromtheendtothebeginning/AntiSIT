import 'dart:async';

import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'class_reminder_service.dart';
import 'reminder_text.dart';
import 'reminder_capability_impl.dart';
import 'reminder_guide_page.dart';

/// 上课提醒：课前 15 分钟的后台本地通知，App 没打开也能收到。
/// 提醒时刻由课表换算出来 → 硬依赖课程表；课程表停用/删除后它也会一起退场。
class ReminderPlugin extends FeaturePlugin {
  const ReminderPlugin();

  static const pluginId = 'reminder';

  @override
  String get id => pluginId;
  @override
  String get name => '上课提醒'; // 插件清单里的稳定名，不做 i18n
  @override
  String get description => rt('plugin.description', [ClassReminderService.leadMinutes]);
  @override
  List<String> get dependencies => const [PluginIds.timetable];
  @override
  int get settingsOrder => 40;

  @override
  Future<void> init() async {
    await Future.wait([
      PluginI18n.load(kReminderTextId),
      PluginConfig.load('plugin_reminder'),
    ]);
    await ClassReminderService.I.loadEnabled();
    // 初始化通知插件 + 排最多 64 条定时通知，别挡着进主页。
    unawaited(_rescheduleQuietly());
  }

  static Future<void> _rescheduleQuietly() async {
    try {
      await ClassReminderService.I.reschedule();
    } catch (e) {
      debugPrint('[上课提醒] 启动排期失败：$e');
    }
  }

  /// 提醒是课表的一部分，设置收在「课程表设置」二级页里，不单独占「我的」的一行。
  @override
  List<Widget> timetableSettingsTiles(BuildContext context, PluginRegistry registry) =>
      const [_ReminderTile()];
}

/// 开关 + 一行自检摘要；状态详情与系统设置引导在 [ReminderGuidePage]。
class _ReminderTile extends StatefulWidget {
  const _ReminderTile();

  @override
  State<_ReminderTile> createState() => _ReminderTileState();
}

class _ReminderTileState extends State<_ReminderTile> with WidgetsBindingObserver {
  ReminderHealth? _health;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!AppState.siteDemo && ClassReminderService.I.enabled) unawaited(_load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// 从二级页 / 系统设置页回来时重查，摘要才是最新的。
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && ClassReminderService.I.enabled) {
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    final h = await ClassReminderService.I.health();
    if (mounted) setState(() => _health = h);
  }

  /// 打开时申请通知权限（必要时再要精确闹钟权限）并按当前课表排期；
  /// 开关状态由服务自己 notifyListeners，这里不用 setState。
  Future<void> _toggle(bool v) async {
    final messenger = ScaffoldMessenger.of(context);
    String? tip;
    if (v) {
      tip = await ClassReminderService.I.enable();
      if (!AppState.siteDemo) await _load();
    } else {
      await ClassReminderService.I.disable();
      tip = rt('tile.justOff');
    }
    if (!mounted || tip == null) return;
    messenger.showSnackBar(SnackBar(content: Text(tip), behavior: SnackBarBehavior.floating));
  }

  Future<void> _openGuide() async {
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const ReminderGuidePage()));
    if (mounted && !AppState.siteDemo) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final svc = ClassReminderService.I;
    return ListenableBuilder(
      listenable: svc,
      builder: (context, _) => Column(
        children: [
          SwitchListTile(
            secondary: const Icon(Icons.notifications_active_outlined),
            title: Text(rt('tile.title')),
            subtitle: Text(
              svc.enabled
                  ? rt('tile.on', [ClassReminderService.leadMinutes])
                  : rt('tile.off'),
              style: const TextStyle(fontSize: 12),
            ),
            value: svc.enabled,
            onChanged: _toggle,
          ),
          if (svc.enabled || AppState.siteDemo) _guideEntry(),
        ],
      ),
    );
  }

  Widget _guideEntry() {
    final h = _health;
    final issue = h?.firstIssue;
    return ListTile(
      leading: Icon(
        issue == null ? Icons.fact_check_outlined : Icons.error_outline_rounded,
        color: issue == null ? SemColors.accent : SemColors.danger,
      ),
      title: Text(
        rt('tile.stateTitle'),
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        AppState.siteDemo
            ? rt(ClassReminderService.I.enabled ? 'tile.demoOn' : 'tile.off')
            : h == null
            ? rt('tile.checking')
            : issue == null
            ? rt('tile.healthy', [
                ClassReminderService.horizonDays,
                h.planned,
              ])
            : rt('tile.issue', [issue, h.issueCount]),
        style: TextStyle(
          fontSize: 12,
          color: issue == null ? SemColors.textMuted : SemColors.danger,
        ),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: _openGuide,
    );
  }
}

/// 插件包入口：tool/gen_plugins.dart 按包名登记；能力 key 就是本插件 id，课表页（铃铛）与
/// 课表存储（课表变更后重排期）按「接口 + id」取用，被停用时铃铛消失、不再排期；
/// EXCLUDE_REMINDER 为真时整包被摇掉。
const PluginBundle pluginBundle = PluginBundle(
  features: [ReminderPlugin()],
  capabilities: {PluginIds.reminder: ReminderCapabilityImpl()},
);
