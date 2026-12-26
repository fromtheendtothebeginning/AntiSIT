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
      expect(await ExtAutoRefresh.manifestAutoRefresh(item), isTrue);
      expect(await ExtAutoRefresh.isEligible(item), isTrue);
      expect(
        await ExtAutoRefresh.isEligible(
          item.copyWith(permissions: const ['notification']),
        ),
        isFalse,
        reason: '缺 background 权限不跑',
      );
      await File(
        '${dir.path}/ext.json',
      ).writeAsString('{"id":"sit.demo","main":"main.js"}');
      expect(await ExtAutoRefresh.manifestAutoRefresh(item), isFalse);
    });

    test('调度：冷启动 / 回前台先延后，退后台撤销等待，计时从恢复后重算', () async {
      final s = ExtAutoRefresh.I;
      s.debugResetScheduler();
      addTearDown(s.debugResetScheduler);
      var runs = 0;
      s.debugRunOverride = () async => runs++;
      // 只把测试里的延迟压到毫秒级，验证的仍是同一套 Timer 状态机。
      s.coldStartDelay = const Duration(milliseconds: 120);
      s.foregroundDelay = const Duration(milliseconds: 120);
      s.start();
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(runs, 0, reason: '冷启动首帧后不立刻跑');
      await Future<void>.delayed(const Duration(milliseconds: 140));
      expect(runs, 1);

      s.didChangeAppLifecycleState(AppLifecycleState.paused);
      await Future<void>.delayed(const Duration(milliseconds: 180));
      expect(runs, 1, reason: '后台不运行');

      s.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(runs, 1, reason: '回前台先让出转场，不立即跑');
      await Future<void>.delayed(const Duration(milliseconds: 140));
      expect(runs, 2);

      // 正在延后等待时切后台：这轮必须被撤销；恢复后重新从 3s 档（测试里 120ms）计时。
      s.didChangeAppLifecycleState(AppLifecycleState.paused);
      s.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      s.didChangeAppLifecycleState(AppLifecycleState.paused);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(runs, 2, reason: '等待中被切到后台就撤销');
      s.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await Future<void>.delayed(const Duration(milliseconds: 180));
      expect(runs, 3);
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
