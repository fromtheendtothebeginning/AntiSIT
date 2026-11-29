import 'package:campus_core/campus_core.dart';

/// OpenCode Go 提供商插件的文案入口：文字都在 `assets/i18n/zh.json`，代码里只写 key。
///
/// 提供商插件没有 `init()`（[AiProviderPlugin] 不提供生命周期），文案表由
/// `PluginRegistry.load()` 的 `loadAllPluginTexts()` 按包名统一预加载。
const String kOpenCodeGoTextId = 'plugin_ai_opencode_go';

/// 取一条文案；[args] 替换 `{0}`、`{1}` 这样的占位符。缺 key 返回 key 本身。
String ocg(String key, [List<Object?> args = const []]) =>
    PluginI18n.t(kOpenCodeGoTextId, key, args);
