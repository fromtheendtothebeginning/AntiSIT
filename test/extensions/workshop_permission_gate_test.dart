import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_ext/plugin_ext.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 工坊草稿也是「别人/模型写的代码」：预览与安装都必须走权限门；
/// 旧版本落盘的工坊条目没有 enforced 字段，加载时补标并回写。
void main() {
  late Directory dir;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ExtensionStore.I = ExtensionStore();
    ExtensionStore.builtins = const [];
    dir = Directory.systemTemp.createTempSync('ext_workshop_gate_');
    ExtensionStore.documentsDirectory = () async => dir.path;
  });

  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test('工坊草稿的预览项与安装项都带 permissionsEnforced', () async {
    final store = WorkshopStore(documentsDirectory: () async => dir.path);
    final draft = await store.create(id: 'sit.workshop-gate');
    expect(draft.manifest.permissions, isEmpty);

    final preview = store.itemOf(draft);
    expect(preview.gated, isTrue, reason: '预览也必须按草稿清单声明权限');
    expect(preview.permissionsEnforced, isTrue);

    final installed = await store.install(draft.id);
    expect(installed.gated, isTrue);
    expect(installed.permissionsEnforced, isTrue);
    final saved = ExtensionStore.I.items.singleWhere((e) => e.id == draft.id);
    expect(saved.gated, isTrue);
    // 再 install 一次走 copyWith 分支，标记不能丢
    final again = await store.install(draft.id);
    expect(again.gated, isTrue);
    expect(again.permissionsEnforced, isTrue);
  });

  test('旧 git 版本落盘的工坊条目缺 enforced：load 自动补标并回写', () async {
    final legacy = jsonEncode({
      'id': 'sit.legacy-workshop',
      'name': '旧工坊草稿',
      'url': '${dir.path}/ext/sit.legacy-workshop/main.js',
      'bundled': true,
      'runtime': 'cordis',
      'version': '1.0.0',
      'permissions': <String>[],
    });
    SharedPreferences.setMockInitialValues({
      'plugin.ext.items': <String>[legacy],
    });
    ExtensionStore.I = ExtensionStore();
    await ExtensionStore.I.load();
    final item = ExtensionStore.I.items.single;
    expect(item.gated, isTrue, reason: '旧数据没有 enforced 也要按别人写的包受权限门约束');
    expect(item.permissionsEnforced, isTrue);
    final raw = (await SharedPreferences.getInstance())
        .getStringList('plugin.ext.items')!
        .single;
    expect(raw, contains('"enforced":true'), reason: '迁移后回写，避免每次启动重复迁移');
  });

  test('正在用的手动远程书签不被误锁', () async {
    final remote = jsonEncode({
      'id': 'e-user-bookmark',
      'name': '我的书签',
      'url': 'https://example.com/app',
      'permissions': <String>[],
    });
    SharedPreferences.setMockInitialValues({
      'plugin.ext.items': <String>[remote],
    });
    ExtensionStore.I = ExtensionStore();
    await ExtensionStore.I.load();
    final item = ExtensionStore.I.items.single;
    expect(item.gated, isFalse);
    expect(item.permissionsEnforced, isFalse);
  });

  testWidgets('工坊草稿未声明 secrets：secrets.get 被权限门拒绝', (tester) async {
    final store = WorkshopStore(documentsDirectory: () async => dir.path);
    final draft = await store.create(id: 'sit.workshop-secrets');
    final item = store.itemOf(draft);
    late ExtBridge bridge;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) {
              bridge = ExtBridge(extId: item.id, context: ctx, item: item);
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    await expectLater(
      bridge.call('secrets.get', {'key': 'token'}),
      throwsA(predicate((e) => '$e'.contains('没有声明'))),
    );
  });
}
