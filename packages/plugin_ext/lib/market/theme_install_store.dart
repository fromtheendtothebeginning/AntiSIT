import 'dart:async';
import 'dart:convert';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 从市场安装的主题在本机的来源记录（版本 / 内容哈希 / 源 id）。
class ThemeInstallMeta {
  const ThemeInstallMeta({
    required this.id,
    required this.version,
    required this.sha256,
    required this.sourceId,
  });

  final String id;
  final String version;
  final String sha256;

  /// `''` = 官方目录；第三方源是源 id。
  final String sourceId;

  Map<String, Object?> toJson() => {
    'id': id,
    'version': version,
    'sha256': sha256,
    'sourceId': sourceId,
  };

  static ThemeInstallMeta? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final id = '${raw['id'] ?? ''}'.trim();
    if (id.isEmpty) return null;
    return ThemeInstallMeta(
      id: id,
      version: '${raw['version'] ?? ''}'.trim(),
      sha256: '${raw['sha256'] ?? ''}'.trim().toLowerCase(),
      sourceId: '${raw['sourceId'] ?? ''}'.trim(),
    );
  }
}

/// 市场安装的主题元数据：注册表的 `JsonThemePlugin` 才是主题本身，
/// 这里只记它从哪个源、哪个版本装来，供市场判断已装 / 可更新 / 卸载。
///
/// 主题在外观页长按删除后，注册表不再有它——监听注册表变化把悬空记录清掉，
/// 市场卡片自然回到「未安装」。
class ThemeInstallStore extends ChangeNotifier {
  ThemeInstallStore();

  static ThemeInstallStore I = ThemeInstallStore();

  static const String _kInstalled = 'plugin.ext.theme.installed';

  Map<String, ThemeInstallMeta> _meta = <String, ThemeInstallMeta>{};
  bool _loaded = false;
  bool _listening = false;

  bool get loaded => _loaded;

  Future<void> load() async {
    final sp = await SharedPreferences.getInstance();
    final map = <String, ThemeInstallMeta>{};
    for (final raw in sp.getStringList(_kInstalled) ?? const <String>[]) {
      try {
        final m = ThemeInstallMeta.tryParse(jsonDecode(raw));
        if (m != null) map[m.id] = m;
      } catch (e) {
        debugPrint('[market] 主题安装记录解析失败已跳过：$e');
      }
    }
    _meta = map;
    _loaded = true;
    if (prune()) await _persist();
    _listen();
    notifyListeners();
  }

  void _listen() {
    if (_listening) return;
    _listening = true;
    PluginRegistry.I.addListener(_onRegistryChanged);
  }

  void _onRegistryChanged() {
    if (prune()) {
      unawaited(_persist());
      notifyListeners();
    }
  }

  /// 丢掉注册表里已不存在的主题记录；返回是否有变化。
  bool prune() {
    final live = {for (final t in PluginRegistry.I.customThemes) t.id};
    final next = <String, ThemeInstallMeta>{
      for (final e in _meta.entries)
        if (live.contains(e.key)) e.key: e.value,
    };
    final changed = next.length != _meta.length;
    _meta = next;
    return changed;
  }

  ThemeInstallMeta? metaOf(String id) => _meta[id];

  Future<void> record(ThemeInstallMeta meta) async {
    _meta = {..._meta, meta.id: meta};
    await _persist();
    notifyListeners();
  }

  Future<void> remove(String id) async {
    if (!_meta.containsKey(id)) return;
    _meta = <String, ThemeInstallMeta>{..._meta}..remove(id);
    await _persist();
    notifyListeners();
  }

  Future<void> _persist() async {
    final sp = await SharedPreferences.getInstance();
    await sp.setStringList(_kInstalled, [
      for (final m in _meta.values) jsonEncode(m.toJson()),
    ]);
  }
}
