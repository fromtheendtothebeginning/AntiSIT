import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'timetable_config.dart';
import 'timetable_text.dart';

/// 周视图网格的固定尺寸：节次轴宽、单节高、时段色带高、午休、晚饭空档、表头。
/// 具体数值在 `assets/config.json`（见 [TtConfig]）：改排版不用动代码。
double get kAxisW => TtConfig.value.axisWidth;
double get kSlotH => TtConfig.value.slotHeight;
double get kBandH => TtConfig.value.bandHeight;
double get kNoonH => TtConfig.value.noonHeight;

/// 16:30–18:00 没有节次（晚饭空档）：留一行给该时段的日程，否则保存了也看不见。
double get kGapH => TtConfig.value.gapHeight;
double get kHeaderH => TtConfig.value.headerHeight;

/// 时表最上／最下各节。
String ttClockOf(int minutes) =>
    '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';

/// 一次课的实际开始／结束分钟：调休新增课按自己带的时刻，其余随当前作息。
int ttCourseStartMin(TtCourse c) => c is TtLesson
    ? c.startMin
    : hm(TimetableStore.slotStarts[c.slotStart.clamp(0, 10)]);

int ttCourseEndMin(TtCourse c) => c is TtLesson
    ? c.endMin
    : hm(TimetableStore.slotEnds[c.slotEnd.clamp(0, 10)]);

/// 真实时刻到周视图纵向像素的分段映射：课内按行连续，午休／晚饭空档也按时间比例。
double ttMinuteY(int minutes) {
  final anchors = <(int, double)>[];
  for (var r = 0; r <= 10; r++) {
    anchors.add((hm(TimetableStore.slotStarts[r]), weekRowY(r)));
    anchors.add((hm(TimetableStore.slotEnds[r]), weekRowY(r) + kSlotH));
  }
  anchors.sort((a, b) => a.$1.compareTo(b.$1));
  if (minutes <= anchors.first.$1) return anchors.first.$2;
  if (minutes >= anchors.last.$1) return anchors.last.$2;
  for (var i = 1; i < anchors.length; i++) {
    final a = anchors[i - 1], b = anchors[i];
    if (minutes <= b.$1) {
      final span = b.$1 - a.$1;
      if (span <= 0) return b.$2;
      return a.$2 + (b.$2 - a.$2) * (minutes - a.$1) / span;
    }
  }
  return anchors.last.$2;
}

/// 第 [row] 节（0-10）在网格里的 y 坐标（含午休与晚饭空档）。
double weekRowY(int row) {
  if (row <= 3) return kBandH + row * kSlotH;
  if (row <= 7) {
    return kBandH + 4 * kSlotH + kNoonH + kBandH + (row - 4) * kSlotH;
  }
  return kBandH +
      4 * kSlotH +
      kNoonH +
      kBandH +
      4 * kSlotH +
      kGapH +
      kBandH +
      (row - 8) * kSlotH;
}

/// 第 [rowExclusive] 行结束处的 y（半开区间上界，1–11）。
///
/// 不能拿下一行的起点 [weekRowY] 当上一节的底：上午/下午结束时会多跨过
/// 午休、晚饭空档和下一时段色带，课程卡的底部文字就会落进色带里。
double weekRowEndY(int rowExclusive) {
  final last = (rowExclusive - 1).clamp(0, 10);
  return weekRowY(last) + kSlotH;
}

/// 11 节网格的总高度。
double get weekGridHeight => weekRowY(10) + kSlotH;

/// 周视图分页的固定高度：外框上下 4+4 + 卡片内边距 8 + 表头 + 网格。
double get weekPagerHeight => kHeaderH + weekGridHeight + 8 + 16 + 4;

/// 当周某列（0=周一）的日期 ISO；未设学期起点返回空串。
String columnISO(SemesterTt tt, int week, int dayIndex) {
  if (tt.startDate.isEmpty) return '';
  return TimetableStore.iso(
    TimetableStore.dateOfWeekDay(tt.startDate, week, dayIndex),
  );
}

/// 该列的调休规则：按日期命中，同一天只会命中一条。
TtAdjust? columnAdjust(SemesterTt tt, int week, int dayIndex) {
  final iso = columnISO(tt, week, dayIndex);
  if (iso.isEmpty) return null;
  for (final a in tt.adjustments) {
    if (a.date == iso) return a;
  }
  return null;
}

/// 该列实际按星期几的课表上课；off 放假返回 null。
int? columnEffectiveDay(SemesterTt tt, int week, int dayIndex) {
  final a = columnAdjust(tt, week, dayIndex);
  if (a == null) return dayIndex;
  return a.type == 'off' ? null : a.day;
}

/// 某列（某周某天）这一天，这条日程是否发生。
///
/// 判据与课表页老行为一致：每周 / 每两周重复的日程跟着这一列「实际上的是星期几」
/// 走（调休 follow 按被借的星期出现，off 那天不出现）；每月重复锚在日期上，不看调休。
/// 学期起点没设时判不出日期，只有重复日程还能按星期几显示。
bool eventOccursInColumn(SemesterTt tt, TtEvent e, int week, int dayIndex) {
  // 没设学期起点时判不出日期：自定义重复按段里的星期挑，其余按 e.day。
  if (tt.startDate.isEmpty) {
    if (e.isCustomRepeat) {
      return e.segments.any((s) => s.weekdays.contains(dayIndex));
    }
    return e.isRepeating && e.day == dayIndex;
  }
  final date = TimetableStore.dateOfWeekDay(tt.startDate, week, dayIndex);
  return e.occursOnColumn(
    date,
    semesterStart: TimetableStore.semesterStartOf(tt) ?? date,
    weekdayOverride: columnEffectiveDay(tt, week, dayIndex),
  );
}

/// 这一天这条日程的起止时刻（HH:mm）：自定义重复取命中的那一段，其余用自身时刻。
///
/// 段的时刻各段自己带（「单周周一 9:00-10:00、双周周二 14:00-15:00」），
/// 所以网格 / 日视图 / 今日卡 / 导出都必须按「具体哪一天」取时刻，不能只看 e.start。
(String, String) eventTimesOn(SemesterTt tt, TtEvent e, DateTime date) {
  if (!e.isCustomRepeat) return (e.start, e.end);
  final start = TimetableStore.semesterStartOf(tt);
  if (start == null) return (e.start, e.end);
  final seg = e.segmentOn(date, semesterStart: start);
  return seg == null ? (e.start, e.end) : (seg.start, seg.end);
}

/// 某列（某周某天）这一天，这条日程的起止时刻；判不出日期时退回自身时刻。
(String, String) eventTimesInColumn(
  SemesterTt tt,
  TtEvent e,
  int week,
  int dayIndex,
) {
  if (!e.isCustomRepeat) return (e.start, e.end);
  final iso = columnISO(tt, week, dayIndex);
  final d = DateTime.tryParse(iso);
  if (d == null) return (e.start, e.end);
  return eventTimesOn(tt, e, d);
}

/// 分段次的公共判据：'HH:mm' → 一天中的分钟，格式不对返回 -1。
int hm(String s) {
  final p = s.split(':');
  if (p.length != 2) return -1;
  return (int.tryParse(p[0]) ?? -1) * 60 + (int.tryParse(p[1]) ?? -1);
}

/// 周次类型（all / odd / even）的中文名。
String weekTypeLabel(String t) => switch (t) {
  'odd' => tts('weekTypeLabel.odd'),
  'even' => tts('weekTypeLabel.even'),
  _ => tts('weekTypeLabel.all'),
};

/// 与网站一致：课名哈希 → 5 色相（蓝紫/青绿/橙/绿/粉）。
const List<double> _courseHues = [258.0, 174.0, 25.0, 145.0, 335.0];

/// 课程块底色：深色下提亮提饱和，浅色下 16% 透明度。
Color courseBlockColor(String name) {
  var h = 0;
  for (final ch in name.codeUnits) {
    h = (h * 31 + ch) % 100000;
  }
  final hue = _courseHues[h % _courseHues.length];
  return SemColors.isDark
      ? HSLColor.fromAHSL(0.30, hue, 0.55, 0.68).toColor()
      : HSLColor.fromAHSL(0.16, hue, 0.70, 0.58).toColor();
}

/// 这节课是否已上完：按该列当天日期 + 实际下课时刻判断，不能只看「今天」那一列。
bool courseIsPast(TtCourse c, String colISO) =>
    TimetableStore.lessonPassed(colISO, ttClockOf(ttCourseEndMin(c)));

/// [eventIsPast] 的可指定时刻版本：自定义重复当天命中的是某一时段，
/// 不能拿日程自身的 start/end 判（会有「9:00 那段其实已过、14:00 那段还没到」）。
bool eventIsPastOn(TtEvent e, String colISO, {String? start, String? end}) {
  final startMin = hm(start ?? e.start);
  final endMin = hm(end ?? e.end);
  final useEnd = endMin >= 0 ? endMin : startMin;
  final iso = e.isRepeating ? colISO : e.date;
  final d = DateTime.tryParse(iso);
  if (d == null || useEnd < 0) return false;
  final at = DateTime(d.year, d.month, d.day, useEnd ~/ 60, useEnd % 60);
  return at.isBefore(DateTime.now());
}

/// 日程是否已结束：单次看它那一天，重复日程看这一列的日期；没写时刻不置灰。
bool eventIsPast(TtEvent e, String colISO) {
  final iso = e.isRepeating ? colISO : e.date;
  final d = DateTime.tryParse(iso);
  if (d == null) return false;
  final endMin = hm(e.end) >= 0 ? hm(e.end) : hm(e.start);
  if (endMin < 0) return false;
  final at = DateTime(d.year, d.month, d.day, endMin ~/ 60, endMin % 60);
  return at.isBefore(DateTime.now());
}

/// 这条日程是否和同一天的其他日程 / 课程在时间上真重叠。
bool eventOverlaps(TtEvent e, List<TtEvent> events, List<TtCourse> courses) {
  final sm = hm(e.start);
  final em = hm(e.end);
  if (sm < 0 || em < 0) return false;
  bool hit(int start, int end) => start < em && end > sm;
  for (final o in events) {
    if (identical(o, e)) continue;
    final os = hm(o.start);
    final oe = hm(o.end);
    if (os >= 0 && oe >= 0 && hit(os, oe)) return true;
  }
  for (final c in courses) {
    final cs = ttCourseStartMin(c);
    final ce = ttCourseEndMin(c);
    if (hit(cs, ce)) return true;
  }
  return false;
}

/// 同一列中一个时间块的并排栏位安排。
class TtLane {
  const TtLane(this.lane, this.lanes);

  /// 从 0 起的栏位序号。
  final int lane;

  /// 本重叠簇的总栏数。
  final int lanes;
}

/// 给同一列的时间块分配并排栏位。
///
/// 输入是每个块的（开始分钟, 结束分钟），返回按输入顺序对应的 [TtLane]。
/// 只有真正重叠（首尾相接不算）的块才会分栏；同一个重叠簇里的块共用同一个
/// 总栏数，这样簇内卡片等宽，不会出现有的半宽、有的整宽。
List<TtLane> assignTtLanes(List<(int, int)> spans) {
  final n = spans.length;
  final result = List<TtLane>.filled(n, const TtLane(0, 1));
  if (n == 0) return result;
  final order = List<int>.generate(n, (i) => i)
    ..sort((a, b) {
      final byStart = spans[a].$1.compareTo(spans[b].$1);
      if (byStart != 0) return byStart;
      final byEnd = spans[a].$2.compareTo(spans[b].$2);
      if (byEnd != 0) return byEnd;
      return a.compareTo(b);
    });
  var i = 0;
  while (i < n) {
    final cluster = <int>[order[i]];
    var maxEnd = spans[order[i]].$2;
    var j = i + 1;
    while (j < n) {
      final idx = order[j];
      final (start, end) = spans[idx];
      // 与簇内所有块都不重叠（首尾相接算不重叠）就另起一簇。
      if (start >= maxEnd) break;
      cluster.add(idx);
      if (end > maxEnd) maxEnd = end;
      j++;
    }
    final laneEnds = <int>[];
    final laneIndexes = <int>[];
    for (final idx in cluster) {
      final (start, end) = spans[idx];
      var lane = laneEnds.indexWhere((laneEnd) => laneEnd <= start);
      if (lane < 0) {
        laneEnds.add(end);
        lane = laneEnds.length - 1;
      } else if (end > laneEnds[lane]) {
        laneEnds[lane] = end;
      }
      laneIndexes.add(lane);
    }
    final lanes = laneEnds.length;
    for (var k = 0; k < cluster.length; k++) {
      result[cluster[k]] = TtLane(laneIndexes[k], lanes);
    }
    i = j;
  }
  return result;
}

/// 按与 [Text] 相同的样式 / 宽度 / 文字缩放量高度，供卡片决定放哪几行。
double measureTextHeight(
  BuildContext context,
  String text,
  TextStyle style, {
  required double maxWidth,
  int maxLines = 1,
  bool oneLine = false,
}) {
  final tp = TextPainter(
    text: TextSpan(
      text: text,
      style: DefaultTextStyle.of(context).style.merge(style),
    ),
    maxLines: maxLines,
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
  )..layout(maxWidth: oneLine ? double.infinity : maxWidth);
  final h = tp.height;
  tp.dispose();
  return h;
}

/// 与 [Text] 相同的样式 / 宽度 / 文字缩放量排版，返回实际高度以及是否
/// 在 [maxLines] 行内完整显示。用于需要换行但不能以省略号截断的内容。
({double height, bool fits}) measureWrappedText(
  BuildContext context,
  String text,
  TextStyle style, {
  required double maxWidth,
  required int maxLines,
}) {
  final tp = TextPainter(
    text: TextSpan(
      text: text,
      style: DefaultTextStyle.of(context).style.merge(style),
    ),
    maxLines: maxLines,
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
  )..layout(maxWidth: maxWidth);
  final result = (height: tp.height, fits: !tp.didExceedMaxLines);
  tp.dispose();
  return result;
}

/// 按与 [Text] 相同的样式量单行宽度（判断一行放不放得下）。
double measureTextWidth(BuildContext context, String text, TextStyle style) {
  final tp = TextPainter(
    text: TextSpan(
      text: text,
      style: DefaultTextStyle.of(context).style.merge(style),
    ),
    maxLines: 1,
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
  )..layout();
  final w = tp.width;
  tp.dispose();
  return w;
}
