import 'package:campus_core/campus_core.dart';

/// 每个页面只保留当前学期的课次。保存课表、修改作息和云端覆盖都会更新 revision。
class TimetableProjection {
  (SemesterTt, int)? _key;
  late List<TtLesson> _lessons;
  TtCourseColumns? _columns;

  List<TtLesson> lessonsFor(SemesterTt tt) {
    final key = (tt, TimetableStore.revision.value);
    if (_key != key) {
      _lessons = ttProjectLessons(tt);
      _columns = null;
      _key = key;
    }
    return _lessons;
  }

  TtCourseColumns columnsFor(SemesterTt tt) {
    final lessons = lessonsFor(tt);
    return _columns ??= TtCourseColumns(lessons);
  }
}
