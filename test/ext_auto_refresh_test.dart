import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_ext/cordis_bootstrap.dart';
import 'package:plugin_ext/plugin_ext.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 无页面自动刷新：清单筛选、节流、headless 桥接不弹窗不授权。
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('清单筛选', () {
    test('ext.json 声明 autoRefresh 且权限足够才参与', () async {
      final dir = await Directory.systemTemp.createTemp('ext_refresh_');
      addTearDown(() => dir.delete(recursive: true));
      final main = File('${dir.path}/main.js');
      await main.writeAsString('export default {}');
      await File(
        '${dir.path}/ext.json',
      ).writeAsString('{"id":"sit.demo","main":"main.js","autoRefresh":true}');
      final item = ExtensionItem(
        id: 'sit.demo',
        name: 'demo',
        url: main.path,
        bundled: true,
        runtime: ExtensionItem.runtimeCordis,
        permissions: const ['background', 'notification'],
      );
      expect(ExtAutoRefresh.manifestAutoRefresh(item), isTrue);
      expect(ExtAutoRefresh.isEligible(item), isTrue);
      expect(
        ExtAutoRefresh.isEligible(
          item.copyWith(permissions: const ['notification']),
        ),
        isFalse,
        reason: '缺 background 权限不跑',
      );
      await File(
        '${dir.path}/ext.json',
      ).writeAsString('{"id":"sit.demo","main":"main.js"}');
      expect(ExtAutoRefresh.manifestAutoRefresh(item), isFalse);
    });

    test('节流：同一拓展 10 分钟内不重复刷新', () {
      const now = 1000000000000;
      expect(ExtAutoRefresh.dueForRefresh(lastRunMs: now, nowMs: now), isFalse);
      expect(
        ExtAutoRefresh.dueForRefresh(
          lastRunMs: now,
          nowMs: now + const Duration(minutes: 10).inMilliseconds,
        ),
        isTrue,
      );
    });
  });

  group('启动排期', () {
    testWidgets('start 不在首帧执行；5 秒后才尝试，暂停取消且回前台重新计时', (tester) async {
      final svc = ExtAutoRefresh.I;
      addTearDown(svc.debugResetForTest);
      svc.debugResetForTest();
      svc.start();
      expect(svc.runAttempts, 0, reason: '只注册生命周期与计时器，不创建隐藏页');
      await tester.pump(const Duration(seconds: 4));
      expect(svc.runAttempts, 0, reason: '首屏稳定前不自动刷新');
      await tester.pump(const Duration(milliseconds: 1100));
      expect(svc.runAttempts, 1, reason: '约 5 秒后才执行首次自动刷新');

      svc.didChangeAppLifecycleState(AppLifecycleState.paused);
      await tester.pump(const Duration(seconds: 10));
      expect(svc.runAttempts, 1, reason: '退到后台取消待执行的启动定时器');

      svc.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pump(const Duration(seconds: 4));
      expect(svc.runAttempts, 1, reason: '回到前台重新等 5 秒，不立刻跑');
      await tester.pump(const Duration(milliseconds: 1100));
      expect(svc.runAttempts, 2, reason: '重新计时到期后恢复自动刷新');
      svc.debugResetForTest();
    });
  });

  group('headless 桥接', () {
    test('toast / 保活 / 外部调用不碰界面与系统服务', () async {
      final bridge = ExtBridge(
        extId: 'sit.demo',
        context: _DeadContext(),
        headless: true,
      );
      expect(await bridge.call('toast', {'text': '不该出现'}), isTrue);
      expect(
        await bridge.call('background.keepAlive', {'enabled': true}),
        isTrue,
      );
      await expectLater(
        bridge.call('scan.open', null),
        throwsA(isA<ArgumentError>()),
      );
      await expectLater(
        bridge.call('login.open', {'url': 'https://example.com'}),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('运行时授权只认已存记录，不弹框不落拒绝', () async {
      final bridge = ExtBridge(
        extId: 'sit.demo',
        context: _DeadContext(),
        headless: true,
      );
      final denied =
          await bridge.call('permissions.request', {
                'name': 'notification.popup',
              })
              as Map;
      expect(denied['granted'], isFalse);
      expect(await ExtConsentService.I.grants('sit.demo'), isEmpty);

      await ExtConsentService.I.allow('sit.demo', 'notification.popup');
      final allowed =
          await bridge.call('permissions.request', {
                'name': 'notification.popup',
              })
              as Map;
      expect(allowed['granted'], isTrue);
    });

    test('ready 信号与 bootstrap headless 注入', () async {
      final bridge = ExtBridge(
        extId: 'sit.demo',
        context: _DeadContext(),
        headless: true,
      );
      expect(await bridge.call('autoRefresh.ready', {}), isTrue);
      await expectLater(bridge.ready, completes);
      final item = ExtensionItem(
        id: 'sit.demo',
        name: '演示',
        url: 'x',
        bundled: true,
        runtime: ExtensionItem.runtimeCordis,
        permissions: const ['background', 'notification'],
      );
      final boot = buildCordisBootstrap(
        item: item,
        mainJs: 'export default {}',
        css: '',
        appVersion: '1.0.0',
        headless: true,
      );
      expect(boot, contains('"headless":true'));
      expect(boot, contains("call('autoRefresh.ready'"));
      expect(boot, contains('this.headless = !!META.headless'));
    });
  });
}

class _DeadContext implements BuildContext {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('headless 不应碰到界面');
}
