import 'dart:async';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_ecard/plugin_ecard.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 校园码刷新节奏：默认每 10 秒换一张（可在「我的 → 配置」调整），服务端 refresh 更短时听服务端的。
void main() {
  group('校园码刷新倒计时', () {
    test('默认每 10 秒换一张，服务端的 55 秒有效期不再决定节奏', () {
      expect(ecardCountdownSeconds(55), 10);
      expect(ecardCountdownSeconds(null), 10);
    });

    test('按配置的间隔换码', () {
      expect(ecardCountdownSeconds(55, interval: 5), 5);
      expect(ecardCountdownSeconds(55, interval: 15), 15);
      expect(ecardCountdownSeconds(55, interval: 30), 30);
    });

    test('服务端有效期更短就听服务端的，并提前 3 秒换码', () {
      expect(ecardCountdownSeconds(8, interval: 10), 5);
      expect(ecardCountdownSeconds(20, interval: 30), 17);
    });

    test('再短的码也留 5 秒，不至于一秒一变', () {
      expect(ecardCountdownSeconds(5, interval: 10), 5);
      expect(ecardCountdownSeconds(1, interval: 10), 5);
      expect(ecardCountdownSeconds(0, interval: 10), 5);
    });

    test('码龄超过 30 秒才过期，整 30 秒仍有效，没有取得时间算过期', () {
      final at = DateTime(2026, 12, 30, 12);
      expect(ecardCodeExpired(null, at), isTrue);
      expect(
        ecardCodeExpired(at, at.add(const Duration(seconds: 30))),
        isFalse,
      );
      expect(
        ecardCodeExpired(
          at,
          at.add(const Duration(seconds: 30, milliseconds: 1)),
        ),
        isTrue,
      );
    });
  });

  testWidgets('离开校园码 31 秒再切回：只强制刷新一次，旧码立即撤下且失败后不再循环', (tester) async {
    SharedPreferences.setMockInitialValues({});
    AppState.I.demo = true;
    await PluginI18n.load(kEcardTextId);
    PluginRegistry.I = PluginRegistry(features: const [EcardPlugin()]);
    tester.binding.defaultBinaryMessenger.setMockMessageHandler(
      'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
      (_) async => const StandardMessageCodec().encodeMessage(<Object?>[null]),
    );
    var now = DateTime(2026, 12, 30, 12);
    final active = ValueNotifier<int>(0);
    final pending = <Completer<Map<String, dynamic>>>[];
    Future<Map<String, dynamic>> fetch() {
      final c = Completer<Map<String, dynamic>>();
      pending.add(c);
      return c.future;
    }

    await tester.pumpWidget(
      MaterialApp(
        home: EcardPage(
          activeTab: active,
          myTab: 1,
          clock: () => now,
          fetcher: fetch,
        ),
      ),
    );
    expect(pending, isEmpty, reason: '未激活时不取码');
    active.value = 1;
    await tester.pump();
    expect(pending, hasLength(1));
    pending[0].complete({
      'data': {'code': 'first', 'card_balance': 10.0, 'refresh': 55},
    });
    await tester.pump();
    expect(find.byKey(const ValueKey('ecard-code-expired')), findsNothing);

    active.value = 0;
    now = now.add(const Duration(seconds: 31));
    active.value = 1;
    await tester.pump();
    expect(pending, hasLength(2), reason: '切回发现码龄超过 30 秒，立即强制刷新');
    expect(find.byKey(const ValueKey('ecard-code-expired')), findsOneWidget);
    active.value = 0;
    active.value = 1;
    await tester.pump();
    expect(pending, hasLength(2), reason: '请求在途时反复切换不叠加第二次');
    pending[1].complete({
      'data': {'code': 'second', 'card_balance': 10.0, 'refresh': 55},
    });
    await tester.pump();
    expect(find.byKey(const ValueKey('ecard-code-expired')), findsNothing);

    active.value = 0;
    now = now.add(const Duration(seconds: 31));
    active.value = 1;
    await tester.pump();
    expect(pending, hasLength(3));
    pending[2].completeError(ApiError('network down'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    expect(find.byKey(const ValueKey('ecard-code-expired')), findsOneWidget);
    expect(pending, hasLength(3), reason: '强制刷新失败不逐秒循环请求');
    await tester.pumpWidget(const SizedBox.shrink());
    AppState.I.demo = false;
  });
}
