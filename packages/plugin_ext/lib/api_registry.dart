import 'cordis_bundle.dart' show CordisManifest;

import 'extension_item.dart' show compareVersions;

/// 拓展对外暴露的接口登记（预留）：接口实现留在提供方拓展自己的 main.js 里；
/// 本文件只描述「谁能提供什么」与查表规则。当前仅市场安装/更新时登记、卸载时撤销，
/// 运行时跨拓展调用与消费方降级尚未接入。
class ExtApiEntry {
  const ExtApiEntry({
    required this.extId,
    required this.name,
    required this.reference,
  });

  /// 提供方拓展 id（= 它的 ext.json id）。
  final String extId;

  /// 接口名（与市场目录条目 `api` 里声明的名字一致）。
  final String name;

  /// 预留的宿主调用引用（形如 `ext.<id>.<api>`）；当前 ExtBridge 尚未按它分发调用。
  final String reference;

  @override
  String toString() => '$name（$extId）';
}

/// 依赖插件接口的内存登记表：只记录当前进程里由市场安装/更新登记过的接口，
/// 不是启动时的全量快照；目前没有生产代码按名字消费。
class ExtApiRegistry {
  ExtApiRegistry();

  /// 进程内默认实例；启动流程不会替换它，测试里会重置为干净实例。
  static ExtApiRegistry I = ExtApiRegistry();

  final Map<String, ExtApiEntry> _entries = {};

  /// 当前进程内存里已登记的接口（按名字去重）。
  List<ExtApiEntry> get entries => List.unmodifiable(_entries.values);

  /// 某个拓展在当前登记表里的接口名。
  List<String> apisOf(String extId) => [
    for (final e in _entries.values)
      if (e.extId == extId) e.name,
  ];

  /// 按名字查当前登记表；找不到返回 null。目前只有测试调用，尚未接入运行时消费方。
  ExtApiEntry? byName(String name) => _entries[name.trim()];

  /// 登记一个接口（同名覆盖：更新拓展 = 换登记）。
  void register(ExtApiEntry entry) {
    final name = entry.name.trim();
    if (name.isEmpty) return;
    _entries[name] = entry;
  }

  /// 撤销某个拓展登记的全部接口（卸载时调用；不会触发其他拓展的状态变化）。
  void unregisterOwner(String extId) {
    _entries.removeWhere((_, e) => e.extId == extId);
  }

  void clear() => _entries.clear();
}

/// 从拓展清单登记它声明的接口（目前由市场安装/更新后调用；启动恢复、ZIP 导入和内置拓展不走这里）。
void registerManifestApis(CordisManifest manifest) {
  for (final name in manifest.api) {
    ExtApiRegistry.I.register(ExtApiEntry(
      extId: manifest.id,
      name: name,
      reference: 'ext.${manifest.id}.$name',
    ));
  }
}

/// 返回 `required` 中当前登记表里找不到的接口名；纯查询辅助，尚未接入安装或运行时校验。
List<String> missingApisFor({
  required List<String> required,
  required ExtApiRegistry registry,
}) => [
  for (final name in required)
    if (registry.byName(name) == null) name,
];

/// 纯函数版本门（目前仅测试使用）；安装计划的版本检查在
/// `market/ext_dependency_plan.dart` 里直接比较版本。
bool satisfiesDependencyVersion({
  required String installedVersion,
  required String required,
}) {
  if (required.isEmpty) return true;
  if (installedVersion.isEmpty) return false;
  return compareVersions(installedVersion, required) >= 0;
}
