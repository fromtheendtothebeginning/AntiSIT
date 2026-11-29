import 'package:campus_core/campus_core.dart';

/// 学生评教插件的文案入口：文字都在 `assets/i18n/zh.json`，代码里只写 key。
const String kEvaluateTextId = 'plugin_evaluate';

/// 取一条评教文案；[args] 替换 `{0}`、`{1}` 这样的占位符。缺 key 返回 key 本身。
String eva(String key, [List<Object?> args = const []]) =>
    PluginI18n.t(kEvaluateTextId, key, args);
