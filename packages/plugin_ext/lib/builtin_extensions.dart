import 'extension_item.dart';
import 'ext_text.dart';

/// **编译前固定的拓展**：发行方在这里加，随包一起发布（用户端当「内置」：不能删改）。
///
/// 它们不落盘（用户的清单里没有），改完清单升级 App 就生效；内置 Cordis 拓展的
/// `url` 写成 `asset:<main.js 的 asset key>`，文件放在 `assets/builtin/<name>/`。
///
/// 名字与简介走文案表，所以这是一份**清单定义**（不含文案）；[kBuiltinExtensions]
/// 每次按当前语言取一次，读不到文案时退回 key（不会白屏）。
const List<ExtensionItem> _builtinDefs = [
  ExtensionItem(
    id: 'builtin.workshop',
    name: '',
    url: 'asset:packages/plugin_ext/assets/builtin/workshop/main.js',
    bundled: true,
    builtin: true,
    runtime: ExtensionItem.runtimeCordis,
    version: '1.2.0',
    // files：从「技能」面板导入 SKILL.md / 粘贴文本要用文件选择器；
    // voice：输入框旁边的麦克风（系统识别的结果只回填输入框）；
    // clipboard：MCP 面板的「粘贴配置」要读一次剪贴板（读取时会再弹一次确认）
    permissions: ['storage', 'ai', 'files', 'voice', 'clipboard'],
  ),
  ExtensionItem(
    id: 'builtin.couple-timetable',
    name: '',
    url: 'asset:packages/plugin_ext/assets/builtin/couple_timetable/main.js',
    bundled: true,
    builtin: true,
    runtime: ExtensionItem.runtimeCordis,
    version: '1.0.0',
    icon: 'line:favorite',
    // timetable：读当前学期课表；couple：配对并同步课表快照；
    // camera：扫描配对二维码；storage：记住本机上次看到的配对状态。
    permissions: ['storage', 'timetable', 'couple', 'camera'],
  ),
];

/// 内置拓展的名字 / 简介文案 key（按 id 取；缺项退回拓展工坊的 key，不会白屏）。
const Map<String, (String, String)> _builtinTextKeys = {
  'builtin.workshop': ('ext.workshop.name', 'ext.workshop.desc'),
  'builtin.couple-timetable': ('ext.couple.name', 'ext.couple.desc'),
};

/// 内置拓展清单：名字 / 简介在取出时才查文案表（缺 key 显示 key 本身）。
///
/// 名字沿用 `kBuiltinExtensions`：测试与清单代码都按它引用；它是 getter 而不是
/// const 列表，因为文案要等 `PluginI18n.load` 之后才读得到。
List<ExtensionItem> get kBuiltinExtensions => [
  for (final e in _builtinDefs)
    e.withCard(
      name: etx(_builtinTextKeys[e.id]?.$1 ?? 'ext.workshop.name'),
      desc: etx(_builtinTextKeys[e.id]?.$2 ?? 'ext.workshop.desc'),
    ),
];
