/// 抢课预览课表的只读数据：只含周次/星期/节次，不含学期日期与调休。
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
}
