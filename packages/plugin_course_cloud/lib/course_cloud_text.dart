import 'package:campus_core/campus_core.dart';

/// 流体云课程通知插件的文案入口：文字都在 `assets/i18n/zh.json`，代码里只写 key。
const String kCourseCloudTextId = 'plugin_course_cloud';

/// 取一条课程通知文案；[args] 替换 `{0}`、`{1}` 这样的占位符。缺 key 返回 key 本身。
String cc(String key, [List<Object?> args = const []]) =>
    PluginI18n.t(kCourseCloudTextId, key, args);
