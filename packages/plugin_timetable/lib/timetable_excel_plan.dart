import 'package:campus_core/campus_core.dart';

import 'timetable_excel.dart';

/// 学校安排中与个人课表某门课、某一周对应的一组待确认改排。
class TtExcelPlanGroup {
  TtExcelPlanGroup({
    required this.key,
    required this.courseName,
    required this.courseTeachers,
    required this.variants,
    required this.sheetName,
    required this.sheetWeek,
    required this.targetWeek,
    required this.rows,
    required this.originals,
    required this.warnings,
  });

  final String key;
  final String courseName;
  final String courseTeachers;
  final List<TtCourse> variants;
  final String sheetName;
  final int sheetWeek;
  final int targetWeek;
  final List<TtExcelEntry> rows;
  final List<TtLesson> originals;
  final List<String> warnings;

  TtCourse get primary => variants.first;
}

class TtExcelPlan {
  TtExcelPlan({
    required this.groups,
    required this.ignored,
    required this.ambiguous,
  });
  final List<TtExcelPlanGroup> groups;
  final List<String> ignored;
  final List<String> ambiguous;
}

List<String> _people(String raw) => raw
    .split(RegExp(r'[、,，;；\s]+'))
    .map((s) => s.trim())
    .where((s) => s.isNotEmpty)
    .toSet()
    .toList();

String _normName(String s) => s
    .replaceAll(RegExp(r'\s+'), '')
    .replaceAll('（', '(')
    .replaceAll('）', ')')
    .trim();

String _logicalKey(TtCourse c) =>
    '${_normName(c.name)}|${_people(c.teachers).join(',')}';

List<TtLesson> _bareLessons(SemesterTt tt) {
  final empty = SemesterTt(
    name: tt.name,
    startDate: tt.startDate,
    weekCount: tt.weekCount,
    courses: tt.courses,
    events: const [],
    adjustments: tt.adjustments,
    jwxtWeeks: tt.jwxtWeeks,
  );
  return ttProjectLessons(empty);
}

/// 只把教师或课名能完整、唯一对上的行变成候选；其余留在 ignored/ambiguous。
TtExcelPlan buildTtExcelPlan(SemesterTt tt, TtExcelWorkbook wb) {
  final ignored = <String>[];
  final ambiguous = <String>[];
  if (tt.startDate.isEmpty) {
    return TtExcelPlan(
      groups: const [],
      ignored: ignored,
      ambiguous: ambiguous,
    );
  }
  final bare = _bareLessons(tt);
  final logical = <String, List<TtCourse>>{};
  for (final c in <TtCourse>[
    ...TimetableStore.deriveImported(tt),
    ...tt.courses,
  ]) {
    if (c.name.trim().isEmpty) continue;
    logical.putIfAbsent(_logicalKey(c), () => []).add(c);
  }
  final groups = <TtExcelPlanGroup>[];
  for (final sheet in wb.sheets) {
    final byCourse = <String, List<TtExcelEntry>>{};
    final variantByKey = <String, List<TtCourse>>{};
    for (final e in sheet.entries) {
      final people = e.teachers;
      final name = _normName(e.courseName);
      var candidates = logical.entries.where((it) {
        final c = it.value.first;
        final ct = _people(c.teachers);
        if (people.isEmpty || !people.any(ct.contains)) return false;
        if (name.isNotEmpty && _normName(c.name) != name) return false;
        return true;
      }).toList();
      if (candidates.isEmpty) {
        ignored.add('${sheet.name} ${e.cell}：未找到教师／课程相同的已有课程');
        continue;
      }
      if (candidates.length > 1) {
        ambiguous.add('${sheet.name} ${e.cell}：${e.teachersRaw} 对应多门课程，未自动采用');
        continue;
      }
      final it = candidates.single;
      byCourse.putIfAbsent(it.key, () => []).add(e);
      variantByKey[it.key] = it.value;
    }
    for (final en in byCourse.entries) {
      final rows = en.value..sort((a, b) => a.weekday.compareTo(b.weekday));
      final variants = variantByKey[en.key]!;
      final warnings = <String>[];
      if (sheet.week > tt.weekCount) {
        ignored.add('${sheet.name}：超出当前学期周数 ${tt.weekCount}');
        continue;
      }
      final target = sheet.week;
      final ids = variants.map((c) => c.id).toSet();
      final originals =
          bare.where((l) => l.week == target && ids.contains(l.id)).toList()
            ..sort(
              (a, b) => a.day.compareTo(b.day) != 0
                  ? a.day.compareTo(b.day)
                  : a.startMin.compareTo(b.startMin),
            );
      for (final e in rows) {
        final date = TimetableStore.dateOfWeekDay(
          tt.startDate,
          target,
          e.weekday,
        );
        final iso = TimetableStore.iso(date);
        if (ttEffectiveDay(tt, target, e.weekday) == null) {
          warnings.add('$iso 按调休安排放假，这一节不会生效');
        }
        final s = e.startMin(
          TimetableStore.slotStarts,
          TimetableStore.slotEnds,
        );
        final end = e.endMin(
          TimetableStore.slotStarts,
          TimetableStore.slotEnds,
        );
        if (s < 0 || end <= s || end > 23 * 60 + 59) {
          warnings.add('${e.cell} 时间无效');
        }
      }
      groups.add(
        TtExcelPlanGroup(
          key: '${variants.first.name}|${sheet.week}',
          courseName: variants.first.name,
          courseTeachers: variants.first.teachers,
          variants: variants,
          sheetName: sheet.name,
          sheetWeek: sheet.week,
          targetWeek: target,
          rows: rows,
          originals: originals,
          warnings: warnings,
        ),
      );
    }
  }
  groups.sort((a, b) {
    final byWeek = a.targetWeek.compareTo(b.targetWeek);
    return byWeek != 0 ? byWeek : a.courseName.compareTo(b.courseName);
  });
  return TtExcelPlan(groups: groups, ignored: ignored, ambiguous: ambiguous);
}

class TtExcelChangeSet {
  TtExcelChangeSet({required this.group, required this.changes});
  final TtCourseChangeGroup group;
  final List<TtCourseChange> changes;
}

int _stamp = 0;
String ttNewChangeId(String prefix) {
  _stamp++;
  return '$prefix-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-$_stamp';
}

String ttExcelFingerprint(List<int> bytes) {
  var h = 2166136261;
  for (final b in bytes) {
    h ^= b;
    h = (h * 16777619) & 0xffffffff;
  }
  return '${bytes.length}-${h.toRadixString(16)}';
}

/// 用确认后的勾选生成一批变更。旧课只停勾选的；新课只加勾选的并保留原课时字段。
TtExcelChangeSet buildTtExcelChanges({
  required SemesterTt tt,
  required String fileName,
  required String fingerprint,
  required TtExcelPlan plan,
  required Set<String> selectedOldKeys,
  required Set<String> selectedRowIds,
}) {
  final groupId = ttNewChangeId('excel');
  final changes = <TtCourseChange>[];
  for (final g in plan.groups) {
    final olds = g.originals
        .where((o) => selectedOldKeys.contains(o.lessonKey))
        .toList();
    final rows = g.rows
        .where((e) => selectedRowIds.contains('${g.key}|${e.cell}'))
        .toList();
    final count = [olds.length, rows.length].reduce((a, b) => a > b ? a : b);
    for (var i = 0; i < count; i++) {
      final old = i < olds.length ? olds[i] : null;
      final row = i < rows.length ? rows[i] : null;
      String targetDate = '';
      int start = 0, end = 0;
      if (row != null) {
        targetDate = TimetableStore.iso(
          TimetableStore.dateOfWeekDay(tt.startDate, g.targetWeek, row.weekday),
        );
        start = row.startMin(
          TimetableStore.slotStarts,
          TimetableStore.slotEnds,
        );
        end = row.endMin(TimetableStore.slotStarts, TimetableStore.slotEnds);
      }
      changes.add(
        TtCourseChange(
          id: ttNewChangeId('chg'),
          groupId: groupId,
          kind: row == null ? 'cancel' : (old == null ? 'add' : 'replace'),
          sourceDate: old?.dateISO ?? '',
          source: old == null ? null : TtCourseRef.of(old),
          targetDate: targetDate,
          startMin: start,
          endMin: end,
          name: g.primary.name,
          teachers: g.primary.teachers,
          place: row?.place ?? g.primary.place,
          code: g.primary.code,
          clazz: g.primary.clazz,
          excelCode: row?.code ?? '',
        ),
      );
    }
  }
  return TtExcelChangeSet(
    group: TtCourseChangeGroup(
      id: groupId,
      name: fileName,
      source: 'excel',
      fingerprint: fingerprint,
      createdAt: DateTime.now().millisecondsSinceEpoch,
    ),
    changes: changes,
  );
}
