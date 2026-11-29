import 'package:campus_core/campus_core.dart';

/// 宿主（根包 [campus_service]）的文案入口：界面文字都在 `assets/i18n/zh.json`，
/// 代码里只写 key（改字 / 加语言都不用碰逻辑）。
///
/// 宿主的启动**早于**任何插件：这里的文案由启动流程自己读（见 [loadHostText]，
/// boot_page 的第一步），不依赖插件的 `init()`，也不进 `PluginRegistry.load()`
/// 的插件预加载——那是给插件包的。
const String kHostTextId = 'campus_service';

/// 取一条宿主文案；[args] 替换 `{0}`、`{1}` 这样的占位符。
///
/// 没加载 / 没有这个 key 时返回 key 本身（见 [PluginI18n.t]），界面上会露出
/// 可疑的 key 而不是白屏。
String ht(String key, [List<Object?> args = const []]) =>
    PluginI18n.t(kHostTextId, key, args);

/// 宿主文案表在工程里的位置：根工程的 `assets/i18n/`，不是插件那种
/// `packages/<包名>/assets/i18n/`。不显式传路径就会整屏露出 key。
const String kHostTextAsset = 'assets/i18n/zh.json';

/// 读宿主自己的文案表：启动流程最前面调一次（重复调用不重复读盘）。
Future<void> loadHostText() =>
    PluginI18n.load(kHostTextId, assetPath: kHostTextAsset);
