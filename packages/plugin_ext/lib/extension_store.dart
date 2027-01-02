import 'dart:convert';
import 'dart:io';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ext_consent.dart';
import 'ext_keys.dart';
import 'ext_notification.dart';
import 'ext_secrets.dart';
import 'extension_item.dart';
import 'ext_text.dart';

/// 拓展清单 + 每个拓展自己的键值存储。
///
/// 清单全部来自用户（`plugin.ext.items`）；每个拓展的键值数据在 `plugin.ext.data.<id>.*`，
/// 解压文件在 `<文档目录>/ext/<id>/`。
class ExtensionStore extends ChangeNotifier {
  ExtensionStore();

  /// 宿主启动时换成真实实例；测试里换成干净的（与 `PluginRegistry.I` 同一个套路）。
  static ExtensionStore I = ExtensionStore();

  static const String _kItems = 'plugin.ext.items';
  static const String _kOrder = 'plugin.ext.order';
  static const String _kSizes = 'plugin.ext.sizes';
  static const String _kHideUrls = 'plugin.ext.hide_urls';
  static const String _kDataPrefix = 'plugin.ext.data.';

  /// 改过 id 的拓展（旧 → 新）。旧 id 下的键值数据、授权记录、卡片排序与尺寸在
  /// [load] 时一次性搬到新 id 下；搬完旧键就没了，重复启动不会再搬。
  static const Map<String, String> _renamedIds = {
    'builtin.workshop': 'anticraft.workshop',
  };

  List<ExtensionItem> _items = [];
  bool _legacyKeysMigrated = false;

  /// 卡片的自定义排序（按拓展 id 记）：空 = 默认顺序（按添加先后）。
  List<String> _order = [];

  /// 卡片的自定义尺寸（按拓展 id 记）：空 = 全部默认 2x3。
  Map<String, GridCardSize> _sizes = <String, GridCardSize>{};

  /// 当前的拓展清单（副本，外部改不动），按 [_order] 排。
  List<ExtensionItem> get items => List.unmodifiable(_applyOrder(_items));

  /// 按 [_order] 重排：排过的在前（按存的先后），没排过的保持原顺序接在后面。
  List<ExtensionItem> _applyOrder(List<ExtensionItem> all) {
    if (_order.isEmpty) return all;
    final pos = {for (var i = 0; i < _order.length; i++) _order[i]: i};
    final ordered = [
      for (final e in all)
        if (pos.containsKey(e.id)) e,
    ]..sort((a, b) => pos[a.id]!.compareTo(pos[b.id]!));
    return [
      ...ordered,
      for (final e in all)
        if (!pos.containsKey(e.id)) e,
    ];
  }

  /// 保存自定义排序（按显示顺序传 id）；传空 = 恢复默认顺序。
  Future<void> setOrder(List<String> ids) async {
    _order = List.unmodifiable(ids);
    final sp = await SharedPreferences.getInstance();
    if (ids.isEmpty) {
      await sp.remove(_kOrder);
    } else {
      await sp.setStringList(_kOrder, ids);
    }
    notifyListeners();
  }

  /// 拓展卡片的网格尺寸：没改过就是默认的 2x3。
  GridCardSize sizeOf(String id) => _sizes[id] ?? GridCardSize.standard;

  /// 是否有用户改过尺寸的拓展卡片（排序页据此决定要不要露出「重置大小」）。
  bool get hasCustomSizes => _sizes.isNotEmpty;

  /// 保存某张拓展卡片的尺寸。传 [GridCardSize.standard] = 恢复默认（不会多存一条）。
  Future<void> setSize(String id, GridCardSize size) async {
    if (!_items.any((e) => e.id == id)) return;
    final next = Map<String, GridCardSize>.of(_sizes);
    if (size == GridCardSize.standard) {
      next.remove(id);
    } else {
      next[id] = size;
    }
    final same =
        next.length == _sizes.length &&
        next.entries.every((e) => _sizes[e.key] == e.value);
    if (same) return;
    _sizes = next;
    await _persistSizes();
    notifyListeners();
  }

  /// 把所有拓展卡片恢复到默认尺寸。
  Future<void> resetSizes() async {
    if (_sizes.isEmpty) return;
    _sizes = <String, GridCardSize>{};
    await (await SharedPreferences.getInstance()).remove(_kSizes);
    notifyListeners();
  }

  Future<void> _persistSizes() async {
    final sp = await SharedPreferences.getInstance();
    if (_sizes.isEmpty) {
      await sp.remove(_kSizes);
      return;
    }
    await sp.setString(
      _kSizes,
      jsonEncode({
        for (final entry in _sizes.entries) entry.key: entry.value.key,
      }),
    );
  }

  /// 读尺寸表：坏数据 / 认不出的尺寸都按默认处理，不把整页带崩。
  static Map<String, GridCardSize> _parseSizes(String? raw) {
    if (raw == null || raw.isEmpty) return <String, GridCardSize>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return <String, GridCardSize>{};
      return {
        for (final entry in decoded.entries)
          if (entry.value is String)
            '${entry.key}': GridCardSize.parse(entry.value),
      };
    } catch (e) {
      debugPrint('[ext] 卡片尺寸解析失败已忽略：$e');
      return <String, GridCardSize>{};
    }
  }

  /// 隐藏全部网址的总开关：卡片上直接不显示网址那一行（编辑 / 详情里始终看得到）。
  bool hideUrls = false;

  /// 是否已经从本地读过一次（页面据此决定要不要 load）。
  bool loaded = false;

  /// 这个 id 归官方拓展（已装的官方目录包）：别的包不能顶着它装，
  /// 否则草稿 / 扫码包能替换官方拓展的文件却沿用它的官方标记。
  bool isOfficial(String id) => _items.any((e) => e.id == id && e.official);

  Future<void> load() async {
    // 旧版把「弹不出来」存成了「用户拒绝」：先按新规则清一遍假拒绝（幂等，只跑一次）
    try {
      await ExtConsentService.migrateLegacyDenials();
    } catch (e) {
      debugPrint('[ext] 授权记录迁移失败，按原样继续：$e');
    }
    final sp = await SharedPreferences.getInstance();
    // 旧版本工坊安装的草稿没写 permissionsEnforced，落盘再读回来会绕过权限门。
    // 这类条目（bundled Cordis、非市场来源）统一补标并回写。
    var gateMigrated = false;
    final stored = <ExtensionItem>[];
    for (final raw in sp.getStringList(_kItems) ?? <String>[]) {
      for (final e in _tryParseOne(raw)) {
        if (e.bundled &&
            !e.fromMarket &&
            e.runtime == ExtensionItem.runtimeCordis &&
            !e.permissionsEnforced) {
          stored.add(e.copyWith(permissionsEnforced: true));
          gateMigrated = true;
        } else {
          stored.add(e);
        }
      }
    }
    _items = stored;
    await _migrateLegacyKeys();
    _order = sp.getStringList(_kOrder) ?? [];
    hideUrls = sp.getBool(_kHideUrls) ?? false;
    _sizes = _parseSizes(sp.getString(_kSizes));
    await _migrateRenamedIds(sp);
    // 尺寸只留清单里还存在的拓展；默认尺寸没有存的必要
    final alive = {for (final e in _items) e.id};
    _sizes.removeWhere(
      (id, size) => !alive.contains(id) || size == GridCardSize.standard,
    );
    // 演示模式：种一条「市场装的旧版」假拓展，配合演示目录走「可更新 → 跳市场 → 更新」；
    // 退出演示时清掉 demo-* 条目（已更新到 v2.0.0 后不自动降回，靠 demoResetNote 手动重置）。
    if (AppState.I.demo) {
      if (!_items.any((e) => e.id == 'demo-note')) {
        _items = [..._items, _demoInstalledNote()];
        await _persist();
      }
    } else if (_items.any((e) => e.id.startsWith('demo-'))) {
      _items = [
        for (final e in _items)
          if (!e.id.startsWith('demo-')) e,
      ];
      await _persist();
    }
    if (gateMigrated) await _persist();
    loaded = true;
    notifyListeners();
  }

  /// 手动把演示记事本降回 v1.0.0（演示模式重测「可更新 → 跳市场」用）。
  Future<void> demoResetNote() async {
    if (!AppState.I.demo) return;
    final have = _items.where((e) => e.id == 'demo-note').toList();
    if (have.isEmpty) return;
    _items = [
      for (final e in _items) e.id == 'demo-note' ? _demoInstalledNote() : e,
    ];
    await _persist();
    notifyListeners();
  }

  /// 演示用的「已装 v1.0.0」记事本（市场目录里是 v2.0.0，所以显示可更新）。
  static ExtensionItem _demoInstalledNote() => ExtensionItem(
    id: 'demo-note',
    name: etx('ext.store.demoName'),
    url: 'demo://demo-note/main.js',
    desc: etx('ext.store.demoDesc'),
    icon: '📒',
    bundled: true,
    runtime: ExtensionItem.runtimeCordis,
    version: '1.0.0',
    sha256: 'demo-note-1',
    permissions: ['storage'],
    fromMarket: true,
  );

  Future<void> setHideUrls(bool v) async {
    if (hideUrls == v) return;
    hideUrls = v;
    await (await SharedPreferences.getInstance()).setBool(_kHideUrls, v);
    notifyListeners();
  }

  Future<void> add(ExtensionItem item) async {
    _items = [..._items, item];
    await _persist();
    notifyListeners();
  }

  Future<void> update(ExtensionItem item) async {
    _items = [for (final e in _items) e.id == item.id ? item : e];
    await _persist();
    notifyListeners();
  }

  /// 删除：压缩包导入的连同解压出来的文件一起清掉，
  /// 它的键值数据（`plugin.ext.data.<id>.*`）也一起清——删除弹窗就是这么跟用户说的。
  Future<void> remove(String id) async {
    final gone = [
      for (final e in _items)
        if (e.id == id) e,
    ];
    _items = [
      for (final e in _items)
        if (e.id != id) e,
    ];
    await _persist();
    for (final e in gone) {
      if (e.bundled) await _deleteBundle(e.id);
    }
    // 卸载时把它排过的通知一起撤掉（非移动端 / 权限异常不该挡住卸载）
    try {
      await ExtNotificationService.instance.cancelAll(extId: id);
    } catch (_) {}
    if (_sizes.remove(id) != null) await _persistSizes();
    await clearData(id);
    notifyListeners();
  }

  /// 换掉某条拓展卡片上的显示值（网页用 `card.setName` / `setDesc` / `setIcon` 改自己的
  /// 卡片）；找不到这条拓展返回 false。
  Future<bool> setCard(
    String id, {
    String? name,
    String? desc,
    String? icon,
  }) async {
    final i = _items.indexWhere((e) => e.id == id);
    if (i < 0) return false;
    await update(_items[i].withCard(name: name, desc: desc, icon: icon));
    return true;
  }

  /// 拓展解压目录的根目录来源（`<文档目录>/ext/<id>`）；单测里 path_provider 没实现，
  /// 所以留一个可替换的取目录函数。
  static Future<String> Function() documentsDirectory = () async =>
      (await getApplicationDocumentsDirectory()).path;

  /// 某个拓展的解压根目录：`<文档目录>/ext/<id>`。
  ///
  /// id 会拼进文件系统路径，**必须拦住带分隔符 / `..` 的 id**（目录里写
  /// `../../x` 就成了任意目录递归删除 + 写文件）。各处安装入口虽然都校验过，
  /// 这里再兜一道底：id 必须是单段名，且算出来的路径要落在 `ext/` 下面。
  Future<String> bundleDir(String id) async {
    final root = p.normalize('${await documentsDirectory()}/ext');
    final dir = p.normalize(p.join(root, id));
    final singleSegment =
        id.isNotEmpty &&
        !id.contains('/') &&
        !id.contains('\\') &&
        id != '.' &&
        id != '..';
    if (!singleSegment || !p.isWithin(root, dir)) {
      throw StateError(etx('ext.store.badId', [id]));
    }
    return dir;
  }

  Future<void> _deleteBundle(String id) async {
    try {
      final dir = Directory(await bundleDir(id));
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    } catch (e) {
      debugPrint('[ext] 清理压缩包目录失败：$e');
    }
  }

  /// 删掉某个拓展的解压目录（导入取消时清刚解出来的文件用）。
  Future<void> deleteBundleDir(String id) => _deleteBundle(id);

  Future<Object?> dataGet(String extId, String key) async {
    final sp = await SharedPreferences.getInstance();
    var raw = sp.getString(extNamespacedKey(_kDataPrefix, extId, key));
    if (raw == null && !_legacyKeysMigrated) {
      raw = sp.getString(extLegacyKey(_kDataPrefix, extId, key));
    }
    if (raw == null) return null;
    try {
      return jsonDecode(raw);
    } catch (_) {
      return raw; // 不是 JSON 就原样给回去
    }
  }

  Future<void> dataSet(String extId, String key, Object? value) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(
      extNamespacedKey(_kDataPrefix, extId, key),
      jsonEncode(value),
    );
    await sp.remove(extLegacyKey(_kDataPrefix, extId, key));
  }

  Future<void> dataRemove(String extId, String key) async {
    final sp = await SharedPreferences.getInstance();
    await sp.remove(extNamespacedKey(_kDataPrefix, extId, key));
    await sp.remove(extLegacyKey(_kDataPrefix, extId, key));
  }

  /// 清掉某条拓展的全部键值数据（删除拓展时用）。返回清掉的条数。
  Future<int> clearData(String extId) async {
    final sp = await SharedPreferences.getInstance();
    final prefix = extNamespacedPrefix(_kDataPrefix, extId);
    final legacyPrefix = extLegacyPrefix(_kDataPrefix, extId);
    final keys = [
      for (final k in sp.getKeys())
        if (k.startsWith(prefix) || k.startsWith(legacyPrefix)) k,
    ];
    for (final k in keys) {
      await sp.remove(k);
    }
    return keys.length;
  }

  /// 旧版直接用 '.' 拼 `data.<extId>.<key>` / `secret.*` / `consent.*`，id 含点号时
  /// 会跨拓展撞键。加载清单后一次性把所有已装拓展（含改过 id 的旧 id）的旧键迁到
  /// 新命名空间并停用旧键回退。
  Future<void> _migrateLegacyKeys() async {
    final sp = await SharedPreferences.getInstance();
    final ids = extIdsLongestFirst([
      for (final e in _items) e.id,
      ..._renamedIds.keys,
    ]);
    final keys = [
      for (final k in sp.getKeys())
        if (k.startsWith(_kDataPrefix) && !k.startsWith('$_kDataPrefix@')) k,
    ];
    for (final k in keys) {
      final owner = splitLegacyNamespacedKey(
        k.substring(_kDataPrefix.length),
        ids,
      );
      if (owner == null) continue;
      final raw = sp.get(k);
      final nk = extNamespacedKey(_kDataPrefix, owner.id, owner.key);
      if (raw is String && !sp.containsKey(nk)) await sp.setString(nk, raw);
      await sp.remove(k);
    }
    _legacyKeysMigrated = true;
    await ExtSecrets.migrateLegacy(ids);
    await ExtConsentService.migrateLegacy(ids);
  }

  /// 把改过 id 的拓展在本机留下的东西搬到新 id 下：键值数据、授权记录、卡片排序与尺寸。
  /// 新 id 下已有的键不动（用户可能已经在新 id 下用过）；旧内置卡片的覆盖值随内置拓展一起清掉。
  Future<void> _migrateRenamedIds(SharedPreferences sp) async {
    for (final t in _renamedIds.entries) {
      final from = extNamespacedPrefix(_kDataPrefix, t.key);
      final to = extNamespacedPrefix(_kDataPrefix, t.value);
      for (final k in sp.getKeys().toList()) {
        if (!k.startsWith(from)) continue;
        final nk = '$to${k.substring(from.length)}';
        final raw = sp.get(k);
        if (!sp.containsKey(nk) && raw is String) await sp.setString(nk, raw);
        await sp.remove(k);
      }
      await ExtConsentService.renameExt(t.key, t.value);
      if (_order.contains(t.key)) {
        _order = [for (final id in _order) id == t.key ? t.value : id];
        await sp.setStringList(_kOrder, _order);
      }
      final size = _sizes.remove(t.key);
      if (size != null) {
        _sizes[t.value] = size;
        await _persistSizes();
      }
    }
    await sp.remove('plugin.ext.builtin_card');
  }

  /// 写回用户清单里的全部条目。
  Future<void> _persist() async {
    final sp = await SharedPreferences.getInstance();
    await sp.setStringList(_kItems, [
      for (final e in _items) jsonEncode(e.toJson()),
    ]);
  }

  /// 单条坏数据只跳过它自己，别把整张清单带崩。
  static List<ExtensionItem> _tryParseOne(String raw) {
    try {
      return [ExtensionItem.parse(jsonDecode(raw))];
    } catch (e) {
      debugPrint('[ext] 拓展条目解析失败已跳过：$e');
      return const [];
    }
  }
}
