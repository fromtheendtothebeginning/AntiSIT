import 'timetable_schedule.dart';
import 'timetable_store.dart';
import 'json_num.dart';

/// 一次课程调整的来源分组。调整项只引用分组，不改基础课程。
class TtCourseChangeGroup {
  TtCourseChangeGroup({
    required this.id,
    required this.name,
    this.source = 'manual',
    this.fingerprint = '',
    this.createdAt = 0,
  });

  String id;
  String name;
  String source; // excel / manual
  String fingerprint; // 导入文件指纹，用于识别同源重复导入
  int createdAt;

  factory TtCourseChangeGroup.fromJson(Map<String, dynamic> j) =>
      TtCourseChangeGroup(
        id: '${j['id'] ?? ''}',
        name: '${j['name'] ?? ''}',
        source: '${j['source'] ?? 'manual'}',
        fingerprint: '${j['fingerprint'] ?? ''}',
        createdAt: asInt(j['createdAt']) ?? 0,
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'source': source,
    'fingerprint': fingerprint,
    'createdAt': createdAt,
  };
}

/// 被调整的原课身份快照。手改课保留稳定 id；教务推导的 jw-* 会重编号，
/// 所以导入课只比语义字段，不拿编号当持久主键。
class TtCourseRef {
  TtCourseRef({
    required this.courseId,
    required this.imported,
    required this.name,
    required this.teachers,
    required this.place,
    required this.day,
    required this.slotStart,
    required this.slotEnd,
    this.code = '',
    this.clazz = '',
  });

  String courseId;
  bool imported;
  String name;
  String teachers;
  String place;
  int day;
  int slotStart;
  int slotEnd;
  String code;
  String clazz;

  factory TtCourseRef.of(TtCourse c) => TtCourseRef(
    courseId: c.id,
    imported: c.id.startsWith('jw-'),
    name: c.name,
    teachers: c.teachers,
    place: c.place,
    day: c.day,
    slotStart: c.slotStart,
    slotEnd: c.slotEnd,
    code: c.code,
    clazz: c.clazz,
  );

  factory TtCourseRef.fromJson(Map<String, dynamic> j) => TtCourseRef(
    courseId: '${j['courseId'] ?? ''}',
    imported: j['imported'] == true,
    name: '${j['name'] ?? ''}',
    teachers: '${j['teachers'] ?? ''}',
    place: '${j['place'] ?? ''}',
    day: asInt(j['day']) ?? 0,
    slotStart: asInt(j['slotStart']) ?? 0,
    slotEnd: asInt(j['slotEnd']) ?? 0,
    code: '${j['code'] ?? ''}',
    clazz: '${j['clazz'] ?? ''}',
  );

  Map<String, dynamic> toJson() => {
    'courseId': courseId,
    'imported': imported,
    'name': name,
    'teachers': teachers,
    'place': place,
    'day': day,
    'slotStart': slotStart,
    'slotEnd': slotEnd,
    'code': code,
    'clazz': clazz,
  };

  static String _norm(String s) => s.trim().replaceAll(RegExp(r'\s+'), ' ');

  /// 不能把已重新编号的 jw-* 当身份；导入课要求原始字段仍一致。
  bool matches(TtCourse c) {
    if (!imported) return c.id == courseId;
    return c.id.startsWith('jw-') &&
        _norm(c.name) == _norm(name) &&
        _norm(c.place) == _norm(place) &&
        _norm(c.teachers) == _norm(teachers) &&
        c.day == day &&
        c.slotStart == slotStart &&
        c.slotEnd == slotEnd;
  }

  String label() =>
      teachers.trim().isEmpty ? name : '$name · ${teachers.trim()}';
}

/// 一条固定到具体日期和分钟的课程调整。
///
/// [kind]：cancel 仅停原课；replace 停原课并上 [targetDate] 的新课；
/// add 不压原课、只补一节（仍保留 [source] 用于显示归属和失效检查）。
class TtCourseChange {
  TtCourseChange({
    required this.id,
    required this.groupId,
    required this.kind,
    required this.sourceDate,
    this.source,
    this.targetDate = '',
    this.startMin = 0,
    this.endMin = 0,
    this.name = '',
    this.teachers = '',
    this.place = '',
    this.code = '',
    this.clazz = '',
    this.excelCode = '',
  });

  String id;
  String groupId;
  String kind; // cancel / replace / add
  String sourceDate; // YYYY-MM-DD
  TtCourseRef? source;
  String targetDate;
  int startMin;
  int endMin;
  String name;
  String teachers;
  String place;
  String code;
  String clazz;

  /// 学校表里的课程序号／教师序号，仅作匹配证据，不覆盖原课程名称。
  String excelCode;

  bool get hasTarget => kind == 'replace' || kind == 'add';

  factory TtCourseChange.fromJson(Map<String, dynamic> j) => TtCourseChange(
    id: '${j['id'] ?? ''}',
    groupId: '${j['groupId'] ?? ''}',
    kind: '${j['kind'] ?? 'cancel'}',
    sourceDate: '${j['sourceDate'] ?? ''}',
    source: j['source'] is Map<String, dynamic>
        ? TtCourseRef.fromJson(j['source'] as Map<String, dynamic>)
        : null,
    targetDate: '${j['targetDate'] ?? ''}',
    startMin: asInt(j['startMin']) ?? 0,
    endMin: asInt(j['endMin']) ?? 0,
    name: '${j['name'] ?? ''}',
    teachers: '${j['teachers'] ?? ''}',
    place: '${j['place'] ?? ''}',
    code: '${j['code'] ?? ''}',
    clazz: '${j['clazz'] ?? ''}',
    excelCode: '${j['excelCode'] ?? ''}',
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'groupId': groupId,
    'kind': kind,
    'sourceDate': sourceDate,
    if (source != null) 'source': source!.toJson(),
    if (hasTarget) ...{
      'targetDate': targetDate,
      'startMin': startMin,
      'endMin': endMin,
      'name': name,
      'teachers': teachers,
      'place': place,
      'code': code,
      'clazz': clazz,
      if (excelCode.isNotEmpty) 'excelCode': excelCode,
    },
  };
}

/// 投影后的一次具体课次。继承 [TtCourse] 让旧卡片仍能接收元数据，
/// 但周次、显示列、日期和实际分钟都以这里为准。
class TtLesson extends TtCourse {
  TtLesson({
    required TtCourse base,
    required this.lessonKey,
    required this.week,
    required this.columnDay,
    required this.dateISO,
    required this.startMin,
    required this.endMin,
    this.adjusted = false,
    this.adjustmentId = '',
    this.sourceDate = '',
  }) : super(
         id: base.id,
         name: base.name,
         day: base.day,
         slotStart: base.slotStart,
         slotEnd: base.slotEnd,
         weekType: base.weekType,
         weekStart: week,
         weekEnd: week,
         place: base.place,
         teachers: base.teachers,
         code: base.code,
         clazz: base.clazz,
       );

  final String lessonKey;
  final int week;
  final int columnDay;
  final String dateISO;
  final int startMin;
  final int endMin;
  final bool adjusted;
  final String adjustmentId;
  final String sourceDate;
}

int _minutesOfClock(String s) {
  final p = s.split(':');
  final h = p.isNotEmpty ? int.tryParse(p[0]) : null;
  final m = p.length > 1 ? int.tryParse(p[1]) : null;
  if (h == null || m == null) return 0;
  return h * 60 + m;
}

/// 调休换算后该列实际上课的模板星期；不依赖插件包的几何实现。
int? ttEffectiveDay(SemesterTt tt, int week, int columnDay) {
  if (tt.startDate.isEmpty) return columnDay;
  final iso = ttIso(ttDateOfWeekDay(tt.startDate, week, columnDay));
  for (final a in tt.adjustments) {
    if (a.date != iso) continue;
    return a.type == 'off' ? null : a.day.clamp(0, 6);
  }
  return columnDay;
}

/// 把基础课与课程调整合成为整个学期的生效课次。唯一规则：
/// 调休先决定某列上不上课、上哪天的模板；再在那一列的真实日期上替换／停课；
/// 最终只给仍能对应原课次的调整生成新课，失去原课的调整不套到别的课上。
List<TtLesson> ttProjectLessons(
  SemesterTt tt, {
  List<String>? slotStarts,
  List<String>? slotEnds,
}) {
  final starts = slotStarts ?? TimetableStore.slotStarts;
  final ends = slotEnds ?? TimetableStore.slotEnds;
  int startOf(TtCourse c) {
    final s = c.slotStart.clamp(0, starts.length - 1);
    return _minutesOfClock(starts[s]);
  }

  int endOf(TtCourse c) {
    final e = c.slotEnd.clamp(0, ends.length - 1);
    return _minutesOfClock(ends[e]);
  }

  final base = <TtCourse>[
    ...ttDeriveImported(tt),
    ...tt.courses,
  ].where((c) => c.name.trim().isNotEmpty).toList();
  final changes = tt.courseChanges;
  final out = <TtLesson>[];
  final matched = <String>{};
  final weeks = tt.weekCount.clamp(0, 60);

  // 先单独核对“原课是否真的存在”。换日可能把周五的课移到周一，
  // 目标日比原日期早，不能边扫边判，否则会漏掉向前移动的整批调整。
  if (tt.startDate.isNotEmpty) {
    final claimed = <String>{};
    for (var w = 1; w <= weeks; w++) {
      for (var d = 0; d < 7; d++) {
        final iso = ttIso(ttDateOfWeekDay(tt.startDate, w, d));
        final eff = ttEffectiveDay(tt, w, d);
        if (eff == null) continue;
        for (final c in base.where((c) => c.day == eff && ttCoversWeek(c, w))) {
          for (final ch in changes) {
            if (ch.sourceDate != iso || ch.source == null) continue;
            if (claimed.contains(ch.id) || !ch.source!.matches(c)) continue;
            matched.add(ch.id);
            claimed.add(ch.id);
            break;
          }
        }
      }
    }
  }

  TtLesson lessonOf(
    TtCourse c,
    int week,
    int col,
    String iso, {
    required String key,
    bool adjusted = false,
    String adjustmentId = '',
    String sourceDate = '',
    int? fixedStart,
    int? fixedEnd,
  }) => TtLesson(
    base: c,
    lessonKey: key,
    week: week,
    columnDay: col,
    dateISO: iso,
    startMin: adjusted ? (fixedStart ?? startOf(c)) : startOf(c),
    endMin: adjusted ? (fixedEnd ?? endOf(c)) : endOf(c),
    adjusted: adjusted,
    adjustmentId: adjustmentId,
    sourceDate: sourceDate,
  );

  if (tt.startDate.isEmpty) {
    // 没有学期起点就没有具体日期，无法套用日期级调整，保持旧课表语义。
    for (var w = 1; w <= weeks; w++) {
      for (var d = 0; d < 7; d++) {
        for (final c in base.where((c) => c.day == d && ttCoversWeek(c, w))) {
          out.add(lessonOf(c, w, d, '', key: '${c.id}@$w-$d-0'));
        }
      }
    }
  } else {
    for (var w = 1; w <= weeks; w++) {
      for (var d = 0; d < 7; d++) {
        final date = ttDateOfWeekDay(tt.startDate, w, d);
        final iso = ttIso(date);
        final eff = ttEffectiveDay(tt, w, d);
        if (eff == null) continue; // 当天放假；当天的调整也不生效
        final dayCourses = base
            .where((c) => c.day == eff && ttCoversWeek(c, w))
            .toList();
        final usedChanges = <String>{};
        var baselineIndex = 0;
        for (final c in dayCourses) {
          TtCourseChange? hit;
          for (final ch in changes) {
            if (ch.sourceDate != iso || ch.source == null) continue;
            if (!ch.source!.matches(c)) continue;
            if (usedChanges.contains(ch.id)) continue;
            hit = ch;
            break;
          }
          if (hit != null) {
            usedChanges.add(hit.id);
            matched.add(hit.id);
            if (hit.kind == 'replace') {
              // 新课在目标日期那一列生成，不在被停掉的原日期生成。
            }
          } else {
            out.add(
              lessonOf(c, w, d, iso, key: '${c.id}@$w-$d-$baselineIndex'),
            );
          }
          baselineIndex++;
        }
        for (final ch in changes) {
          if (!ch.hasTarget || ch.targetDate != iso) continue;
          final valid = ch.source == null || matched.contains(ch.id);
          if (!valid) continue;
          final s = ttCourseChangeSourceOrSnapshot(ch);
          final slotSpan = ttSlotSpanForMinutes(
            ch.startMin,
            ch.endMin,
            starts,
            ends,
          );
          final clone = TtCourse(
            id: ch.id,
            name: (ch.name.trim().isEmpty ? s.name : ch.name).trim(),
            place: ch.place.trim(),
            teachers: (ch.teachers.trim().isEmpty ? s.teachers : ch.teachers)
                .trim(),
            day: ttEffectiveDay(tt, w, d) ?? d,
            slotStart: slotSpan.$1,
            slotEnd: slotSpan.$2,
            weekType: 'all',
            weekStart: w,
            weekEnd: w,
            code: (ch.code.trim().isEmpty ? s.code : ch.code).trim(),
            clazz: (ch.clazz.trim().isEmpty ? s.clazz : ch.clazz).trim(),
          );
          out.add(
            lessonOf(
              clone,
              w,
              d,
              iso,
              key: 'adj:${ch.id}@$w-$d',
              adjusted: true,
              adjustmentId: ch.id,
              sourceDate: ch.sourceDate,
              fixedStart: ch.startMin,
              fixedEnd: ch.endMin,
            ),
          );
        }
      }
    }
  }
  out.sort((a, b) {
    final byDate = a.dateISO.compareTo(b.dateISO);
    if (byDate != 0) return byDate;
    final byStart = a.startMin.compareTo(b.startMin);
    if (byStart != 0) return byStart;
    return a.lessonKey.compareTo(b.lessonKey);
  });
  return out;
}

/// 新结果的兜底元数据；正常情况下 apply 时已经写全了快照。
TtCourseRef ttCourseChangeSourceOrSnapshot(TtCourseChange ch) =>
    ch.source ??
    TtCourseRef(
      courseId: '',
      imported: false,
      name: ch.name,
      teachers: ch.teachers,
      place: ch.place,
      day: 0,
      slotStart: 0,
      slotEnd: 0,
      code: ch.code,
      clazz: ch.clazz,
    );

/// 分钟区间大致覆盖哪几节（仅作排序和兼容字段；显式时间仍以 startMin/endMin 为准）。
(int, int) ttSlotSpanForMinutes(
  int startMin,
  int endMin,
  List<String> starts,
  List<String> ends,
) {
  if (starts.isEmpty || ends.isEmpty) return (0, 0);
  final count = starts.length < ends.length ? starts.length : ends.length;
  var first = 0;
  for (var i = 0; i < count; i++) {
    if (_minutesOfClock(ends[i]) > startMin) {
      first = i;
      break;
    }
    first = i;
  }
  var last = first;
  for (var i = first; i < count; i++) {
    if (_minutesOfClock(starts[i]) < endMin) last = i;
  }
  if (last < first) last = first;
  return (first.clamp(0, 10), last.clamp(0, 10));
}
