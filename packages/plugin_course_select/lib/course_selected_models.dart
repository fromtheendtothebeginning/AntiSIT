import 'package:campus_core/campus_core.dart';

/// 统一的已选课程行：保留所在轮次用于安全退课，不按轮次分组展示。
class SelectedCourseEntry {
  const SelectedCourseEntry({this.scope, required this.course});

  final CourseScope? scope;
  final SelectedCourse course;

  CourseEnrollmentState get state => course.enrollmentState;

  /// 仅「选上 / 待选」且带教务当前凭证时可退课；被筛、未知状态与只读降级均禁止。
  bool get canDrop {
    final s = state;
    return scope != null &&
        (s == CourseEnrollmentState.accepted ||
            s == CourseEnrollmentState.pending) &&
        course.canDrop;
  }
}

/// 一次强刷的全量结果；scopeErrors 非空表示只读降级（成功轮次仍可展示）。
class SelectedCoursesOverview {
  const SelectedCoursesOverview({
    required this.entries,
    this.scopeErrors = const [],
  });

  final List<SelectedCourseEntry> entries;
  final List<String> scopeErrors;

  bool get readOnly => scopeErrors.isNotEmpty;
}

String _norm(String value) => value.trim().toUpperCase();

String _sectionNameOf(SelectedCourse c) => _norm(c.raw['jxbmc'] ?? '');

int _stateRank(CourseEnrollmentState state) => switch (state) {
  CourseEnrollmentState.accepted => 3,
  CourseEnrollmentState.pending => 2,
  CourseEnrollmentState.unknown => 1,
  CourseEnrollmentState.rejected => 0,
};

/// 合并已选列表与专门筛除查询。
/// * 同一教学班只留状态证据更强的一行（选上 > 待选 > 未知）。
/// * 已选/待选行能按课程代码 + 教学班名称关联到某条筛除记录时，隐藏旧筛除历史。
/// * 关联证据不足的筛除记录保留，不靠课程名相似或省略 ID 猜测。
List<SelectedCourseEntry> mergeSelectedCourseEntries({
  required Iterable<SelectedCourseEntry> active,
  required Iterable<SelectedCourse> rejected,
}) {
  final out = <SelectedCourseEntry>[];
  final indexByKey = <String, int>{};
  for (final entry in active) {
    final c = entry.course;
    final section = c.sectionJxbId.trim();
    final key = section.isNotEmpty
        ? 'sec:${_norm(section)}'
        : 'fallback:${_norm(c.courseId)}|${_sectionNameOf(c)}|${_norm(c.name)}';
    final at = indexByKey[key];
    if (at == null) {
      indexByKey[key] = out.length;
      out.add(entry);
    } else if (_stateRank(entry.state) > _stateRank(out[at].state)) {
      out[at] = entry;
    }
  }
  final seenRejected = <String>{};
  for (final r in rejected) {
    final rCode = _norm(r.courseId);
    final rSection = _sectionNameOf(r);
    final sameActive =
        rCode.isNotEmpty &&
        rSection.isNotEmpty &&
        out.any((e) {
          final a = e.course;
          return _norm(a.courseId) == rCode && _sectionNameOf(a) == rSection;
        });
    if (sameActive) continue;
    final key = '$rCode|$rSection|${_norm(r.name)}';
    if (!seenRejected.add(key)) continue;
    out.add(SelectedCourseEntry(course: r));
  }
  return List.unmodifiable(out);
}

String _errorText(Object e) => e is ApiError ? e.message : '$e';

/// 每次进入/刷新都强刷所有轮次已选与专门筛除结果，不读 15 秒缓存。
/// 筛除接口失败直接抛出（整页错误，不能用旧列表假装状态完整）；
/// 单个轮次失败则保留其余成功轮次并标记只读降级。
Future<SelectedCoursesOverview> loadSelectedCoursesOverview(
  List<CourseScope> scopes,
) async {
  final rejected = await ApiClient.I.screenedOutCourses();
  final active = <SelectedCourseEntry>[];
  final errors = <String>[];
  for (final scope in scopes) {
    try {
      final rows = await ApiClient.I.selectedCourses(scope, force: true);
      for (final row in rows) {
        active.add(SelectedCourseEntry(scope: scope, course: row));
      }
    } catch (e) {
      errors.add('${scope.name}：${_errorText(e)}');
    }
  }
  return SelectedCoursesOverview(
    entries: mergeSelectedCourseEntries(active: active, rejected: rejected),
    scopeErrors: List.unmodifiable(errors),
  );
}
