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

/// 已选课程页的状态筛选；仅用于展示合并后的最终条目。
enum SelectedCourseStatusFilter { all, accepted, pending, rejected, unknown }

bool selectedCourseMatchesStatus(
  SelectedCourseEntry entry,
  SelectedCourseStatusFilter filter,
) {
  return switch (filter) {
    SelectedCourseStatusFilter.all => true,
    SelectedCourseStatusFilter.accepted =>
      entry.state == CourseEnrollmentState.accepted,
    SelectedCourseStatusFilter.pending =>
      entry.state == CourseEnrollmentState.pending,
    SelectedCourseStatusFilter.rejected =>
      entry.state == CourseEnrollmentState.rejected,
    SelectedCourseStatusFilter.unknown =>
      entry.state == CourseEnrollmentState.unknown,
  };
}

/// 按状态过滤已经合并去重的条目；不改变顺序、状态或退课资格。
List<SelectedCourseEntry> filterSelectedCourseEntries(
  Iterable<SelectedCourseEntry> entries,
  SelectedCourseStatusFilter filter,
) => filter == SelectedCourseStatusFilter.all
    ? List.unmodifiable(entries)
    : List.unmodifiable(
        entries.where((e) => selectedCourseMatchesStatus(e, filter)),
      );

/// 一次强刷的全量结果。已选轮次与筛除查询分别保留结果和错误：
/// 任一来源失败只降级该来源，页面仍可展示另一个成功来源并保持只读。
class SelectedCoursesOverview {
  const SelectedCoursesOverview({
    required this.active,
    required this.rejected,
    this.scopeErrors = const [],
    this.screenedError,
  });

  final List<SelectedCourseEntry> active;
  final List<SelectedCourse> rejected;
  final List<String> scopeErrors;
  final String? screenedError;

  List<SelectedCourseEntry> get entries =>
      mergeSelectedCourseEntries(active: active, rejected: rejected);

  bool get complete => scopeErrors.isEmpty && screenedError == null;

  bool get readOnly => !complete;

  String get errorSummary => [
    if (scopeErrors.isNotEmpty) scopeErrors.join('；'),
    if (screenedError != null) '被筛课程：$screenedError',
  ].join('\n');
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
/// 两个来源并发请求、互不取消：轮次失败保留其余成功轮次，筛除失败只清空
/// 被筛结果并记录错误，成功来源的数据不会被另一个失败抹掉。
Future<SelectedCoursesOverview> loadSelectedCoursesOverview(
  List<CourseScope> scopes,
) async {
  final active = <SelectedCourseEntry>[];
  final errors = <String>[];
  var rejected = const <SelectedCourse>[];
  String? screenedError;
  Future<void> loadActive() => Future.wait([
    for (final scope in scopes)
      () async {
        try {
          final rows = await ApiClient.I.selectedCourses(scope, force: true);
          for (final row in rows) {
            active.add(SelectedCourseEntry(scope: scope, course: row));
          }
        } catch (e) {
          errors.add('${scope.name}：${_errorText(e)}');
        }
      }(),
  ]);
  Future<void> loadRejected() async {
    try {
      rejected = await ApiClient.I.screenedOutCourses();
    } catch (e) {
      screenedError = _errorText(e);
    }
  }

  await Future.wait([loadActive(), loadRejected()]);
  return SelectedCoursesOverview(
    active: List.unmodifiable(active),
    rejected: rejected,
    scopeErrors: List.unmodifiable(errors),
    screenedError: screenedError,
  );
}
