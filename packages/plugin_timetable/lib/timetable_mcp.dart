import 'package:campus_core/campus_core.dart';

String _clock(int minute) =>
    '${(minute ~/ 60).toString().padLeft(2, '0')}:${(minute % 60).toString().padLeft(2, '0')}';

Future<CampusWritePlan> prepareTimetableChange(
  CampusJson args,
  CampusWriteRefs refs,
) async {
  final store = TimetableStore.instance;
  if (!store.loaded) await store.load();
  final key =
      args['semester'] ??
      (store.active.isEmpty ? store.semesters.keys.firstOrNull : store.active);
  final tt = store.semesters[key];
  if (tt == null || tt.startDate.isEmpty) {
    throw const CampusReadError('semester_unavailable');
  }
  final revision = TimetableStore.revision.value;
  final lessons = ttProjectLessons(tt);
  final sources = lessons.where(
    (l) => l.lessonKey == args['lessonKey'] && !l.adjusted,
  );
  if (sources.length != 1) throw const CampusReadError('lesson_unavailable');
  final source = sources.single;
  final date = args['targetDate'] as String;
  final parsed = DateTime.tryParse(date);
  final start = args['startMin'] as int;
  final end = args['endMin'] as int;
  final place = args['place'] as String? ?? source.place;
  if (parsed == null ||
      TimetableStore.iso(parsed) != date ||
      start < 0 ||
      start >= end ||
      end > 1439 ||
      (source.dateISO == date &&
          source.startMin == start &&
          source.endMin == end &&
          source.place == place)) {
    throw const CampusReadError('invalid_arguments');
  }
  if (lessons.any(
    (l) =>
        l != source &&
        l.dateISO == date &&
        l.startMin < end &&
        l.endMin > start,
  )) {
    throw const CampusReadError('lesson_conflict');
  }
  final now = DateTime.now();
  final id = 'mcp-${now.microsecondsSinceEpoch}';
  final group = TtCourseChangeGroup(
    id: id,
    name: 'MCP · ${source.name}',
    createdAt: now.millisecondsSinceEpoch,
  );
  final change = TtCourseChange(
    id: id,
    groupId: id,
    kind: 'replace',
    sourceDate: source.dateISO,
    source: TtCourseRef.of(source),
    targetDate: date,
    startMin: start,
    endMin: end,
    place: place,
  );
  // 用课表本身的投影规则验证目标日、原课匹配及调休，避免只停课没有补课。
  final preview = SemesterTt.fromJson(tt.toJson())..courseChanges.add(change);
  final projected = ttProjectLessons(preview);
  if (projected.length != lessons.length ||
      projected.any((l) => l.lessonKey == source.lessonKey) ||
      !projected.any((l) => l.adjustmentId == id && l.dateISO == date)) {
    throw const CampusReadError('lesson_unavailable');
  }
  return CampusWritePlan('AntiSIT 课表 · ${source.name} ${source.teachers}\n'
      '${source.dateISO} ${_clock(source.startMin)}–${_clock(source.endMin)} ${source.place}\n'
      '调整到 $date ${_clock(start)}–${_clock(end)} $place', (_) async {
    if (!identical(store.semesters[key], tt) ||
        TimetableStore.revision.value != revision) {
      throw const CampusReadError('lesson_unavailable');
    }
    tt.courseChangeGroups.add(group);
    tt.courseChanges.add(change);
    try {
      await store.save();
    } catch (_) {
      tt.courseChangeGroups.remove(group);
      tt.courseChanges.remove(change);
      throw const CampusReadError('save_failed');
    }
    return {'status': 'adjusted'};
  });
}
