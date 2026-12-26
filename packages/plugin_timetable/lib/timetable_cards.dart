import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'timetable_text.dart';

import 'timetable_dim.dart';
import 'timetable_geometry.dart';

/// 顶部「今天」卡：今天第几周、调休说明与最近一节课。
Widget buildTodayCard({
  required SemesterTt tt,
  required int? todayWeek,
  required List<TtCourse> allCourses,
  required VoidCallback onOpenSemesterSettings,

  ValueChanged<TtEvent>? onEventTap,
}) {
  final shown = tt.events;
  final now = DateTime.now();
  final tw = todayWeek;
  final noStart = tt.startDate.isEmpty;
  // 调休规则同样作用于今天：off → 无课，follow → 按被借星期的课表
  final adj = tw == null ? null : columnAdjust(tt, tw, now.weekday - 1);
  final effDay = adj == null
      ? now.weekday - 1
      : (adj.type == 'off' ? null : adj.day);
  List<TtCourse> courses = const [];
  if (tw != null && effDay != null) {
    courses =
        allCourses
            .where((c) => TimetableStore.coversWeek(c, tw) && c.day == effDay)
            .toList()
          ..sort((a, b) => a.slotStart.compareTo(b.slotStart));
  }
  // 判「上完没有」要用今天这一列的真实日期：调休补课时 effDay 是被借的星期，
  // 拿被借那天的日期去比会把今天的课全判成已上完，卡片就一片空白。
  final upcoming = (tw == null || effDay == null)
      ? courses
      : TimetableStore.upcomingOn(
          courses,
          startDate: tt.startDate,
          week: tw,
          dayIndex: now.weekday - 1,
          endTimes: TimetableStore.slotEnds,
          now: now,
        );
  final next = upcoming.isEmpty ? null : upcoming.first;
  // 今天还有没有日程（按重复规则 + 筛选条件判；调休与日程无关）
  // （const 空列表不能被 sort() 改动，所以分开写：先取空，再在可变列表上排序。）
  final todayEvents = <TtEvent>[];
  if (!noStart && tw != null) {
    for (final e in shown) {
      if (eventOccursInColumn(tt, e, tw, now.weekday - 1)) todayEvents.add(e);
    }
    todayEvents.sort((a, b) => hm(a.start).compareTo(hm(b.start)));
  }
  return Padding(
    padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
    child: AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.today_rounded, size: 15, color: SemColors.accent),
              const SizedBox(width: 6),
              Text(
                noStart
                    ? tts('today.noStart')
                    : tw == null
                    ? tts('today.holiday')
                    : tts('today.title', [tw]),
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
              const Spacer(),
              if (noStart)
                GestureDetector(
                  onTap: onOpenSemesterSettings,
                  child: Text(
                    tts('today.goSet'),
                    style: TextStyle(fontSize: 12, color: SemColors.accent),
                  ),
                )
              else
                Text(
                  adj?.type == 'off'
                      ? tts('today.offAdjusted')
                      : (adj?.type == 'follow'
                            ? tts('today.followDay', [
                                tts('week.dayNames')[adj!.day],
                              ])
                            : (courses.isEmpty
                                  ? tts('today.noClass')
                                  : (next == null
                                        ? tts('today.allDone')
                                        : tts('today.left', [
                                            upcoming.length,
                                          ])))),
                  style: TextStyle(
                    fontSize: 12,
                    color: adj?.type == 'off'
                        ? SemColors.danger
                        : SemColors.textMuted,
                  ),
                ),
            ],
          ),
          if (!noStart && tw != null && todayEvents.isNotEmpty) ...[
            const SizedBox(height: 8),
            _todayEventRow(tt, todayEvents, now, onEventTap),
          ],
          if (!noStart && tw != null && next != null) ...[
            const SizedBox(height: 8),
            _nextClassRow(next, now, tt, tw),
          ],
        ],
      ),
    ),
  );
}

/// 今天这一列的真实日期（yyyy-MM-dd）；学期起点未设置时返回空串。
String _todayISO(SemesterTt tt, int? todayWeek) {
  final tw = todayWeek;
  if (tw == null) return '';
  return columnISO(tt, tw, DateTime.now().weekday - 1);
}

/// 今天还有的日程（考试 / 自定义事项）：一列小胶囊，按开始时刻排序，已结束的压暗。
Widget _todayEventRow(
  SemesterTt tt,
  List<TtEvent> events,
  DateTime now,
  ValueChanged<TtEvent>? onEventTap,
) {
  final colISO = TimetableStore.iso(now);
  return SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        for (final e in events) ...[
          Builder(
            builder: (context) {
              // 自定义重复当天命中的那一段决定这次几点到几点。
              final (st, et) = eventTimesOn(tt, e, now);
              final past =
                  eventIsPastOn(e, colISO, start: st, end: et) &&
                  AppState.I.dimCompleted;
              final isExam = e.kind == 'exam';
              final accent = isExam ? SemColors.danger : SemColors.accent;
              final rawBg = isExam
                  ? SemColors.dangerSoft
                  : SemColors.accentSoft;
              // 胶囊压在今天卡的卡面上：已结束就把底色 / 文字 / 描边预合成成不透明色。
              final under = ttRawCardSurface();
              final rawBorder = accent.withValues(alpha: 0.3);
              return GestureDetector(
                onTap: onEventTap == null ? null : () => onEventTap(e),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: past ? ttDimBackground(rawBg, under) : rawBg,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: past
                          ? ttDimColor(rawBorder, rawBg, under: under)
                          : rawBorder,
                    ),
                  ),
                  child: Text(
                    st.isEmpty ? e.name : '$st ${e.name}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: past
                          ? ttDimColor(accent, rawBg, under: under)
                          : accent,
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(width: 8),
        ],
      ],
    ),
  );
}

/// 今天最近一节还没上完的课（时间、节次、地点；正在上的标「正在上课」）。
Widget _nextClassRow(TtCourse c, DateTime now, SemesterTt tt, int todayWeek) {
  final from = TimetableStore.slotStarts[c.slotStart.clamp(0, 10)];
  final to = TimetableStore.slotEnds[c.slotEnd.clamp(0, 10)];
  final colISO = _todayISO(tt, todayWeek);
  // 正在上课 = 已到上课时刻且还没下课（只看「没下课」会把还没开始的课也标成正在上）。
  final inClass =
      colISO.isNotEmpty &&
      TimetableStore.lessonPassed(colISO, from, now: now) &&
      !TimetableStore.lessonPassed(colISO, to, now: now);
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    decoration: BoxDecoration(
      color: courseBlockColor(c.name),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Row(
      children: [
        SizedBox(
          width: 86,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                from,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                to,
                style: TextStyle(fontSize: 10, color: SemColors.textMuted),
              ),
            ],
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      c.name,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (inClass) ...[
                    const SizedBox(width: 6),
                    // 玻璃化：底色很淡 + 文字半透明 + 细描边，压在课程色块上不抢主体
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: SemColors.accent.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: SemColors.accent.withValues(alpha: 0.25),
                          width: 0.8,
                        ),
                      ),
                      child: Text(
                        tts('today.inClass'),
                        style: TextStyle(
                          fontSize: 9.5,
                          color: SemColors.accent.withValues(alpha: 0.85),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              Text(
                '${tts('week.slotRange', [c.slotStart + 1, c.slotEnd + 1])}'
                '${c.place.isEmpty ? '' : ' · ${c.place}'}'
                '${c.teachers.isEmpty ? '' : ' · ${c.teachers}'}',
                style: TextStyle(fontSize: 11, color: SemColors.textSecondary),
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// 近期考试 / 日程提醒条：全局信息，不随左右切周变化；没有日程时不占位。
///
/// 「近期」按下一次发生的日期算：每周 / 每两周 / 每月 / 自定义重复都各有下一次。
Widget buildExamStrip({required SemesterTt tt}) {
  final shown = tt.events;
  final now = DateTime.now();
  final day0 = DateTime(now.year, now.month, now.day);
  final upcoming = <(TtEvent, int)>[];
  for (final e in shown) {
    final next = TimetableStore.eventNextOccurrence(tt, e, day0, limitDays: 90);
    if (next == null) continue;
    upcoming.add((e, next.difference(day0).inDays));
  }
  if (upcoming.isEmpty) return const SizedBox.shrink();
  upcoming.sort((a, b) => a.$2.compareTo(b.$2));
  return Padding(
    padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
    child: AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                upcoming.first.$1.kind == 'exam'
                    ? Icons.event_note_rounded
                    : Icons.schedule_rounded,
                size: 15,
                color: SemColors.danger,
              ),
              const SizedBox(width: 6),
              Text(
                tts('upcoming.title'),
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
              const Spacer(),
              Text(
                tts('upcoming.count', [upcoming.length]),
                style: TextStyle(fontSize: 12, color: SemColors.textMuted),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 32,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: math.min(5, upcoming.length),
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, i) {
                final (e, diff) = upcoming[i];
                final at = day0.add(Duration(days: diff));
                // 今天已经结束的那条也压暗（列表本身只列今天及以后）：
                // 胶囊底、文字与下方卡面同色系预合成，不用逐条 Opacity。
                final past =
                    eventIsPast(e, TimetableStore.iso(at)) &&
                    AppState.I.dimCompleted;
                final under = ttRawCardSurface();
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: past
                        ? ttDimBackground(SemColors.dangerSoft, under)
                        : SemColors.dangerSoft,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '${e.name} ${TimetableStore.iso(at).substring(5)} '
                    '${switch (diff) {
                      0 => tts('upcoming.today'),
                      1 => tts('upcoming.tomorrow'),
                      _ => tts('upcoming.days', [diff]),
                    }}',
                    style: TextStyle(
                      fontSize: 12,
                      color: past
                          ? ttDimColor(
                              SemColors.danger,
                              SemColors.dangerSoft,
                              under: under,
                            )
                          : SemColors.danger,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    ),
  );
}

/// 日视图某一天的内容（不含顶部两块）；竖向滚动由外层统一负责。
Widget buildDayBody({
  required SemesterTt tt,
  required List<TtCourse> allCourses,
  required int week,
  required int day,
  required int? todayWeek,
  required void Function(TtCourse course, int week) onCourseTap,
  required ValueChanged<TtEvent> onEventTap,
}) {
  final colISO = columnISO(tt, week, day);
  final adj = columnAdjust(tt, week, day);
  final eff = adj == null ? day : (adj.type == 'off' ? null : adj.day);
  final courses =
      (eff == null
            ? <TtCourse>[]
            : allCourses
                  .where(
                    (c) => c.day == eff && TimetableStore.coversWeek(c, week),
                  )
                  .toList())
        ..sort((a, b) => a.slotStart.compareTo(b.slotStart));
  final dayEvents =
      tt.events.where((e) => eventOccursInColumn(tt, e, week, day)).toList()
        ..sort(
          (a, b) => hm(
            eventTimesInColumn(tt, a, week, day).$1,
          ).compareTo(hm(eventTimesInColumn(tt, b, week, day).$1)),
        );

  final isToday = todayWeek == week && day == DateTime.now().weekday - 1;
  final dateText = colISO.isEmpty
      ? tts('week.count', [week])
      : tts('date.monthDay', [
          int.tryParse(colISO.substring(5, 7)) ?? '',
          int.tryParse(colISO.substring(8)) ?? '',
        ]);

  final items = <(int, Widget)>[
    for (final c in courses)
      (
        hm(TimetableStore.slotStarts[c.slotStart.clamp(0, 10)]),
        _dayCourseCard(c, week, colISO, onCourseTap),
      ),
    for (final e in dayEvents)
      (
        hm(eventTimesInColumn(tt, e, week, day).$1) < 0
            ? 0
            : hm(eventTimesInColumn(tt, e, week, day).$1),
        _dayEventCard(
          e,
          colISO,
          onEventTap,
          startText: eventTimesInColumn(tt, e, week, day).$1,
          endText: eventTimesInColumn(tt, e, week, day).$2,
        ),
      ),
  ]..sort((a, b) => a.$1.compareTo(b.$1));

  return Padding(
    padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Text(
              tts('date.heading', [dateText, tts('week.dayNames')[day]]),
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
            const SizedBox(width: 8),
            if (isToday)
              Capsule(tts('upcoming.today'), color: SemColors.accent),
          ],
        ),
        if (adj != null) ...[
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: adj.type == 'off'
                  ? SemColors.dangerSoft
                  : SemColors.infoSoft,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              adj.type == 'off'
                  ? tts('day.adjustedOff')
                  : tts('day.adjustedFollow', [tts('week.dayNames')[adj.day]]),
              style: TextStyle(
                fontSize: 12.5,
                color: adj.type == 'off' ? SemColors.danger : SemColors.info,
              ),
            ),
          ),
        ],
        const SizedBox(height: 10),
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 60),
            child: Column(
              children: [
                Icon(
                  Icons.event_available_outlined,
                  size: 44,
                  color: SemColors.textMuted,
                ),
                const SizedBox(height: 10),
                Text(
                  adj?.type == 'off' ? tts('day.noCourse') : tts('day.noPlans'),
                  style: TextStyle(color: SemColors.textMuted),
                ),
              ],
            ),
          )
        else
          ...items.map((it) => it.$2),
      ],
    ),
  );
}

/// 日视图的一天里的一节课卡（已上完的压暗）。
Widget _dayCourseCard(
  TtCourse c,
  int week,
  String colISO,
  void Function(TtCourse course, int week) onCourseTap,
) {
  final past = courseIsPast(c, colISO) && AppState.I.dimCompleted;
  final rs = c.slotStart.clamp(0, 10);
  final re = c.slotEnd.clamp(0, 10);
  // 已结束：卡面与文字颜色直接按 0.55 预合成成不透明色，不套整卡 Opacity。
  final rawSurface = ttRawCardSurface();
  Color fg(Color color, [Color? backdrop]) =>
      past ? ttDimColor(color, backdrop ?? rawSurface) : color;
  final badgeRaw = courseBlockColor(c.name);
  return Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: AppCard(
      surface: past ? ttDimBackground(rawSurface) : null,
      onTap: () => onCourseTap(c, week),
      padding: const EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: past ? ttDimBackground(badgeRaw) : badgeRaw,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              children: [
                Text(
                  TimetableStore.slotStarts[rs],
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: fg(SemColors.textPrimary, badgeRaw),
                  ),
                ),
                Text(
                  TimetableStore.slotEnds[re],
                  style: TextStyle(
                    fontSize: 10,
                    color: fg(SemColors.textSecondary, badgeRaw),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  c.name,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: fg(SemColors.textPrimary),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  tts('course.slotLine', [
                    c.slotStart + 1,
                    c.slotEnd + 1,
                    c.weekStart,
                    c.weekEnd,
                    weekTypeLabel(c.weekType),
                  ]),
                  style: TextStyle(
                    fontSize: 11.5,
                    color: fg(SemColors.textMuted),
                  ),
                ),
                if (c.place.isNotEmpty || c.teachers.isNotEmpty)
                  Text(
                    [
                      if (c.place.isNotEmpty) c.place,
                      if (c.teachers.isNotEmpty) c.teachers,
                    ].join(' · '),
                    style: TextStyle(
                      fontSize: 12,
                      color: fg(SemColors.textSecondary),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// 日视图的一天里的日程 / 考试卡（结束后整体压暗）。
Widget _dayEventCard(
  TtEvent e,
  String colISO,
  ValueChanged<TtEvent> onEventTap, {
  String? startText,
  String? endText,
}) {
  final isExam = e.kind == 'exam';
  final st = startText ?? e.start;
  final et = endText ?? e.end;
  final past =
      eventIsPastOn(e, colISO, start: st, end: et) && AppState.I.dimCompleted;
  // 已结束不再套整卡 Opacity：卡面、徽章底与各层文字按原底色预合成成不透明色。
  final rawSurface = ttRawCardSurface();
  Color fg(Color color, [Color? backdrop]) =>
      past ? ttDimColor(color, backdrop ?? rawSurface) : color;
  final badgeRaw = isExam ? SemColors.dangerSoft : SemColors.accentSoft;
  final accent = isExam ? SemColors.danger : SemColors.accent;
  return Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: AppCard(
      surface: past ? ttDimBackground(rawSurface) : null,
      onTap: () => onEventTap(e),
      padding: const EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: past ? ttDimBackground(badgeRaw) : badgeRaw,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              children: [
                Text(
                  st.isEmpty ? '—' : st,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: fg(accent, badgeRaw),
                  ),
                ),
                if (et.isNotEmpty)
                  Text(
                    et,
                    style: TextStyle(
                      fontSize: 10,
                      color: fg(SemColors.textSecondary, badgeRaw),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        e.name,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: fg(
                            isExam ? SemColors.danger : SemColors.textPrimary,
                          ),
                        ),
                      ),
                    ),
                    if (e.isRepeating)
                      past
                          ? Capsule(
                              e.repeatLabel,
                              color: fg(SemColors.info),
                              soft: ttDimColor(
                                SemColors.info.withValues(alpha: 0.12),
                                rawSurface,
                              ),
                            )
                          : Capsule(e.repeatLabel, color: SemColors.info),
                  ],
                ),
                if (e.place.isNotEmpty)
                  Text(
                    e.place,
                    style: TextStyle(
                      fontSize: 12,
                      color: fg(SemColors.textSecondary),
                    ),
                  ),
                if (e.note.isNotEmpty)
                  Text(
                    e.note,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: fg(SemColors.textMuted),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
