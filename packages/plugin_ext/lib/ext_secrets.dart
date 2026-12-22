/// 拓展的加密凭据存储：Cookie / Token 这类「丢了会被冒用」的值走系统 Keystore /
/// Keychain，按拓展 id 隔离；普通数据仍用 `ctx.storage`（明文 SharedPreferences）。
library;

import 'package:campus_core/campus_core.dart';

import 'ext_keys.dart';

class ExtSecrets {
  static const String _prefix = 'plugin.ext.secret.';
  static bool _legacyReadAllowed = true;

  static String _storageKey(String extId, String key) =>
      extNamespacedKey(_prefix, extId, key);

  static String _legacyStorageKey(String extId, String key) =>
      extLegacyKey(_prefix, extId, key);

  static Future<String?> get(String extId, String key) async {
    final current = await SecureStore.I.read(_storageKey(extId, key));
    if (current != null) return current;
    // 启动迁移完成前兼容旧键；迁移后旧键已迁走 / 删除，不再按旧格式回退。
    if (!_legacyReadAllowed) return null;
    return SecureStore.I.read(_legacyStorageKey(extId, key));
  }

  static Future<void> set(String extId, String key, String value) async {
    await SecureStore.I.write(_storageKey(extId, key), value);
    await SecureStore.I.remove(_legacyStorageKey(extId, key));
  }

  static Future<void> remove(String extId, String key) async {
    await SecureStore.I.remove(_storageKey(extId, key));
    await SecureStore.I.remove(_legacyStorageKey(extId, key));
  }

  /// 加载已装拓展清单时调用：按已知 id（最长优先）把旧 `secret.<id>.<key>`
  /// 迁到新命名空间，随后停用旧键回退。密钥存不支持枚举时保持逐键兼容，下轮再迁。
  static Future<void> migrateLegacy(Iterable<String> installedIds) async {
    final store = SecureStore.I;
    if (store is! SecureKeyEnumerable) return;
    final ids = extIdsLongestFirst(installedIds);
    try {
      final keys = (await (store as SecureKeyEnumerable).keys()).toList();
      for (final k in keys) {
        if (!k.startsWith(_prefix)) continue;
        final rest = k.substring(_prefix.length);
        if (rest.startsWith('@')) continue;
        final owner = splitLegacyNamespacedKey(rest, ids);
        if (owner == null) continue;
        final value = await store.read(k);
        final nk = extNamespacedKey(_prefix, owner.id, owner.key);
        if (value != null && await store.read(nk) == null) {
          await store.write(nk, value);
        }
        await store.remove(k);
      }
      _legacyReadAllowed = false;
    } catch (_) {
      // 迁移失败不影响使用：仍保留旧键回退，等下次启动再试。
    }
  }

  /// 键名限制成短标识，避免把整段 JSON 当 key 或写出奇怪的前缀。
  static bool validKey(String key) =>
      key.isNotEmpty &&
      key.length <= 128 &&
      RegExp(r'^[A-Za-z0-9._:-]+$').hasMatch(key);
}
