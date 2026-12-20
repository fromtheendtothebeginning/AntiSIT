import 'package:campus_core/campus_core.dart';

/// 抢课插件的文案入口：文字都在 `assets/i18n/zh.json`，代码里只写 key。
const String kCourseSelectTextId = 'plugin_course_select';

/// 取一条抢课文案；[args] 替换 `{0}`、`{1}` 这样的占位符。缺 key 返回 key 本身。
String crs(String key, [List<Object?> args = const []]) =>
    PluginI18n.t(kCourseSelectTextId, key, args);

/// 教学班的统一显示名：优先教务原始名称，没有名称时显示真实教学班编号。
String courseSectionLabel(CourseSection section) {
  if (section.name.trim().isNotEmpty) return section.name;
  final number = section.teachingClassNumber;
  return number.isNotEmpty
      ? crs('offer.sectionNumber', [number])
      : crs('offer.sectionFallback');
}
