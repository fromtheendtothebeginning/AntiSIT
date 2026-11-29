import 'package:campus_core/campus_core.dart';

/// 工具中心插件的文案入口：文字都在 `assets/i18n/zh.json`，代码里只写 key。
const String kToolsTextId = 'plugin_tools';

/// 取一条工具中心文案；[args] 替换 `{0}`、`{1}` 这样的占位符。缺 key 返回 key 本身。
String tl(String key, [List<Object?> args = const []]) =>
    PluginI18n.t(kToolsTextId, key, args);
