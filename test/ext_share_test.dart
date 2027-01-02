import 'dart:convert';
import 'dart:io';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_ext/plugin_ext.dart';
import 'package:plugin_ext/ext_share.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const manifest = {
    'id': 'tool.text',
    'name': '工具',
    'main': 'main.js',
    'permissions': ['files'],
    'fileHandlers': [
      {
        'id': 'view',
        'title': '查看',
        'accept': ['text/*', '.md'],
        'icon': 'document',
        'subtitle': 'UTF-8',
      },
      {
        'id': 'view',
        'title': '重复',
        'accept': ['*/*'],
      },
      {
        'id': 'bad',
        'title': '错误',
        'accept': ['*'],
      },
      {
        'id': 'pdf',
        'title': '阅读',
        'accept': ['application/pdf'],
      },
    ],
  };
  late Directory root;
  late ShareAttachment file;
  late ExtensionItem item;
  setUp(() {
    root = Directory.systemTemp.createTempSync('share_ext');
    final data = File('${root.path}/data')
      ..writeAsBytesSync([...List.filled(192 * 1024, 4), 5, 6]);
    file = ShareAttachment(
      path: data.path,
      displayName: 'README.MD',
      mime: 'application/octet-stream',
      size: data.lengthSync(),
    );
    item = ExtensionItem(
      id: 'tool.text',
      name: '工具',
      url: '${root.path}/main.js',
      bundled: true,
      runtime: 'cordis',
      permissions: ['files'],
      permissionsEnforced: true,
    );
  });
  tearDown(() => root.deleteSync(recursive: true));
  test('清单保留有效入口，后缀和 MIME 任一匹配，忽略重复与错误入口', () {
    final handlers = CordisManifest.parse(
      CordisManifest.parse(manifest).toJson(),
    ).fileHandlers;
    expect(handlers.map((h) => h.id), ['view', 'pdf']);
    expect(handlers.first.matches(file), isTrue);
    expect(handlers.last.matches(file), isFalse);
    expect(
      handlers.first.matches(
        const ShareAttachment(
          path: '',
          displayName: 'f',
          mime: 'text/plain; charset=utf-8',
          size: 10,
        ),
      ),
      isTrue,
    );
  });
  test('已安装拓展按权限和文件类型展示对应操作', () async {
    SharedPreferences.setMockInitialValues({});
    final original = ExtensionStore.I;
    addTearDown(() => ExtensionStore.I = original);
    final store = ExtensionStore.I = ExtensionStore()..loaded = true;
    File('${root.path}/ext.json').writeAsStringSync(jsonEncode(manifest));
    File(item.url).writeAsStringSync('export default {}');
    const capability = ExtShareCapability();
    await store.add(item.copyWith(permissions: []));
    expect(await capability.actions(file), isEmpty);
    await store.update(item);
    final action = (await capability.actions(file)).single;
    expect(action.title, '查看');
    expect(action.subtitle, 'UTF-8');
    expect(action.source, '工具');
    expect(action.icon, Icons.description_outlined);
  });
  testWidgets('仅选中的页面按块读取，不暴露路径，拒绝越界、后台和无权限调用', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final context = tester.element(find.byType(Scaffold));
    ExtBridge bridge({
      bool selected = true,
      bool headless = false,
      bool allowed = true,
    }) => ExtBridge(
      extId: item.id,
      context: context,
      item: allowed ? item : item.copyWith(permissions: []),
      headless: headless,
      received: selected ? (handler: 'view', file: file) : null,
    );
    const method = 'files.received';
    expect(await bridge(selected: false).call(method, null), isNull);
    await expectLater(
      bridge(headless: true).call(method, null),
      throwsArgumentError,
    );
    await expectLater(
      bridge(allowed: false).call(method, null),
      throwsArgumentError,
    );
    final current = bridge();
    expect(await current.call(method, null), {
      'name': file.displayName,
      'mime': file.mime,
      'size': file.size,
      'handler': 'view',
    });
    await expectLater(
      current.call(method, {'offset': -1}),
      throwsArgumentError,
    );
    await tester.runAsync(() async {
      final chunk = await current.call(method, {'offset': 0}) as String;
      expect(base64Decode(chunk), hasLength(192 * 1024));
      expect(
        await current.call(method, {'offset': 192 * 1024}),
        base64Encode([5, 6]),
      );
    });
  });
}
