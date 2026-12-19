import 'dart:convert';
import 'dart:io';

import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 服务器每小时轮询快照：App 先读快照，命中就不再打实时接口；缺项 / 404 回退实时。
void main() {
  late HttpServer server;
  late int port;
  late List<String> hits;
  late Map<String, dynamic> items;
  late String stamp;
  late bool snapshot404;

  setUp(() async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({});
    await AppState.I.load();
    AppState.I.demo = false;
    AppState.I.mode = AppMode.server;
    AppState.I.token = 'test-token';
    AppState.I.serverUrl = '';
    ApiClient.I.invalidateSnapshot();

    hits = [];
    items = {};
    stamp = DateTime.now().toIso8601String();
    snapshot404 = false;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    port = server.port;
    AppState.I.serverUrl = 'http://127.0.0.1:$port';
    server.listen((req) async {
      final path = req.uri.path;
      hits.add(path);
      req.response.headers.contentType = ContentType.json;
      if (path == '/api/campus-open/snapshot') {
        if (snapshot404) {
          req.response.statusCode = 404;
          req.response.write(jsonEncode({'detail': 'Not Found'}));
        } else {
          req.response.write(
            jsonEncode({'ok': true, 'fetched_at': stamp, 'items': items}),
          );
        }
      } else if (path == '/api/campus-open/score') {
        req.response.write(
          jsonEncode({
            'ok': true,
            'data': {'live': true},
          }),
        );
      } else if (path == '/api/campus-open/timetable/week') {
        final body = jsonDecode(await utf8.decoder.bind(req).join());
        req.response.write(
          jsonEncode({'ok': true, 'zs': body['zs'], 'live': true}),
        );
      } else if (path == '/api/campus-open/grades') {
        req.response.write(
          jsonEncode({
            'ok': true,
            'data': {
              'grades': [
                {
                  'kcmc': '高等数学',
                  'jsxm': '张三',
                  'kch': 'B1221031',
                  'jxbmc': '2501387',
                  'kkbmmc': '数学学院',
                },
              ],
            },
          }),
        );
      } else if (path == '/api/campus-open/activities/a1/signup') {
        req.response.write(jsonEncode({'ok': true, 'data': {}}));
      } else {
        req.response.write(
          jsonEncode({
            'ok': true,
            'data': {'live': true},
          }),
        );
      }
      await req.response.close();
    });
  });

  tearDown(() async {
    await server.close(force: true);
    ApiClient.I.invalidateSnapshot();
  });

  test('二课分数命中快照时不再打实时接口', () async {
    items = {
      'score': {
        'payload': {
          'ok': true,
          'data': {'cached': true},
        },
        'fetched_at': stamp,
      },
    };

    final r = await ApiClient.I.score();

    expect(r['data']['cached'], isTrue);
    expect(hits, ['/api/campus-open/snapshot']);
  });

  test('快照缺项时回退实时接口', () async {
    final r = await ApiClient.I.score();

    expect(r['data']['live'], isTrue);
    expect(hits, contains('/api/campus-open/score'));
  });

  test('课表按学年/学期/周命中，学期不符走实时', () async {
    items = {
      'timetable': {
        'payload': {
          'ok': true,
          'xnm': '2025',
          'xqm': '12',
          'weeks': {
            '1': {'ok': true, 'zs': 1, 'cached': true},
          },
        },
        'fetched_at': stamp,
      },
    };

    final hit = await ApiClient.I.timetableWeek('2025', '12', 1);
    expect(hit['cached'], isTrue);

    final missWeek = await ApiClient.I.timetableWeek('2025', '12', 2);
    expect(missWeek['live'], isTrue);

    final missTerm = await ApiClient.I.timetableWeek('2024', '12', 1);
    expect(missTerm['live'], isTrue);
  });

  test('写操作成功后清掉内存快照', () async {
    items = {
      'activities': {
        'payload': {
          'ok': true,
          'data': {'cached': true},
        },
        'fetched_at': stamp,
      },
    };

    final first = await ApiClient.I.activities();
    expect(first['data']['cached'], isTrue);

    await ApiClient.I.activitySignup('a1');
    final again = await ApiClient.I.activities();
    expect(again['data']['cached'], isTrue, reason: '重新拉快照后仍由服务端缓存提供');
    expect(
      hits.where((p) => p == '/api/campus-open/snapshot').length,
      2,
      reason: '写操作后应重新拉一次快照',
    );
  });

  test('快照超过 24 小时回退实时接口', () async {
    items = {
      'score': {
        'payload': {
          'ok': true,
          'data': {'cached': true},
        },
        'fetched_at': DateTime.now()
            .subtract(const Duration(hours: 25))
            .toIso8601String(),
      },
    };

    final r = await ApiClient.I.score();

    expect(r['data']['live'], isTrue);
    expect(hits, contains('/api/campus-open/score'));
  });

  test('成绩快照缺少课程展示字段时回退实时接口', () async {
    items = {
      'grades': {
        'payload': {
          'ok': true,
          'data': {
            'grades': [
              {'kcmc': '高等数学', 'cj': '92'},
            ],
          },
        },
        'fetched_at': stamp,
      },
    };

    final r = await ApiClient.I.grades();

    expect(r['data']['grades'][0]['jsxm'], '张三');
    expect(hits, contains('/api/campus-open/grades'));
  });

  test('成绩快照带课程展示字段时命中快照', () async {
    items = {
      'grades': {
        'payload': {
          'ok': true,
          'data': {
            'grades': [
              {
                'kcmc': '旧缓存课程',
                'jsxm': '李四',
                'kch': 'B1',
                'jxbmc': 'J1',
                'kkbmmc': '数学学院',
              },
            ],
          },
        },
        'fetched_at': stamp,
      },
    };

    final r = await ApiClient.I.grades();

    expect(r['data']['grades'][0]['jsxm'], '李四');
    expect(hits, ['/api/campus-open/snapshot']);
  });

  test('成绩主动刷新强制绕过快照', () async {
    items = {
      'grades': {
        'payload': {
          'ok': true,
          'data': {
            'grades': [
              {
                'kcmc': '旧缓存课程',
                'jsxm': '李四',
                'kch': 'B1',
                'jxbmc': 'J1',
                'kkbmmc': '数学学院',
              },
            ],
          },
        },
        'fetched_at': stamp,
      },
    };

    final r = await ApiClient.I.grades(force: true);

    expect(r['data']['grades'][0]['jsxm'], '张三');
    expect(hits, ['/api/campus-open/grades']);
  });

  test('旧服务器没有快照接口时回退实时且不再重试', () async {
    snapshot404 = true;

    final a = await ApiClient.I.score();
    final b = await ApiClient.I.score();

    expect(a['data']['live'], isTrue);
    expect(b['data']['live'], isTrue);
    expect(
      hits.where((p) => p == '/api/campus-open/snapshot').length,
      1,
      reason: '404 后本进程不再尝试快照',
    );
  });
}
