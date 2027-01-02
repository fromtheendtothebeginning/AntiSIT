import 'dart:io';

import 'package:campus_service/mcp_permissions.dart';
import 'package:campus_service/phone_mcp_writes.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

/// MCP 安装拓展（`CampusWrite.extension`）：市场 / 网址 zip / 网址书签三种方式，
/// 两个查询助手与稳定错误码；每次都要经手机确认，提交阶段的本地失败不会报成结果未确认。
void main() {
  setUpExtensionEnv();

  late Directory dir;
  late Future<String> Function() savedDocs;
  late MarketFetcher savedOfficialFetcher;
  late MarketFetcher savedSourceFetcher;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('ext_mcp_');
    savedDocs = ExtensionStore.documentsDirectory;
    ExtensionStore.documentsDirectory = () async => dir.path;
    MarketSource.I = MarketSource();
    ExtSourceStore.I = ExtSourceStore();
    // 测试里不打真网络：官方目录默认拉不到（演示模式不走取数函数，不受影响）。
    savedOfficialFetcher = MarketSource.fetcher;
    savedSourceFetcher = ExtSourceStore.fetcher;
    MarketSource.fetcher = (_) async => throw StateError('offline');
    ExtSourceStore.fetcher = (_) async => throw StateError('offline');
  });

  tearDown(() {
    ScannedBundleInstaller.debugDownload = null;
    MarketSource.fetcher = savedOfficialFetcher;
    ExtSourceStore.fetcher = savedSourceFetcher;
    ExtensionStore.documentsDirectory = savedDocs;
    AppState.I.demo = false;
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  Matcher code(String expected) =>
      throwsA(isA<CampusReadError>().having((e) => e.code, 'code', expected));

  const extJson =
      '{"id":"sit.demo-tool","name":"演示工具","desc":"d",'
      '"version":"1.0.0","main":"main.js","permissions":["storage"]}';

  List<int> toolZip() => makeZip({
    'ext.json': extJson,
    'main.js': 'export default { apply(ctx) {} }',
  });

  test('拓展插件登记了写操作，宿主注册三个工具并校验参数', () {
    final handler = McpPermissions.availableWrites(
      PluginRegistry.I,
    )[CampusWrite.extension];
    expect(handler, isNotNull);
    expect(handler!.lookup, isNotNull);
    expect(
      PhoneWriteTool.values
          .where((t) => t.action == CampusWrite.extension)
          .map((t) => t.tool),
      ['search_extensions', 'inspect_extension', 'install_extension'],
    );
    expect(PhoneWriteTool.searchExtensions.lookup, isTrue);
    expect(PhoneWriteTool.inspectExtension.lookup, isTrue);
    expect(PhoneWriteTool.installExtension.lookup, isFalse);

    const install = PhoneWriteTool.installExtension;
    install.validate({'method': 'market', 'id': 'sit.x', 'source': 'a/b'});
    install.validate({'method': 'url', 'ref': 'abc'});
    install.validate({
      'method': 'url',
      'url': 'https://example.com/a.zip',
      'sha256': 'A' * 64,
    });
    install.validate({
      'method': 'bookmark',
      'name': '甲',
      'url': 'a.example.com',
    });
    for (final bad in [
      {'method': 'zip'},
      {'method': 'url', 'url': 'https://example.com/a.zip', 'sha256': 'abc'},
      {'method': 'bookmark', 'name': '甲', 'url': 'https://a.example.com\n'},
      {'id': 'sit.x'},
    ]) {
      expect(
        () => install.validate(bad),
        code('invalid_arguments'),
        reason: '$bad',
      );
    }
  });

  test('search_extensions：按名称 / id 找市场条目，带来源、已装版本与是否可更新', () async {
    AppState.I.demo = true;
    final refs = CampusWriteRefs();
    final result = await lookupExtension({'query': 'demo-note'}, refs) as Map;
    final entries = result['entries'] as List;
    expect(entries, hasLength(1));
    expect(entries.single['id'], 'demo-note');
    expect(entries.single['source'], '');
    expect(entries.single['sourceLabel'], '官方目录');
    expect(entries.single['installedVersion'], isNull);
    expect(entries.single['hasUpdate'], isFalse);
    expect(result['sources'], isEmpty);

    // 已装旧版：报已装版本与可更新
    await ExtensionStore.I.add(
      const ExtensionItem(
        id: 'demo-note',
        name: '记事本',
        url: '',
        bundled: true,
        fromMarket: true,
        version: '1.0.0',
      ),
    );
    final again = await lookupExtension({'query': 'demo-note'}, refs) as Map;
    expect((again['entries'] as List).single['installedVersion'], '1.0.0');
    expect((again['entries'] as List).single['hasUpdate'], isTrue);

    expect((await lookupExtension({'query': 'zzz'}, refs))['entries'], isEmpty);
  });

  test('inspect_extension 下载校验返回 ref；install 复用 ref 免二次下载，确认后入列', () async {
    final bytes = toolZip();
    final digest = sha256.convert(bytes).toString();
    var downloads = 0;
    ScannedBundleInstaller.debugDownload = (_) async {
      downloads++;
      return bytes;
    };
    final refs = CampusWriteRefs();
    final inspected =
        await lookupExtension({
              'url': 'https://example.com/sit.demo-tool.zip',
              'sha256': digest.toUpperCase(),
            }, refs)
            as Map;
    expect(downloads, 1);
    expect(inspected['id'], 'sit.demo-tool');
    expect(inspected['name'], '演示工具');
    expect(inspected['permissions'], ['storage']);
    expect(inspected['installed'], isFalse);
    expect(inspected['sha256'], digest);

    final plan = await prepareExtensionInstall({
      'method': 'url',
      'ref': inspected['ref'] as String,
    }, refs);
    expect(downloads, 1, reason: 'ref 复用已校验的包');
    expect(plan.summary, contains('安装拓展 · 网址下载'));
    expect(plan.summary, contains('sit.demo-tool 演示工具 v1.0.0'));
    expect(plan.summary, contains('https://example.com/sit.demo-tool.zip'));
    expect(plan.summary, contains(digest.substring(0, 16)));
    expect(plan.summary, contains('storage'));

    final result = await plan.submit(() {}) as Map;
    expect(result['status'], 'installed');
    final item = ExtensionStore.I.items.single;
    expect(item.id, 'sit.demo-tool');
    expect(item.sha256, digest);
    expect(item.permissionsEnforced, isTrue, reason: '网址包是别人写的代码，走权限门');
    expect(File(item.url).existsSync(), isTrue);

    // 同一包再装：已存在
    await expectLater(
      prepareExtensionInstall({
        'method': 'url',
        'ref': inspected['ref'] as String,
      }, refs),
      code('ext_already_installed'),
    );
    // 没经过 inspect 的 ref 不能用
    await expectLater(
      prepareExtensionInstall({
        'method': 'url',
        'ref': 'forged',
      }, CampusWriteRefs()),
      code('invalid_reference'),
    );
  });

  test('错误码：非 https / 哈希不符 / 坏包 / 下载失败 / 非法 method / 官方目录拉不到', () async {
    final refs = CampusWriteRefs();
    final zero = '0' * 64;
    await expectLater(
      lookupExtension({
        'url': 'http://example.com/a.zip',
        'sha256': zero,
      }, refs),
      code('ext_invalid_url'),
    );
    ScannedBundleInstaller.debugDownload = (_) async => [1, 2, 3];
    await expectLater(
      lookupExtension({
        'url': 'https://example.com/a.zip',
        'sha256': zero,
      }, refs),
      code('ext_hash_mismatch'),
    );
    // 哈希对得上但不是 zip：坏包
    final junk = sha256.convert([1, 2, 3]).toString();
    await expectLater(
      lookupExtension({
        'url': 'https://example.com/a.zip',
        'sha256': junk,
      }, refs),
      code('ext_package_broken'),
    );
    ScannedBundleInstaller.debugDownload = (_) async =>
        throw const SocketException('x');
    await expectLater(
      lookupExtension({
        'url': 'https://example.com/a.zip',
        'sha256': zero,
      }, refs),
      code('ext_download_failed'),
    );
    await expectLater(
      prepareExtensionInstall({'method': 'zip'}, refs),
      code('invalid_arguments'),
    );
    await expectLater(
      prepareExtensionInstall({
        'method': 'bookmark',
        'name': '',
        'url': 'https://a.example.com',
      }, refs),
      code('invalid_arguments'),
    );
    // 非演示模式且官方目录拉不到：不拿半份目录装东西
    await expectLater(
      prepareExtensionInstall({'method': 'market', 'id': 'sit.x'}, refs),
      code('ext_market_unavailable'),
    );
  });

  test('market：演示目录按 id 安装，摘要含来源 / 版本 / 权限；找不到的 id 明确报错', () async {
    AppState.I.demo = true;
    final refs = CampusWriteRefs();
    final plan = await prepareExtensionInstall({
      'method': 'market',
      'id': 'demo-note',
    }, refs);
    expect(plan.summary, contains('官方目录'));
    expect(plan.summary, contains('demo-note'));
    expect(plan.summary, contains('v2.0.0'));
    expect(plan.summary, contains('storage'));

    final result = await plan.submit(() {}) as Map;
    expect(result['status'], 'installed');
    final item = ExtensionStore.I.items.single;
    expect(item.id, 'demo-note');
    expect(item.version, '2.0.0');
    expect(item.fromMarket, isTrue);
    // 已装再装是更新
    final update = await prepareExtensionInstall({
      'method': 'market',
      'id': 'demo-note',
    }, refs);
    expect(await update.submit(() {}), containsPair('status', 'updated'));

    await expectLater(
      prepareExtensionInstall({'method': 'market', 'id': 'nope'}, refs),
      code('ext_not_found'),
    );
  });

  test('market 第三方源：按 source 选源下载校验入列并记来源；别的源不能顶掉它', () async {
    final bytes = makeZip({
      'ext.json':
          '{"id":"sit.third-tool","name":"第三方工具","desc":"d",'
          '"version":"1.2.0","main":"main.js","permissions":["network"]}',
      'main.js': 'export default { apply(ctx) {} }',
    });
    final digest = sha256.convert(bytes).toString();
    MarketEntry entry(String source) => MarketEntry(
      id: 'sit.third-tool',
      name: '第三方工具',
      desc: 'd',
      author: 'a',
      category: '工具',
      icon: '',
      type: 'bundle',
      runtime: 'cordis',
      version: '1.2.0',
      url: '',
      homepage: '',
      zip: 'dist/sit.third-tool/1.2.0.zip',
      sha256: digest,
      size: bytes.length,
      permissions: const ['network'],
      minAppVersion: '',
      base: 'https://cdn.example.com/a/b/',
      sourceId: source,
    );
    ExtSource source(String repo) => ExtSource(
      id: 'github.com/$repo',
      input: repo,
      base: 'https://cdn.example.com/$repo/',
      label: repo,
      keyId: 'k',
      publicKey: 'p',
    );
    // 官方目录按「已就绪、无条目」直接摆好：这里只验第三方源的路径
    MarketSource.I
      ..entries = const []
      ..status = MarketStatus.ready;
    ExtSourceStore.I = ExtSourceStore()
      ..sources = [source('a/b'), source('c/other')]
      ..entriesBySource = {
        'github.com/a/b': [entry('github.com/a/b')],
        'github.com/c/other': [entry('github.com/c/other')],
      }
      ..loaded = true;
    var fetched = 0;
    ExtSourceStore.fetcher = (url) async {
      fetched++;
      expect(
        '$url',
        'https://cdn.example.com/a/b/dist/sit.third-tool/1.2.0.zip',
      );
      return bytes;
    };

    final found =
        await lookupExtension({'query': 'third'}, CampusWriteRefs()) as Map;
    expect(
      (found['entries'] as List).map((e) => e['sourceLabel']),
      containsAll(['a/b', 'c/other']),
    );
    expect(
      ((await lookupExtension({'source': 'A/B'}, CampusWriteRefs()))['entries']
              as List)
          .single['source'],
      'github.com/a/b',
      reason: 'source 不分大小写，可用 id / 输入 / 标签',
    );

    final refs = CampusWriteRefs();
    final plan = await prepareExtensionInstall({
      'method': 'market',
      'id': 'sit.third-tool',
      'source': 'a/b',
    }, refs);
    expect(plan.summary, contains('a/b'));
    expect(plan.summary, contains('v1.2.0'));
    expect(plan.summary, contains('network'));
    await plan.submit(() {});
    expect(fetched, 1);
    final item = ExtensionStore.I.items.single;
    expect(item.id, 'sit.third-tool');
    expect(item.sourceId, 'github.com/a/b');
    expect(item.official, isFalse);
    expect(item.version, '1.2.0');

    await expectLater(
      prepareExtensionInstall({
        'method': 'market',
        'id': 'sit.third-tool',
        'source': 'c/other',
      }, CampusWriteRefs()),
      code('ext_source_conflict'),
    );
  });

  test('bookmark：只添加网址书签不装代码，缺协议按 https 补', () async {
    final plan = await prepareExtensionInstall({
      'method': 'bookmark',
      'name': '课表工具',
      'url': 'example.com/tool',
    }, CampusWriteRefs());
    expect(plan.summary, contains('添加网址书签'));
    expect(plan.summary, contains('课表工具'));
    expect(plan.summary, contains('https://example.com/tool'));
    final result = await plan.submit(() {}) as Map;
    expect(result['status'], 'added');
    final item = ExtensionStore.I.items.single;
    expect(item.name, '课表工具');
    expect(item.url, 'https://example.com/tool');
    expect(item.bundled, isFalse);
  });

  test('宿主管线：确认拿到摘要、取消回 cancelled、不需要校园登录、提交失败不报结果未确认', () async {
    // 非演示、没登录：装拓展在本机，不该被 login_required 拦
    expect(AppState.I.loggedIn, isFalse);
    final seen = <String>[];
    final deny = PhoneMcpWrites(PluginRegistry.I, {CampusWrite.extension}, (
      action,
      summary,
    ) async {
      seen.add('${action.name}: $summary');
      return false;
    });
    expect(
      deny.tools.map((t) => t.tool),
      containsAll([
        'search_extensions',
        'inspect_extension',
        'install_extension',
      ]),
    );
    const bookmark = {
      'method': 'bookmark',
      'name': '课表工具',
      'url': 'https://example.com/tool',
    };
    await expectLater(
      deny.call(
        PhoneWriteTool.installExtension,
        bookmark,
        CampusWriteRefs(),
        () => true,
      ),
      code('cancelled'),
    );
    expect(seen.single, startsWith('extension: 添加网址书签\n课表工具'));

    final allow = PhoneMcpWrites(PluginRegistry.I, {
      CampusWrite.extension,
    }, (_, _) async => true);
    final added =
        await allow.call(
              PhoneWriteTool.installExtension,
              bookmark,
              CampusWriteRefs(),
              () => true,
            )
            as Map;
    expect(added['status'], 'added');

    // 确认弹窗期间别的途径装上了同 id：提交阶段失败是「确定没装上」，不能报成未确认
    final bytes = toolZip();
    ScannedBundleInstaller.debugDownload = (_) async => bytes;
    final racing = PhoneMcpWrites(PluginRegistry.I, {CampusWrite.extension}, (
      _,
      _,
    ) async {
      await ExtensionStore.I.add(
        const ExtensionItem(id: 'sit.demo-tool', name: 'x', url: ''),
      );
      return true;
    });
    await expectLater(
      racing.call(
        PhoneWriteTool.installExtension,
        {
          'method': 'url',
          'url': 'https://example.com/sit.demo-tool.zip',
          'sha256': sha256.convert(bytes).toString(),
        },
        CampusWriteRefs(),
        () => true,
      ),
      code('ext_id_exists'),
    );
  });
}
