import 'package:campus_core/campus_core.dart';

/// 课程表插件的文案入口。
///
/// 所有给用户看的文字都放在 `packages/plugin_timetable/assets/i18n/zh.json`，
/// 代码里只写 key：文案改字、加语言都不用碰逻辑。
///
/// 缺 key / 没加载时返回 key 本身（见 [PluginI18n.t]），界面上会直接暴露出来，
/// 不会被一个空串悄悄吞掉。
const String kTimetableTextId = 'plugin_timetable';

/// 取一条课程表文案；[args] 替换 `{0}`、`{1}` 这样的占位符。
String tts(String key, [List<Object?> args = const []]) =>
    PluginI18n.t(kTimetableTextId, key, args);
