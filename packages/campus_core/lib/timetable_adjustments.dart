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

/// 规范化匹配用的课名：去空白、全角括号转半角。
String _ttMatchName(String s) => s
    .replaceAll(RegExp(r'\s+'), '')
    .replaceAll('（', '(')
    .replaceAll('）', ')')
    .trim();

/// 规范化表内序号／官方代码／教学班标识，规则与 Excel 解析一致：
/// 全角转半角、去空白，纯数字再去前导零。
String ttMatchIdentifier(String raw) {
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

/// 每批调整只推导一次教务课程。纯手动调整无需建立教学班索引。
class _ExcelChangeValidator {
  _ExcelChangeValidator(this.tt, {this.base});

  final SemesterTt tt;
  final List<TtCourse>? base;
  late final _excelGroups = {
    for (final g in tt.courseChangeGroups)
      if (g.source == 'excel') g.id,
  };
  late final _names = _indexClasses();

  Map<(String, String), Set<String>> _indexClasses() {
    final names = <(String, String), Set<String>>{};
    for (final c in base ?? ttDeriveImported(tt).followedBy(tt.courses)) {
      final key = (ttMatchIdentifier(c.code), ttMatchIdentifier(c.clazz));
      (names[key] ??= {}).add(_ttMatchName(c.name));
    }
    return names;
  }

  bool trusted(TtCourseChange ch) {
    if (ch.excelCode.trim().isEmpty && !_excelGroups.contains(ch.groupId)) {
      return true;
    }
    final code = ttMatchIdentifier(ch.code);
    final clazz = ttMatchIdentifier(ch.clazz);
    // 旧记录没有任何班级标识时不臆断，交给原逻辑处理。
    if (code.isEmpty && clazz.isEmpty) return true;
    final serial = ttMatchIdentifier(ch.excelCode);
    if (serial.isNotEmpty && serial != code && serial != clazz) return false;
    final source = ch.source;
    if (source != null &&
        (ttMatchIdentifier(source.code) != code ||
            ttMatchIdentifier(source.clazz) != clazz)) {
      return false;
    }
    final names = _names[(code, clazz)];
    final name = _ttMatchName(ch.name);
    return names != null && (name.isEmpty || names.contains(name));
  }
}

/// Excel 调整的表内序号、来源快照与本人的真实教学班必须相符。
bool ttExcelChangeTrusted(SemesterTt tt, TtCourseChange ch) =>
    _ExcelChangeValidator(tt).trusted(ch);

/// 清掉已经不可能对应本人真实教学班的旧 Excel 调整，返回移除条数。
/// 只删调整，不改基础课；仍有有效调整的分组保留，已空的组一起移除。
int ttDropMismatchedExcelChanges(SemesterTt tt) {
  if (tt.courseChanges.isEmpty) return 0;
  final validator = _ExcelChangeValidator(tt);
  final keep = tt.courseChanges.where(validator.trusted).toList();
  final removed = tt.courseChanges.length - keep.length;
  if (removed == 0) return 0;
  tt.courseChanges
    ..clear()
    ..addAll(keep);
  final groups = keep.map((c) => c.groupId).toSet();
  tt.courseChangeGroups.removeWhere((g) => !groups.contains(g.id));
  return removed;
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

  /// 相对学期起点的时刻，调休时取实际列。
  Duration get startOffset =>
      Duration(days: (week - 1) * 7 + columnDay, minutes: startMin);
  Duration get endOffset =>
      Duration(days: (week - 1) * 7 + columnDay, minutes: endMin);

  final bool adjusted;
  final String adjustmentId;
  final String sourceDate;
}

/// 投影课次按实际周、列取。预览和日历也接收未投影课程，只有它们才按模板星期展开。
class TtCourseColumns {
  TtCourseColumns(Iterable<TtCourse> courses) {
    for (final c in courses) {
      if (c is TtLesson) {
        (_lessons[(c.week, c.columnDay)] ??= []).add(c);
      } else {
        (_templates[c.day] ??= []).add(c);
      }
    }
  }

  final _lessons = <(int, int), List<TtLesson>>{};
  final _templates = <int, List<TtCourse>>{};

  bool get isNotEmpty => _lessons.isNotEmpty || _templates.isNotEmpty;

  Iterable<TtCourse> onDay(int week, int column, int? effectiveDay) {
    if (effectiveDay == null) return const [];
    final lessons = _lessons[(week, column)] ?? const <TtLesson>[];
    final templates = _templates[effectiveDay];
    if (templates == null) return lessons;
    return <TtCourse>[
      ...lessons,
      for (final c in templates)
        if (ttCoversWeek(c, week)) c,
    ];
  }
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
  final out = <TtLesson>[];
  final weeks = tt.weekCount.clamp(0, 60);
  if (weeks == 0) return out;
  final base = [...ttDeriveImported(tt), ...tt.courses];
  if (base.isEmpty && tt.courseChanges.isEmpty) return out;

  final starts = (slotStarts ?? TimetableStore.slotStarts)
      .map(_minutesOfClock)
      .toList();
  final ends = (slotEnds ?? TimetableStore.slotEnds)
      .map(_minutesOfClock)
      .toList();
  final byDay = <int, List<TtCourse>>{};
  for (final c in base) {
    if (c.name.trim().isNotEmpty) (byDay[c.day] ??= []).add(c);
  }

  // 没设起点时仍能按周次显示基础课，日期级规则暂不生效。
  final start = tt.startDate.isEmpty
      ? null
      : ttDateOfWeekDay(tt.startDate, 1, 0);
  final adjustments = <String, TtAdjust>{};
  final sources = <String, List<TtCourseChange>>{};
  final targets = <String, List<TtCourseChange>>{};
  if (start != null) {
    for (final a in tt.adjustments) {
      adjustments[a.date] ??= a;
    }
    final validator = _ExcelChangeValidator(tt, base: base);
    for (final ch in tt.courseChanges) {
      if (!validator.trusted(ch)) continue;
      if (ch.source != null) (sources[ch.sourceDate] ??= []).add(ch);
      if (ch.hasTarget) (targets[ch.targetDate] ??= []).add(ch);
    }
  }

  final matched = <String>{};
  final pending = <(TtCourseChange, int, int, int)>[];
  for (var w = 1; w <= weeks; w++) {
    for (var d = 0; d < 7; d++) {
      final iso = start == null
          ? ''
          : ttIso(start.add(Duration(days: (w - 1) * 7 + d)));
      final adj = adjustments[iso];
      if (adj?.type == 'off') continue;
      final eff = adj?.day.clamp(0, 6) ?? d;
      final changes = sources[iso];
      var baselineIndex = 0;
      for (final c in byDay[eff] ?? const <TtCourse>[]) {
        if (!ttCoversWeek(c, w)) continue;
        // 有起点时编号包含被停掉的课；无起点沿用旧的 -0 键。
        final index = start == null ? 0 : baselineIndex++;
        if (changes != null) {
          final hit = changes.indexWhere(
            (ch) => !matched.contains(ch.id) && ch.source!.matches(c),
          );
          if (hit >= 0) {
            final change = changes[hit];
            matched.add(change.id);
            if (change.kind != 'add') continue;
          }
        }
        out.add(
          TtLesson(
            base: c,
            lessonKey: '${c.id}@$w-$d-$index',
            week: w,
            columnDay: d,
            dateISO: iso,
            startMin: starts[c.slotStart.clamp(0, starts.length - 1)],
            endMin: ends[c.slotEnd.clamp(0, ends.length - 1)],
          ),
        );
      }
      for (final ch in targets[iso] ?? const <TtCourseChange>[]) {
        pending.add((ch, w, d, eff));
      }
    }
  }

  // 跨日调整可能先遇到目标日。只暂存这些调整，核对完原课后无需再扫一遍学期。
  for (final (ch, w, d, eff) in pending) {
    if (ch.source != null && !matched.contains(ch.id)) continue;
    final s = ttCourseChangeSourceOrSnapshot(ch);
    final span = _slotSpan(ch.startMin, ch.endMin, starts, ends);
    final clone = TtCourse(
      id: ch.id,
      name: (ch.name.trim().isEmpty ? s.name : ch.name).trim(),
      place: ch.place.trim(),
      teachers: (ch.teachers.trim().isEmpty ? s.teachers : ch.teachers).trim(),
      day: eff,
      slotStart: span.$1,
      slotEnd: span.$2,
      weekType: 'all',
      weekStart: w,
      weekEnd: w,
      code: (ch.code.trim().isEmpty ? s.code : ch.code).trim(),
      clazz: (ch.clazz.trim().isEmpty ? s.clazz : ch.clazz).trim(),
    );
    out.add(
      TtLesson(
        base: clone,
        lessonKey: 'adj:${ch.id}@$w-$d',
        week: w,
        columnDay: d,
        dateISO: ch.targetDate,
        startMin: ch.startMin,
        endMin: ch.endMin,
        adjusted: true,
        adjustmentId: ch.id,
        sourceDate: ch.sourceDate,
      ),
    );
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
) => _slotSpan(
  startMin,
  endMin,
  starts.map(_minutesOfClock).toList(),
  ends.map(_minutesOfClock).toList(),
);

(int, int) _slotSpan(
  int startMin,
  int endMin,
  List<int> starts,
  List<int> ends,
) {
  if (starts.isEmpty || ends.isEmpty) return (0, 0);
  final count = starts.length < ends.length ? starts.length : ends.length;
  var first = 0;
  for (var i = 0; i < count; i++) {
    if (ends[i] > startMin) {
      first = i;
      break;
    }
    first = i;
  }
  var last = first;
  for (var i = first; i < count; i++) {
    if (starts[i] < endMin) last = i;
  }
  if (last < first) last = first;
  return (first.clamp(0, 10), last.clamp(0, 10));
}
