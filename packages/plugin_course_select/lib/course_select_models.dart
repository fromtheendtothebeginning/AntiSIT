import 'dart:convert';

import 'package:flutter/foundation.dart' show listEquals;

import 'package:campus_core/campus_core.dart';

import 'course_select_text.dart';

/// 抢课页面与 MCP 共用本次登录的待抢计划。只留内存，避免持久化教务控制参数。
class PendingCoursePlan {
  static CampusReadSession? _session;
  static final _targets = <CourseGrabTarget>[];

  static List<CourseGrabTarget> get targets {
    if (_session?.isCurrent != true) {
      _targets.clear();
      _session = CampusReadSession();
    }
    return _targets;
  }
}

/// 一个已解析出课程/教学班对象的待抢目标：执行器提交和预览都基于它。
class CourseGrabTarget {
  const CourseGrabTarget({
    required this.scope,
    required this.offer,
    required this.section,
    required this.entry,
    this.subClasses = const [],
  });

  final CourseScope scope;
  final CourseOffer offer;
  final CourseSection section;
  final CoursePlanEntry entry;
  final List<CourseSubClassChoice> subClasses;

  bool get needsSubClassChoice => section.hasSubClasses && subClasses.isEmpty;

  CourseGrabTarget withSection(CourseSection s) => CourseGrabTarget(
    scope: scope,
    offer: offer,
    section: s,
    entry: targetPlanEntry(scope, offer, s, subClasses: subClasses),
    subClasses: subClasses,
  );

  CourseGrabTarget withSubClasses(List<CourseSubClassChoice> choices) =>
      CourseGrabTarget(
        scope: scope,
        offer: offer,
        section: section,
        entry: targetPlanEntry(scope, offer, section, subClasses: choices),
        subClasses: List.unmodifiable(choices),
      );
}

String _mergeCourseText(Iterable<String> values) {
  final out = <String>[];
  for (final raw in values) {
    for (final part in raw.split(RegExp(r'[；;]+'))) {
      final v = part.trim();
      if (v.isNotEmpty && !out.contains(v)) out.add(v);
    }
  }
  return out.join('；');
}

/// 同一门课在列表里的分组 key（同一 kch_id 的多位教师合并展示）。
String courseGroupKey(CourseOffer offer) =>
    '${offer.scopeId}|${offer.id.isNotEmpty ? offer.id : offer.name}';

String _normalizeClassMatch(String value) =>
    value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

Set<String> _classMatchCodes(Iterable<Object?> candidates) {
  final codes = <String>{};
  for (final candidate in candidates) {
    final code = readableCourseCode([candidate]);
    if (code.isNotEmpty) codes.add(_normalizeClassMatch(code));
  }
  return codes;
}

/// 课程是否出现在行政班推荐课表中。
///
/// 任一可读课程代码相同，或规范化完整课程名相同即命中。不同来源的课程号字段
/// 可能缺失、使用内部 ID 或编码体系不同，不能用单侧首个代码不同就排除同名课程。
/// 只做精确规范化名匹配，不做子串、别名或教师/教学班猜测。
bool courseExistsInClassTimetable(
  CourseOffer offer,
  Iterable<ClassRecommendedCourse> timetable,
) {
  final codes = _classMatchCodes([
    offer.raw['kch'],
    offer.raw['kch_id'],
    offer.raw['kcid'],
    offer.raw['kcb_id'],
    offer.id,
  ]);
  final name = _normalizeClassMatch(offer.name);
  for (final course in timetable) {
    final classCodes = _classMatchCodes([
      course.courseCode,
      course.courseCodeId,
    ]);
    if (codes.intersection(classCodes).isNotEmpty) return true;
    if (name.isNotEmpty && name == _normalizeClassMatch(course.name)) {
      return true;
    }
  }
  return false;
}

String _normalizeScreenedMatch(String value) =>
    value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

Set<String> _screenedCodes(Iterable<Object?> candidates) => {
  for (final candidate in candidates)
    if (readableCourseCode([candidate]).isNotEmpty)
      _normalizeScreenedMatch(readableCourseCode([candidate])),
};

/// 当前课程是否命中教务筛除历史。双方有可读课程代码时只认代码交集；
/// 任一方缺代码时才按完整规范化课程名精确匹配，不做模糊或教师/教学班猜测。
bool courseMatchesScreenedHistory(CourseOffer offer, SelectedCourse screened) {
  final offerCodes = _screenedCodes([
    offer.raw['kch'],
    offer.raw['kch_id'],
    offer.raw['kcid'],
    offer.id,
  ]);
  final screenedCodes = _screenedCodes([
    screened.courseId,
    screened.raw['kch'],
    screened.raw['kch_id'],
    screened.raw['kcid'],
  ]);
  if (offerCodes.isNotEmpty && screenedCodes.isNotEmpty) {
    return offerCodes.intersection(screenedCodes).isNotEmpty;
  }
  final name = _normalizeScreenedMatch(offer.name);
  return name.isNotEmpty && name == _normalizeScreenedMatch(screened.name);
}

/// 课程组是否至少有一个当前 offer 命中前轮筛除记录。
bool courseGroupMatchesScreenedHistory(
  CourseOfferGroup group,
  Iterable<SelectedCourse> screenedHistory,
) {
  for (final offer in group.offers) {
    for (final screened in screenedHistory) {
      if (courseMatchesScreenedHistory(offer, screened)) return true;
    }
  }
  return false;
}

/// 选课轮次是否为通识课（名称或教务类别码 10）。
bool isGeneralScope(CourseScope scope) {
  if (scope.name.contains('通识')) return true;
  final code = (scope.params['kklxdm'] ?? '').trim();
  return code == '10';
}

/// 单门课程是否按通识课展示；通识轮次内的行同样适用。
bool isGeneralCourse(
  CourseOffer offer, {
  String scopeName = '',
  bool generalScope = false,
}) {
  String pick(String key) => (offer.raw[key] ?? '').trim();
  return generalScope ||
      scopeName.contains('通识') ||
      pick('kclbmc').contains('通识') ||
      pick('kcxzmc').contains('通识') ||
      pick('kklxmc').contains('通识') ||
      pick('kzmc').contains('通识') ||
      pick('kklxdm') == '10';
}

/// 通识类别拆分：去掉通用头，保留每个具体类别供筛选。
List<String> courseGeneralCategories(CourseOffer offer) {
  final raw = (offer.raw['kzmc'] ?? '').trim();
  if (raw.isEmpty) return const [];
  final parts = raw
      .split(RegExp(r'[，,、;；]+'))
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty);
  bool isGeneralHeader(String value) {
    if (!value.contains('通识')) return false;
    final rest = value.replaceAll(RegExp(r'通识|选修|必修|教育|课程|课|[()（）\s]'), '');
    return rest.isEmpty;
  }

  final out = <String>[];
  final seen = <String>{};
  for (final part in parts) {
    if (isGeneralHeader(part)) continue;
    final key = part.toLowerCase();
    if (seen.add(key)) out.add(part);
  }
  return out;
}

/// 课程类型标签：优先课程类别与性质，缺失时回退到选课类别/轮次名。
///
/// 通识类课程优先显示具体类别（如「人文精神与明德修养」）；没有类别时回退到
/// 「通识课」或「通识课 · 必修/选修」。
String courseTypeLabel(
  CourseOffer offer, {
  String scopeName = '',
  String nature = '',
}) {
  String pick(String key) => (offer.raw[key] ?? '').trim();
  String merge(String a, String b) {
    final la = a.toLowerCase();
    final lb = b.toLowerCase();
    if (la == lb || la.contains(lb) || lb.contains(la)) {
      return a.length >= b.length ? a : b;
    }
    return '$a · $b';
  }

  final category = pick('kclbmc');
  final rawNature = pick('kcxzmc');
  final scope = scopeName.trim();
  final isGeneral = isGeneralCourse(offer, scopeName: scope);
  if (isGeneral) {
    final generalCategory = courseGeneralCategory(offer);
    if (generalCategory.isNotEmpty) return generalCategory;
    final effectiveNature = rawNature.isNotEmpty ? rawNature : nature.trim();
    if (effectiveNature.isEmpty || effectiveNature.contains('通识')) {
      return '通识课';
    }
    return '通识课 · $effectiveNature';
  }
  if (category.isNotEmpty && rawNature.isNotEmpty) {
    return merge(category, rawNature);
  }
  if (category.isNotEmpty) return category;
  if (rawNature.isNotEmpty) return rawNature;
  for (final key in const ['kcbj', 'kklxmc']) {
    final value = pick(key);
    if (value.isNotEmpty) return value;
  }
  if (scope.isNotEmpty) return scope;
  final code = pick('kklxdm');
  return switch (code) {
    '1' || '01' => '主修课程',
    '6' || '06' => '板块课',
    '15' => '非计划课程',
    _ => '',
  };
}

/// 通识课程的具体类别：教务 `kzmc` 形如 `通识课,人文精神与明德修养`。
/// 去掉「通识课」「通识选修课」这类通用头，保留类别段；多段用 ` · ` 连接。
String courseGeneralCategory(CourseOffer offer) {
  return courseGeneralCategories(offer).join(' · ');
}

String _normalizeGeneralType(String value) =>
    value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

const Set<String> _generalTypeWildcards = {
  '通识',
  '通识课',
  '通识教育课',
  '通识选修课',
  '通识必修课',
  '通识教育选修课',
};

/// 通识类型关键字搜索：具体类别按忽略大小写的子串匹配；通用词命中该通识课程。
bool courseMatchesGeneralTypeQuery(
  CourseOffer offer,
  String query, {
  String scopeName = '',
  bool generalScope = false,
}) {
  final q = _normalizeGeneralType(query);
  if (q.isEmpty) return false;
  if (!isGeneralCourse(
    offer,
    scopeName: scopeName,
    generalScope: generalScope,
  )) {
    return false;
  }
  if (_generalTypeWildcards.contains(q.replaceAll(' ', ''))) return true;
  return courseGeneralCategories(
    offer,
  ).any((category) => _normalizeGeneralType(category).contains(q));
}

/// 类型筛选：有多个类别的课程任一具体类别相等即命中；空选择表示不过滤。
bool courseMatchesGeneralType(
  CourseOffer offer,
  String category, {
  String scopeName = '',
  bool generalScope = false,
}) {
  final wanted = _normalizeGeneralType(category);
  if (wanted.isEmpty) return true;
  if (!isGeneralCourse(
    offer,
    scopeName: scopeName,
    generalScope: generalScope,
  )) {
    return false;
  }
  return courseGeneralCategories(
    offer,
  ).any((value) => _normalizeGeneralType(value) == wanted);
}

/// 类型选项按首次出现收集并去重，保留教务给出的具体类别文本。
List<String> generalTypeOptions(
  Iterable<CourseOffer> offers, {
  String scopeName = '',
  bool generalScope = false,
}) {
  final out = <String>[];
  final seen = <String>{};
  for (final offer in offers) {
    if (!isGeneralCourse(
      offer,
      scopeName: scopeName,
      generalScope: generalScope,
    )) {
      continue;
    }
    for (final category in courseGeneralCategories(offer)) {
      if (seen.add(_normalizeGeneralType(category))) out.add(category);
    }
  }
  return out;
}

/// 从已加载的教学班里取课程性质（如「选修」），供通识课标签使用。
String courseNatureFromSections(Iterable<CourseSection> sections) {
  for (final section in sections) {
    final value = (section.raw['kcxzmc'] ?? '').trim();
    if (value.isNotEmpty) return value;
  }
  return '';
}

/// 轮次缓存的稳定 key：轮次 id + 全部控制参数摘要。
String courseScopeCacheKey(CourseScope scope) => courseSelectFingerprint([
  scope.id,
  courseSelectParamsFingerprint(scope.params),
]);

/// 教师字段拆成姓名列表（去重并保留顺序）。
/// 从教学班里收集教师名（去重并保留出现顺序）。
List<String> teacherNamesFromSections(Iterable<CourseSection> sections) {
  final out = <String>[];
  for (final section in sections) {
    for (final name in teacherNamesOf(section.teacher)) {
      if (!out.contains(name)) out.add(name);
    }
  }
  return out;
}

String _normalizeTeacherName(String name) => name.trim().toLowerCase();

/// 按教师关键词筛选候选教师名：先全名精确匹配，没有精确命中再做包含匹配。
List<String> matchingTeacherNames(Iterable<String> names, String query) {
  final q = _normalizeTeacherName(query);
  if (q.isEmpty) return const [];
  final unique = <String>[];
  final seen = <String>{};
  for (final name in names) {
    final trimmed = name.trim();
    if (trimmed.isEmpty || !seen.add(_normalizeTeacherName(trimmed))) continue;
    unique.add(trimmed);
  }
  final exact = [
    for (final name in unique)
      if (_normalizeTeacherName(name) == q) name,
  ];
  if (exact.isNotEmpty) return exact;
  return [
    for (final name in unique)
      if (_normalizeTeacherName(name).contains(q)) name,
  ];
}

/// 课程组可见的教师名：课程行自带的教师与已加载教学班教师的并集。
List<String> teacherNamesOfGroup(
  CourseOfferGroup group,
  List<CourseSection>? sections,
) {
  final out = <String>[];
  for (final option in group.teachers) {
    final name = option.name.trim();
    if (name.isNotEmpty && !out.contains(name)) out.add(name);
  }
  for (final name in teacherNamesFromSections(sections ?? const [])) {
    if (!out.contains(name)) out.add(name);
  }
  return out;
}

List<String> teacherNamesOf(String raw) {
  final out = <String>[];
  for (final part in raw.split(RegExp(r'[,，、;；/]+'))) {
    final name = part.trim();
    if (name.isNotEmpty && !out.contains(name)) out.add(name);
  }
  return out;
}

/// 课程组里的一个教师选项。
class CourseTeacherOption {
  const CourseTeacherOption({required this.name, required this.offer});

  final String name;
  final CourseOffer offer;
}

/// 同一门课的 offer 集合与可选的教师。
class CourseOfferGroup {
  const CourseOfferGroup({
    required this.key,
    required this.name,
    required this.offers,
    required this.teachers,
  });

  final String key;
  final String name;
  final List<CourseOffer> offers;
  final List<CourseTeacherOption> teachers;
}

/// 按课程合并 offer，并按教师拆分选项。
List<CourseOfferGroup> groupCourseOffers(List<CourseOffer> offers) {
  final byKey = <String, List<CourseOffer>>{};
  final order = <String>[];
  for (final offer in offers) {
    final key = courseGroupKey(offer);
    final list = byKey.putIfAbsent(key, () {
      order.add(key);
      return <CourseOffer>[];
    });
    list.add(offer);
  }
  return [for (final key in order) _buildCourseGroup(key, byKey[key]!)];
}

CourseOfferGroup _buildCourseGroup(String key, List<CourseOffer> offers) {
  final options = <CourseTeacherOption>[];
  final seen = <String>{};
  for (final offer in offers) {
    final names = teacherNamesOf(offer.teacher);
    if (names.isEmpty) {
      if (seen.add('')) {
        options.add(CourseTeacherOption(name: '', offer: offer));
      }
      continue;
    }
    for (final name in names) {
      if (seen.add(name)) {
        options.add(CourseTeacherOption(name: name, offer: offer));
      }
    }
  }
  if (options.isEmpty) {
    options.add(CourseTeacherOption(name: '', offer: offers.first));
  }
  return CourseOfferGroup(
    key: key,
    name: offers.first.name,
    offers: List.unmodifiable(offers),
    teachers: List.unmodifiable(options),
  );
}

/// 只保留选中教师的教学班；没有教师信息或匹配不到时返回全部。
List<CourseSection> sectionsForTeacher(
  List<CourseSection> sections,
  String teacher, {
  bool strict = false,
}) {
  final target = teacher.trim();
  if (target.isEmpty) return sections;
  final filtered = sections.where((s) {
    if (teacherNamesOf(s.teacher).contains(target)) return true;
    return s.teacher.trim().isNotEmpty && s.teacher.contains(target);
  }).toList();
  return filtered.isEmpty && !strict ? sections : filtered;
}

String _sectionKeyOf(SelectedCourse c) => c.sectionId.isNotEmpty
    ? c.sectionId
    : (c.id.isNotEmpty ? c.id : c.courseId);

String _normalizeSelectedMatchName(String name) =>
    name.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

/// 已选条目与本课程组是否指向同一门课。
/// 有课程 ID 时只认 ID；任一方缺 ID 才用去空白规范化的课程名。
bool selectedPlanMatchesOffer(CoursePlanEntry entry, CourseOffer offer) {
  if (entry.kind != CoursePlanKind.selected) return false;
  final selectedId = entry.offerId.trim();
  final offerId = offer.id.trim();
  if (selectedId.isNotEmpty && offerId.isNotEmpty) {
    return selectedId == offerId;
  }
  final selectedName = _normalizeSelectedMatchName(entry.name);
  return selectedName.isNotEmpty &&
      selectedName == _normalizeSelectedMatchName(offer.name);
}

/// 是否选中了本课程下的同一个教学班（按稳定班号，不按可变提交令牌）。
bool selectedPlanMatchesSection(
  CoursePlanEntry entry,
  CourseOffer offer,
  CourseSection section,
) {
  if (!selectedPlanMatchesOffer(entry, offer)) return false;
  final sectionId = entry.sectionId.trim();
  return sectionId.isNotEmpty && sectionId == section.id.trim();
}

/// 课程组内任一项已选即视为整门课程已选（用于列表徽标与过滤）。
bool selectedGroupContainsCourse(
  CourseOfferGroup group,
  List<CoursePlanEntry> selected,
) {
  for (final offer in group.offers) {
    for (final entry in selected) {
      if (selectedPlanMatchesOffer(entry, offer)) return true;
    }
  }
  return false;
}

/// 已选课程接口的一行 → 计划条目（时间来自已选接口原样给的字段）。
CoursePlanEntry selectedPlanEntry(
  CourseScope scope,
  SelectedCourse c, {
  List<SelectedSubClass> subClasses = const [],
}) {
  final sid = _sectionKeyOf(c);
  final time = _mergeCourseText([
    c.time,
    for (final sub in subClasses) sub.time,
  ]);
  final location = _mergeCourseText([
    c.location,
    for (final sub in subClasses) sub.location,
  ]);
  final teacher = _mergeCourseText([
    c.teacher,
    for (final sub in subClasses) sub.teacher,
  ]);
  final meetings = parseCourseMeetings(time);
  return CoursePlanEntry(
    key: 'selected:${scope.id}|$sid|${c.name}',
    scopeId: scope.id,
    offerId: c.courseId,
    sectionId: sid,
    name: c.name,
    teacher: teacher,
    location: location,
    credit: c.credit,
    code: readableCourseCode([
      c.raw['kch'],
      c.raw['kch_id'],
      c.raw['kcid'],
      c.courseId,
    ]),
    rawTime: time,
    meetings: meetings,
    kind: CoursePlanKind.selected,
  );
}

/// 可选教学班 → 待抢计划条目。
CoursePlanEntry targetPlanEntry(
  CourseScope scope,
  CourseOffer offer,
  CourseSection section, {
  List<CourseSubClassChoice> subClasses = const [],
}) {
  final baseTime = section.time.isNotEmpty ? section.time : offer.time;
  final rawTime = _mergeCourseText([
    baseTime,
    for (final sub in subClasses) sub.time,
  ]);
  final location = _mergeCourseText([
    section.location.isNotEmpty ? section.location : offer.location,
    for (final sub in subClasses) sub.location,
  ]);
  final teacher = _mergeCourseText([
    section.teacher.isNotEmpty ? section.teacher : offer.teacher,
    for (final sub in subClasses) sub.teacher,
  ]);
  return CoursePlanEntry(
    key: 'target:${scope.id}|${offer.id}|${section.id}',
    scopeId: scope.id,
    offerId: offer.id,
    sectionId: section.id,
    name: offer.name,
    sectionName: courseSectionLabel(section, offer: offer),
    teacher: teacher,
    location: location,
    credit: offer.credit,
    code: readableCourseCode([offer.raw['kch'], offer.raw['kch_id'], offer.id]),
    rawTime: rawTime,
    meetings: parseCourseMeetings(rawTime),
    kind: CoursePlanKind.target,
  );
}

/// 冲突对方 → 「课程（时间、时间）」摘要。
String courseConflictSummary(List<CourseConflict> cs, CoursePlanEntry self) {
  final out = <String>{};
  for (final c in cs) {
    final other = c.a.key == self.key ? c.b : c.a;
    out.add('${other.name}（${c.times.map(describeCourseMeeting).join('、')}）');
  }
  return out.join('、');
}

/// 单个计划条目与既有计划（已选 + 待抢）之间的冲突。
List<CourseConflict> conflictsForCourseEntry(
  CoursePlanEntry entry,
  Iterable<CoursePlanEntry> planEntries,
) {
  final all = [...planEntries, entry];
  return findCourseConflicts(
    all,
  ).where((c) => c.a.key == entry.key || c.b.key == entry.key).toList();
}

/// 某门课某个教学班与既有计划的冲突。
List<CourseConflict> conflictsForCourseSection(
  CourseScope scope,
  CourseOffer offer,
  CourseSection section,
  Iterable<CoursePlanEntry> planEntries, {
  List<CourseSubClassChoice> subClasses = const [],
}) => conflictsForCourseEntry(
  targetPlanEntry(scope, offer, section, subClasses: subClasses),
  planEntries,
);

/// 仅缓存单班判断。计划刷新后按实际时间和排除关系判断能否复用。
class SectionConflictCache {
  SectionConflictCache({this.onMiss});

  final void Function()? onMiss;
  String? _signature;
  List<CoursePlanEntry> _plan = const [];
  final _results = <(String, String, String), (String, bool)>{};
  final _scopeKeys = Expando<String>();
  Map<String, dynamic>? _saved;

  void restore(Map<String, dynamic>? saved) {
    _saved = saved;
    _restoreMatching();
  }

  void _restoreMatching() {
    final saved = _saved;
    if (_signature == null || saved?['plan'] != _signature) return;
    _saved = null;
    if (saved?['rows'] case final List rows) {
      for (final row in rows) {
        if (row case [
          String scope,
          String offer,
          String section,
          String time,
          bool blocked,
        ]) {
          _results.putIfAbsent((scope, offer, section), () => (time, blocked));
        }
      }
    }
  }

  Map<String, dynamic> snapshot() => {
    'plan': _signature,
    'rows': [
      for (final e in _results.entries)
        [e.key.$1, e.key.$2, e.key.$3, e.value.$1, e.value.$2],
    ],
  };

  void updatePlan(List<CoursePlanEntry> plan) {
    if (_signature != null && listEquals(_plan, plan)) return;
    // 教务返回顺序不影响冲突，周次集合也按固定顺序编码。
    final entries = [
      for (final e in plan)
        jsonEncode([
          e.kind.name,
          e.key,
          e.parentKey,
          e.scopeId,
          e.offerId,
          e.sectionId,
          e.rawTime,
          for (final m in e.meetings)
            [m.day, m.startSlot, m.endSlot, m.weeks.toList()..sort()],
        ]),
    ]..sort();
    final signature = courseSelectFingerprint(entries);
    _plan = List.unmodifiable(plan);
    if (_signature == signature) return;
    _signature = signature;
    _results.clear();
    _restoreMatching();
  }

  bool conflicts(CourseScope scope, CourseOffer offer, CourseSection section) {
    final time = section.time.isEmpty ? offer.time : section.time;
    final scopeKey = _scopeKeys[scope] ??= courseScopeCacheKey(scope);
    final key = (scopeKey, offer.id, section.id);
    final cached = _results[key];
    if (cached != null && cached.$1 == time) return cached.$2;
    final blocked = _check(scope, offer, section);
    _results[key] = (time, blocked);
    onMiss?.call();
    return blocked;
  }

  bool _check(CourseScope scope, CourseOffer offer, CourseSection section) {
    final target = targetPlanEntry(scope, offer, section);
    return _plan.any(
      (entry) => findCourseConflicts([entry, target]).isNotEmpty,
    );
  }
}

/// 同一课程的教学班稳定排序：不冲突在前，冲突在后；可只保留不冲突项。
({List<CourseSection> sections, int hiddenCount}) orderSectionsByConflict(
  CourseScope scope,
  CourseOffer offer,
  List<CourseSection> sections,
  Iterable<CoursePlanEntry> planEntries, {
  bool hideConflicting = false,
  SectionConflictCache? cache,
}) {
  final free = <CourseSection>[];
  final conflicted = <CourseSection>[];
  for (final section in sections) {
    if (!(cache?.conflicts(scope, offer, section) ??
        conflictsForCourseSection(
          scope,
          offer,
          section,
          planEntries,
        ).isNotEmpty)) {
      free.add(section);
    } else {
      conflicted.add(section);
    }
  }
  if (hideConflicting) {
    return (sections: List.unmodifiable(free), hiddenCount: conflicted.length);
  }
  return (
    sections: List.unmodifiable([...free, ...conflicted]),
    hiddenCount: 0,
  );
}

/// 某门课程的全部教学班是否都与既有计划冲突。空列表或读取失败不当成全冲突。
bool allSectionsConflict(
  CourseScope scope,
  CourseOffer offer,
  List<CourseSection> sections,
  Iterable<CoursePlanEntry> planEntries,
) {
  if (sections.isEmpty) return false;
  final plan = planEntries.toList(growable: false);
  for (final section in sections) {
    if (conflictsForCourseSection(scope, offer, section, plan).isEmpty) {
      return false;
    }
  }
  return true;
}

/// 一次已选状态读取的结果：任一轮次失败都算不完整（一键计划必须等它成功）。
class SelectionSnapshot {
  const SelectionSnapshot({
    required this.entries,
    required this.complete,
    this.error,
    this.coursesByScope = const {},
  });

  final List<CoursePlanEntry> entries;
  final bool complete;
  final String? error;

  /// 按 [courseScopeCacheKey] 保存各轮次原始已选列表，供持久缓存恢复。
  final Map<String, List<SelectedCourse>> coursesByScope;
}

SelectionSnapshot selectionSnapshotFromCourses(
  List<CourseScope> scopes,
  Map<String, List<SelectedCourse>> coursesByScope, {
  required bool complete,
  String? error,
  Map<String, List<SelectedSubClass>> subClassesByScope = const {},
}) {
  final entries = <CoursePlanEntry>[];
  final seen = <String>{};
  for (final scope in scopes) {
    final list = coursesByScope[courseScopeCacheKey(scope)];
    if (list == null) continue;
    final scopeSubClasses =
        subClassesByScope[courseScopeCacheKey(scope)] ?? const [];
    for (final c in list) {
      final e = selectedPlanEntry(
        scope,
        c,
        subClasses: [
          for (final sub in scopeSubClasses)
            if (sub.parentJxbId == c.sectionJxbId) sub,
        ],
      );
      final dedupe = e.sectionId.isNotEmpty
          ? 'sec:${e.sectionId}'
          : '${e.scopeId}|${e.offerId}|${e.name}|${e.rawTime}';
      if (!seen.add(dedupe)) continue;
      entries.add(e);
    }
  }
  return SelectionSnapshot(
    entries: List.unmodifiable(entries),
    complete: complete,
    error: error,
    coursesByScope: {
      for (final entry in coursesByScope.entries)
        entry.key: List<SelectedCourse>.unmodifiable(entry.value),
    },
  );
}

Future<SelectionSnapshot> loadSelectionSnapshot(
  List<CourseScope> scopes, {
  bool force = false,
}) async {
  final coursesByScope = <String, List<SelectedCourse>>{};
  final subClassesByScope = <String, List<SelectedSubClass>>{};
  final errors = <String>[];
  for (final scope in scopes) {
    try {
      final key = courseScopeCacheKey(scope);
      final list = await ApiClient.I.selectedCourses(scope, force: force);
      coursesByScope[key] = list;
      if (list.any((c) => c.hasSubClasses)) {
        try {
          subClassesByScope[key] = await ApiClient.I.selectedSubClasses(
            scope,
            list,
          );
        } catch (e) {
          errors.add('${scope.name}：${e is ApiError ? e.message : e}');
        }
      }
    } catch (e) {
      errors.add('${scope.name}：${e is ApiError ? e.message : e}');
    }
  }
  return selectionSnapshotFromCourses(
    scopes,
    coursesByScope,
    complete: errors.isEmpty,
    error: errors.isEmpty ? null : errors.join('\n'),
    subClassesByScope: subClassesByScope,
  );
}
