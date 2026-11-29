import 'package:campus_core/campus_core.dart';

/// 拓展插件的文案入口：文字都在 `assets/i18n/zh.json`，代码里只写 key。
///
/// 前缀用 `etx` 而不是 `ext`：包里有 `final ext = p.extension(name)` 这样的局部变量，
/// 同名函数会撞成 `invocation_of_non_function_expression`。
const String kExtTextId = 'plugin_ext';

/// 取一条拓展文案；[args] 替换 `{0}`、`{1}` 这样的占位符。缺 key 返回 key 本身。
String etx(String key, [List<Object?> args = const []]) =>
    PluginI18n.t(kExtTextId, key, args);
