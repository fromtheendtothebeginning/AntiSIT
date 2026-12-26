import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'timetable_text.dart';

import 'timetable_config.dart';
import 'timetable_dim.dart';
import 'timetable_geometry.dart';

/// 周视图里的一节课块：按小节序号（0-10）定位，点击看详情。
Widget buildCourseBlock({
  required TtCourse course,
  required String colISO,
  required VoidCallback onTap,
  required double columnWidth,
  int lane = 0,
  int lanes = 1,
}) {
  final past = courseIsPast(course, colISO) && AppState.I.dimCompleted;
  final rowStart = course.slotStart.clamp(0, 10);
  final rowEnd = course.slotEnd.clamp(0, 10) + 1; // 半开区间
  final top = weekRowY(rowStart);
  final height = (rowEnd - rowStart) * kSlotH - 4;
  final (placePrefix, placeCode) = _splitPlace(course.place);
  final (left, width) = _laneRect(columnWidth, lane, lanes);
  // 并排的卡片用不透明底色：隔着栏缝也不能透出下层网格或其他块的字。
  final blockColor = lanes > 1
      ? Color.alphaBlend(courseBlockColor(course.name), SemColors.bg)
      : courseBlockColor(course.name);
  return Positioned(
    top: top + 2,
    height: height,
    left: left,
    width: width,
    child: InkWell(
      key: ValueKey('tt-course-${course.id}'),
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      // 上完的课整体压暗（与日视图卡片同一淡化程度）：底色与文字已在下面
      // 预先合成成不透明色，不再套 Opacity 离屏层。
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: past ? ttDimBackground(SemColors.neutralSoft) : blockColor,
          borderRadius: BorderRadius.circular(8),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.15,
            child: LayoutBuilder(
              builder: (context, box) => _courseCardBody(
                context,
                box,
                course,
                past,
                rowStart,
                placePrefix,
                placeCode,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// 课程卡内容：按真实像素预算取舍，放不下就不放。
/// 优先级：课名（1-3 行）→ 教室号 → 上课时间 → 楼名 → 教师。
Widget _courseCardBody(
  BuildContext context,
  BoxConstraints box,
  TtCourse c,
  bool past,
  int rowStart,
  String placePrefix,
  String placeCode,
) {
  final w = box.maxWidth;
  final avail = box.maxHeight - 1; // 1px 余量，避免量高和实际排版差一点点就溢出
  // 已上完：文字原先画在压暗后的中性底上，这里直接把颜色与那层底预合成。
  final nameColor = past
      ? ttDimColor(SemColors.textMuted, SemColors.neutralSoft)
      : SemColors.textPrimary;
  final timeColor = past
      ? ttDimColor(SemColors.textMuted, SemColors.neutralSoft)
      : SemColors.textSecondary;
  final placeColor = past
      ? ttDimColor(SemColors.textMuted, SemColors.neutralSoft)
      : SemColors.textSecondary;
  final teacherColor = past
      ? ttDimColor(SemColors.textMuted, SemColors.neutralSoft)
      : SemColors.textMuted;
  final nameStyle = TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.w600,
    height: 1.2,
    color: nameColor,
  );
  final timeStyle = TextStyle(fontSize: 9, color: timeColor);
  final placeStyle = TextStyle(fontSize: 10, height: 1.15, color: placeColor);
  final teacherStyle = TextStyle(fontSize: 9.5, color: teacherColor);

  double nameAt(int lines) => measureTextHeight(
    context,
    c.name,
    nameStyle,
    maxWidth: w,
    maxLines: lines,
  );
  final codeH = placeCode.isEmpty
      ? 0.0
      : measureTextHeight(
          context,
          placeCode,
          placeStyle,
          maxWidth: w,
          oneLine: true,
        );
  final prefixH1 = placePrefix.isEmpty
      ? 0.0
      : measureTextHeight(
          context,
          placePrefix,
          placeStyle,
          maxWidth: w,
          maxLines: 1,
        );
  // 课名先给 3 行；地点放不下就降到 2/1 行，课名永远至少留一行。
  final reserveH = placeCode.isNotEmpty ? codeH : prefixH1;
  var nameLines = 1;
  for (final n in const [3, 2, 1]) {
    if (nameAt(n) + reserveH <= avail) {
      nameLines = n;
      break;
    }
  }
  var used = nameAt(nameLines);

  var showCode = false;
  if (placeCode.isNotEmpty && used + codeH <= avail) {
    showCode = true;
    used += codeH;
  }
  // 地点排在时间前面：左侧节次轴已经写着上课时间，教室号比重复的时间更该保。
  var prefixLines = 0;
  if (placePrefix.isNotEmpty) {
    final h2 = measureTextHeight(
      context,
      placePrefix,
      placeStyle,
      maxWidth: w,
      maxLines: 2,
    );
    if (used + h2 <= avail) {
      prefixLines = 2;
      used += h2;
    } else if (used + prefixH1 <= avail) {
      prefixLines = 1;
      used += prefixH1;
    }
  }
  final timeText = TimetableStore.slotStarts[rowStart];
  final timeH = measureTextHeight(
    context,
    timeText,
    timeStyle,
    maxWidth: w,
    oneLine: true,
  );
  var showTime = false;
  if (used + timeH <= avail) {
    showTime = true;
    used += timeH;
  }
  final teacherH = c.teachers.isEmpty
      ? 0.0
      : measureTextHeight(
          context,
          c.teachers,
          teacherStyle,
          maxWidth: w,
          maxLines: 1,
        );
  var showTeacher = false;
  if (c.teachers.isNotEmpty && used + teacherH <= avail) {
    showTeacher = true;
    used += teacherH;
  }
  final pushDown =
      avail - used >= 6 && (showCode || prefixLines > 0 || showTeacher);

  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (showTime)
        Text(
          timeText,
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          style: timeStyle,
        ),
      Text(
        c.name,
        maxLines: nameLines,
        overflow: TextOverflow.ellipsis,
        style: nameStyle,
      ),
      if (pushDown) const Spacer(),
      if (prefixLines > 0)
        Text(
          placePrefix,
          maxLines: prefixLines,
          overflow: TextOverflow.ellipsis,
          style: placeStyle,
        ),
      if (showCode)
        Text(
          placeCode,
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          style: placeStyle,
        ),
      if (showTeacher)
        Text(
          c.teachers,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: teacherStyle,
        ),
    ],
  );
}

/// 地点拆成「楼名 + 教室编号」：「第二教学楼 A301」→（第二教学楼, A301）。
/// 单独的「3」多半是「3号楼」的楼号，不当教室号拆出来。
(String, String) _splitPlace(String place) {
  final p = place.trim();
  if (p.isEmpty) return ('', '');
  final matches = RegExp(r'[A-Za-z]*\d[A-Za-z0-9-]*').allMatches(p).toList();
  if (matches.isEmpty) return (p, '');
  final m = matches.last;
  final code = m.group(0)!;
  if (code.length < 2 && !RegExp(r'[A-Za-z]').hasMatch(code)) return (p, '');
  final prefix = p
      .substring(0, m.start)
      .replaceAll(RegExp(r'[\s·,，、/|-]+$'), '')
      .trim();
  return (prefix, code);
}

/// 日程 / 考试块：按真实时刻定位，不吸附到整节（首尾相接的日程不会叠在一起）。
List<Widget> buildEventBlocks({
  required SemesterTt tt,
  required int week,
  required int day,
  required TtEvent event,
  required String colISO,
  required bool solid,
  required VoidCallback onTap,
  required double columnWidth,
  int lane = 0,
  int lanes = 1,
}) {
  // 自定义重复的时刻各段自己带：这一天命中哪一段，就用那一场的时刻画。
  final (startText, endText) = eventTimesInColumn(tt, event, week, day);
  final sm = hm(startText);
  final em = hm(endText);
  if (sm < 0 || em < 0) return const [];
  final (left, width) = _laneRect(columnWidth, lane, lanes);
  var first = -1;
  for (var s = 0; s <= 10; s++) {
    final bMin = hm(TimetableStore.slotStarts[s]);
    final eMin = hm(TimetableStore.slotEnds[s]);
    if (em > bMin && sm < eMin && first < 0) first = s;
  }
  final isExam = event.kind == 'exam';
  final past =
      eventIsPastOn(event, colISO, start: startText, end: endText) &&
      AppState.I.dimCompleted;
  if (first < 0) {
    // 16:30–18:00 没有节次：落在晚饭空档里的日程单独画在空档行，别让它保存了却看不见。
    final gapStart = hm(TimetableStore.slotEnds[7]);
    final gapEnd = hm(TimetableStore.slotStarts[8]);
    if (em <= gapStart || sm >= gapEnd) return const [];
    final gapTop = kBandH + 4 * kSlotH + kNoonH + kBandH + 4 * kSlotH;
    return [
      Positioned(
        top: gapTop + 2,
        height: kGapH - 4,
        left: left,
        width: width,
        child: GestureDetector(
          key: ValueKey('tt-event-${event.id}'),
          onTap: onTap,
          child: _eventFrame(
            isExam: isExam,
            solid: solid,
            past: past,
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.15,
              child: LayoutBuilder(
                builder: (context, box) => _eventCardBody(
                  context,
                  box,
                  event,
                  isExam,
                  compact: true,
                  solid: solid,
                  past: past,
                  startText: startText,
                  endText: endText,
                ),
              ),
            ),
          ),
        ),
      ),
    ];
  }
  final gridTop = hm(TimetableStore.slotStarts.first);
  final gridBottom = hm(TimetableStore.slotEnds.last);
  final from = math.max(sm, gridTop);
  final to = math.min(em, gridBottom);
  final top = _yOfMinute(from);
  var bottom = _yOfMinute(to);
  // 太短的日程给一个能放下一行字的可见高度（不吸附回整节，避免又和邻居叠上）
  final minH = TtConfig.value.minBlockHeight;
  if (bottom - top < minH) bottom = math.min(top + minH, weekGridHeight);
  return [
    Positioned(
      top: top + 2,
      height: math.max(bottom - top - 4, 8),
      left: left,
      width: width,
      child: GestureDetector(
        key: ValueKey('tt-event-${event.id}'),
        onTap: onTap,
        // 时间过了的日程跟课一样压暗：在 _eventFrame 里预合成底色与文字色。
        child: _eventFrame(
          isExam: isExam,
          solid: solid,
          past: past,
          padding: const EdgeInsets.all(3),
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.15,
            child: LayoutBuilder(
              builder: (context, box) => _eventCardBody(
                context,
                box,
                event,
                isExam,
                solid: solid,
                past: past,
                startText: startText,
                endText: endText,
              ),
            ),
          ),
        ),
      ),
    ),
  ];
}

/// 一天中的分钟 → 网格 y：节次内按分钟线性插值，午休 / 晚饭空档按空档高度插值。
double _yOfMinute(int minute) {
  for (var s = 0; s <= 10; s++) {
    final st = hm(TimetableStore.slotStarts[s]);
    final en = hm(TimetableStore.slotEnds[s]);
    if (minute <= st) return weekRowY(s);
    if (minute <= en) return weekRowY(s) + (minute - st) / (en - st) * kSlotH;
    if (s < 10) {
      final nextSt = hm(TimetableStore.slotStarts[s + 1]);
      if (minute < nextSt) {
        final segTop = weekRowY(s) + kSlotH;
        final segBottom = weekRowY(s + 1);
        return segTop + (minute - en) / (nextSt - en) * (segBottom - segTop);
      }
    }
  }
  return weekRowY(10) + kSlotH;
}

/// 日程块外壳：已结束时底色 / 描边预先淡淡合成成不透明色，不套整块 Opacity。
Widget _eventFrame({
  required bool isExam,
  required bool solid,
  required bool past,
  required EdgeInsetsGeometry padding,
  required Widget child,
}) {
  final rawBg = _eventBg(isExam, solid);
  final rawBorder = (isExam ? SemColors.danger : SemColors.accent).withValues(
    alpha: 0.4,
  );
  return Container(
    padding: padding,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: past ? ttDimBackground(rawBg) : rawBg,
      borderRadius: BorderRadius.circular(8),
      border: Border.all(
        color: past ? ttDimColor(rawBorder, rawBg) : rawBorder,
      ),
    ),
    child: child,
  );
}

/// 日程卡内容：课名优先，其次时间，再放地点 / 座位；每行按真实像素量过，放不下就不放。
Widget _eventCardBody(
  BuildContext context,
  BoxConstraints box,
  TtEvent e,
  bool isExam, {
  bool compact = false,
  bool solid = false,
  bool past = false,
  String? startText,
  String? endText,
}) {
  final rawBg = _eventBg(isExam, solid);
  Color fg(Color c) => past ? ttDimColor(c, rawBg) : c;
  // 自定义重复的场次时刻来自命中的那一段，取不到就用日程自身时刻。
  final st = startText ?? e.start;
  final et = endText ?? e.end;
  final w = box.maxWidth;
  final avail = box.maxHeight - 1;
  final nameStyle = TextStyle(
    fontSize: compact ? 9.5 : 10.5,
    fontWeight: FontWeight.w600,
    height: 1.2,
    color: fg(isExam ? SemColors.danger : SemColors.textPrimary),
  );
  final timeStyle = TextStyle(
    fontSize: compact ? 8 : 9,
    color: fg(isExam ? SemColors.danger : SemColors.accent),
  );
  final placeStyle = TextStyle(
    fontSize: compact ? 9 : 9.5,
    color: fg(SemColors.textSecondary),
  );
  final seatStyle = TextStyle(fontSize: 9, color: fg(SemColors.textSecondary));
  final (placePrefix, placeCode) = _splitPlace(e.place);
  final seatValue = e.seat.trim();
  // 带座位的卡先留出一行座位的高度，课名/时间只在这个预算内取舍；
  // 否则窄列里课名多折一行就会把座位整行挤没。
  final seatReserve = seatValue.isEmpty
      ? 0.0
      : measureTextHeight(
          context,
          seatValue,
          seatStyle,
          maxWidth: w,
          maxLines: 1,
        );
  final budgetAvail = math.max(avail - seatReserve, 0.0);

  double nameAt(int lines) => measureTextHeight(
    context,
    e.name,
    nameStyle,
    maxWidth: w,
    maxLines: lines,
  );
  if (nameAt(1) > avail) return const SizedBox.shrink();

  // 时间先压成一行；窄列放不下完整区间就只留开始时刻，别折成两行把卡片撑爆。
  var timeText = '$st${et.isNotEmpty ? '~$et' : ''}';
  if (et.isNotEmpty && measureTextWidth(context, timeText, timeStyle) > w) {
    timeText = st;
  }
  final timeH = timeText.isEmpty
      ? 0.0
      : measureTextHeight(
          context,
          timeText,
          timeStyle,
          maxWidth: w,
          oneLine: true,
        );

  // 课名尽量多留行；为了塞时间可以把 3 行降到 2 行，但不降到 1 行——课名比时间更重要。
  var nameLines = 1;
  for (final n in const [3, 2, 1]) {
    if (nameAt(n) <= budgetAvail) {
      nameLines = n;
      break;
    }
  }
  var used = nameAt(nameLines);
  var showTime = false;
  if (timeH > 0 && used + timeH <= budgetAvail) {
    showTime = true;
    used += timeH;
  } else if (nameLines > 2 && nameAt(2) + timeH <= budgetAvail) {
    nameLines = 2;
    used = nameAt(2) + timeH;
    showTime = true;
  }

  // 座位是考试卡的关键信息：先给它预留高度，再用剩下的空间放地点。
  // 优先完整「座位 12」单行；放不下改紧凑「座12」；仍放不下至少保留纯座位号。
  // 每种写法都量到能在剩余行数内完整显示才画，绝不绘制成省略号。
  ({int lines, double height})? fitSeat(String text, double remaining) {
    if (text.isEmpty) return null;
    final first = measureWrappedText(
      context,
      text,
      seatStyle,
      maxWidth: w,
      maxLines: 1,
    );
    if (first.height <= 0 || remaining < first.height) return null;
    final maxByHeight = (remaining / first.height).floor();
    for (var lines = 1; lines <= maxByHeight; lines++) {
      final measured = measureWrappedText(
        context,
        text,
        seatStyle,
        maxWidth: w,
        maxLines: lines,
      );
      if (measured.fits && measured.height <= remaining) {
        return (lines: lines, height: measured.height);
      }
    }
    return null;
  }

  var seatText = '';
  var seatLines = 0;
  var seatH = 0.0;
  if (seatValue.isNotEmpty) {
    final remaining = avail - used;
    final fullText = tts('course.seatWith', [seatValue]);
    final full = fitSeat(fullText, remaining);
    var chosenText = '';
    ({int lines, double height})? chosen;
    if (full != null && full.lines == 1) {
      chosenText = fullText;
      chosen = full;
    } else {
      final compactText = tts('course.seatShort', [seatValue]);
      final compact = fitSeat(compactText, remaining);
      if (compact != null) {
        chosenText = compactText;
        chosen = compact;
      } else {
        final bare = fitSeat(seatValue, remaining);
        if (bare != null) {
          chosenText = seatValue;
          chosen = bare;
        } else if (full != null) {
          chosenText = fullText;
          chosen = full;
        }
      }
    }
    if (chosen != null) {
      seatText = chosenText;
      seatLines = chosen.lines;
      seatH = chosen.height;
      used += seatH;
    }
  }
  final showSeat = seatLines > 0;

  final codeH = placeCode.isEmpty
      ? 0.0
      : measureTextHeight(
          context,
          placeCode,
          placeStyle,
          maxWidth: w,
          oneLine: true,
        );
  var showCode = false;
  if (placeCode.isNotEmpty && used + codeH <= avail) {
    showCode = true;
    used += codeH;
  }
  var prefixLines = 0;
  if (placePrefix.isNotEmpty) {
    final h2 = measureTextHeight(
      context,
      placePrefix,
      placeStyle,
      maxWidth: w,
      maxLines: 2,
    );
    final h1 = measureTextHeight(
      context,
      placePrefix,
      placeStyle,
      maxWidth: w,
      maxLines: 1,
    );
    if (used + h2 <= avail) {
      prefixLines = 2;
      used += h2;
    } else if (used + h1 <= avail) {
      prefixLines = 1;
      used += h1;
    }
  }
  final pushDown =
      !compact &&
      avail - used >= 6 &&
      (showCode || prefixLines > 0 || showSeat);

  return Column(
    mainAxisAlignment: compact
        ? MainAxisAlignment.center
        : MainAxisAlignment.start,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (showTime)
        Text(
          timeText,
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          style: timeStyle,
        ),
      Text(
        e.name,
        maxLines: nameLines,
        overflow: TextOverflow.ellipsis,
        style: nameStyle,
      ),
      if (pushDown) const Spacer(),
      if (prefixLines > 0)
        Text(
          placePrefix,
          maxLines: prefixLines,
          overflow: TextOverflow.ellipsis,
          style: placeStyle,
        ),
      if (showCode)
        Text(
          placeCode,
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          style: placeStyle,
        ),
      if (showSeat)
        Text(
          key: ValueKey('tt-event-seat-${e.id}'),
          seatText,
          maxLines: seatLines,
          softWrap: true,
          overflow: TextOverflow.clip,
          style: seatStyle,
        ),
    ],
  );
}

/// 同一列按 [lane] / [lanes] 算出块的左边缘与宽度；单栏保持原来的 2px 边距。
(double, double) _laneRect(double columnWidth, int lane, int lanes) {
  const gap = 2.0;
  final usable = math.max(columnWidth - 4, 1.0);
  final count = lanes < 1 ? 1 : lanes;
  if (count == 1) return (2.0, usable);
  final index = lane.clamp(0, count - 1);
  final width = math.max((usable - gap * (count - 1)) / count, 1.0);
  return (2.0 + index * (width + gap), width);
}

/// 重叠的日程改用不透明底色：半透明卡叠半透明卡会让下面的文字透上来。
Color _eventBg(bool isExam, bool solid) {
  final soft = isExam ? SemColors.dangerSoft : SemColors.accentSoft;
  if (!solid) return soft;
  final grid = Color.alphaBlend(SemColors.card, SemColors.bg);
  return Color.alphaBlend(soft, grid);
}
