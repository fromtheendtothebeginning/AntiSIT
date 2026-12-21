import 'package:campus_core/campus_core.dart';

import 'course_select_text.dart';

/// 下学期可能已发布的个人课表来源（教务按周查询）。
typedef TimetableWeekReader =
    Future<Map<String, dynamic>> Function(String xnm, String xqm, int week);

/// 按日期推算“下学期”：第一学期之后是第二学期，第二学期之后是下一学年第一学期。
(String, String) nextSemesterAfter(DateTime now) {
  final (year, term) = AppState.inferSemester(now);
  if (term == '3') return (year, '12');
  final y = int.tryParse(year);
  return (y == null ? '${now.year}' : '${y + 1}', '3');
}

bool _noPublishedTimetable(ApiError error) {
  final message = error.message;
  return message.contains('没有课表') || message.contains('no timetable');
}

/// 读取推算的下学期已发布个人课表并转换为只读周预览。
///
/// 第一周的“没有课表”表示学校尚未发布该学期数据，返回 null；网络、登录或
/// 解析失败仍抛出，不能把请求失败说成“没有课表”。没有发布数据之外的空周
/// 不终止读取，因为课程可能从更晚的周次开始。不写课表本地数据或计划缓存。
Future<TimetablePreviewData?> loadNextSemesterPreview({
  DateTime? now,
  TimetableWeekReader? readWeek,
}) async {
  final (xnm, xqm) = nextSemesterAfter(now ?? DateTime.now());
  final read = readWeek ?? ApiClient.I.timetableWeek;
  final courses = <TimetablePreviewCourse>[];
  var maxWeek = 0;
  for (var week = 1; week <= kCoursePlanMaxWeeks; week++) {
    Map<String, dynamic> resp;
    try {
      resp = await read(xnm, xqm, week);
    } on ApiError catch (e) {
      if (_noPublishedTimetable(e)) break;
      rethrow;
    }
    final raw = resp['courses'];
    if (raw is! List) {
      throw ApiError('下学期课表返回格式不完整');
    }
    final rows = raw.whereType<Map>();
    var added = false;
    for (final row in rows) {
      String text(String key) => '${row[key] ?? ''}'.trim();
      final name = text('name');
      if (name.isEmpty) continue;
      final day = int.tryParse('${row['day'] ?? ''}');
      final start = int.tryParse('${row['slotStart'] ?? ''}');
      final end = int.tryParse('${row['slotEnd'] ?? ''}');
      if (day == null ||
          day < 0 ||
          day > 6 ||
          start == null ||
          end == null ||
          start < 0 ||
          end < start ||
          end >= 11) {
        continue;
      }
      final code = text('code');
      final clazz = text('clazz');
      final place = text('place');
      final teachers = text('teachers');
      final id = 'official-$xnm-$xqm-$week-${courses.length}';
      courses.add(
        TimetablePreviewCourse(
          id: id,
          name: name,
          sectionName: clazz,
          place: place,
          teachers: teachers,
          code: code,
          kind: 'official',
          courseKey: '$code|$clazz|$name',
          day: day,
          startSlot: start,
          endSlot: end,
          weeks: {week},
          weeksInferred: false,
        ),
      );
      added = true;
    }
    if (added && week > maxWeek) maxWeek = week;
  }
  if (courses.isEmpty) return null;
  final y = int.tryParse(xnm);
  final nextYear = y == null ? '?' : '${y + 1}';
  final termName = xqm == '3'
      ? crs('preview.nextSemesterFirst')
      : crs('preview.nextSemesterSecond');
  return TimetablePreviewData(
    title: crs('preview.nextSemesterTitle', [xnm, nextYear, termName]),
    weekCount: maxWeek.clamp(1, kCoursePlanMaxWeeks),
    courses: List.unmodifiable(courses),
  );
}
