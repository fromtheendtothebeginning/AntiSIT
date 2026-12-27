import 'package:campus_core/campus_core.dart';

/// DeepSeek 提供商插件的文案入口：文字都在 `assets/i18n/zh.json`，代码里只写 key。
///
/// 提供商插件没有 `init()`（[AiProviderPlugin] 不提供生命周期），文案随包按需读取：
/// 启动只装启用功能插件的资源，AI 设置与提供商选择使用前由注册表补齐全部包。
const String kDeepSeekTextId = 'plugin_ai_deepseek';

/// 取一条 DeepSeek 文案；[args] 替换 `{0}`、`{1}` 这样的占位符。缺 key 返回 key 本身。
String dsx(String key, [List<Object?> args = const []]) =>
    PluginI18n.t(kDeepSeekTextId, key, args);
