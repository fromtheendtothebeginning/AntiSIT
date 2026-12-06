import 'dart:async';

import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'reminder_text.dart';

import 'class_reminder_service.dart';

/// 上课提醒的二级页：自检结果 + 各项系统设置入口。
/// 排期成功 ≠ 能弹出来——通知权限、精确闹钟、厂商省电策略任一项不对，用户那边都是「提醒不来」，
/// 而这三项都只有系统设置页能改，所以详情与一键入口都放这儿。
class ReminderGuidePage extends StatefulWidget {
  const ReminderGuidePage({super.key});

  @override
  State<ReminderGuidePage> createState() => _ReminderGuidePageState();
}

class _ReminderGuidePageState extends State<ReminderGuidePage>
    with WidgetsBindingObserver {
  ReminderHealth? _health;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// 从系统设置页回来时重查一次，改没改掉看得见。
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_load());
  }

  Future<void> _load() async {
    if (AppState.siteDemo) return;
    final h = await ClassReminderService.I.health();
    if (mounted) setState(() => _health = h);
  }

  @override
  Widget build(BuildContext context) {
    final h = _health;
    // 整页监听 AppState：悬浮玻璃顶栏开关改完要连 Scaffold 一起重建。
    return ListenableBuilder(
      listenable: AppState.I,
      builder: (context, _) {
        // 先算顶栏留白：body 里的 MediaQuery 已扣掉状态栏。
        final topInset = glassTopInset(context);
        return Scaffold(
          extendBodyBehindAppBar: glassTopBarEnabled,
          appBar: glassAppBar(context, title: Text(rt('guide.title'))),
          body: GlassFadedBody(
            barHeight: topInset,
            child: AppState.siteDemo
              ? ListView(
                  padding: EdgeInsets.fromLTRB(12, 4 + topInset, 12, 24),
                  children: [
                    AppCard(
                      child: ListTile(
                        title: Text(rt(ClassReminderService.I.enabled
                            ? 'tile.demoOn'
                            : 'tile.off')),
                        subtitle: Text(rt('tile.demoStatus')),
                      ),
                    ),
                  ],
                )
              : h == null
              ? Center(
                  child: Text(
                    rt('guide.checking'),
                    style: TextStyle(fontSize: 13, color: SemColors.textMuted),
                  ),
                )
              : ListView(
                  padding: EdgeInsets.fromLTRB(12, 4 + topInset, 12, 24),
                  children: [
                    _verdict(h),
                    const SizedBox(height: 10),
                    _sectionTitle(rt('guide.permissions')),
                    AppCard(
                      child: Column(
                        children: [
                          if (h.notifications != null)
                            _StatusRow(
                              ok: h.notifications == true,
                              label: rt('guide.notify'),
                              value: h.notifications == true
          ? rt('guide.allowed')
          : rt('guide.notAllowed'),
                              action: h.notifications == true
                                  ? null
                                  : (
                                      rt('guide.goEnable'),
                                      ClassReminderService
                                          .I.openNotificationSettings,
                                    ),
                            ),
                          if (h.exactAlarm != null)
                            _StatusRow(
                              ok: h.exactAlarm == true,
                              label: rt('guide.exactAlarm'),
                              value: h.exactAlarm == true
          ? rt('guide.allowed')
          : rt('guide.notAllowed'),
                              action: h.exactAlarm == true
                                  ? null
                                  : (
                                      rt('guide.goAllow'),
                                      ClassReminderService
                                          .I.openExactAlarmSettings,
                                    ),
                            ),
                          if (h.batteryUnrestricted != null)
                            _StatusRow(
                              ok: h.batteryUnrestricted == true,
                              label: rt('guide.background'),
                              value:
                                  h.batteryUnrestricted == true
              ? rt('guide.unrestricted')
              : rt('guide.restricted'),
                              action: h.batteryUnrestricted == true
                                  ? null
                                  : (rt('guide.goSettings'), _openBattery),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    _sectionTitle(rt('guide.planned')),
                    AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _StatusRow(
                            ok: h.planned > 0,
                            muted: h.planned == 0,
                            label: rt('guide.horizonDays', [ClassReminderService.horizonDays]),
                            value: h.planned > 0 ? rt('guide.count', [h.planned]) : rt('guide.none'),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            rt('guide.plannedHint'),
                            style: TextStyle(
                              fontSize: 11.5,
                              color: SemColors.textMuted,
                              height: 1.6,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    _sectionTitle(rt('guide.reasons')),
                    AppCard(
                      child: Text(
                        [
                          rt('guide.reasonNotify'),
                          rt('guide.reasonExact'),
                          rt('guide.reasonBackground'),
                          rt('guide.reasonSwept'),
                        ].join('\n'),
                        style: TextStyle(
                          fontSize: 12,
                          color: SemColors.textSecondary,
                          height: 1.75,
                        ),
                      ),
                    ),
                  ],
                ),
          ),
        );
      },
    );
  }

  /// 顶部结论：一眼知道要不要动手。
  Widget _verdict(ReminderHealth h) => AppCard(
        child: Row(
          children: [
            Icon(
              h.allGood
                  ? Icons.check_circle_rounded
                  : Icons.error_outline_rounded,
              size: 22,
              color: h.allGood ? SemColors.success : SemColors.danger,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    h.allGood
                        ? rt('guide.healthy')
                        : rt('guide.issues', [h.issueCount]),
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color:
                          h.allGood ? SemColors.textPrimary : SemColors.danger,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    h.allGood
                        ? rt('guide.lead', [ClassReminderService.leadMinutes])
                        : rt('guide.stepHint'),
                    style: TextStyle(
                      fontSize: 12,
                      color: SemColors.textMuted,
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );

  Widget _sectionTitle(String title) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
        child: Text(
          title,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.bold,
            color: SemColors.textSecondary,
          ),
        ),
      );

  /// 电池优化列表页；有些 ROM 没有这个页，退到应用信息页（省电策略在那儿）。
  Future<void> _openBattery() async {
    final ok = await ClassReminderService.I.openBatterySettings();
    if (!ok) await ClassReminderService.I.openAppInfoSettings();
  }
}

/// 一行状态：左边圆点表示好不好，右边可选一个动作。
class _StatusRow extends StatelessWidget {
  const _StatusRow({
    required this.ok,
    required this.label,
    required this.value,
    this.action,
    this.muted = false,
  });

  final bool ok;
  final String label;
  final String value;
  final (String, Future<void> Function())? action;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final color = muted
        ? SemColors.textMuted
        : (ok ? SemColors.success : SemColors.danger);
    final done = action;
    return InkWell(
      onTap: done == null ? null : () => done.$2(),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Icon(
              muted
                  ? Icons.info_outline_rounded
                  : (ok
                      ? Icons.check_circle_rounded
                      : Icons.error_outline_rounded),
              size: 14,
              color: color,
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 76,
              child: Text(
                label,
                style: TextStyle(fontSize: 12, color: SemColors.textSecondary),
              ),
            ),
            Expanded(
              child: Text(
                value,
                style: TextStyle(fontSize: 12, color: color, height: 1.35),
              ),
            ),
            if (done != null) ...[
              const SizedBox(width: 6),
              Text(
                done.$1,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: SemColors.accent,
                ),
              ),
              Icon(Icons.chevron_right, size: 16, color: SemColors.accent),
            ],
          ],
        ),
      ),
    );
  }
}
