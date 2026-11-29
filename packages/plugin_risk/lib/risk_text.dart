import 'package:campus_core/campus_core.dart';

/// 风险提醒插件的文案入口：文字（含条款正文）都在 `assets/i18n/zh.json`。
const String kRiskTextId = 'plugin_risk';

/// 取一条风险提醒文案；[args] 替换 `{0}`、`{1}` 这样的占位符。缺 key 返回 key 本身。
String rk(String key, [List<Object?> args = const []]) =>
    PluginI18n.t(kRiskTextId, key, args);
