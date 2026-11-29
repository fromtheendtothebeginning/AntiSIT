import 'package:campus_core/campus_core.dart';

/// InkTheme 的文案入口：文字都在 `assets/i18n/zh.json`，代码里只写 key。
const String kInkThemeTextId = 'plugin_theme_ink';

/// 取一条主题文案；[args] 替换 `{0}`、`{1}` 这样的占位符。缺 key 返回 key 本身。
String ti(String key, [List<Object?> args = const []]) =>
    PluginI18n.t(kInkThemeTextId, key, args);
