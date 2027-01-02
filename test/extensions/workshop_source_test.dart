import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

/// 拓展工坊不再编译进 App：源码在 `extensions/anticraft.workshop`，作为官方市场包安装。
/// 这里验清单是市场包字段、宿主资产里没有它，以及装上后能拼出 Cordis 页面。
void main() {
  setUpExtensionEnv();

  group('拓展工坊（官方市场包）', () {
    test('源码清单是完整的市场包字段，宿主资产里没有内置拓展', () {
      final manifest =
          jsonDecode(File('$workshopSourceDir/ext.json').readAsStringSync())
              as Map<String, dynamic>;
      expect(manifest['id'], 'anticraft.workshop');
      expect(manifest['id'], ExtBridge.workshopExtId, reason: '桥接的特权 id 要对得上');
      expect(manifest['type'], 'bundle');
      expect(manifest['runtime'], 'cordis');
      expect(manifest['main'], 'main.js');
      expect(manifest['style'], 'style.css');
      expect(manifest['version'], matches(RegExp(r'^\d+\.\d+\.\d+$')));
      expect(manifest['author'], isNotEmpty);
      expect(manifest['category'], isNotEmpty);
      expect(manifest['minAppVersion'], matches(RegExp(r'^\d+\.\d+\.\d+')));
      expect(
        manifest['permissions'],
        containsAll(<String>['storage', 'ai', 'files', 'voice', 'clipboard']),
        reason: '工坊用到的接口权限都要声明：它现在和别的市场包一样走权限门',
      );
      for (final f in ['ext.json', 'main.js', 'style.css']) {
        expect(File('$workshopSourceDir/$f').existsSync(), isTrue, reason: f);
      }
      final pubspec = File(
        'packages/plugin_ext/pubspec.yaml',
      ).readAsStringSync();
      expect(pubspec, isNot(contains('assets/builtin')));
      expect(
        Directory('packages/plugin_ext/assets/builtin').existsSync(),
        isFalse,
      );
    });

    test('版本门槛对齐：当前 App 满足工坊要求，最后一个旧版被挡住', () {
      final manifest =
          jsonDecode(File('$workshopSourceDir/ext.json').readAsStringSync())
              as Map<String, dynamic>;
      final min = '${manifest['minAppVersion']}';
      final pubspec = File('pubspec.yaml').readAsStringSync();
      final versionLine = RegExp(
        r'^version:\s*(\S+)\s*$',
        multiLine: true,
      ).firstMatch(pubspec)!.group(1)!;
      final appVersion = versionLine.split('+').first;
      expect(
        compareVersions(appVersion, min),
        greaterThanOrEqualTo(0),
        reason: '当前 pubspec 版本 $appVersion 必须满足工坊 minAppVersion $min',
      );
      final item = ExtensionItem(
        id: manifest['id'] as String,
        name: manifest['name'] as String,
        url: '',
        bundled: true,
        runtime: ExtensionItem.runtimeCordis,
        minAppVersion: min,
      );
      expect(
        item.needsNewerApp('1.49.5-dev.6'),
        isTrue,
        reason: '旧版 App 会拒绝非内置包的 workshop.*，市场必须在下载前拦住',
      );
      expect(item.needsNewerApp(appVersion), isFalse);
      expect(item.needsNewerApp('1.49.5-dev.8'), isFalse);
      expect(item.needsNewerApp('1.49.5-dev.10'), isFalse, reason: '数字段按数值比较');
    });

    test('官方市场包装上后能拼出 Cordis 页面，main.js 不裸奔', () async {
      final item = await installWorkshopSource();
      expect(item.official, isTrue, reason: '官方目录装的才算官方，才有 workshop.*');
      final page = await CordisBundleLoader.load(item, appVersion: '1.25.0');
      expect(page.html, contains('正在启动「拓展工坊」'));
      expect(page.html, contains('workshop.list'), reason: '宿主服务已注入');
      expect(
        page.html,
        contains('workshop.session.create'),
        reason: '多对话接口已注入',
      );
      expect(
        page.html,
        contains('workshop.session.rename'),
        reason: '重命名对话接口已注入',
      );
      expect(page.html, contains('workshop.renameDraft'), reason: '重命名拓展接口已注入');
      expect(page.html, contains('ai.chatToolsStream'), reason: '流式 AI 接口已注入');
      expect(page.html, contains("script-src 'unsafe-inline' blob:"));
      expect(
        page.html,
        isNot(contains('你是 AntiSIT「拓展工坊」里的编码 Agent')),
        reason: 'main.js 走 base64，不应直接出现在 HTML 里',
      );
    });

    test('草稿工作区：新建 / 读写 / 校验 / 安装', () async {
      final dir = Directory.systemTemp.createTempSync('ext_workshop_');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      final savedDocs = ExtensionStore.documentsDirectory;
      ExtensionStore.documentsDirectory = () async => dir.path;
      addTearDown(() => ExtensionStore.documentsDirectory = savedDocs);

      final workshop = WorkshopStore(documentsDirectory: () async => dir.path);
      final draft = await workshop.create(name: '喝水记录');
      expect(draft.manifest.name, '喝水记录');
      final files = await workshop.listFiles(draft.id);
      expect(
        files.map((f) => f.path),
        containsAll(['ext.json', 'main.js', 'style.css']),
      );

      final main = await workshop.readFileVersioned(draft.id, 'main.js');
      expect(main.content, contains('export default'));
      expect(main.version, matches(RegExp(r'^[0-9a-f]{64}$')));
      expect(await workshop.validate(draft.id), isEmpty);

      await workshop.writeFile(
        draft.id,
        'main.js',
        'export default { apply(ctx) { ctx.ui.root.textContent = "hi" } }',
        expectedVersion: main.version,
      );
      expect((await workshop.validate(draft.id)), isEmpty);

      await workshop.writeFile(
        draft.id,
        'app.js',
        'localStorage.setItem("x", 1)',
      );
      expect(
        (await workshop.validate(draft.id)).join(),
        contains('localStorage'),
      );

      expect(
        () => workshop.readFile(draft.id, '../evil.txt'),
        throwsA(isA<FormatException>()),
      );

      final app = await workshop.readFileVersioned(draft.id, 'app.js');
      await workshop.deleteFile(
        draft.id,
        'app.js',
        expectedVersion: app.version,
      );
      await workshop.writeFile(
        draft.id,
        'files.js',
        'const picked = await ctx.files.pick({ accept: ".txt" });',
      );
      expect(
        (await workshop.validate(draft.id)).join(),
        contains('ctx.files'),
        reason: '用了 ctx.files 却没声明 files 权限要提醒',
      );
      final filesJs = await workshop.readFileVersioned(draft.id, 'files.js');
      await workshop.deleteFile(
        draft.id,
        'files.js',
        expectedVersion: filesJs.version,
      );
      await expectLater(
        workshop.deleteFile(draft.id, 'ext.json'),
        throwsA(isA<FormatException>()),
      );
      final item = await workshop.install(draft.id);
      expect(item.id, draft.id);
      expect(item.runtime, ExtensionItem.runtimeCordis);
      expect(item.bundled, isTrue);
      expect(File(item.url).existsSync(), isTrue);
      expect(File(item.url).readAsStringSync(), contains('ctx.ui.root'));
      expect(ExtensionStore.I.items.any((e) => e.id == draft.id), isTrue);
    });
  });
}
