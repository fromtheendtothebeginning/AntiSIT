import 'package:campus_core/campus_core.dart';

import 'cordis_bundle.dart';
import 'extension_item.dart';
import 'extension_store.dart';
import 'ext_text.dart';
import 'market/market_entry.dart';
import 'market/market_installer.dart';
import 'market/market_source.dart';
import 'market/market_sources.dart';
import 'scanned_install.dart';

/// inspect_extension 交给 install_extension 的东西：已校验的包 + 它来自哪个地址。
typedef _Inspected = ({ScannedBundle bundle, String url});

/// 一次最多回多少条市场搜索结果（目录条目很多时别把模型上下文撑爆）。
const int _searchLimit = 20;

/// 官方目录 + 已添加的第三方源；官方目录拉不到（网络与缓存都没有）就回
/// `ext_market_unavailable`，不拿半份目录装东西。
Future<({MarketSource official, ExtSourceStore sources})> _catalogs() async {
  final official = MarketSource.I;
  if (!official.ready) await official.load();
  if (!official.ready) throw const CampusReadError('ext_market_unavailable');
  final sources = ExtSourceStore.I;
  if (!sources.loaded) await sources.load();
  return (official: official, sources: sources);
}

/// `source` 接受源的 id、当初输入的内容或显示名（都不分大小写）。
/// 空串按官方目录算；搜索传 [anyIfEmpty] 让空串表示不限来源。
bool _sameSource(
  MarketEntry entry,
  String source,
  ExtSourceStore sources, {
  bool anyIfEmpty = false,
}) {
  final want = source.trim().toLowerCase();
  if (want.isEmpty) return anyIfEmpty || entry.official;
  if (entry.sourceId.toLowerCase() == want) return true;
  final s = sources.byId(entry.sourceId);
  return s != null &&
      (s.input.toLowerCase() == want || s.label.toLowerCase() == want);
}

String _sourceLabel(MarketEntry entry, ExtSourceStore sources) => entry.official
    ? etx('ext.mcp.officialSource')
    : (sources.byId(entry.sourceId)?.label ?? entry.sourceId);

String _permissions(List<String> permissions) =>
    permissions.isEmpty ? etx('ext.mcp.noPermissions') : permissions.join(', ');

CampusJson _describeEntry(MarketEntry e, ExtSourceStore sources) => {
  'id': e.id,
  'name': e.name,
  'desc': e.desc,
  'author': e.author,
  'version': e.version,
  'source': e.sourceId,
  'sourceLabel': _sourceLabel(e, sources),
  'type': e.type,
  'runtime': e.runtime,
  'permissions': e.permissions,
  'minAppVersion': e.minAppVersion,
  'homepage': e.homepage,
  'installedVersion': MarketInstaller().installedVersionOf(e),
  'hasUpdate': MarketInstaller().hasUpdate(e),
};

/// 查询助手（`search_extensions` / `inspect_extension` 共用这一个入口，按参数形状分派）：
/// 带 `url` 是下载校验一个 zip，否则是在市场目录里找。
Future<CampusJson> lookupExtension(
  CampusJson args,
  CampusWriteRefs refs,
) async {
  if (args.containsKey('url')) {
    final inspected = await _fetchBundle(args, refs);
    return {
      ..._describeManifest(inspected.bundle.manifest),
      'url': inspected.url,
      'sha256': inspected.bundle.sha256,
      'installed': ExtensionStore.I.items.any(
        (e) => e.id == inspected.bundle.manifest.id,
      ),
      'ref': refs.add(inspected),
    };
  }
  final c = await _catalogs();
  final query = '${args['query'] ?? ''}'.trim().toLowerCase();
  final source = '${args['source'] ?? ''}';
  final hits =
      [
        for (final e in [...c.official.entries, ...c.sources.allEntries])
          if (!e.isTheme && _sameSource(e, source, c.sources, anyIfEmpty: true))
            e,
      ].where((e) {
        if (query.isEmpty) return true;
        return e.name.toLowerCase().contains(query) ||
            e.id.toLowerCase().contains(query) ||
            e.desc.toLowerCase().contains(query);
      });
  return {
    'entries': [
      for (final e in hits.take(_searchLimit)) _describeEntry(e, c.sources),
    ],
    'sources': [
      for (final s in c.sources.sources) {'id': s.id, 'label': s.label},
    ],
  };
}

CampusJson _describeManifest(CordisManifest m) => {
  'id': m.id,
  'name': m.name,
  'desc': m.desc,
  'version': m.version,
  'permissions': m.permissions,
  'minAppVersion': m.minAppVersion,
};

/// 下载并校验一个 zip：带 `ref` 用 inspect_extension 已经校验过的那份，否则按 `url` + `sha256` 现下。
Future<_Inspected> _fetchBundle(CampusJson args, CampusWriteRefs refs) async {
  final ref = args['ref'] as String?;
  if (ref != null) return refs.resolve<_Inspected>(ref);
  final url = args['url'] as String? ?? '';
  final sha256 = args['sha256'] as String? ?? '';
  // 与扫码安装同一道门：只认 https。先在这里判掉，免得被归到「包坏了」。
  final uri = Uri.tryParse(url);
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
    throw const CampusReadError('ext_invalid_url');
  }
  try {
    final bundle = await ScannedBundleInstaller().download(
      ScanBundleOutcome(url: url, sha256: sha256, raw: url),
    );
    return (bundle: bundle, url: url);
  } on ScannedInstallError catch (e) {
    throw CampusReadError('ext_${e.code}');
  } on FormatException {
    throw const CampusReadError('ext_package_broken');
  } catch (_) {
    throw const CampusReadError('ext_download_failed');
  }
}

/// `install_extension` 的准备阶段：按 `method` 解析出要在手机上确认的内容。
/// 提交阶段只会做本地解压 / 入列，失败一律是「确定没装上」，不会报成结果未确认。
Future<CampusWritePlan> prepareExtensionInstall(
  CampusJson args,
  CampusWriteRefs refs,
) async {
  switch (args['method']) {
    case 'market':
      return _prepareMarket(args);
    case 'url':
      return _prepareBundle(args, refs);
    case 'bookmark':
      return _prepareBookmark(args);
    default:
      throw const CampusReadError('invalid_arguments');
  }
}

Future<CampusWritePlan> _prepareMarket(CampusJson args) async {
  final id = '${args['id'] ?? ''}'.trim();
  final c = await _catalogs();
  MarketEntry? entry;
  for (final e in [...c.official.entries, ...c.sources.allEntries]) {
    if (!e.isTheme &&
        e.id == id &&
        _sameSource(e, '${args['source'] ?? ''}', c.sources)) {
      entry = e;
      break;
    }
  }
  if (entry == null) throw const CampusReadError('ext_not_found');
  // 闭包里要用：拷一份不可空的，用户确认的就是这一条（版本与 sha256 都固定在它上）。
  final picked = entry;
  if (picked.isLegacyBundle) throw const CampusReadError('ext_legacy_bundle');
  if (picked.needsNewerApp(await ExtensionItem.appVersionLoader())) {
    throw const CampusReadError('ext_need_newer_app');
  }
  // 同一个 id 只能由一个源管：不能借 MCP 让另一个源顶掉已装的拓展。
  final have = MarketInstaller().installed(id);
  if (have != null && have.sourceId != picked.sourceId) {
    throw const CampusReadError('ext_source_conflict');
  }
  final source = _sourceLabel(picked, c.sources);
  return CampusWritePlan('${etx('ext.mcp.marketTitle', [source])}\n'
      '${picked.id} ${picked.name} v${picked.version}\n'
      '${etx('ext.mcp.author', [picked.author])}\n'
      '${etx('ext.mcp.permissions', [_permissions(picked.permissions)])}', (
    _,
  ) async {
    try {
      final item = await MarketInstaller().install(picked);
      return {
        'status': have == null ? 'installed' : 'updated',
        'id': item.id,
        'version': item.version,
      };
    } on CampusReadError {
      rethrow;
    } catch (_) {
      throw const CampusReadError('ext_install_failed');
    }
  });
}

Future<CampusWritePlan> _prepareBundle(
  CampusJson args,
  CampusWriteRefs refs,
) async {
  final inspected = await _fetchBundle(args, refs);
  final m = inspected.bundle.manifest;
  if (ExtensionStore.I.items.any((e) => e.id == m.id)) {
    throw const CampusReadError('ext_already_installed');
  }
  return CampusWritePlan('${etx('ext.mcp.urlTitle')}\n'
      '${m.id} ${m.name} v${m.version}\n'
      '${inspected.url}\n'
      'sha256 ${inspected.bundle.sha256.substring(0, 16)}…\n'
      '${etx('ext.mcp.permissions', [_permissions(m.permissions)])}', (
    _,
  ) async {
    try {
      final item = await ScannedBundleInstaller().install(inspected.bundle);
      return {'status': 'installed', 'id': item.id, 'version': item.version};
    } on ScannedInstallError catch (e) {
      throw CampusReadError('ext_${e.code}');
    } catch (_) {
      throw const CampusReadError('ext_install_failed');
    }
  });
}

Future<CampusWritePlan> _prepareBookmark(CampusJson args) async {
  final name = '${args['name'] ?? ''}'.trim();
  final url = ExtensionItem.normalizeUrl('${args['url'] ?? ''}');
  if (url == null || name.isEmpty) {
    throw const CampusReadError('invalid_arguments');
  }
  return CampusWritePlan('${etx('ext.mcp.bookmarkTitle')}\n$name\n$url', (
    _,
  ) async {
    final item = ExtensionItem(id: ExtensionItem.newId(), name: name, url: url);
    await ExtensionStore.I.add(item);
    return {'status': 'added', 'id': item.id};
  });
}
