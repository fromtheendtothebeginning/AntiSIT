import 'package:campus_core/plugin_i18n.dart';

/// campus_core（契约层）的文案入口。
///
/// 界面文案都放在 [`packages/campus_core/assets/i18n/zh.json`]，代码里只写 key：
/// 改字、加语言都不用碰逻辑。缺 key / 没加载时返回 key 本身
/// （见 [PluginI18n.t]），界面上会直接暴露出来，不会被空串悄悄吞掉。
const String kCoreTextId = 'campus_core';

/// 取一条契约层文案；[args] 替换 `{0}`、`{1}` 这样的占位符。
String coreT(String key, [List<Object?> args = const []]) =>
    PluginI18n.t(kCoreTextId, key, args);
