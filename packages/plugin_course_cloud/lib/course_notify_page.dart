import 'dart:async';

import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'course_cloud_service.dart';
import 'course_cloud_text.dart';

/// 「课程通知方式」二级页：不通知 / 弹窗 / 流体云三选一 + 流体云预览与系统诊断。
///
/// 上课提醒据此跳过课程通知；流体云模式由 [CourseCloudService] 把未来 7 天课程窗口
/// 交给原生闹钟。选完留在本页，返回后「课程表设置」里的行摘要会跟着变。
class CourseNotifyPage extends StatefulWidget {
  const CourseNotifyPage({super.key});

  @override
  State<CourseNotifyPage> createState() => _CourseNotifyPageState();
}

class _CourseNotifyPageState extends State<CourseNotifyPage> {
  FluidCloudInfo? _info;

  FluidCloudCapability? get _capability =>
      PluginRegistry.I.capability<FluidCloudCapability>(PluginIds.fluidCloud);

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final info = await _capability?.info();
    if (mounted) setState(() => _info = info);
  }

  Future<void> _choose(String value) async {
    await CourseCloudService.I.setMode(value);
    if (mounted) setState(() {});
  }

  Future<void> _preview() async {
    final ok = await CourseCloudService.I.preview();
    if (!mounted) return;
    // 预览失败多半是通知权限没开 / 渠道被系统关了，直接说清楚。
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(ok ? cc('tile.previewSend') : cc('tile.previewFailed')),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // 整页监听 AppState：换通知方式 / 顶栏开关都要重画。
    return ListenableBuilder(
      listenable: AppState.I,
      builder: (context, _) {
        // 顶栏留白要在建 Scaffold 之前算（body 里的 MediaQuery 已被扣掉状态栏）。
        final topInset = glassTopInset(context);
        final info = _info;
        return Scaffold(
          extendBodyBehindAppBar: glassTopBarEnabled,
          appBar: glassAppBar(context, title: Text(cc('tile.title'))),
          body: GlassFadedBody(
            barHeight: topInset,
            child: ListView(
              // 顶部让出悬浮顶栏
              padding: EdgeInsets.fromLTRB(12, 8 + topInset, 12, 24),
              children: [
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        cc('tile.desc'),
                        style: TextStyle(
                          fontSize: 11.5,
                          color: SemColors.textMuted,
                          height: 1.6,
                        ),
                      ),
                      const SizedBox(height: 4),
                      _option(
                        CourseNotifyMode.none,
                        cc('tile.none'),
                        cc('tile.noneDesc'),
                      ),
                      _option(
                        CourseNotifyMode.popup,
                        cc('tile.popup'),
                        cc('tile.popupDesc', [leadMinutes]),
                      ),
                      _option(
                        CourseNotifyMode.cloud,
                        cc('tile.cloud'),
                        cc('tile.cloudDesc', [leadMinutes]),
                      ),
                    ],
                  ),
                ),
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const _FluidCloudPreview(),
                      if (info != null && !info.isKnownVendor)
                        _hint(cc('tile.unknownVendor'), SemColors.textMuted)
                      else if (info != null && !info.promotedSupported)
                        _hint(
                          cc('tile.oldAndroid', [info.apiLevel]),
                          SemColors.textMuted,
                        ),
                      if (info != null &&
                          info.isKnownVendor &&
                          info.promotedSupported)
                        _hint(
                          cc('tile.knownVendor', [info.label, info.apiLevel]),
                          SemColors.textMuted,
                        ),
                      if (info != null && info.vendor == 'coloros')
                        _hint(cc('tile.colorosUpk'), SemColors.textMuted),
                      if (info != null && !info.notificationsEnabled)
                        _hint(cc('tile.noNotify'), SemColors.danger),
                      if (info != null &&
                          info.notificationsEnabled &&
                          !info.exactAlarm)
                        _hint(cc('tile.noExactAlarm'), SemColors.warning),
                      if (AppState.I.courseNotifyMode ==
                          CourseNotifyMode.cloud) ...[
                        const Divider(height: 18),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: _preview,
                            icon: const Icon(
                              Icons.play_circle_outline,
                              size: 18,
                            ),
                            label: Text(cc('tile.previewButton')),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _hint(String text, Color color) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Text(
      text,
      style: TextStyle(fontSize: 11, color: color, height: 1.5),
    ),
  );

  Widget _option(String value, String title, String subtitle) {
    final selected = AppState.I.courseNotifyMode == value;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title, style: const TextStyle(fontSize: 14.5)),
      subtitle: Text(subtitle, style: const TextStyle(fontSize: 11.5)),
      trailing: Icon(
        selected ? Icons.check_circle_rounded : Icons.circle_outlined,
        size: 20,
        color: selected ? SemColors.accent : SemColors.textMuted,
      ),
      onTap: () => unawaited(_choose(value)),
    );
  }
}

/// 课前 lead 分钟（与 [CourseCloudService.leadMinutes] 同一个数，文案里用）。
int get leadMinutes => CourseCloudService.leadMinutes;

/// 流体云卡片预览：胶囊态（课程 + 剩余时间）与展开态（状态 → 课程 → 地点/时间 → 进度）。
/// 只用于设置页里看设计；真实样式由系统（ColorOS / OriginOS / 澎湃OS）决定。
class _FluidCloudPreview extends StatelessWidget {
  const _FluidCloudPreview();

  static int _minutes(String hhmm) {
    final p = hhmm.split(':');
    return (int.tryParse(p.first) ?? 0) * 60 +
        (p.length > 1 ? int.tryParse(p[1]) ?? 0 : 0);
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final nowMin = now.hour * 60 + now.minute;
    final today = TimetableStore.todayCourses(now: now);
    _TtSlot? current;
    _TtSlot? upcoming;
    for (final c in today) {
      final start = _minutes(c.start);
      final end = _minutes(c.end);
      if (start <= nowMin && nowMin < end && current == null) {
        current = _TtSlot(c.name, c.place, start, end);
      } else if (start > nowMin && upcoming == null) {
        upcoming = _TtSlot(c.name, c.place, start, end);
      }
    }
    final hero =
        current ??
        upcoming ??
        _TtSlot(
          cc('preview.demoCourse'),
          cc('preview.demoPlace'),
          10 * 60 + 15,
          10 * 60 + 55,
        );
    final isCurrent = current != null;
    final remaining = isCurrent
        ? (hero.end - nowMin).clamp(0, 24 * 60)
        : leadMinutes;
    final nearEnd = isCurrent && remaining <= 15;
    // 系统里的倒计时会跳，这里统一给「大概时间」；最后 15 分钟固定一句话。
    final status = nearEnd
        ? cc('preview.nearEnd')
        : isCurrent
        ? cc('preview.inClass', [_hhmm(hero.end)])
        : upcoming != null
        ? cc('preview.startsIn', [hero.start - nowMin])
        : cc('preview.nextLesson');
    final range = '${_hhmm(hero.start)}–${_hhmm(hero.end)}';
    _TtSlot? next;
    for (final c in today) {
      final start = _minutes(c.start);
      if (start < hero.end) continue;
      if (next == null || start < next.start) {
        next = _TtSlot(c.name, c.place, start, _minutes(c.end));
      }
    }
    final nextText = next == null
        ? null
        : (next.place.isEmpty
              ? cc('preview.nextNoPlace', [next.name])
              : cc('preview.nextWithPlace', [next.place, next.name]));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              cc('preview.title'),
              style: TextStyle(fontSize: 11, color: SemColors.textMuted),
            ),
            const Spacer(),
            Text(
              cc('preview.realStyle'),
              style: TextStyle(fontSize: 10, color: SemColors.textMuted),
            ),
          ],
        ),
        const SizedBox(height: 6),
        // 展开态
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          // 与 App 内的玻璃卡一致：卡面 + 细边框，不用深色渐变。
          decoration: BoxDecoration(
            color: SemColors.card,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: SemColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: isCurrent
                          ? SemColors.accent
                          : SemColors.neutralSoft,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      status,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: isCurrent ? Colors.white : SemColors.textMuted,
                      ),
                    ),
                  ),
                  const Spacer(),
                  Text(
                    range,
                    style: TextStyle(fontSize: 11, color: SemColors.textMuted),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                hero.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  height: 1.2,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                hero.place.isEmpty ? cc('preview.placeTbd') : hero.place,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  color: SemColors.textSecondary,
                ),
              ),
              if (nextText != null) ...[
                const SizedBox(height: 4),
                Text(
                  nextText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: SemColors.textMuted),
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  Text(
                    isCurrent
                        ? cc('preview.endsAt', [_hhmm(hero.end)])
                        : cc('preview.startsAt', [_hhmm(hero.start)]),
                    style: TextStyle(
                      fontSize: 10.5,
                      color: SemColors.textMuted,
                    ),
                  ),
                  const Spacer(),
                  // 底部信息（OPPO 组合模板的 trailing）：只放一个操作。
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: SemColors.accentSoft,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      cc('preview.viewTimetable'),
                      style: TextStyle(fontSize: 10.5, color: SemColors.accent),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        // 胶囊态（状态栏 / 灵动岛那一行）。
        Align(
          alignment: Alignment.centerLeft,
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 7, 10, 7),
            decoration: BoxDecoration(
              color: SemColors.textPrimary,
              borderRadius: BorderRadius.circular(999),
            ),
            // 上岛排版：摄像头左边课程名、右边地点
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.calendar_month_outlined,
                    size: 13,
                    color: isCurrent ? SemColors.accent : SemColors.warning,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      hero.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: SemColors.bg,
                      ),
                    ),
                  ),
                  if (hero.place.isNotEmpty) ...[
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        hero.place,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: SemColors.bg),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  static String _hhmm(int minutes) =>
      '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';
}

class _TtSlot {
  const _TtSlot(this.name, this.place, this.start, this.end);
  final String name;
  final String place;
  final int start;
  final int end;
}
