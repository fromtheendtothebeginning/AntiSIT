import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'timetable_config.dart';
import 'timetable_text.dart';

import 'timetable_blocks.dart';
import 'timetable_geometry.dart';

/// 周视图某一周的格子（不含顶部「今天」卡与近期日程条，它们在分页之外）。
Widget buildWeekGrid({
  required SemesterTt tt,
  required int week,
  required int? todayWeek,
  required TtCourseColumns allCourses,
  required bool? loggedIn,
  required bool directMode,
  required void Function(TtCourse course, int week) onCourseTap,
  required ValueChanged<TtEvent> onEventTap,
  bool previewMode = false,
}) {
  final hasAny = allCourses.isNotEmpty || tt.events.isNotEmpty;
  // 课表不在进入 / 翻周时自动拉取，所以「没有数据」就是真的没有：
  // 未登录时提示去登录后导入，已登录时提示手动导入（不再有「正在拉这一周」的转圈）。
  if (!hasAny && previewMode) {
    return Center(
      child: Text(
        tts('preview.empty'),
        style: TextStyle(color: SemColors.textMuted),
      ),
    );
  }
  if (!hasAny && week == 1) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.edit_calendar_outlined,
            size: 40,
            color: SemColors.textMuted,
          ),
          const SizedBox(height: 8),
          Text(tts('grid.empty'), style: TextStyle(color: SemColors.textMuted)),
          const SizedBox(height: 4),
          if (loggedIn != null)
            Text(
              tts(
                loggedIn
                    ? 'grid.emptyImported'
                    : (directMode ? 'grid.emptyDirect' : 'grid.emptyServer'),
              ),
              style: TextStyle(fontSize: 12, color: SemColors.textMuted),
            ),
          const SizedBox(height: 60),
        ],
      ),
    );
  }

  final todayIdx = todayWeek == week ? DateTime.now().weekday - 1 : -1;
  final dates = List.generate(7, (day) => columnISO(tt, week, day));
  final adjustments = [for (final iso in dates) columnAdjust(tt, iso)];
  return Center(
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: TtConfig.value.gridMaxWidth),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 4, 10, 0),
        child: Container(
          decoration: BoxDecoration(
            color: SemColors.card,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: SemColors.border),
          ),
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: SizedBox(
            height: kHeaderH + weekGridHeight + 8,
            child: Column(
              children: [
                _dayHeaders(
                  adjustments,
                  dates,
                  todayIdx,
                  showDates: !previewMode,
                ),
                Expanded(
                  child: Stack(
                    children: [
                      // 中午细线（11:55）
                      Positioned(
                        top: kBandH + 4 * kSlotH + kNoonH / 2 - 0.5,
                        left: 0,
                        right: 0,
                        child: Row(
                          children: [
                            SizedBox(
                              width: kAxisW,
                              child: Text(
                                '11:55',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 8,
                                  color: SemColors.textMuted,
                                ),
                              ),
                            ),
                            Expanded(
                              child: Container(
                                height: 1,
                                color: SemColors.border,
                              ),
                            ),
                          ],
                        ),
                      ),
                      // 先画网格底层：竖线、时段色带都在课程 / 日程卡下方。
                      // 若把色带放在最后绘制，跨午休的长课或日程会被色带盖住文字。
                      Positioned(
                        left: kAxisW,
                        right: 0,
                        top: 0,
                        height: weekGridHeight,
                        child: Row(
                          children: [
                            for (var di = 0; di < 7; di++)
                              Expanded(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    border: Border(
                                      // 与卡片外框同色，别额外加透明度，否则浅色主题下像一条跳出来的分割线
                                      left: BorderSide(
                                        color: SemColors.border,
                                        style: BorderStyle.solid,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      // 时段色带盖在天分隔竖线上方，但仍低于课程 / 日程卡。
                      _band(0, tts('grid.morning')),
                      _band(
                        kBandH + 4 * kSlotH + kNoonH,
                        tts('grid.afternoon'),
                      ),
                      _band(
                        kBandH +
                            4 * kSlotH +
                            kNoonH +
                            kBandH +
                            4 * kSlotH +
                            kGapH,
                        tts('grid.evening'),
                      ),

                      // 节次轴
                      Positioned(
                        left: 0,
                        top: 0,
                        width: kAxisW,
                        height: weekGridHeight,
                        child: Column(
                          children: [
                            for (final group in const [
                              [0, 1, 2, 3],
                              [4, 5, 6, 7],
                              [8, 9, 10],
                            ]) ...[
                              for (final row in group)
                                SizedBox(
                                  width: kAxisW,
                                  height: kSlotH,
                                  child: Center(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          '${row + 1}',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: SemColors.textMuted,
                                          ),
                                        ),
                                        Text(
                                          TimetableStore.slotStarts[row],
                                          style: TextStyle(
                                            fontSize: 7.5,
                                            color: SemColors.textMuted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              if (group != const [8, 9, 10])
                                SizedBox(
                                  width: kAxisW,
                                  height:
                                      kBandH +
                                      (group == const [0, 1, 2, 3]
                                          ? kNoonH
                                          : 0) +
                                      (group == const [4, 5, 6, 7] ? kGapH : 0),
                                ),
                            ],
                          ],
                        ),
                      ),
                      // 7 天列（调休规则在渲染层生效）
                      Positioned(
                        left: kAxisW,
                        right: 0,
                        top: 0,
                        height: weekGridHeight,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: List.generate(7, (di) {
                            final eff = columnEffectiveDay(adjustments[di], di);
                            return Expanded(
                              child: _dayColumn(
                                dates[di],
                                allCourses.onDay(week, di, eff),
                                eventsInColumn(tt, dates[di], di, eff),
                                (c) => onCourseTap(c, week),
                                onEventTap,
                              ),
                            );
                          }),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// 一列只计算一次时间和分栏。宽度变化时只重排卡片。
Widget _dayColumn(
  String iso,
  Iterable<TtCourse> dayCourses,
  List<TtColumnEvent> events,
  ValueChanged<TtCourse> onCourseTap,
  ValueChanged<TtEvent> onEventTap,
) {
  // 完全相同的条目只画一张，同一节次内不同时刻的调课仍要区分。
  final seen = <String>{};
  final courses = <TtCourse>[];
  for (final c in dayCourses) {
    final key =
        '${c.name}|${c.place}|${c.teachers}|'
        '${c.day}|${c.slotStart}|${c.slotEnd}|'
        '${c.weekType}|${c.weekStart}|${c.weekEnd}|'
        '${c.code}|${c.clazz}|${ttCourseStartMin(c)}|${ttCourseEndMin(c)}';
    if (seen.add(key)) courses.add(c);
  }
  courses.sort((a, b) => ttCourseStartMin(a).compareTo(ttCourseStartMin(b)));
  events.sort((a, b) => a.startMin.compareTo(b.startMin));
  final lanes = assignTtLanes([
    for (final c in courses) (ttCourseStartMin(c), ttCourseEndMin(c)),
    for (final e in events) (e.startMin, e.endMin),
  ]);
  final count = courses.length;
  return LayoutBuilder(
    builder: (context, box) => Stack(
      children: [
        for (var i = 0; i < count; i++)
          buildCourseBlock(
            course: courses[i],
            colISO: iso,
            onTap: () => onCourseTap(courses[i]),
            columnWidth: box.maxWidth,
            lane: lanes[i].lane,
            lanes: lanes[i].lanes,
          ),
        for (var i = 0; i < events.length; i++)
          ...buildEventBlocks(
            item: events[i],
            colISO: iso,
            solid: lanes[count + i].lanes > 1,
            onTap: () => onEventTap(events[i].event),
            columnWidth: box.maxWidth,
            lane: lanes[count + i].lane,
            lanes: lanes[count + i].lanes,
          ),
      ],
    ),
  );
}

/// 表头：左边月份，右边 7 天的星期与日期（今天高亮，调休列换色）。
Widget _dayHeaders(
  List<TtAdjust?> adjustments,
  List<String> dates,
  int todayIdx, {
  bool showDates = true,
}) {
  final monthLabel = dates.first.isEmpty
      ? ''
      : tts('date.month', [int.tryParse(dates.first.substring(5, 7)) ?? '']);
  return SizedBox(
    height: kHeaderH,
    child: Row(
      children: [
        SizedBox(
          width: kAxisW,
          child: Text(
            monthLabel,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 9, color: SemColors.textMuted),
          ),
        ),
        Expanded(
          child: Row(
            children: List.generate(7, (i) {
              final isToday = i == todayIdx;
              final adj = adjustments[i];
              final wdColor = adj == null
                  ? (isToday ? SemColors.accent : SemColors.textPrimary)
                  : (adj.type == 'off' ? SemColors.danger : SemColors.info);
              return Expanded(
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 1),
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  decoration: BoxDecoration(
                    color: isToday ? SemColors.accentStrong : null,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          tts('week.dayName', [tts('week.dayNames')[i]]),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: wdColor,
                          ),
                        ),
                        if (showDates)
                          Text(
                            dates[i].isEmpty
                                ? '-'
                                : dates[i].substring(5).replaceAll('-', '/'),
                            style: TextStyle(
                              fontSize: 10,
                              color: isToday
                                  ? SemColors.accent
                                  : SemColors.textMuted.withValues(alpha: 0.85),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            }),
          ),
        ),
      ],
    ),
  );
}

/// 时段色带（上午 / 下午 / 晚上）：不进最左时间列。
Widget _band(double top, String label) => Positioned(
  top: top,
  left: kAxisW,
  right: 0,
  height: kBandH,
  child: Container(
    color: SemColors.stripe,
    alignment: Alignment.center,
    child: Text(
      label,
      style: TextStyle(
        fontSize: 9,
        letterSpacing: 2,
        color: SemColors.textMuted,
      ),
    ),
  ),
);
