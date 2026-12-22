import 'dart:convert';

import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_ext/plugin_ext.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 拓展 id 与键都允许点号：命名空间必须无歧义，旧键按已装 id 最长匹配迁移。
void main() {
  String itemJson(String id) => jsonEncode({
    'id': id,
    'name': id,
    'url': '/tmp/$id/main.js',
    'bundled': true,
    'runtime': 'cordis',
    'permissionsEnforced': true,
    'permissions': <String>[],
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ExtensionStore.I = ExtensionStore();
    ExtensionStore.builtins = const [];
    SecureStore.I = MemorySecureStore();
  });

  test('storage：foo.bar + x 与 foo + bar.x 不撞键，clearData 只清自己', () async {
    final store = ExtensionStore.I;
    await store.dataSet('foo.bar', 'x', 'A');
    await store.dataSet('foo', 'bar.x', 'B');
    await store.dataSet('foo', 'plain', 'C');
    expect(await store.dataGet('foo.bar', 'x'), 'A');
    expect(await store.dataGet('foo', 'bar.x'), 'B');
    expect(await store.dataGet('foo', 'plain'), 'C');

    final sp = await SharedPreferences.getInstance();
    expect(
      sp.getKeys().where(
        (k) => k.startsWith('plugin.ext.data.') && !k.contains('@'),
      ),
      isEmpty,
      reason: '新写入只用编码后的命名空间',
    );

    expect(await store.clearData('foo'), 2);
    expect(await store.dataGet('foo', 'bar.x'), isNull);
    expect(await store.dataGet('foo', 'plain'), isNull);
    expect(await store.dataGet('foo.bar', 'x'), 'A', reason: '不能误删更长 id 的数据');
  });

  test('加载清单时迁移 storage / secrets / consent 旧键，按最长 id 归属', () async {
    SharedPreferences.setMockInitialValues({
      'plugin.ext.items': <String>[itemJson('foo'), itemJson('foo.bar')],
      'plugin.ext.data.foo.bar.x': '1',
      'plugin.ext.data.foo.plain': '2',
      'plugin.ext.consent.foo.bar.cap': true,
    });
    final sec = SecureStore.I as MemorySecureStore;
    sec.mem['plugin.ext.secret.foo.bar.x'] = 'A';
    sec.mem['plugin.ext.secret.foo.plain'] = 'P';
    ExtensionStore.I = ExtensionStore();
    await ExtensionStore.I.load();

    final store = ExtensionStore.I;
    expect(await store.dataGet('foo.bar', 'x'), 1);
    expect(await store.dataGet('foo', 'plain'), 2);
    expect(
      await store.dataGet('foo', 'bar.x'),
      isNull,
      reason: '旧 foo.bar 数据不能归给 foo',
    );
    final sp = await SharedPreferences.getInstance();
    expect(
      sp.getKeys().where(
        (k) =>
            k.startsWith('plugin.ext.data.') ||
            (k.startsWith('plugin.ext.consent.') &&
                k != 'plugin.ext.consent.schema'),
      ),
      everyElement(contains('@')),
      reason: '旧 data / consent 键迁移后删除',
    );

    expect(await ExtSecrets.get('foo.bar', 'x'), 'A');
    expect(await ExtSecrets.get('foo', 'plain'), 'P');
    expect(await ExtSecrets.get('foo', 'bar.x'), isNull);
    expect(
      sec.mem.keys.where((k) => k.startsWith('plugin.ext.secret.')),
      everyElement(contains('@')),
    );

    final grantsFooBar = await ExtConsentService.I.grants('foo.bar');
    expect(grantsFooBar['cap'], isTrue);
    final grantsFoo = await ExtConsentService.I.grants('foo');
    expect(grantsFoo['bar.cap'], isNull, reason: 'foo.bar 的授权不能算到 foo 头上');

    // 迁移后旧键回退停用：再写旧格式也读不到
    sec.mem['plugin.ext.secret.foo.extra'] = 'OLD';
    expect(await ExtSecrets.get('foo', 'extra'), isNull);
  });

  test('secrets / consent 新写入按编码 id 隔离', () async {
    await ExtSecrets.set('foo.bar', 'x', 'A');
    await ExtSecrets.set('foo', 'bar.x', 'B');
    expect(await ExtSecrets.get('foo.bar', 'x'), 'A');
    expect(await ExtSecrets.get('foo', 'bar.x'), 'B');

    await ExtConsentService.I.allow('foo.bar', 'cap');
    await ExtConsentService.I.allow('foo', 'bar.cap');
    expect((await ExtConsentService.I.grants('foo.bar'))['cap'], isTrue);
    expect((await ExtConsentService.I.grants('foo'))['bar.cap'], isTrue);
    await ExtConsentService.I.revokeAll('foo');
    expect((await ExtConsentService.I.grants('foo')).isEmpty, isTrue);
    expect((await ExtConsentService.I.grants('foo.bar'))['cap'], isTrue);
  });
}
