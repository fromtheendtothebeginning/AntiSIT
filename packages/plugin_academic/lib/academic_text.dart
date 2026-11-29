import 'package:campus_core/campus_core.dart';

/// 学业情况插件的文案入口：文字都在 `assets/i18n/zh.json`，代码里只写 key。
const String kAcademicTextId = 'plugin_academic';

/// 取一条学业情况文案；[args] 替换 `{0}`、`{1}` 这样的占位符。缺 key 返回 key 本身。
String ac(String key, [List<Object?> args = const []]) =>
    PluginI18n.t(kAcademicTextId, key, args);
