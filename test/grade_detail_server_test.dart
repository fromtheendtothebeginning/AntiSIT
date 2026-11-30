import 'dart:convert';
import 'dart:io';

import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 服务器模式拿「成绩分项」：打的是 /api/campus-open/grades/detail，
/// 参数必须是成绩行上带回来的那四个内部编号（错的参数=白跑一趟隧道）。
void main() {
  late HttpServer server;
  late List<Uri> hits;

  setUp(() async {
    HttpOverrides.global = null; // 真 HTTP：清掉框架换上的假 HttpClient
    SharedPreferences.setMockInitialValues({});
    await AppState.I.load();
    AppState.I.demo = false;
    AppState.I.mode = AppMode.server;
    AppState.I.token = 'test-token';
    hits = [];
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    AppState.I.serverUrl = 'http://127.0.0.1:${server.port}';
  });

  tearDown(() async => server.close(force: true));

  void reply(String body, {int status = 200}) {
    server.listen((req) async {
      hits.add(req.uri);
      req.response.statusCode = status;
      req.response.headers.contentType = ContentType.json;
      req.response.write(body);
      await req.response.close();
    });
  }

  Map<String, dynamic> row() => {
    'kcmc': '高等数学(上)',
    'cj': '92',
    'jxb_id': 'JXB1',
    'xh_id': 'XH1',
    'xnm': '2026',
    'xqm': '3',
  };

  test('打的是分项接口，四个内部编号原样带上', () async {
    reply(
      jsonEncode({
        'ok': true,
        'data': {
          'items': [
            {'name': '平时', 'ratio': 30.0, 'score': '88'},
            {'name': '期中', 'ratio': 20.0, 'score': '91'},
            {'name': '期末', 'ratio': 50.0, 'score': '95'},
          ],
          'total': '92',
          'forcedFinal': false,
        },
      }),
    );
    final r = await ApiClient.I.gradeDetail(row());
    final data = (r['data'] as Map).cast<String, dynamic>();
    expect((data['items'] as List).length, 3);
    expect(data['total'], '92');

    final u = hits.single;
    expect(u.path, '/api/campus-open/grades/detail');
    expect(u.queryParameters['jxb_id'], 'JXB1');
    expect(u.queryParameters['xh_id'], 'XH1');
    expect(u.queryParameters['xnm'], '2026');
    expect(u.queryParameters['xqm'], '3');
    expect(u.queryParameters['kcmc'], '高等数学(上)');
  });

  test('老服务端没这条接口：404 要能被页面认出来（不是笼统的加载失败）', () async {
    reply(jsonEncode({'detail': 'Not Found'}), status: 404);
    await expectLater(
      ApiClient.I.gradeDetail(row()),
      throwsA(isA<ApiError>().having((e) => e.code, 'code', 404)),
    );
    expect(hits.single.path, '/api/campus-open/grades/detail');
  });

  test('建隧道中（202）：分项请求会等隧道建好再重试，不是直接报错', () async {
    var hits2 = 0;
    server.listen((req) async {
      hits2++;
      req.response.headers.contentType = ContentType.json;
      if (hits2 == 1) {
        req.response.statusCode = 202;
        req.response.write(
          jsonEncode({'vpn_connecting': true, 'retry_after': 1}),
        );
      } else {
        req.response.write(
          jsonEncode({
            'ok': true,
            'data': {
              'items': [
                {'name': '期末', 'ratio': 100.0, 'score': '92'},
              ],
              'total': '92',
            },
          }),
        );
      }
      await req.response.close();
    });
    ApiClient.tunnelWarmup.value = 0;
    addTearDown(() => ApiClient.tunnelWarmup.value = 0);
    final r = await ApiClient.I.gradeDetail(row());
    expect((r['data']['items'] as List).single['name'], '期末');
    expect(hits2, 2, reason: '202 之后必须重试一次');
    expect(ApiClient.tunnelWarmup.value, 0, reason: '等完隧道计数要归零');
  });
}
