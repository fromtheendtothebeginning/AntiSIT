import 'package:campus_core/campus_core.dart';

/// WebView 内核插件的文案入口：文字都在 `assets/i18n/zh.json`，代码里只写 key。
const String kWebViewTextId = 'plugin_webview';

/// 取一条 WebView 内核文案；[args] 替换 `{0}`、`{1}` 这样的占位符。缺 key 返回 key 本身。
String wv(String key, [List<Object?> args = const []]) =>
    PluginI18n.t(kWebViewTextId, key, args);
