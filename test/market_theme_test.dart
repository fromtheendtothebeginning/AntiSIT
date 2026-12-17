import 'dart:convert';

import 'package:campus_core/campus_core.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_ext/plugin_ext.dart';
import 'package:plugin_ext/market/market_view_tiles.dart';
import 'package:plugin_theme_glass/plugin_theme_glass.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 主题插件的市场数据流：JsonThemePlugin 的 desc/author、目录解析与校验、
/// 安装 / 更新 / 卸载、来源记录、本地冲突与内置冲突、依赖规划忽略主题。
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PluginRegistry.I = PluginRegistry(themes: const [GlassTheme()]);
    ThemeInstallStore.I = ThemeInstallStore();
  });

  String hex(List<int> bytes) => sha256.convert(bytes).toString();

  Map<String, Object?> themeMap({String id = 'theme.moonlight'}) => {
    'id': id,
    'name': '月白',
    'desc': '清冷的月白配色',
    'author': 'me',
    'light': {
      'bg': '#E3E9F2',
      'surface': '#FFFFFF',
      'accent': '#3E639B',
      'gold': '#8A6420',
      'text': '#16233A',
    },
    'dark': {
      'bg': '#0B1322',
      'surface': '#111A2B',
      'accent': '#93B1D4',
      'gold': '#E4B863',
      'text': '#FFFFFF',
    },
  };

  List<int> themeBytes({String id = 'theme.moonlight'}) =>
      utf8.encode(jsonEncode(themeMap(id: id)));

  Map<String, Object?> entryJson(
    List<int> bytes, {
    String id = 'theme.moonlight',
    String version = '1.0.0',
    String path = 'themes/theme.moonlight/1.0.0.json',
    String? sha,
  }) => {
    'id': id,
    'name': '月白',
    'desc': '清冷的月白配色',
    'author': 'me',
    'category': '主题',
    'icon': 'brush',
    'type': 'theme',
    'version': version,
    'theme': path,
    'sha256': sha ?? hex(bytes),
    'size': bytes.length,
  };

  MarketEntry themeEntry(
    List<int> bytes, {
    String id = 'theme.moonlight',
    String version = '1.0.0',
    String sourceId = '',
    String minAppVersion = '',
  }) => MarketEntry(
    id: id,
    name: '月白',
    desc: '清冷的月白配色',
    author: 'me',
    category: '主题',
    icon: 'brush',
    type: 'theme',
    version: version,
    url: '',
    homepage: '',
    zip: '',
    theme: 'themes/$id/$version.json',
    sha256: hex(bytes),
    size: bytes.length,
    permissions: const [],
    minAppVersion: minAppVersion,
    sourceId: sourceId,
  );

  group('JsonThemePlugin 的 desc / author', () {
    test('往返保留，旧 JSON（无这两个字段）照常解析', () {
      final t = JsonThemePlugin.parse(jsonEncode(themeMap()));
      expect(t.desc, '清冷的月白配色');
      expect(t.author, 'me');
      expect(t.description, '清冷的月白配色');

      final back = JsonThemePlugin.parse(jsonEncode(t.toJson()));
      expect(back.id, t.id);
      expect(back.name, t.name);
      expect(back.desc, t.desc);
      expect(back.author, t.author);

      final raw = themeMap()
        ..remove('desc')
        ..remove('author');
      final old = JsonThemePlugin.parse(jsonEncode(raw));
      expect(old.desc, isEmpty);
      expect(old.author, isEmpty);
      expect(old.description, isNotEmpty, reason: '没写 desc 用默认说明');
      expect(old.toJson().containsKey('desc'), isFalse);
    });
  });

  group('市场目录解析 theme 条目', () {
    test('合法条目保留，artifactPath 指向主题 JSON', () {
      final bytes = themeBytes();
      final raw = {
        'schema': 1,
        'extensions': [entryJson(bytes)],
      };
      final list = parseCatalog(utf8.encode(jsonEncode(raw)));
      final e = list.single;
      expect(e.isTheme, isTrue);
      expect(e.type, 'theme');
      expect(e.theme, 'themes/theme.moonlight/1.0.0.json');
      expect(e.artifactPath, 'themes/theme.moonlight/1.0.0.json');
      expect(e.sha256, hex(bytes));
      expect(e.usable, isTrue);
    });

    test('坏字段的 theme 条目被跳过，不影响同目录里的好条目', () {
      final bytes = themeBytes();
      final ok = entryJson(bytes);
      final badPath = entryJson(bytes, id: 'theme.a', path: '../theme.a.json');
      final badAbs = entryJson(bytes, id: 'theme.b', path: '/themes/x.json');
      final badUrl = entryJson(bytes, id: 'theme.c', path: 'https://x/y.json');
      final badExt = entryJson(bytes, id: 'theme.d', path: 'themes/x/y.txt');
      final badSha = entryJson(bytes, id: 'theme.e', sha: 'zz' * 32);
      final badVer = entryJson(bytes, id: 'theme.f', version: '1.0');
      final raw = {
        'schema': 1,
        'extensions': [ok, badPath, badAbs, badUrl, badExt, badSha, badVer],
      };
      final list = parseCatalog(utf8.encode(jsonEncode(raw)));
      expect(list.map((e) => e.id), ['theme.moonlight']);
    });
  });

  group('安装 / 更新 / 卸载主题', () {
    test('安装后进入注册表并自动应用，来源与版本落盘', () async {
      final store = await loadStore();
      final bytes = themeBytes();
      final entry = themeEntry(bytes);
      final installer = MarketInstaller(themes: store);
      installer.downloadOverride = (_) async => bytes;

      await installer.installTheme(entry);

      final r = PluginRegistry.I;
      final custom = r.customThemes.single;
      expect(custom.id, 'theme.moonlight');
      expect(custom.name, '月白');
      expect(custom.desc, '清冷的月白配色');
      expect(custom.author, 'me');
      expect(r.theme.id, 'theme.moonlight', reason: '安装主题会立即应用');
      expect(installer.entryInstalled(entry), isTrue);
      expect(store.metaOf('theme.moonlight')!.version, '1.0.0');
      expect(store.metaOf('theme.moonlight')!.sourceId, '');
      expect(installer.hasUpdate(entry), isFalse);

      // 重启后重新 load：记录还在、主题仍在注册表
      final again = ThemeInstallStore();
      await again.load();
      expect(again.metaOf('theme.moonlight')!.version, '1.0.0');
    });

    test('版本升高或同版本换内容都算可更新；卸掉旧装新后记录跟着变', () async {
      final store = await loadStore();
      final v1 = themeBytes();
      final installer = MarketInstaller(themes: store);
      installer.downloadOverride = (_) async => v1;
      final e1 = themeEntry(v1);
      await installer.installTheme(e1);

      final e2 = themeEntry(v1, version: '1.1.0');
      expect(installer.hasUpdate(e2), isTrue);
      final raw = themeMap();
      final changed = utf8.encode(
        jsonEncode({
          ...raw,
          'light': {...(raw['light'] as Map), 'bg': '#E3E9F3'},
        }),
      );
      final sameVersionNewSha = themeEntry(changed);
      expect(installer.hasUpdate(sameVersionNewSha), isTrue);

      installer.downloadOverride = (_) async => changed;
      await installer.installTheme(sameVersionNewSha);
      expect(store.metaOf('theme.moonlight')!.sha256, hex(changed));
      expect(
        PluginRegistry.I.customThemes
            .where((t) => t.id == 'theme.moonlight')
            .length,
        1,
      );
    });

    test('哈希不符 / 非 UTF-8 文本 / JSON 格式错 / id 不一致：都不改注册表', () async {
      final store = await loadStore();
      final installer = MarketInstaller(themes: store);
      final registry = PluginRegistry.I;

      final good = themeBytes();
      final badHash = themeEntry(good);
      installer.downloadOverride = (_) async => utf8.encode('{}');
      await expectLater(
        installer.installTheme(badHash),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('不一致'),
          ),
        ),
      );

      final broken = List<int>.filled(100, 0xff);
      installer.downloadOverride = (_) async => broken;
      await expectLater(
        installer.installTheme(themeEntry(broken)),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('UTF-8'),
          ),
        ),
      );

      final notTheme = utf8.encode('{"hello":1}');
      installer.downloadOverride = (_) async => notTheme;
      await expectLater(
        installer.installTheme(themeEntry(notTheme)),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('格式不对'),
          ),
        ),
      );

      final otherId = themeBytes(id: 'theme.other');
      installer.downloadOverride = (_) async => otherId;
      await expectLater(
        installer.installTheme(themeEntry(otherId)),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('不一致'),
          ),
        ),
      );
      expect(registry.customThemes, isEmpty);
      expect(store.metaOf('theme.moonlight'), isNull);
    });

    test('体积上限：超限直接拒绝', () async {
      final store = await loadStore();
      final installer = MarketInstaller(themes: store);
      final huge = List<int>.filled(MarketInstaller.themeMaxBytes + 1, 32);
      installer.downloadOverride = (_) async => huge;
      await expectLater(
        installer.installTheme(themeEntry(huge)),
        throwsA(
          isA<StateError>().having((e) => e.message, 'message', contains('太大')),
        ),
      );
      expect(PluginRegistry.I.customThemes, isEmpty);
    });

    test('内置同 id 主题冲突：拒绝安装', () async {
      final store = await loadStore();
      final bytes = themeBytes(id: 'theme.glass');
      final installer = MarketInstaller(themes: store);
      installer.downloadOverride = (_) async => bytes;
      await expectLater(
        installer.installTheme(themeEntry(bytes, id: 'theme.glass')),
        throwsA(
          isA<StateError>().having((e) => e.message, 'message', contains('冲突')),
        ),
      );
      expect(PluginRegistry.I.theme.id, GlassTheme().id);
      expect(PluginRegistry.I.customThemes, isEmpty);
    });

    test('本机已有同 id 的自定义主题（本地导入，无市场记录）：拒绝覆盖', () async {
      final store = await loadStore();
      await PluginRegistry.I.addTheme(
        JsonThemePlugin.parse(jsonEncode(themeMap())),
      );
      final bytes = themeBytes();
      final installer = MarketInstaller(themes: store);
      installer.downloadOverride = (_) async => bytes;
      await expectLater(
        installer.installTheme(themeEntry(bytes)),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('自定义主题'),
          ),
        ),
      );
      expect(store.metaOf('theme.moonlight'), isNull);
    });

    test('同一个 id 换了源：拒绝接管', () async {
      final store = await loadStore();
      final bytes = themeBytes();
      final installer = MarketInstaller(themes: store);
      installer.downloadOverride = (_) async => bytes;
      await installer.installTheme(themeEntry(bytes, sourceId: 'src-a'));
      await expectLater(
        installer.installTheme(themeEntry(bytes, sourceId: 'src-b')),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('不能换到'),
          ),
        ),
      );
      expect(store.metaOf('theme.moonlight')!.sourceId, 'src-a');
    });

    test('minAppVersion 高于当前 App：在下载前拦下', () async {
      final saved = ExtensionItem.appVersionLoader;
      addTearDown(() => ExtensionItem.appVersionLoader = saved);
      ExtensionItem.appVersionLoader = () async => '1.48.0';
      final store = await loadStore();
      final bytes = themeBytes();
      final installer = MarketInstaller(themes: store);
      var downloaded = false;
      installer.downloadOverride = (_) async {
        downloaded = true;
        return bytes;
      };
      await expectLater(
        installer.installTheme(themeEntry(bytes, minAppVersion: '9.0.0')),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('升级 App'),
          ),
        ),
      );
      expect(downloaded, isFalse);
    });

    test('卸载：从注册表消失，正在用则回落默认主题，记录清掉', () async {
      final store = await loadStore();
      final bytes = themeBytes();
      final installer = MarketInstaller(themes: store);
      installer.downloadOverride = (_) async => bytes;
      await installer.installTheme(themeEntry(bytes));
      expect(PluginRegistry.I.theme.id, 'theme.moonlight');

      await installer.uninstallTheme('theme.moonlight');
      expect(PluginRegistry.I.customThemes, isEmpty);
      expect(PluginRegistry.I.theme.id, GlassTheme().id);
      expect(store.metaOf('theme.moonlight'), isNull);
    });

    test('在外观里长按删除主题后，市场安装记录同步清掉', () async {
      final store = await loadStore();
      final bytes = themeBytes();
      final installer = MarketInstaller(themes: store);
      installer.downloadOverride = (_) async => bytes;
      await installer.installTheme(themeEntry(bytes));

      await PluginRegistry.I.removeTheme('theme.moonlight');
      expect(store.metaOf('theme.moonlight'), isNull);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final again = ThemeInstallStore();
      await again.load();
      expect(again.metaOf('theme.moonlight'), isNull);
    });
  });

  group('市场主题卡片', () {
    Widget wrap(MarketEntryCard card) => MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: card)),
    );

    MarketEntryCard card(
      MarketEntry e, {
      required bool installed,
      required bool applied,
      required bool update,
      required VoidCallback onOpen,
      required VoidCallback onInstall,
      required VoidCallback onUninstall,
    }) => MarketEntryCard(
      entry: e,
      installed: installed,
      applied: applied,
      update: update,
      needsApp: false,
      focused: false,
      busy: false,
      onOpen: onOpen,
      onInstall: onInstall,
      onUninstall: onUninstall,
    );

    testWidgets('未安装：显示「安装」与「主题」标签，点击走安装回调', (tester) async {
      final e = themeEntry(themeBytes());
      var installs = 0;
      await tester.pumpWidget(
        wrap(
          card(
            e,
            installed: false,
            applied: false,
            update: false,
            onOpen: () {},
            onInstall: () => installs++,
            onUninstall: () {},
          ),
        ),
      );
      expect(find.textContaining('主题'), findsWidgets);
      expect(find.text('安装'), findsOneWidget);
      expect(find.byIcon(Icons.delete_outline), findsNothing);
      await tester.tap(find.text('安装'));
      expect(installs, 1);
    });

    testWidgets('已安装未应用：显示「应用」与卸载；点应用走 onOpen，点删除走 onUninstall', (
      tester,
    ) async {
      final e = themeEntry(themeBytes());
      var opened = 0;
      var uninstalls = 0;
      await tester.pumpWidget(
        wrap(
          card(
            e,
            installed: true,
            applied: false,
            update: false,
            onOpen: () => opened++,
            onInstall: () {},
            onUninstall: () => uninstalls++,
          ),
        ),
      );
      expect(find.text('应用'), findsOneWidget);
      expect(find.text('打开'), findsNothing);
      await tester.tap(find.text('应用'));
      expect(opened, 1);
      await tester.tap(find.byIcon(Icons.delete_outline));
      expect(uninstalls, 1);
    });

    testWidgets('使用中：「使用中」按钮禁用，点击不触发应用', (tester) async {
      final e = themeEntry(themeBytes());
      var opened = 0;
      await tester.pumpWidget(
        wrap(
          card(
            e,
            installed: true,
            applied: true,
            update: false,
            onOpen: () => opened++,
            onInstall: () {},
            onUninstall: () {},
          ),
        ),
      );
      expect(find.text('使用中'), findsOneWidget);
      expect(find.text('应用'), findsNothing);
      await tester.tap(find.text('使用中'));
      expect(opened, 0);
    });

    testWidgets('有新版：显示「更新」，点击走安装（更新）回调，不显示卸载', (tester) async {
      final e = themeEntry(themeBytes());
      var installs = 0;
      await tester.pumpWidget(
        wrap(
          card(
            e,
            installed: true,
            applied: true,
            update: true,
            onOpen: () {},
            onInstall: () => installs++,
            onUninstall: () {},
          ),
        ),
      );
      expect(find.text('更新'), findsOneWidget);
      expect(find.text('应用'), findsNothing);
      expect(find.byIcon(Icons.delete_outline), findsNothing);
      await tester.tap(find.text('更新'));
      expect(installs, 1);
    });
  });
}

Future<ThemeInstallStore> loadStore() async {
  final store = ThemeInstallStore();
  await store.load();
  return store;
}
