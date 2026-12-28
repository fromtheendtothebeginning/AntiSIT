import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'timetable_text.dart';

import 'timetable_geometry.dart';

/// 课程详情弹层：时间 / 地点 / 教师 / 代码 / 教学班，带编辑与删除入口。
void showCourseDetailSheet(
  BuildContext context, {
  required TtCourse course,
  required bool imported,
  required VoidCallback onEdit,
  required VoidCallback onDelete,
}) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    course.name,
                    style: Theme.of(ctx).textTheme.titleLarge,
                  ),
                ),
                if (imported)
                  Capsule(tts('course.imported'), color: SemColors.info),
              ],
            ),
            const SizedBox(height: 12),
            _detailRow(
              tts('course.time'),
              tts('course.whenLine', [
                tts('week.dayNames')[course.day],
                course.slotStart + 1,
                course.slotEnd + 1,
                weekTypeLabel(course.weekType),
                course.weekStart,
                course.weekEnd,
              ]),
            ),
            _detailRow(
              tts('course.place'),
              course.place.isEmpty ? '-' : course.place,
            ),
            _detailRow(
              tts('course.teachers'),
              course.teachers.isEmpty ? '-' : course.teachers,
            ),
            if (course.code.isNotEmpty)
              _detailRow(tts('course.code'), course.code),
            if (course.clazz.isNotEmpty)
              _detailRow(tts('course.class'), course.clazz),
            const SizedBox(height: 8),
            Row(
              children: [
                TextButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    onEdit();
                  },
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: Text(
                    imported ? tts('course.editImported') : tts('course.edit'),
                  ),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    onDelete();
                  },
                  icon: Icon(
                    Icons.delete_outline,
                    size: 18,
                    color: SemColors.danger,
                  ),
                  label: Text(
                    tts('course.delete'),
                    style: TextStyle(color: SemColors.danger),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

bool _hasCourseWeek(TtCourse base, int from, int to) {
  for (var w = from; w <= to; w++) {
    if (TimetableStore.coversWeek(base, w)) return true;
  }
  return false;
}

TtCourse _courseRange(TtCourse base, int from, int to) => TtCourse(
  id: TimetableStore.genId(),
  name: base.name,
  place: base.place,
  teachers: base.teachers,
  day: base.day,
  slotStart: base.slotStart,
  slotEnd: base.slotEnd,
  weekType: base.weekType,
  weekStart: from,
  weekEnd: to,
  code: base.code,
  clazz: base.clazz,
);

String _changeCourseName(TtCourseChange ch) =>
    ch.name.trim().isEmpty ? (ch.source?.name ?? '').trim() : ch.name.trim();

/// 把一次删除应用到内存中的课表；界面确认后由 [deleteCourse] 落盘。
///
/// 周/日视图点中的是投影后的 [TtLesson]：手动课的周次已被压成单周，
/// 新增/替换的调课则根本不在 tt.courses 里，不能直接拿它去拆周或删课。
void deleteCourseOccurrence(
  SemesterTt tt, {
  required TtCourse course,
  required int week,
  required bool imported,
  required bool all,
}) {
  if (imported) {
    TimetableStore.removeImportedOccurrence(tt, course, all: all, week: week);
    return;
  }
  if (course is TtLesson && course.adjusted) {
    if (all) {
      final name = course.name.trim();
      final ids = tt.courseChanges
          .where((ch) => ch.hasTarget && _changeCourseName(ch) == name)
          .map((ch) => ch.id)
          .toSet();
      tt.courseChanges.removeWhere((ch) => ids.contains(ch.id));
    } else {
      final index = tt.courseChanges.indexWhere(
        (ch) => ch.id == course.adjustmentId,
      );
      if (index < 0) return;
      final ch = tt.courseChanges[index];
      if (ch.kind == 'replace' && ch.hasTarget) {
        // 删除这次新安排本身，不把被它替换掉的原课重新放出来。
        ch.kind = 'cancel';
        ch.targetDate = '';
        ch.startMin = 0;
        ch.endMin = 0;
        ch.excelCode = '';
      } else if (ch.kind == 'add') {
        tt.courseChanges.removeAt(index);
      }
    }
    final groups = tt.courseChanges.map((ch) => ch.groupId).toSet();
    tt.courseChangeGroups.removeWhere((g) => !groups.contains(g.id));
    return;
  }
  if (all) {
    tt.courses.removeWhere((x) => x.name == course.name);
    return;
  }
  // 找到未被投影压成单周的原始手动课程，再按它自己的周次/单双周拆分。
  final index = tt.courses.indexWhere((x) => x.id == course.id);
  if (index < 0) return;
  final base = tt.courses[index];
  if (!TimetableStore.coversWeek(base, week)) return;
  final parts = <TtCourse>[];
  if (base.weekStart < week && _hasCourseWeek(base, base.weekStart, week - 1)) {
    parts.add(_courseRange(base, base.weekStart, week - 1));
  }
  if (week < base.weekEnd && _hasCourseWeek(base, week + 1, base.weekEnd)) {
    parts.add(_courseRange(base, week + 1, base.weekEnd));
  }
  tt.courses.removeAt(index);
  tt.courses.addAll(parts);
}

/// 删除课程：选择「仅本周一次」还是「全部」；手动课程按周次拆分保留其余周。
Future<void> deleteCourse(
  BuildContext context, {
  required SemesterTt tt,
  required TtCourse course,
  required int week,
  required bool imported,
}) async {
  final adjusted = course is TtLesson && course.adjusted;
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              tts('course.deleteMode'),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          ListTile(
            title: Text(tts('week.only', [week])),
            subtitle: imported || adjusted
                ? null
                : Text(
                    tts('course.splitHint'),
                    style: const TextStyle(fontSize: 12),
                  ),
            onTap: () => Navigator.pop(ctx, 'week'),
          ),
          if (!adjusted)
            ListTile(
              title: Text(
                imported ? tts('course.thisWeek') : tts('course.allSessions'),
              ),
              onTap: () => Navigator.pop(ctx, 'all'),
            ),
        ],
      ),
    ),
  );
  if (choice == null) return;
  deleteCourseOccurrence(
    tt,
    course: course,
    week: week,
    imported: imported,
    all: choice == 'all',
  );
  await TimetableStore.instance.save();
}

/// 日程详情弹层：时间 / 地点 / 座位 / 备注，带编辑与删除入口。
void showEventDetailSheet(
  BuildContext context, {
  required TtEvent event,
  required VoidCallback onEdit,
  required VoidCallback onDelete,
}) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    event.name,
                    style: Theme.of(ctx).textTheme.titleLarge,
                  ),
                ),
                if (event.kind == 'exam')
                  Capsule(tts('course.exam'), color: SemColors.danger),
                if (event.isRepeating)
                  Capsule(event.repeatLabel, color: SemColors.info),
              ],
            ),
            const SizedBox(height: 12),
            _detailRow(tts('course.time'), eventTimeText(event)),
            if (event.isRepeating)
              _detailRow(tts('event.repeat'), eventRepeatText(event)),
            if (event.place.isNotEmpty)
              _detailRow(tts('course.place'), event.place),
            if (event.seat.isNotEmpty)
              _detailRow(tts('course.seat'), event.seat),
            if (event.note.isNotEmpty)
              _detailRow(tts('event.note'), event.note),
            const SizedBox(height: 8),
            Row(
              children: [
                TextButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    onEdit();
                  },
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: Text(tts('course.edit')),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    onDelete();
                  },
                  icon: Icon(
                    Icons.delete_outline,
                    size: 18,
                    color: SemColors.danger,
                  ),
                  label: Text(
                    tts('course.delete'),
                    style: TextStyle(color: SemColors.danger),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

/// 日程详情里的「时间」一行：单次写日期；重复写多久一次（自定义重复列出每段）。
String eventTimeText(TtEvent e) {
  if (!e.isRepeating) {
    final span = e.start.isEmpty
        ? ''
        : '${e.start}${e.end.isEmpty ? '' : '~${e.end}'}';
    return [e.date, if (span.isNotEmpty) span].join(' ');
  }
  if (e.isCustomRepeat) return tts('event.seeRepeat');
  final wd = tts('week.dayName', [tts('week.dayNames')[e.day.clamp(0, 6)]]);
  final span = e.start.isEmpty
      ? ''
      : '${e.start}${e.end.isEmpty ? '' : '~${e.end}'}';
  final when = e.repeat == TtEvent.repeatMonthly
      ? tts('event.monthly', [_eventMonthDay(e)])
      : '${e.repeatLabel} $wd';
  return [when, if (span.isNotEmpty) span].join(' ');
}

/// 日程详情里的「循环」一行：重复类型 + 起止日期（空串换成不限 / 学期末）。
///
/// 自定义重复把每一段逐行写出来（每段的星期 / 单双周 / 时段 / 范围都可能不同）。
String eventRepeatText(TtEvent e) {
  if (e.isCustomRepeat) {
    return e.segments.map((s) => '${s.label}（${s.rangeLabel}）').join('\n');
  }
  final label = e.repeatLabel;
  final from = e.repeatStart;
  final to = e.repeatEnd;
  if (from.isEmpty && to.isEmpty) return tts('event.noRange', [label]);
  return tts('event.range', [
    label,
    from.isEmpty ? tts('form.any') : from,
    to.isEmpty ? tts('segment.endDateHint') : to,
  ]);
}

/// 每月重复的「几号」：取 repeatStart 的日；没有起点时按每月 1 号（默认）。
String _eventMonthDay(TtEvent e) {
  final d = DateTime.tryParse(e.repeatStart);
  return '${d?.day ?? 1}';
}

/// 详情弹层里的一行「标签 : 值」。
Widget _detailRow(String k, String v) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 4),
  child: Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(
        width: 72,
        child: Text(k, style: TextStyle(color: SemColors.textSecondary)),
      ),
      Expanded(child: Text(v)),
    ],
  ),
);
