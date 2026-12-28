import 'package:campus_core/campus_core.dart';

import 'timetable_excel.dart';

/// 学校安排中与个人课表某个真实教学班、某一周对应的一组待确认改排。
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

  /// 同一个真实教学班的多条上课记录；不使用其它教学班的记录。
  final List<TtCourse> variants;
  final String sheetName;
  final int sheetWeek;
  final int targetWeek;
  final List<TtExcelEntry> rows;
  final List<TtLesson> originals;
  final List<String> warnings;

  TtCourse get primary => variants.first;

  /// 本人教务课表里的官方课程代码／教学班标识，不是 Excel 表内序号。
  String get officialCode => primary.code.trim();
  String get officialClass => primary.clazz.trim();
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

/// 识别表内序号或官方代码：去空白、全角转半角；纯数字再去前导零。
String _normIdentifier(String raw) {
  final b = StringBuffer();
  for (final r in raw.runes) {
    if (r == 0x3000) continue;
    if (r >= 0xFF01 && r <= 0xFF5E) {
      b.writeCharCode(r - 0xFEE0);
    } else {
      b.writeCharCode(r);
    }
  }
  var s = b.toString().replaceAll(RegExp(r'\s+'), '');
  if (RegExp(r'^\d+$').hasMatch(s)) {
    s = s.replaceFirst(RegExp(r'^0+'), '');
    if (s.isEmpty) s = '0';
  }
  return s;
}

String _peopleKey(String raw) => (_people(raw)..sort()).join('\u0001');

String _legacyKey(TtCourse c) =>
    '${_normName(c.name)}|${_peopleKey(c.teachers)}';

/// 官方标识非空才算真实教学班；旧数据／手动课单独退回首变量匹配。
String? _officialKey(TtCourse c) {
  final code = _normIdentifier(c.code);
  final clazz = _normIdentifier(c.clazz);
  if (code.isEmpty && clazz.isEmpty) return null;
  return 'official|${_normName(c.name)}|$code|$clazz';
}

class _ClassVariants {
  _ClassVariants(this.key, this.variants, {required this.isLegacy});
  final String key;
  final List<TtCourse> variants;
  final bool isLegacy;

  TtCourse get first => variants.first;

  bool matchesSerial(String serial) => variants.any(
    (c) =>
        _normIdentifier(c.code) == serial || _normIdentifier(c.clazz) == serial,
  );

  Set<String> get _teachers => {
    for (final c in variants) ..._people(c.teachers),
  };

  /// 课名须一致；教师可为官方名单的子集，但不能为空或张冠李戴。
  bool fits(TtExcelEntry e) {
    final name = _normName(e.courseName);
    if (name.isNotEmpty && _normName(first.name) != name) return false;
    final people = _people(e.teachersRaw);
    if (people.isEmpty) return false;
    final official = _teachers;
    return people.every(official.contains);
  }
}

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

/// 先按表内序号核对本人课表的真实教学班，再校验课名／教师；不跨班折叠。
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
  final classes = <String, _ClassVariants>{};
  for (final c in <TtCourse>[
    ...TimetableStore.deriveImported(tt),
    ...tt.courses,
  ]) {
    if (c.name.trim().isEmpty) continue;
    final official = _officialKey(c);
    final key = official ?? 'legacy|${_legacyKey(c)}';
    final existing = classes[key];
    if (existing == null) {
      classes[key] = _ClassVariants(key, [c], isLegacy: official == null);
    } else {
      existing.variants.add(c);
    }
  }
  final groups = <TtExcelPlanGroup>[];
  for (final sheet in wb.sheets) {
    final byClass = <String, List<TtExcelEntry>>{};
    for (final e in sheet.entries) {
      final serial = _normIdentifier(e.code);
      _ClassVariants? chosen;
      if (serial.isNotEmpty) {
        final bySerial = classes.values.where((c) => c.matchesSerial(serial));
        if (bySerial.isNotEmpty) {
          final fitted = bySerial.where((c) => c.fits(e)).toList();
          if (fitted.length == 1) {
            chosen = fitted.single;
          } else if (fitted.length > 1) {
            ambiguous.add('${sheet.name} ${e.cell}：序号 $serial 对应多个教学班，未自动采用');
            continue;
          } else {
            ambiguous.add(
              '${sheet.name} ${e.cell}：序号 $serial 与表内课程／教师不一致，未自动采用',
            );
            continue;
          }
        } else {
          // 带官方标识的课不能因教师相同就当成另一个序号的班。
          final conflicts = classes.values.where(
            (c) => !c.isLegacy && c.fits(e),
          );
          if (conflicts.isNotEmpty) {
            ignored.add(
              '${sheet.name} ${e.cell}：表内序号 ${e.code.trim()} 与本人课表的班级标识不一致',
            );
            continue;
          }
          final legacy = classes.values
              .where((c) => c.isLegacy && c.fits(e))
              .toList();
          if (legacy.length == 1) {
            chosen = legacy.single;
          } else if (legacy.length > 1) {
            ambiguous.add(
              '${sheet.name} ${e.cell}：${e.teachersRaw} 对应多个旧式课程记录，未自动采用',
            );
            continue;
          }
        }
      } else {
        final matched = classes.values.where((c) => c.fits(e)).toList();
        if (matched.length == 1) {
          chosen = matched.single;
        } else if (matched.length > 1) {
          ambiguous.add(
            '${sheet.name} ${e.cell}：${e.teachersRaw} 对应多个真实教学班，未自动采用',
          );
          continue;
        }
      }
      if (chosen == null) {
        ignored.add('${sheet.name} ${e.cell}：本人课表中没有对应教学班');
        continue;
      }
      byClass.putIfAbsent(chosen.key, () => []).add(e);
    }
    for (final en in byClass.entries) {
      final rows = en.value
        ..sort(
          (a, b) => a.weekday != b.weekday
              ? a.weekday.compareTo(b.weekday)
              : a.periodStart.compareTo(b.periodStart),
        );
      final realClass = classes[en.key]!;
      final variants = realClass.variants;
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
          key: '${realClass.key}|${sheet.name}|${sheet.week}',
          courseName: realClass.first.name,
          courseTeachers: realClass.first.teachers,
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
    var cmp = a.targetWeek.compareTo(b.targetWeek);
    if (cmp == 0) cmp = a.courseName.compareTo(b.courseName);
    if (cmp == 0) cmp = a.courseTeachers.compareTo(b.courseTeachers);
    return cmp == 0 ? a.key.compareTo(b.key) : cmp;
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
