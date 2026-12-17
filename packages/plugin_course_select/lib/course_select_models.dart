import 'package:campus_core/campus_core.dart';

/// 一个已解析出课程/教学班对象的待抢目标：执行器提交和预览都基于它。
class CourseGrabTarget {
  const CourseGrabTarget({
    required this.scope,
    required this.offer,
    required this.section,
    required this.entry,
  });

  final CourseScope scope;
  final CourseOffer offer;
  final CourseSection section;
  final CoursePlanEntry entry;

  CourseGrabTarget withSection(CourseSection s) => CourseGrabTarget(
    scope: scope,
    offer: offer,
    section: s,
    entry: targetPlanEntry(scope, offer, s),
  );
}

String _sectionKeyOf(SelectedCourse c) => c.sectionId.isNotEmpty
    ? c.sectionId
    : (c.id.isNotEmpty ? c.id : c.courseId);

/// 已选课程接口的一行 → 计划条目（时间来自已选接口原样给的字段）。
CoursePlanEntry selectedPlanEntry(CourseScope scope, SelectedCourse c) {
  final sid = _sectionKeyOf(c);
  final meetings = parseCourseMeetings(c.time);
  return CoursePlanEntry(
    key: 'selected:${scope.id}|$sid|${c.name}',
    scopeId: scope.id,
    offerId: c.courseId,
    sectionId: sid,
    name: c.name,
    teacher: c.teacher,
    location: c.location,
    credit: c.credit,
    rawTime: c.time,
    meetings: meetings,
    kind: CoursePlanKind.selected,
  );
}

/// 可选教学班 → 待抢计划条目。
CoursePlanEntry targetPlanEntry(
  CourseScope scope,
  CourseOffer offer,
  CourseSection section,
) {
  final rawTime = section.time.isNotEmpty ? section.time : offer.time;
  final location = section.location.isNotEmpty
      ? section.location
      : offer.location;
  final teacher = section.teacher.isNotEmpty ? section.teacher : offer.teacher;
  return CoursePlanEntry(
    key: 'target:${scope.id}|${offer.id}|${section.id}',
    scopeId: scope.id,
    offerId: offer.id,
    sectionId: section.id,
    name: offer.name,
    sectionName: section.name,
    teacher: teacher,
    location: location,
    credit: offer.credit,
    rawTime: rawTime,
    meetings: parseCourseMeetings(rawTime),
    kind: CoursePlanKind.target,
  );
}

/// 一次已选状态读取的结果：任一轮次失败都算不完整（一键计划必须等它成功）。
class SelectionSnapshot {
  const SelectionSnapshot({
    required this.entries,
    required this.complete,
    this.error,
  });

  final List<CoursePlanEntry> entries;
  final bool complete;
  final String? error;
}

Future<SelectionSnapshot> loadSelectionSnapshot(
  List<CourseScope> scopes,
) async {
  final entries = <CoursePlanEntry>[];
  final errors = <String>[];
  final seen = <String>{};
  for (final scope in scopes) {
    try {
      final list = await ApiClient.I.selectedCourses(scope);
      for (final c in list) {
        final e = selectedPlanEntry(scope, c);
        final dedupe = e.sectionId.isNotEmpty
            ? 'sec:${e.sectionId}'
            : '${e.scopeId}|${e.offerId}|${e.name}|${e.rawTime}';
        if (!seen.add(dedupe)) continue;
        entries.add(e);
      }
    } catch (e) {
      errors.add('${scope.name}：${e is ApiError ? e.message : e}');
    }
  }
  return SelectionSnapshot(
    entries: List.unmodifiable(entries),
    complete: errors.isEmpty,
    error: errors.isEmpty ? null : errors.join('\n'),
  );
}
