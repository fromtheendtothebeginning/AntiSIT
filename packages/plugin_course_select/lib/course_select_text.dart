import 'package:campus_core/campus_core.dart';

/// 抢课插件的文案入口：文字都在 `assets/i18n/zh.json`，代码里只写 key。
const String kCourseSelectTextId = 'plugin_course_select';

/// 取一条抢课文案；[args] 替换 `{0}`、`{1}` 这样的占位符。缺 key 返回 key 本身。
String crs(String key, [List<Object?> args = const []]) =>
    PluginI18n.t(kCourseSelectTextId, key, args);

/// 教学班的统一显示名：优先教务原始名称，没有名称时显示真实教学班编号。
String _sectionLabel(String name, String number) {
  if (name.trim().isNotEmpty) return name;
  final normalizedNumber = number.trim();
  return normalizedNumber.isNotEmpty
      ? crs('offer.sectionNumber', [normalizedNumber])
      : crs('offer.sectionFallback');
}

/// 传入课程行可在旧页面缓存缺少 jxbmc 时补回同一 jxb_id 的真实教学班序号。
String courseSectionLabel(CourseSection section, {CourseOffer? offer}) =>
    _sectionLabel(
      section.teachingClassName,
      section.teachingClassNumberFor(offer),
    );

/// 已选课程使用同一套教学班命名规则，编号不是退课提交令牌。
String selectedCourseSectionLabel(SelectedCourse course) =>
    _sectionLabel(course.teachingClassName, course.teachingClassNumber);
