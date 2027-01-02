/// 拓展私有数据的命名空间键。
///
/// 拓展 id 与键都允许点号（如 `anticraft.workshop` / `a.b`），直接用 '.' 拼前缀会让
/// `foo.bar` 的键 `x` 与 `foo` 的键 `bar.x` 落到同一个存储键上，能跨拓展读写。
/// 这里把 id 做无点号的 base64url 编码并用 `@` 标出新命名空间；id 字符集不含 `@`，
/// 旧键的 id 也绝不可能以 `@` 开头，迁移时两套键不会混淆。
library;

import 'dart:convert';

/// 每个命名空间的根前缀（如 `plugin.ext.data.`）；新键形如 `<prefix>@<id>.<key>`。
String encodeExtNamespaceId(String extId) =>
    base64Url.encode(utf8.encode(extId)).replaceAll('=', '');

String extNamespacedKey(String prefix, String extId, String key) =>
    '$prefix@${encodeExtNamespaceId(extId)}.$key';

String extNamespacedPrefix(String prefix, String extId) =>
    '$prefix@${encodeExtNamespaceId(extId)}.';

/// 旧版直接拼接的键；只用于迁移读取。
String extLegacyKey(String prefix, String extId, String key) =>
    '$prefix$extId.$key';

String extLegacyPrefix(String prefix, String extId) => '$prefix$extId.';

/// 把旧键去掉 prefix 后的剩余部分按「已知且最长的拓展 id」归属，
/// 返回 (id, 余下键名)。没有已知 id 匹配返回 null（孤儿旧数据不猜归属）。
({String id, String key})? splitLegacyNamespacedKey(
  String rest,
  List<String> idsLongestFirst,
) {
  for (final id in idsLongestFirst) {
    final p = '$id.';
    if (rest.startsWith(p) && rest.length > p.length) {
      return (id: id, key: rest.substring(p.length));
    }
  }
  return null;
}

/// 待迁移的拓展 id：去重后按长度从长到短排，避免短 id 抢走 `foo.bar` 的旧键。
List<String> extIdsLongestFirst(Iterable<String> ids) {
  final set = <String>{
    for (final id in ids)
      if (id.isNotEmpty) id,
  }.toList();
  set.sort((a, b) => b.length.compareTo(a.length));
  return set;
}
