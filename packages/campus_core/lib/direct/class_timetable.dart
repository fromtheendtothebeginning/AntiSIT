/// 正方教务 9.0「班级推荐课表」（kbdy/bjkbdy_cxBjKb）的响应模型与纯解析。
///
/// 该接口按行政班返回整班推荐课程，而不是学生已经选上的个人课表。
library;

import '../core_text.dart';
import '../api_error.dart';

/// 班级推荐课表中的一行（一门课的一个上课安排）。
class ClassRecommendedCourse {
  const ClassRecommendedCourse({
    required this.name,
    required this.courseCode,
    this.courseCodeId = '',
    required this.teacher,
    required this.weekday,
    required this.weekdayName,
    required this.periods,
    required this.weeks,
    required this.location,
    required this.teachingClassId,
    required this.teachingClassNumber,
    required this.category,
  });

  final String name;
  final String courseCode;
  final String courseCodeId;
  final String teacher;
  final int? weekday;
  final String weekdayName;
  final String periods;
  final String weeks;
  final String location;
  final String teachingClassId;
  final String teachingClassNumber;
  final String category;
}

String _text(Map<dynamic, dynamic> row, String key) {
  final value = row[key];
  return value == null ? '' : '$value'.trim();
}

/// 解析 `bjkbdy_cxBjKb.html` 的 JSON。缺少 `kbList` 视为解析失败，空课表仍合法。
List<ClassRecommendedCourse> parseClassRecommendedTimetable(Object? json) {
  if (json is! Map || json['kbList'] is! List) {
    throw ApiError(coreT('campus.jwxt.classTimetableParseFailed'));
  }
  final out = <ClassRecommendedCourse>[];
  for (final raw in json['kbList'] as List) {
    if (raw is! Map) continue;
    final name = _text(raw, 'kcmc');
    if (name.isEmpty) continue;
    final weekday = int.tryParse(_text(raw, 'xqj'));
    out.add(
      ClassRecommendedCourse(
        name: name,
        courseCode: _text(raw, 'kch'),
        courseCodeId: _text(raw, 'kch_id'),
        teacher: _text(raw, 'xm'),
        weekday: weekday,
        weekdayName: _text(raw, 'xqjmc'),
        periods: _text(raw, 'jcs'),
        weeks: _text(raw, 'zcd'),
        location: _text(raw, 'cdmc'),
        teachingClassId: _text(raw, 'jxb_id'),
        teachingClassNumber: _text(raw, 'jxbmc'),
        category: _text(raw, 'kclbmc'),
      ),
    );
  }
  return out;
}
