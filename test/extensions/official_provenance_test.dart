import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'harness.dart';

/// 内容来源的信任判定：只有官方签名目录装的才算官方；特权接口与 id 保护按它判。
/// 拓展工坊改成市场包、id 从 builtin.workshop 改为 anticraft.workshop，靠这里守住。
void main() {
  setUpExtensionEnv();

  test('只有官方目录装的算官方；第三方源 / 扫码 / 手填都不算', () {
    const base = ExtensionItem(
      id: 'x',
      name: 'x',
      url: '',
      bundled: true,
      runtime: ExtensionItem.runtimeCordis,
    );
    expect(base.official, isFalse, reason: '手填 / 导入的本地包');
    expect(
      base.copyWith(fromMarket: true).official,
      isTrue,
      reason: '官方目录：sourceId 为空',
    );
    expect(
      base.copyWith(fromMarket: true, sourceId: 'gh:a/b').official,
      isFalse,
      reason: '第三方源没有维护者签名',
    );
    expect(
      base.copyWith(permissionsEnforced: true).official,
      isFalse,
      reason: '扫码 / 导入',
    );
  });

  test('isOfficial：只有已装官方包的 id 才归官方', () async {
    final store = ExtensionStore.I;
    expect(store.isOfficial('sit.official'), isFalse);
    await store.add(
      const ExtensionItem(
        id: 'sit.official',
        name: 'o',
        url: '',
        bundled: true,
        fromMarket: true,
      ),
    );
    await store.add(
      const ExtensionItem(
        id: 'sit.third',
        name: 't',
        url: '',
        bundled: true,
        fromMarket: true,
        sourceId: 'gh:a/b',
      ),
    );
    expect(store.isOfficial('sit.official'), isTrue);
    expect(store.isOfficial('sit.third'), isFalse);
    expect(store.isOfficial('none'), isFalse);
  });

  test('草稿不能顶着已装官方拓展的 id 装；第三方源的仍可覆盖', () async {
    final dir = Directory.systemTemp.createTempSync('ext_official_');
    final savedDocs = ExtensionStore.documentsDirectory;
    ExtensionStore.documentsDirectory = () async => dir.path;
    addTearDown(() {
      ExtensionStore.documentsDirectory = savedDocs;
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final store = ExtensionStore.I;
    await store.add(
      ExtensionItem(
        id: 'sit.official',
        name: 'o',
        url: '${dir.path}/ext/sit.official/main.js',
        bundled: true,
        runtime: ExtensionItem.runtimeCordis,
        version: '1.0.0',
        fromMarket: true,
      ),
    );
    await store.add(
      ExtensionItem(
        id: 'sit.third',
        name: 't',
        url: '${dir.path}/ext/sit.third/main.js',
        bundled: true,
        runtime: ExtensionItem.runtimeCordis,
        version: '1.0.0',
        fromMarket: true,
        sourceId: 'gh:a/b',
      ),
    );
    final workshop = WorkshopStore(documentsDirectory: () async => dir.path);

    // 官方包：拒。否则草稿会替换它的文件却沿用 fromMarket / sourceId，等于拿到官方特权。
    final officialDraft = await workshop.create(id: 'sit.official');
    await expectLater(
      workshop.install(officialDraft.id),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('官方拓展的 id'),
        ),
      ),
    );
    expect(
      File('${dir.path}/ext/sit.official/main.js').existsSync(),
      isFalse,
      reason: '官方包的目录不能被草稿动',
    );

    // 第三方源的：沿用旧行为，允许草稿覆盖（改别人的拓展）。
    final thirdDraft = await workshop.create(id: 'sit.third');
    final item = await workshop.install(thirdDraft.id);
    expect(item.id, 'sit.third');
    expect(
      ExtensionStore.I.items.where((e) => e.id == 'sit.third'),
      hasLength(1),
    );
  });

  test('工坊改 id：旧 id 下的数据 / 授权 / 排序 / 尺寸搬到新 id，新 id 已有的不动', () async {
    const old = 'builtin.workshop';
    const neu = 'anticraft.workshop';
    const data = 'plugin.ext.data.';
    const consent = 'plugin.ext.consent.';
    final dir = Directory.systemTemp.createTempSync('ext_rename_');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final workshop = ExtensionItem(
      id: neu,
      name: '拓展工坊',
      url: '${dir.path}/ext/$neu/main.js',
      bundled: true,
      runtime: ExtensionItem.runtimeCordis,
      version: '1.3.0',
      permissions: const ['storage'],
      fromMarket: true,
    );
    SharedPreferences.setMockInitialValues({
      'plugin.ext.items': [jsonEncode(workshop.toJson())],
      extNamespacedKey(data, old, 'model'): '"gpt"',
      extNamespacedKey(data, old, 'plan_mode'): 'true',
      // 新 id 下已经有一份：不能被旧数据盖掉
      extNamespacedKey(data, neu, 'plan_mode'): 'false',
      extNamespacedKey(consent, old, 'clipboard.read'): true,
      'plugin.ext.order': ['other', old],
      'plugin.ext.sizes': '{"$old":"1x3"}',
      'plugin.ext.builtin_card': '{"$old":{"name":"x"}}',
    });
    ExtensionStore.I = ExtensionStore();
    final store = ExtensionStore.I;
    await store.load();
    final sp = await SharedPreferences.getInstance();

    expect(await store.dataGet(neu, 'model'), 'gpt', reason: '键值数据搬到新 id');
    expect(await store.dataGet(neu, 'plan_mode'), false, reason: '新 id 已有的不动');
    expect(await store.dataGet(old, 'model'), isNull, reason: '旧键搬走');
    expect(
      sp.getKeys().where((k) => k.startsWith(extNamespacedPrefix(data, old))),
      isEmpty,
    );
    expect((await ExtConsentService.I.grants(neu))['clipboard.read'], isTrue);
    expect(await ExtConsentService.I.grants(old), isEmpty);
    expect(sp.getStringList('plugin.ext.order'), ['other', neu]);
    expect(store.sizeOf(neu), GridCardSize.parse('1x3'));
    expect(sp.containsKey('plugin.ext.builtin_card'), isFalse);

    // 幂等：再启动一次不会再动
    ExtensionStore.I = ExtensionStore();
    await ExtensionStore.I.load();
    expect(await ExtensionStore.I.dataGet(neu, 'model'), 'gpt');
    expect(sp.getStringList('plugin.ext.order'), ['other', neu]);
  });
}
