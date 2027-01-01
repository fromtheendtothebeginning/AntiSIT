import 'package:campus_core/campus_core.dart';

import 'course_grab_manager.dart';
import 'course_select_models.dart';

Future<CampusJson> searchGrabSections(
  CampusJson args,
  CampusWriteRefs refs,
) async {
  final identity = CampusReadSession();
  final query = (args['query'] as String).trim();
  final results = <CampusJson>[];
  final seen = <String>{};
  var count = 0;
  var truncated = false;
  for (final scope in await ApiClient.I.courseScopes(force: true)) {
    if (!identity.isCurrent) throw const CampusReadError('unavailable');
    final offers = await ApiClient.I.courseOffers(
      scope,
      keyword: query,
      force: true,
    );
    if (offers.length == 50) truncated = true;
    for (final offer in offers) {
      if (!identity.isCurrent) throw const CampusReadError('unavailable');
      if (!offer.name.toLowerCase().contains(query.toLowerCase())) continue;
      if (++count > 12) return {'sections': results, 'truncated': true};
      for (final section in await ApiClient.I.courseSections(
        offer,
        force: true,
      )) {
        final entry = targetPlanEntry(scope, offer, section);
        if (section.id.isEmpty || !seen.add(entry.key)) continue;
        if (results.length >= 100) {
          return {'sections': results, 'truncated': true};
        }
        final target = CourseGrabTarget(
          scope: scope,
          offer: offer,
          section: section,
          entry: entry,
        );
        results.add({
          'sectionRef': refs.add(target),
          'scope': scope.name,
          'course': entry.name,
          'section': entry.sectionName,
          'teacher': entry.teacher,
          'time': entry.rawTime,
          'location': entry.location,
          'needsSubClassChoice': target.needsSubClassChoice,
        });
      }
    }
  }
  return {'sections': results, 'truncated': truncated};
}

Future<CampusWritePlan> prepareGrabPlan(
  CampusJson args,
  CampusWriteRefs refs,
) async {
  final target = refs.resolve<CourseGrabTarget>(args['sectionRef']);
  final entry = target.entry;
  final scopes = await ApiClient.I.courseScopes(force: true);
  if (!scopes.any(
    (s) => courseScopeCacheKey(s) == courseScopeCacheKey(target.scope),
  )) {
    throw const CampusReadError('invalid_reference');
  }
  final selected = await loadSelectionSnapshot(scopes, force: true);
  if (!selected.complete) throw const CampusReadError('selection_incomplete');
  void check() {
    final others = [
      ...selected.entries,
      ...CourseGrabManager.instance.activeEntries,
      for (final t in PendingCoursePlan.targets) t.entry,
    ];
    if (others.any(
      (e) => sameCoursePlanCourse(e, entry) || sameCoursePlanSection(e, entry),
    )) {
      throw const CampusReadError('duplicate_course');
    }
    if (conflictsForCourseEntry(entry, others).isNotEmpty) {
      throw const CampusReadError('course_conflict');
    }
  }

  check();
  return CampusWritePlan(
    [
      '${target.scope.name} · ${entry.name} · ${entry.sectionName}',
      entry.teacher,
      entry.rawTime,
      entry.location,
      if (target.needsSubClassChoice) '请在待抢计划中补选子教学班。',
      '仅加入待抢计划，由你在抢课页启动。',
    ].join('\n'),
    (_) async {
      check();
      PendingCoursePlan.targets.add(target);
      return {
        'status': 'planned',
        'started': false,
        'needsSubClassChoice': target.needsSubClassChoice,
      };
    },
  );
}
