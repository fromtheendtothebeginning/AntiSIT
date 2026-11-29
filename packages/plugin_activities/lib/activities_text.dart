import 'package:campus_core/campus_core.dart';

/// 二课活动插件的文案入口：文字都在 `assets/i18n/zh.json`，代码里只写 key。
const String kActivitiesTextId = 'plugin_activities';

/// 取一条二课文案；[args] 替换 `{0}`、`{1}` 这样的占位符。缺 key 返回 key 本身。
String act(String key, [List<Object?> args = const []]) =>
    PluginI18n.t(kActivitiesTextId, key, args);
