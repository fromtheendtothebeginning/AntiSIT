import 'timetable_preview.dart';
import 'direct/jwxt.dart';

/// 选课数据的周次上限，与主课程表一致。
const int kCoursePlanMaxWeeks = 40;

/// 默认预览周数（上游没给周次时按这个范围保守推算）。
const int kCoursePlanDefaultWeeks = 20;

const List<String> kCourseWeekdayNames = [
  '周一',
  '周二',
  '周三',
  '周四',
  '周五',
  '周六',
  '周日',
];

/// 一条上课时间：星期 + 节次区间 + 覆盖周次。
class CourseMeeting {
  const CourseMeeting({
    required this.day,
    required this.startSlot,
    required this.endSlot,
    required this.weeks,
    this.weeksInferred = false,
  });

  final int day; // 0=周一
  final int startSlot; // 0 起，含
  final int endSlot; // 0 起，含
  final Set<int> weeks; // 1 起

  /// 上游没给周次，按默认周数推算（冲突判断按全周保守处理）。
  final bool weeksInferred;

  bool conflictsWith(CourseMeeting other) {
    if (day != other.day) return false;
    if (endSlot < other.startSlot || other.endSlot < startSlot) return false;
    return weeks.intersection(other.weeks).isNotEmpty;
  }
}

/// 把教务的时间文本解析成结构化上课时间。
///
/// 兼容「周一 1-2节」「周一第1,2节{第1-16周}」「周三3-4节(双周)」以及
/// 同一字段里的多个时段；没有周次时按 [defaultWeeks] 全周推算并标记。
List<CourseMeeting> parseCourseMeetings(
  String raw, {
  int defaultWeeks = kCoursePlanDefaultWeeks,
}) {
  final text = raw.replaceAll(RegExp(r'[\r\n;；]+'), ' ').trim();
  if (text.isEmpty) return const [];
  final def = defaultWeeks.clamp(1, kCoursePlanMaxWeeks);
  final fallback = {for (var w = 1; w <= def; w++) w};
  final dayRe = RegExp(r'(?:周|星期)\s*([一二三四五六日天])');
  final starts = dayRe.allMatches(text).toList();
  if (starts.isEmpty) return const [];
  final out = <CourseMeeting>[];
  for (var i = 0; i < starts.length; i++) {
    final from = i == 0 ? 0 : starts[i].start;
    final to = i + 1 < starts.length ? starts[i + 1].start : text.length;
    final chunk = text.substring(from, to);
    final dayMatch = starts[i];
    final day = _weekdayIndex(dayMatch.group(1)!);
    final period = RegExp(
      r'第?\s*(\d{1,2})\s*(?:[-~至到,，、]\s*(\d{1,2}))?\s*节',
    ).firstMatch(chunk);
    if (period == null) continue;
    final a = int.tryParse(period.group(1)!) ?? 0;
    final b = int.tryParse(period.group(2) ?? '') ?? a;
    final start = (a < b ? a : b) - 1;
    final end = (a > b ? a : b) - 1;
    if (start < 0 || end >= 11) continue;
    final weeks = <int>{};
    var hasOwnParity = false;
    final weekRe = RegExp(
      r'(\d{1,2}(?:\s*[-~至到]\s*\d{1,2})?(?:\s*[,，、]\s*\d{1,2}(?:\s*[-~至到]\s*\d{1,2})?)*)\s*周'
      r'(?:\s*(?:[（(]\s*([单双])\s*[)）]|([单双])周))?',
    );
    for (final m in weekRe.allMatches(chunk)) {
      final tokenWeeks = <int>{};
      for (final part in m.group(1)!.split(RegExp(r'[,，、]'))) {
        final r = RegExp(
          r'^\s*(\d{1,2})\s*(?:[-~至到]\s*(\d{1,2}))?\s*$',
        ).firstMatch(part);
        if (r == null) continue;
        final x = int.parse(r.group(1)!);
        final y = int.tryParse(r.group(2) ?? '') ?? x;
        final lo = x < y ? x : y;
        final hi = x > y ? x : y;
        for (var w = lo; w <= hi && w <= kCoursePlanMaxWeeks; w++) {
          if (w >= 1) {
            tokenWeeks.add(w);
          }
        }
      }
      final marker = (m.group(2) ?? m.group(3) ?? '').trim();
      if (marker == '单') {
        hasOwnParity = true;
        tokenWeeks.removeWhere((w) => w.isEven);
      } else if (marker == '双') {
        hasOwnParity = true;
        tokenWeeks.removeWhere((w) => w.isOdd);
      }
      weeks.addAll(tokenWeeks);
    }
    var inferred = false;
    if (weeks.isEmpty) {
      weeks.addAll(fallback);
      inferred = true;
    }
    if (!hasOwnParity) {
      final onlyOdd =
          chunk.contains('单周') || RegExp(r'[（(]\s*单\s*[)）]').hasMatch(chunk);
      final onlyEven =
          chunk.contains('双周') || RegExp(r'[（(]\s*双\s*[)）]').hasMatch(chunk);
      if (onlyOdd && !onlyEven) weeks.removeWhere((w) => w.isEven);
      if (onlyEven && !onlyOdd) weeks.removeWhere((w) => w.isOdd);
    }
    if (weeks.isEmpty) {
      weeks.addAll(fallback);
      inferred = true;
    }
    out.add(
      CourseMeeting(
        day: day,
        startSlot: start,
        endSlot: end,
        weeks: Set.unmodifiable(weeks),
        weeksInferred: inferred,
      ),
    );
  }
  out.sort((a, b) {
    final d = a.day.compareTo(b.day);
    return d != 0 ? d : a.startSlot.compareTo(b.startSlot);
  });
  return out;
}

int _weekdayIndex(String s) => switch (s) {
  '一' => 0,
  '二' => 1,
  '三' => 2,
  '四' => 3,
  '五' => 4,
  '六' => 5,
  _ => 6,
};

/// 周次的短描述：连续周合并成区间，如 `1-8,10-16周`。
String describeCourseWeeks(Set<int> weeks) {
  if (weeks.isEmpty) return '';
  final list = weeks.toList()..sort();
  final parts = <String>[];
  var start = list.first;
  var prev = list.first;
  for (var i = 1; i < list.length; i++) {
    final w = list[i];
    if (w == prev + 1) {
      prev = w;
      continue;
    }
    parts.add(start == prev ? '$start' : '$start-$prev');
    start = w;
    prev = w;
  }
  parts.add(start == prev ? '$start' : '$start-$prev');
  return '${parts.join(',')}周';
}

/// 时段的短描述：`周三 3-4节（1-16周）`。
String describeCourseMeeting(CourseMeeting m) {
  final slot = m.startSlot == m.endSlot
      ? '${m.startSlot + 1}'
      : '${m.startSlot + 1}-${m.endSlot + 1}';
  return '${kCourseWeekdayNames[m.day.clamp(0, 6)]} $slot节'
      '${m.weeks.isEmpty ? '' : '（${describeCourseWeeks(m.weeks)}）'}';
}

/// 选课条目来源。
enum CoursePlanKind { selected, target, attached }

/// 计划里的一门课/一个教学班。
class CoursePlanEntry {
  const CoursePlanEntry({
    required this.key,
    required this.scopeId,
    required this.offerId,
    required this.sectionId,
    required this.name,
    this.sectionName = '',
    this.teacher = '',
    this.location = '',
    this.credit = '',
    this.code = '',
    this.rawTime = '',
    this.meetings = const [],
    this.kind = CoursePlanKind.selected,
    this.parentKey,
  });

  final String key;
  final String scopeId;
  final String offerId;
  final String sectionId;
  final String name;
  final String sectionName;
  final String teacher;
  final String location;
  final String credit;

  /// 可读课程代码（教务 kch），不用于提交或匹配；没有可读值为空。
  final String code;
  final String rawTime;
  final List<CourseMeeting> meetings;
  final CoursePlanKind kind;
  final String? parentKey; // 附带课程的主条目 key

  bool get hasSchedule => meetings.isNotEmpty;
  bool get weeksInferred => meetings.any((m) => m.weeksInferred);

  CoursePlanEntry copyWith({
    CoursePlanKind? kind,
    String? key,
    String? parentKey,
    String? code,
  }) => CoursePlanEntry(
    key: key ?? this.key,
    scopeId: scopeId,
    offerId: offerId,
    sectionId: sectionId,
    name: name,
    sectionName: sectionName,
    teacher: teacher,
    location: location,
    credit: credit,
    code: code ?? this.code,
    rawTime: rawTime,
    meetings: meetings,
    kind: kind ?? this.kind,
    parentKey: parentKey ?? this.parentKey,
  );
}

/// 两条课程条目的时间冲突。
class CourseConflict {
  const CourseConflict({required this.a, required this.b, required this.times});

  final CoursePlanEntry a;
  final CoursePlanEntry b;
  final List<CourseMeeting> times; // a 的冲突时段

  bool get involvesTarget =>
      a.kind != CoursePlanKind.selected || b.kind != CoursePlanKind.selected;
}

/// 计算全部条目里的时间冲突（同一门课/同一附带组内部不算）。
List<CourseConflict> findCourseConflicts(List<CoursePlanEntry> entries) {
  final out = <CourseConflict>[];
  for (var i = 0; i < entries.length; i++) {
    final a = entries[i];
    for (var j = i + 1; j < entries.length; j++) {
      final b = entries[j];
      if (a.sectionId.isNotEmpty && a.sectionId == b.sectionId) continue;
      if (a.parentKey != null && a.parentKey == b.key) continue;
      if (b.parentKey != null && b.parentKey == a.key) continue;
      final overlap = <CourseMeeting>[];
      for (final ma in a.meetings) {
        if (b.meetings.any(ma.conflictsWith)) overlap.add(ma);
      }
      if (overlap.isNotEmpty) {
        out.add(CourseConflict(a: a, b: b, times: overlap));
      }
    }
  }
  return out;
}

/// 计划校验结果。
class CoursePlanValidation {
  const CoursePlanValidation({
    required this.ok,
    this.errors = const [],
    this.warnings = const [],
    this.conflicts = const [],
  });

  final bool ok;
  final List<String> errors;
  final List<String> warnings;
  final List<CourseConflict> conflicts;
}

/// 两条计划条目是否指向同一个教学班。
bool sameCoursePlanSection(CoursePlanEntry a, CoursePlanEntry b) =>
    a.sectionId.isNotEmpty && a.sectionId == b.sectionId;

String _normalizeCoursePlanName(String name) =>
    name.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

/// 两条计划条目是否指向同一门课程。
///
/// 有课程 id 时只认 id；任意一方缺少 id 才回退到规范化课程名。教学班相同
/// 也算同一门课程，这样已选课程的其他教学班也能被同一套规则挡住。
bool sameCoursePlanCourse(CoursePlanEntry a, CoursePlanEntry b) {
  if (sameCoursePlanSection(a, b)) return true;
  if (a.offerId.isNotEmpty && b.offerId.isNotEmpty) {
    return a.offerId == b.offerId;
  }
  final an = _normalizeCoursePlanName(a.name);
  return an.isNotEmpty && an == _normalizeCoursePlanName(b.name);
}

/// 在已选条目里查找与目标相同的课程/教学班。
CoursePlanEntry? matchSelectedCourse(
  List<CoursePlanEntry> entries,
  CoursePlanEntry target,
) {
  for (final entry in entries) {
    if (entry.kind == CoursePlanKind.selected &&
        sameCoursePlanCourse(entry, target)) {
      return entry;
    }
  }
  return null;
}

/// 校验「已选 + 目标」组成的计划：目标重复/冲突、时间未知只给警告。
CoursePlanValidation validateCoursePlan(List<CoursePlanEntry> entries) {
  final conflicts = findCourseConflicts(entries);
  final errors = <String>[];
  final warnings = <String>[];
  final targets = entries
      .where((e) => e.kind != CoursePlanKind.selected)
      .toList();
  final seenSections = <String>{};
  final seenOffers = <String>{};
  for (final t in targets) {
    final sectionKey = t.sectionId.isEmpty ? t.key : t.sectionId;
    if (!seenSections.add(sectionKey)) errors.add('${t.name} 重复添加了同一个教学班');
    final offerKey = t.offerId.isNotEmpty
        ? 'id:${t.offerId}'
        : 'name:${_normalizeCoursePlanName(t.name)}';
    if (!seenOffers.add(offerKey)) {
      errors.add('${t.name} 同时选了多个教学班');
    }
    if (!t.hasSchedule) warnings.add('${t.name} 的时间信息不完整，无法预检冲突');
    if (t.kind == CoursePlanKind.target) {
      final selected = matchSelectedCourse(entries, t);
      if (selected != null) {
        errors.add(
          sameCoursePlanSection(selected, t)
              ? '${t.name} 已经选上'
              : '${t.name} 已经选了同一门课程的其他教学班',
        );
      }
    }
  }
  for (final c in conflicts) {
    if (!c.involvesTarget) continue;
    errors.add(
      '${c.a.name} 与 ${c.b.name} 时间冲突（${c.times.map(describeCourseMeeting).join('、')}）',
    );
  }
  return CoursePlanValidation(
    ok: errors.isEmpty,
    errors: List.unmodifiable(errors),
    warnings: List.unmodifiable(warnings),
    conflicts: conflicts,
  );
}

/// 把整门课拼接的地点按现有分隔符对齐到各时段；数量不一致时保守沿用整段。
List<String> previewMeetingPlaces(String location, int meetingCount) {
  if (meetingCount <= 0) return const [];
  final full = location.trim();
  if (full.isEmpty) return List.filled(meetingCount, '');
  final parts = [
    for (final p in full.split(RegExp(r'[；;\r\n]+')))
      if (p.trim().isNotEmpty) p.trim(),
  ];
  if (parts.length == meetingCount) return parts;
  return List.filled(meetingCount, full);
}

/// 已选 + 待抢/附带 → 预览课表数据（不含日期和调休）。
TimetablePreviewData buildTimetablePreview(
  List<CoursePlanEntry> entries, {
  String title = '抢课预览',
  int defaultWeeks = kCoursePlanDefaultWeeks,
}) {
  final courses = <TimetablePreviewCourse>[];
  var maxWeek = 0;
  var inferred = false;
  var n = 0;
  for (final e in entries) {
    final code = readableCourseCode([e.code, e.offerId]);
    final places = previewMeetingPlaces(e.location, e.meetings.length);
    for (var i = 0; i < e.meetings.length; i++) {
      final m = e.meetings[i];
      if (m.weeks.isNotEmpty) {
        final top = m.weeks.reduce((a, b) => a > b ? a : b);
        if (top > maxWeek) maxWeek = top;
      }
      inferred = inferred || m.weeksInferred;
      courses.add(
        TimetablePreviewCourse(
          id: 'pv-${n++}',
          name: e.name,
          sectionName: e.sectionName,
          place: places[i],
          teachers: e.teacher,
          code: code,
          kind: e.kind.name,
          courseKey: e.key,
          day: m.day,
          startSlot: m.startSlot,
          endSlot: m.endSlot,
          weeks: m.weeks,
          weeksInferred: m.weeksInferred,
        ),
      );
    }
  }
  if (inferred) {
    final d = defaultWeeks.clamp(1, kCoursePlanMaxWeeks);
    if (maxWeek < d) maxWeek = d;
  }
  if (maxWeek <= 0) maxWeek = 1;
  return TimetablePreviewData(
    title: title,
    weekCount: maxWeek.clamp(1, kCoursePlanMaxWeeks),
    courses: List.unmodifiable(courses),
    inferredWeeks: inferred,
  );
}
