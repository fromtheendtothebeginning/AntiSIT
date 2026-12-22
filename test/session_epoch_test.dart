import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 会话代次护栏：换服务器不带旧 JWT、不用旧密码自动重登；
/// 刷新 / 自动重登在途时注销或换账号，过期结果不能写回。
void main() {
  setUp(() async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({});
    ApiClient.I.resetForTest();
    await AppState.I.load();
    final st = AppState.I;
    st.demo = false;
    st.mode = AppMode.server;
    st.serverUrl = '';
    st.token = null;
    st.username = null;
    st.password = null;
    st.remember = true;
    st.statusInfo = null;
    st.studentInfo = null;
    st.sessionEpoch = 0;
  });

  test('换服务器清 token / 密码 / 缓存并递增代次，同地址重复保存不踢下线', () async {
    final st = AppState.I;
    st.serverUrl = 'https://old.example';
    st.token = 'old-jwt';
    st.username = 'alice';
    st.password = 'old-pass';
    st.statusInfo = <String, dynamic>{'a': 1};
    st.studentInfo = <String, dynamic>{'b': 2};
    final before = st.sessionEpoch;

    await st.setServer('https://new.example/');
    expect(st.serverUrl, 'https://new.example');
    expect(st.token, isNull);
    expect(st.password, isNull);
    expect(st.username, 'alice', reason: '用户名留给用户重新填写');
    expect(st.statusInfo, isNull);
    expect(st.studentInfo, isNull);
    expect(st.sessionEpoch, before + 1);

    await st.setServer('https://new.example');
    expect(st.sessionEpoch, before + 1, reason: '同一地址重复保存不能踢下线');
  });

  test('换服务器后请求不带旧 JWT，401 也不会用旧密码自动重登', () async {
    final auths = <String?>[];
    final paths = <String>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((req) async {
      auths.add(req.headers.value('authorization'));
      paths.add(req.uri.path);
      req.response.statusCode = 401;
      req.response.headers.contentType = ContentType.json;
      req.response.write(jsonEncode({'detail': 'bad token'}));
      await req.response.close();
    });
    final st = AppState.I;
    st.serverUrl = 'https://old.example';
    st.token = 'old-jwt';
    st.username = 'alice';
    st.password = 'old-pass';
    await st.setServer('http://127.0.0.1:${server.port}');

    await expectLater(ApiClient.I.status(), throwsA(isA<ApiError>()));
    expect(auths, [null], reason: '旧服务器 JWT 不能发给新服务器');
    expect(paths, ['/api/campus-open/status'], reason: '不能触发 refresh / login');
    expect(st.token, isNull);
  });

  test('refresh 在途时注销：返回的 token 不能把会话复活', () async {
    final started = Completer<void>();
    final release = Completer<void>();
    final paths = <String>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((req) async {
      paths.add(req.uri.path);
      req.response.headers.contentType = ContentType.json;
      if (req.uri.path == '/api/refresh') {
        if (!started.isCompleted) started.complete();
        await release.future;
        req.response.write(jsonEncode({'access_token': 'new-token'}));
      } else {
        req.response.statusCode = 401;
        req.response.write(jsonEncode({'detail': 'expired'}));
      }
      await req.response.close();
    });
    final st = AppState.I;
    st.serverUrl = 'http://127.0.0.1:${server.port}';
    st.token = 'old-jwt';
    st.username = 'alice';
    st.password = 'old-pass';

    final f = ApiClient.I.status();
    await started.future.timeout(const Duration(seconds: 5));
    await st.clearSession(manual: true);
    release.complete();

    await expectLater(f, throwsA(isA<ApiError>()));
    expect(st.token, isNull, reason: '注销后不能被在途刷新复活');
    expect(paths.where((p) => p == '/api/login'), isEmpty);
  });

  test('自动重登在途时切账号：旧账号 token 不能写给新账号', () async {
    final loginStarted = Completer<void>();
    final release = Completer<void>();
    final loginBodies = <String>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((req) async {
      req.response.headers.contentType = ContentType.json;
      if (req.uri.path == '/api/login') {
        loginBodies.add(await utf8.decoder.bind(req).join());
        if (!loginStarted.isCompleted) loginStarted.complete();
        await release.future;
        req.response.write(jsonEncode({'access_token': 'old-account-token'}));
      } else {
        req.response.statusCode = 401;
        req.response.write(jsonEncode({'detail': 'expired'}));
      }
      await req.response.close();
    });
    final st = AppState.I;
    st.serverUrl = 'http://127.0.0.1:${server.port}';
    st.token = 'old-jwt';
    st.username = 'olduser';
    st.password = 'oldpass';

    final f = ApiClient.I.status();
    await loginStarted.future.timeout(const Duration(seconds: 5));
    await st.saveLogin(
      token: 'manual-token',
      username: 'newuser',
      password: 'newpass',
    );
    release.complete();

    await expectLater(f, throwsA(isA<ApiError>()));
    expect(st.token, 'manual-token');
    expect(st.username, 'newuser');
    expect(st.password, 'newpass');
    expect(loginBodies.single, contains('olduser'));
  });

  test('换服务器后旧请求的 401 不触发恢复', () async {
    final started = Completer<void>();
    final release = Completer<void>();
    final pathsA = <String>[];
    final pathsB = <String>[];
    final a = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final b = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() async {
      await a.close(force: true);
      await b.close(force: true);
    });
    a.listen((req) async {
      pathsA.add(req.uri.path);
      if (!started.isCompleted) started.complete();
      await release.future;
      req.response.statusCode = 401;
      req.response.headers.contentType = ContentType.json;
      req.response.write(jsonEncode({'detail': 'expired'}));
      await req.response.close();
    });
    b.listen((req) async {
      pathsB.add(req.uri.path);
      req.response.statusCode = 401;
      await req.response.close();
    });
    final st = AppState.I;
    st.serverUrl = 'http://127.0.0.1:${a.port}';
    st.token = 'old-jwt';
    st.username = 'alice';
    st.password = 'old-pass';

    final f = ApiClient.I.status();
    await started.future.timeout(const Duration(seconds: 5));
    await st.setServer('http://127.0.0.1:${b.port}');
    release.complete();

    await expectLater(f, throwsA(isA<ApiError>()));
    expect(pathsA, ['/api/campus-open/status'], reason: '旧会话 401 不做恢复');
    expect(pathsB, isEmpty);
    expect(st.token, isNull);
  });
}
