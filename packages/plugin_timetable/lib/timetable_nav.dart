import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'timetable_text.dart';

/// 底部周切换悬浮条：上一周 / 「第 N 周」/ 下一周；标题点击由宿主处理（双击回今天）。
Widget buildWeekNav({
  required int shownWeek,
  required int weekCount,
  required VoidCallback? onPrev,
  required VoidCallback? onNext,
  required VoidCallback onTitleTap,
}) {
  return Center(
    child: Container(
      decoration: BoxDecoration(
        color: SemColors.navPill,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: SemColors.borderStrong),
        boxShadow: [
          BoxShadow(
            color: SemColors.accent.withValues(alpha: 0.15),
            blurRadius: 12,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _navBtn(Icons.chevron_left, onPrev),
          GestureDetector(
            onTap: onTitleTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Text(
                tts('week.count', [shownWeek]),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          _navBtn(Icons.chevron_right, onNext),
        ],
      ),
    ),
  );
}

/// 底部日切换悬浮条：上一天 / 「周X · 第 N 周」/ 下一天，翻页交给宿主。
Widget buildDayNav({
  required int shownWeek,
  required int shownDay,
  required int weekCount,
  required void Function(int week, int day) onGoDay,
  required VoidCallback onTitleTap,
}) {
  final idx = (shownWeek - 1) * 7 + shownDay;
  return Center(
    child: Container(
      decoration: BoxDecoration(
        color: SemColors.navPill,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: SemColors.borderStrong),
        boxShadow: [
          BoxShadow(
            color: SemColors.accent.withValues(alpha: 0.15),
            blurRadius: 12,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _navBtn(
            Icons.chevron_left,
            // 「上一天」= 全局日索引减一后换算回 (周, 周几)：周一（idx%7==0）要落到
            // 上一周周日。不能拿 idx%7-1（= -1，会被调用方 clamp 成 0，直接跳过 6 天）。
            idx > 0 ? () => onGoDay((idx - 1) ~/ 7 + 1, (idx - 1) % 7) : null,
          ),
          GestureDetector(
            onTap: onTitleTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Text(
                tts('week.dayCount', [
                  tts('week.dayNames')[shownDay],
                  shownWeek,
                ]),
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          _navBtn(
            Icons.chevron_right,
            // 同理按「全局日索引 + 1」换算：(周, 周几) 里的周是 1 起的，
            // 直接拿 idx ~/ 7 当周数会整体差一周（第 5 周点下一天变第 4 周）。
            idx < weekCount * 7 - 1
                ? () => onGoDay((idx + 1) ~/ 7 + 1, (idx + 1) % 7)
                : null,
          ),
        ],
      ),
    ),
  );
}

Widget _navBtn(IconData icon, VoidCallback? onTap) => SizedBox(
  width: 34,
  height: 34,
  child: IconButton(
    padding: EdgeInsets.zero,
    visualDensity: VisualDensity.compact,
    onPressed: onTap,
    icon: Icon(
      icon,
      size: 20,
      color: onTap == null ? SemColors.textMuted : SemColors.textSecondary,
    ),
  ),
);

/// 课表页顶栏右侧操作：周 / 日切换、上课提醒开关、更多菜单。
List<Widget> buildTimetableActions({
  required bool dayView,
  required VoidCallback onToggleView,
  required ReminderCapability? reminder,
  required VoidCallback onToggleReminder,
  required ValueChanged<String> onMenuSelected,
}) {
  return [
    IconButton(
      onPressed: onToggleView,
      icon: Icon(
        dayView
            ? Icons.calendar_view_week_rounded
            : Icons.calendar_view_day_rounded,
      ),
      tooltip: tts(dayView ? 'view.week' : 'view.day'),
    ),
    // 上课提醒由插件提供：能力取不到时整颗按钮都不出现
    if (reminder case final r?)
      glassTopBarAction(
        ListenableBuilder(
          listenable: r.listenable,
          builder: (_, __) => IconButton(
            onPressed: onToggleReminder,
            icon: Icon(
              r.enabled
                  ? Icons.notifications_active
                  : Icons.notifications_off_outlined,
            ),
            tooltip: r.enabled
                ? tts('reminder.on', [r.leadMinutes])
                : tts('reminder.off', [r.leadMinutes]),
          ),
        ),
      ),
    glassTopBarAction(
      PopupMenuButton<String>(
        tooltip: tts('menu.more'),
        onSelected: onMenuSelected,
        itemBuilder: (ctx) => [
          PopupMenuItem(
            value: 'addCourse',
            child: ListTile(
              leading: Icon(Icons.add),
              title: Text(tts('menu.addCourse')),
              contentPadding: EdgeInsets.zero,
              dense: true,
            ),
          ),
          PopupMenuItem(
            value: 'addEvent',
            child: ListTile(
              leading: Icon(Icons.schedule_rounded),
              title: Text(tts('menu.addEvent')),
              contentPadding: EdgeInsets.zero,
              dense: true,
            ),
          ),
          // 调休规则直接从这里进二级页：不再绕「课程表设置 → 调休设置 → 弹层」三步。
          PopupMenuItem(
            value: 'adjust',
            child: ListTile(
              leading: Icon(Icons.swap_horiz_rounded),
              title: Text(tts('menu.adjust')),
              contentPadding: EdgeInsets.zero,
              dense: true,
            ),
          ),
          PopupMenuItem(
            value: 'import',
            enabled: AppState.I.pendingCredentials == null,
            child: ListTile(
              leading: Icon(Icons.cloud_download_outlined),
              title: Text(tts('menu.import')),
              contentPadding: EdgeInsets.zero,
              dense: true,
            ),
          ),
          PopupMenuItem(
            value: 'exams',
            enabled: AppState.I.pendingCredentials == null,
            child: ListTile(
              leading: Icon(Icons.event_note_outlined),
              title: Text(tts('menu.exams')),
              contentPadding: EdgeInsets.zero,
              dense: true,
            ),
          ),
          PopupMenuItem(
            value: 'ical',
            child: ListTile(
              leading: Icon(Icons.ios_share_rounded),
              title: Text(tts('menu.ical')),
              contentPadding: EdgeInsets.zero,
              dense: true,
            ),
          ),
          PopupMenuItem(
            value: 'settings',
            child: ListTile(
              leading: Icon(Icons.settings_outlined),
              title: Text(tts('menu.settings')),
              contentPadding: EdgeInsets.zero,
              dense: true,
            ),
          ),
          PopupMenuItem(
            value: 'switch',
            child: ListTile(
              leading: Icon(Icons.calendar_month_outlined),
              title: Text(tts('menu.switch')),
              contentPadding: EdgeInsets.zero,
              dense: true,
            ),
          ),
        ],
      ),
    ),
  ];
}
