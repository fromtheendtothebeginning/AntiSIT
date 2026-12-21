import 'json_num.dart';

/// 课表预览的只读数据：只含周次/星期/节次，不含学期日期与调休。
class TimetablePreviewData {
  const TimetablePreviewData({
    required this.title,
    required this.weekCount,
    required this.courses,
    this.inferredWeeks = false,
  });

  final String title;
  final int weekCount;
  final List<TimetablePreviewCourse> courses;

  /// 是否有些课程缺少周次、按默认全周推算。
  final bool inferredWeeks;

  Map<String, dynamic> toJson() => {
    'title': title,
    'weekCount': weekCount,
    'courses': [for (final c in courses) c.toJson()],
    'inferredWeeks': inferredWeeks,
  };

  factory TimetablePreviewData.fromJson(
    Map<String, dynamic> json,
  ) => TimetablePreviewData(
    title:
        '${json['title'] == null || json['title'] == '抢课预览' ? '课表预览' : json['title']}',
    weekCount: asInt(json['weekCount']) ?? 1,
    courses: [
      if (json['courses'] is List)
        for (final raw in json['courses'] as List)
          if (raw is Map)
            TimetablePreviewCourse.fromJson(raw.cast<String, dynamic>()),
    ],
    inferredWeeks: json['inferredWeeks'] == true,
  );
}

/// 预览里的一条上课时段（同一门课的不同时段拆成多条）。
class TimetablePreviewCourse {
  const TimetablePreviewCourse({
    required this.id,
    required this.name,
    required this.sectionName,
    required this.place,
    required this.teachers,
    required this.code,
    required this.kind,
    required this.day,
    required this.startSlot,
    required this.endSlot,
    required this.weeks,
    required this.weeksInferred,
    this.courseKey = '',
  });

  final String id;
  final String name;
  final String sectionName;
  final String place;
  final String teachers;
  final String code;

  /// selected / target / attached。
  final String kind;
  final int day;
  final int startSlot;
  final int endSlot;
  final Set<int> weeks;
  final bool weeksInferred;

  /// 同一条计划项（课程/教学班）的归组标识；旧缓存数据可能为空。
  final String courseKey;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'sectionName': sectionName,
    'place': place,
    'teachers': teachers,
    'code': code,
    'kind': kind,
    'day': day,
    'startSlot': startSlot,
    'endSlot': endSlot,
    'weeks': weeks.toList()..sort(),
    'weeksInferred': weeksInferred,
    'courseKey': courseKey,
  };

  factory TimetablePreviewCourse.fromJson(Map<String, dynamic> json) =>
      TimetablePreviewCourse(
        id: '${json['id'] ?? ''}',
        name: '${json['name'] ?? ''}',
        sectionName: '${json['sectionName'] ?? ''}',
        place: '${json['place'] ?? ''}',
        teachers: '${json['teachers'] ?? ''}',
        code: '${json['code'] ?? ''}',
        kind: '${json['kind'] ?? 'selected'}',
        day: asInt(json['day']) ?? 0,
        startSlot: asInt(json['startSlot']) ?? 0,
        endSlot: asInt(json['endSlot']) ?? 0,
        weeks: {
          for (final w
              in (json['weeks'] is List ? json['weeks'] as List : const []))
            if (asInt(w) != null) asInt(w)!,
        },
        weeksInferred: json['weeksInferred'] == true,
        courseKey: '${json['courseKey'] ?? ''}',
      );
}
