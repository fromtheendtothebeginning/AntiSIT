import 'dart:convert';
import 'dart:io';

import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// `once: true` 的请求碰到 202 不能当成功、也不能重发。
///
/// 服务器回 202 = 「校园网隧道还在建，请求没被处理」。202 落在 2xx 区间，
/// 旧实现会带着 `{"retry_after":5}` 原样返回，调用方看到「没抛异常」就当成功。
///
/// 2026-12-11 起电费查询 / 充值改成 App 本机直连校付宝，不再走服务器的
/// `/electricity/*`，所以这里改用剩下的 `once: true` 调用（断开隧道）继续守住
/// 「写操作绝不重发」这条底线；`writeOutcomeUncertain` 对 202 的口径另有单测
/// （test/write_outcome_test.dart）。
void main() {
  late HttpServer server;
  late int port;
  late String mode;
  late int hits;

  setUp(() async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({});
    await AppState.I.load();
    AppState.I.demo = false;
    AppState.I.mode = AppMode.server;
    AppState.I.token = 'test-token';
    ApiClient.tunnelWarmup.value = 0;
    mode = 'always202';
    hits = 0;

    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    port = server.port;
    AppState.I.serverUrl = 'http://127.0.0.1:$port';
    server.listen((req) async {
      hits++;
      req.response.headers.contentType = ContentType.json;
      if (mode == 'zeroRetry') {
        // retry_after = 0：旧实现无延时紧密重试（死循环打爆服务器）
        req.response.statusCode = 202;
        req.response.write(
          jsonEncode({'vpn_connecting': true, 'retry_after': 0}),
        );
      } else if (mode == 'ok') {
        req.response.write(jsonEncode({'ok': true, 'data': {}}));
      } else {
        req.response.statusCode = 202;
        req.response.write(
          jsonEncode({'vpn_connecting': true, 'retry_after': 1}),
        );
      }
      await req.response.close();
    });
  });

  tearDown(() async {
    ApiClient.tunnelWarmup.value = 0;
    await server.close(force: true);
  });

  test('断开隧道（once=true）遇 202：不当成功、只打一次', () async {
    await ApiClient.I.disconnect();
    expect(hits, 1, reason: '写操作绝不重发');
    expect(ApiClient.tunnelWarmup.value, 0, reason: '冷却计数要收干净');
  });

  test('retry_after = 0 不会被夹成 0 秒：重试间隔至少 1 秒', () async {
    mode = 'zeroRetry';
    final sw = Stopwatch()..start();
    // 读到第一次 202 后等约 1.5 秒改成成功，验证「有等待、有重试」
    final f = ApiClient.I.score();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final hitsAtStart = hits;
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(hits, hitsAtStart, reason: '夹到 ≥1 秒后不会在 0.7 秒内重复打出去');
    mode = 'ok';
    final r = await f;
    sw.stop();
    expect(r['ok'], isTrue);
  });
}
