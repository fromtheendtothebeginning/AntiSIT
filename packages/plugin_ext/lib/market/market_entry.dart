import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show debugPrint;

import '../cordis_bundle.dart' show CordisManifest;
import '../extension_item.dart' show compareVersions;
import '../ext_text.dart';

/// 市场目录（`market.json`）里的一条：只带「装得下来」需要的东西。
///
/// 字段合法性由签名前的工具校验，所以这里对单条坏数据是跳过（记一条日志），
/// 不让它把整页拖崩。
class MarketEntry {
  const MarketEntry({
    required this.id,
    required this.name,
    required this.desc,
    required this.author,
    required this.category,
    required this.icon,
    required this.type,
    required this.version,
    required this.url,
    required this.homepage,
    required this.zip,
    this.theme = '',
    required this.sha256,
    required this.size,
    required this.permissions,
    required this.minAppVersion,
    this.runtime = '',
    this.base = '',
    this.sourceId = '',
    this.role = 'application',
    this.requires = const [],
    this.api = const [],
  });

  final String id;
  final String name;
  final String desc;
  final String author;
  final String category;
  final String icon;

  /// `bundle`（自包含 zip）或 `web`（第三方网址）。
  final String type;
  final String version;

  /// web 型：要打开的网址。
  final String url;
  final String homepage;

  /// bundle 型：仓库内相对路径（拼到镜像地址后面就是下载地址）。
  final String zip;

  /// theme 型：主题 JSON 在仓库内的相对路径（`themes/<id>/<version>.json`）。
  final String theme;

  /// bundle 型：下载后必须一致，否则不解压。
  final String sha256;
  final int size;
  final List<String> permissions;

  /// bundle 的运行形态：`cordis`；旧目录没有这个字段 = 旧版 html 包，安装时拒绝。
  final String runtime;

  /// 低于它的 App 装不了（`''` = 没要求）。
  final String minAppVersion;

  /// 这条来自哪个源：**官方目录是空串**，第三方源是它解析出来的 base 地址
  /// （下载时用 `base + zip`，App 不用为第三方源另备镜像）。
  final String base;

  /// 源 id（`''` = 官方目录）。用来判断「同一个 id 是不是换了个源在装」。
  final String sourceId;

  /// `application`（应用插件）或 `dependency`（依赖插件）；老目录没有这个字段 = 应用插件。
  /// 当前 `dependency` 主要用于安装依赖规划和依赖树里的「依赖」标签，尚未做卡片过滤；
  /// 目录里的 `api` 仅供后续接口调用接入使用。
  final String role;

  /// 依赖的插件 id 列表：装它之前要先装好（含它们自己的依赖）。
  /// 元素可以是 `'id'` 字符串，也可以是 `{'id': …, 'version': '1.2.0'}`。
  final List<Object?> requires;

  /// 对外声明的接口名：当前仅解析保存（运行时跨拓展调用尚未接入）；
  /// 实际登记到宿主接口注册表的是包内 ext.json 的 `api`。
  final List<String> api;

  /// 官方目录（内置签名公钥那条）来的条目。
  bool get official => sourceId.isEmpty;

  bool get isBundle => type == 'bundle';

  bool get isWeb => type == 'web';

  /// 主题条目：纯 JSON 配色主题（与拓展共用同一份签名目录）。
  bool get isTheme => type == 'theme';

  /// 下载地址在仓库里的相对路径：主题取 [theme]，其余取 [zip]。
  String get artifactPath => isTheme ? theme : zip;

  bool get isCordis => isBundle && runtime == 'cordis';

  bool get isLegacyBundle => isBundle && runtime != 'cordis';

  /// 「需要升级 App」的判断；读不到本机版本（空串）不设门，别把市场锁死。
  bool needsNewerApp(String appVersion) =>
      minAppVersion.isNotEmpty &&
      appVersion.isNotEmpty &&
      compareVersions(appVersion, minAppVersion) < 0;

  static MarketEntry? tryParse(
    Object? raw, {
    String base = '',
    String sourceId = '',
  }) {
    if (raw is! Map) return null;
    String str(String key) => '${raw[key] ?? ''}'.trim();
    final id = str('id');
    final type = str('type');
    if (id.isEmpty || (type != 'bundle' && type != 'web' && type != 'theme')) {
      return null;
    }
    // id 直接拼进安装目录 `<文档目录>/ext/<id>`：目录（含第三方源）里写 `../../x` 就能
    // 让安装在任意路径递归删除 + 写文件。包内 ext.json 的 id 有 idPattern 管，但那是
    // 解压之后才比对，太晚了——这里先按同一套规则挡掉。
    if (!CordisManifest.idPattern.hasMatch(id)) {
      debugPrint('[market] 目录条目 id 不合法已跳过：$id');
      return null;
    }
    // 主题条目：路径 / 哈希 / 版本任一不合法就跳过（旧版 App 也会按类型白名单跳过）。
    if (type == 'theme') {
      final path = str('theme');
      final sha = str('sha256').toLowerCase();
      if (!validThemePath(path) ||
          !_themeShaRe.hasMatch(sha) ||
          !_themeVersionRe.hasMatch(str('version'))) {
        debugPrint('[market] 主题条目字段不合法已跳过：$id');
        return null;
      }
    }
    final size = raw['size'];
    final perms = raw['permissions'];
    return MarketEntry(
      id: id,
      name: str('name').isEmpty ? id : str('name'),
      desc: str('desc'),
      author: str('author'),
      category: str('category').isEmpty
          ? etx('ext.market.entry.otherCategory')
          : str('category'),
      icon: str('icon'),
      type: type,
      version: str('version'),
      url: str('url'),
      homepage: str('homepage'),
      zip: str('zip'),
      theme: type == 'theme' ? str('theme') : '',
      sha256: type == 'theme' ? str('sha256').toLowerCase() : str('sha256'),
      size: size is int ? size : 0,
      permissions: perms is List ? [for (final p in perms) '$p'] : const [],
      minAppVersion: str('minAppVersion'),
      runtime: str('runtime'),
      base: base,
      sourceId: sourceId,
      role: str('role').isEmpty ? 'application' : str('role'),
      requires: [
        if (raw['requires'] is List)
          for (final r in raw['requires'] as List)
            if (r is String)
              r.trim()
            else if (r is Map && '${r['id'] ?? ''}'.trim().isNotEmpty)
              {
                'id': '${r['id']}'.trim(),
                'version': '${r['version'] ?? ''}'.trim(),
              },
      ],
      api: [
        if (raw['api'] is List)
          for (final a in raw['api'] as List)
            if (a is String && a.trim().isNotEmpty) a.trim(),
      ],
    );
  }

  /// 一条市场条目能不能用（bundle 必须有下载地址与哈希）。
  bool get usable => isBundle
      ? (zip.isNotEmpty && sha256.isNotEmpty)
      : isTheme
      ? (theme.isNotEmpty && sha256.isNotEmpty)
      : (url.startsWith('https://'));

  static final RegExp _themeShaRe = RegExp(r'^[0-9a-f]{64}$');
  static final RegExp _themeVersionRe = RegExp(r'^\d+\.\d+\.\d+$');

  /// 主题文件路径：仓库内相对路径、`.json` 结尾、不含 `..` / 盘符 / 协议。
  static bool validThemePath(String raw) {
    if (raw.isEmpty || raw.startsWith('/') || raw.contains('://')) return false;
    if (raw.contains('\\') || !raw.toLowerCase().endsWith('.json')) {
      return false;
    }
    return !raw.split('/').any((s) => s.isEmpty || s == '.' || s == '..');
  }
}

/// 目录里的一条是否有「更新」：版本更高，或同版本但内容哈希变了（作者重发同一版）。
bool marketHasUpdate({
  required String installedVersion,
  required String installedSha,
  required MarketEntry entry,
}) {
  if (entry.isWeb) return false; // 网址型没有版本概念：站点自己变
  final cmp = compareVersions(entry.version, installedVersion);
  if (cmp > 0) return true;
  if (cmp < 0) return false;
  return entry.sha256.isNotEmpty &&
      installedSha.isNotEmpty &&
      entry.sha256.toLowerCase() != installedSha.toLowerCase();
}

/// 解析整个目录：返回条目列表；坏条目跳过，坏的整份目录抛错。
List<MarketEntry> parseCatalog(
  List<int> bytes, {
  String base = '',
  String sourceId = '',
}) {
  final raw = jsonDecode(utf8.decode(bytes));
  if (raw is! Map) {
    throw FormatException(etx('ext.market.entry.notObject'));
  }
  if (raw['schema'] != 1) {
    throw FormatException(
      etx('ext.market.entry.schemaUnknown', [raw['schema']]),
    );
  }
  final list = raw['extensions'];
  if (list is! List) {
    throw FormatException(etx('ext.market.entry.noExtensions'));
  }
  final out = <MarketEntry>[];
  for (final item in list) {
    final e = MarketEntry.tryParse(item, base: base, sourceId: sourceId);
    if (e != null && e.usable) out.add(e);
  }
  return out;
}

/// 目录里自报的公钥（第三方源自带；官方目录没有，用 App 内置的那把）。
String catalogPublicKeyOf(List<int> bytes) {
  final raw = jsonDecode(utf8.decode(bytes));
  if (raw is! Map) {
    throw FormatException(etx('ext.market.entry.notObject'));
  }
  return '${raw['publicKey'] ?? ''}'.trim();
}

/// 公钥指纹：`sha256(公钥字节)` 前 12 位，按 4 位分组（`A1B2-C3D4-E5F6`）。
/// **必须与市场仓库 `market_tool` 的 `keyFingerprint` 一致**（作者公布、用户核对的就是它）。
String keyFingerprintOf(String publicKeyBase64) {
  try {
    final hex = sha256
        .convert(base64Decode(publicKeyBase64))
        .toString()
        .toUpperCase();
    if (hex.length < 12) return etx('ext.market.entry.invalidKey');
    return '${hex.substring(0, 4)}-${hex.substring(4, 8)}-${hex.substring(8, 12)}';
  } catch (_) {
    return etx('ext.market.entry.invalidKey');
  }
}

/// 目录声明的密钥 id（验签时用来挑公钥）。
String catalogKeyId(List<int> bytes) {
  final raw = jsonDecode(utf8.decode(bytes));
  if (raw is! Map) {
    throw FormatException(etx('ext.market.entry.notObject'));
  }
  return '${raw['keyId'] ?? ''}';
}
