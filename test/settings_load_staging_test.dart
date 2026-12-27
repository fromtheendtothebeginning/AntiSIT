import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 可控安全存储：指定 key 的读取先挂起，用来验证并行、延后与过期结果丢弃。
class GatedSecureStore implements SecureStore {
  GatedSecureStore(this.values);

  final Map<String, String> values;
  final Map<String, Completer<void>> gates = {};
  final Map<String, Completer<void>> started = {};
  final List<String> reads = [];

  Completer<void> hold(String key) => gates[key] = Completer<void>();
  void release(String key) {
    final g = gates[key];
    if (g != null && !g.isCompleted) g.complete();
  }

  Future<void> waitRead(String key) => started
      .putIfAbsent(key, Completer<void>.new)
      .future
      .timeout(const Duration(seconds: 5));

  @override
  Future<String?> read(String key) async {
    reads.add(key);
    final begun = started.putIfAbsent(key, Completer<void>.new);
    if (!begun.isCompleted) begun.complete();
    final g = gates[key];
    if (g != null) await g.future;
    return values[key];
  }

  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> remove(String key) async {
    values.remove(key);
  }
}

Future<void> tick([int rounds = 4]) async {
  for (var i = 0; i < rounds; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

const credsJson =
    '{"studentId":"25110001","password":"campus-pass","grade":"2024"}';

Map<String, String> allSecrets() => {
  'token': 'jwt-old',
  'username': 'alice',
  'password': 'remembered-secret',
  'direct_creds': credsJson,
};

void main() {
  setUp(() async {
    HttpOverrides.global = null;
    ApiClient.I.resetForTest();
    ToolCache.debugReadForTest = null;
    SharedPreferences.setMockInitialValues({});
    await ToolCache.clear();
    SecureStore.I = MemorySecureStore();
  });

  tearDown(() {
    ToolCache.debugReadForTest = null;
    SecureStore.I = MemorySecureStore();
  });

  test('服务器启动并行读三项关键凭据，记住的密码不在首屏等待', () async {
    final store = GatedSecureStore(allSecrets());
    for (final key in ['token', 'username', 'direct_creds', 'password']) {
      store.hold(key);
    }
    SecureStore.I = store;
    SharedPreferences.setMockInitialValues({
      'server_url': 'https://example.test',
      'app_mode': 'server',
      'remember': true,
      'theme_mode': 'dark',
      'boot_animation': true,
    });

    final loading = AppState.I.loadForStartup();
    await tick();
    expect(store.reads.length, 3);
    expect(store.reads.toSet(), {
      'token',
      'username',
      'direct_creds',
    }, reason: '三个独立读取应同时发起，且启动阶段不解密密码');
    expect(AppState.I.password, isNull);

    store.release('direct_creds');
    store.release('username');
    store.release('token');
    await loading.timeout(const Duration(seconds: 5));

    final st = AppState.I;
    expect(st.token, 'jwt-old');
    expect(st.username, 'alice');
    expect(st.creds.studentId, '25110001');
    expect(st.creds.grade, '2024');
    expect(st.password, isNull);
    expect(st.themeMode, ThemeMode.dark);
    expect(st.bootAnimation, isTrue);
    expect(st.loaded, isTrue);
    expect(store.reads, isNot(contains('password')));

    final deferred = st.loadDeferred();
    await tick();
    expect(store.reads.where((k) => k == 'password'), hasLength(1));
    store.release('password');
    await deferred.timeout(const Duration(seconds: 5));
    expect(st.password, 'remembered-secret');
  });

  test('直连启动只读校园凭据；主题落盘不碰未加载的服务器凭据；切回服务器前才补读', () async {
    final store = GatedSecureStore(allSecrets());
    SecureStore.I = store;
    SharedPreferences.setMockInitialValues({
      'app_mode': 'direct',
      'remember': true,
      'server_url': 'https://example.test',
    });
    final st = AppState.I;

    await st.loadForStartup();
    expect(store.reads, ['direct_creds']);
    expect(st.creds.studentId, '25110001');
    expect(st.token, isNull);
    expect(st.username, isNull);
    expect(st.password, isNull);

    await st.loadDeferred();
    expect(store.reads, ['direct_creds'], reason: '直连模式不需要服务器密码');

    // 修改普通设置会触发 _persist；尚未读入的 token / 账号 / 密码必须原样留在盘上。
    await st.setAutoRefreshTools(false);
    expect(store.values['token'], 'jwt-old');
    expect(store.values['username'], 'alice');
    expect(store.values['password'], 'remembered-secret');
    expect(st.token, isNull);

    await st.setMode(AppMode.server);
    expect(store.reads, containsAll(['token', 'username']));
    expect(store.reads, isNot(contains('password')));
    expect(st.token, 'jwt-old');
    expect(st.username, 'alice');
    expect(store.values['password'], 'remembered-secret');

    await st.ensureSavedPassword();
    expect(st.password, 'remembered-secret');
  });

  test('延后的旧密码读取不能覆盖刚保存的新密码', () async {
    final store = GatedSecureStore(allSecrets());
    for (final key in ['token', 'username', 'direct_creds', 'password']) {
      store.hold(key);
    }
    SecureStore.I = store;
    SharedPreferences.setMockInitialValues({
      'server_url': 'https://example.test',
      'app_mode': 'server',
      'remember': true,
    });
    final st = AppState.I;
    final loading = st.loadForStartup();
    await tick();
    store.release('token');
    store.release('username');
    store.release('direct_creds');
    await loading;

    final deferred = st.loadDeferred();
    await store.waitRead('password');
    await st.saveLogin(
      token: 'jwt-new',
      username: 'bob',
      password: 'new-secret',
    );
    expect(st.password, 'new-secret');
    expect(store.values['password'], 'new-secret');

    store.release('password');
    await deferred.timeout(const Duration(seconds: 5));
    expect(st.password, 'new-secret', reason: '在途旧读取回来时代数已变，必须丢弃');
    expect(store.values['password'], 'new-secret');
    expect(st.token, 'jwt-new');
  });

  test('换服务器会清掉盘上旧密码，之后延后读取不会把旧密码带回来', () async {
    final store = GatedSecureStore(allSecrets());
    SecureStore.I = store;
    SharedPreferences.setMockInitialValues({
      'server_url': 'https://old.example',
      'app_mode': 'server',
      'remember': true,
    });
    final st = AppState.I;
    await st.loadForStartup();
    expect(st.password, isNull);
    expect(store.reads, isNot(contains('password')));

    await st.setServer('https://new.example');
    expect(store.values.containsKey('token'), isFalse);
    expect(store.values.containsKey('password'), isFalse);
    expect(store.values['username'], 'alice');

    await st.ensureSavedPassword();
    expect(st.password, isNull);
    expect(store.values.containsKey('password'), isFalse);
  });

  test('401 自动重登在真正需要时才等待记住的密码', () async {
    final store = GatedSecureStore(allSecrets());
    store.hold('password');
    SecureStore.I = store;
    final auths = <String?>[];
    final loginBodies = <String>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((req) async {
      final auth = req.headers.value('authorization');
      req.response.headers.contentType = ContentType.json;
      if (req.uri.path == '/api/login') {
        loginBodies.add(await utf8.decoder.bind(req).join());
        req.response.write(jsonEncode({'access_token': 'fresh-jwt'}));
      } else if (req.uri.path == '/api/refresh') {
        req.response.statusCode = 401;
        req.response.write(jsonEncode({'detail': 'expired'}));
      } else if (auth == 'Bearer fresh-jwt') {
        auths.add(auth);
        req.response.write(jsonEncode({'ok': true}));
      } else {
        req.response.statusCode = 401;
        req.response.write(jsonEncode({'detail': 'expired'}));
      }
      await req.response.close();
    });
    SharedPreferences.setMockInitialValues({
      'server_url': 'http://127.0.0.1:${server.port}',
      'app_mode': 'server',
      'remember': true,
    });
    final st = AppState.I;
    await st.loadForStartup();
    expect(st.password, isNull);

    final request = ApiClient.I.status();
    await store.waitRead('password');
    store.release('password');
    await request.timeout(const Duration(seconds: 8));

    expect(st.password, 'remembered-secret');
    expect(st.token, 'fresh-jwt');
    expect(loginBodies.single, contains('alice'));
    expect(loginBodies.single, contains('remembered-secret'));
    expect(auths, ['Bearer fresh-jwt']);
  });

  test('工具缓存不在启动路径；并发 ensure 共用一趟读取，功能使用前能拿到缓存', () async {
    final store = GatedSecureStore(allSecrets());
    SecureStore.I = store;
    SharedPreferences.setMockInitialValues({
      'app_mode': 'server',
      'server_url': 'https://example.test',
      'tool_cache_score':
          '{"total":9,"credit":6,"student":{"nj":"2024","xm":"张三"}}',
      'tool_cache_electricity': '{"balance":3.5}',
    });
    final st = AppState.I;
    await st.loadForStartup();
    expect(ToolCache.score, isNull, reason: '关键设置读完不等成绩快照解码');
    expect(st.studentInfo, isNull);

    final a = ToolCache.ensureLoaded();
    final b = ToolCache.ensureLoaded();
    expect(identical(a, b), isTrue, reason: '并发调用共享同一趟读取');
    await a;
    expect(ToolCache.score?.total, 9);
    expect(ToolCache.electricity?.balance, 3.5);
  });

  test('工具缓存读盘期间写入新分数，旧盘值不能覆盖新值', () async {
    final gate = Completer<String?>();
    final started = Completer<void>();
    SharedPreferences.setMockInitialValues({
      'tool_cache_score': '{"total":1,"credit":1}',
      'tool_cache_electricity': '{"balance":2.5}',
    });
    ToolCache.debugReadForTest = (key) async {
      if (key == 'tool_cache_score') {
        if (!started.isCompleted) started.complete();
        return gate.future;
      }
      return null;
    };
    final loading = ToolCache.ensureLoaded();
    await started.future.timeout(const Duration(seconds: 5));
    ToolCache.score = ToolCache.scoreOf({'total': 99, 'credit': 88});
    gate.complete('{"total":1,"credit":1}');
    await loading;
    expect(ToolCache.score?.total, 99);
    expect(ToolCache.score?.credit, 88);
  });

  test('工具缓存读盘期间退出登录清空，旧读取结果必须作废', () async {
    final gate = Completer<String?>();
    final started = Completer<void>();
    SharedPreferences.setMockInitialValues({
      'tool_cache_score': '{"total":1,"credit":1}',
      'tool_cache_electricity': '{"balance":2.5}',
    });
    ToolCache.debugReadForTest = (key) async {
      if (key == 'tool_cache_score') {
        if (!started.isCompleted) started.complete();
        return gate.future;
      }
      return null;
    };
    final oldLoading = ToolCache.ensureLoaded();
    await started.future.timeout(const Duration(seconds: 5));
    await ToolCache.clear();
    ToolCache.debugReadForTest = null;
    gate.complete('{"total":1,"credit":1}');
    await oldLoading;
    expect(ToolCache.score, isNull);
    expect(ToolCache.electricity, isNull);
    await ToolCache.ensureLoaded();
    expect(ToolCache.score, isNull);
  });

  const bundleKey = 'session_bundle_v1';
  const bundleReadyKey = 'session_bundle_v1_ready';
  Map<String, dynamic> bundleOf(Map<String, String> values) =>
      (jsonDecode(values[bundleKey]!) as Map).cast<String, dynamic>();
  Map<String, dynamic> credsOf(Map<String, dynamic> bundle) =>
      (jsonDecode(bundle['direct_creds'] as String) as Map)
          .cast<String, dynamic>();
  String completeBundle({
    String token = 'jwt-bundle',
    String username = 'bob',
  }) => jsonEncode({
    'v': 1,
    'token': token,
    'username': username,
    'direct_creds': credsJson,
  });

  test('会话包命中时服务器启动只解密一次，不逐个读旧键，也不提前读密码', () async {
    final store = GatedSecureStore({
      bundleKey: completeBundle(),
      ...allSecrets(),
    });
    store.hold(bundleKey);
    SecureStore.I = store;
    SharedPreferences.setMockInitialValues({
      'server_url': 'https://example.test',
      'app_mode': 'server',
      'remember': true,
      bundleReadyKey: true,
    });
    final st = AppState.I;
    final loading = st.loadForStartup();
    await tick();
    expect(store.reads, [bundleKey]);
    expect(st.loaded, isFalse, reason: '包返回前仍应停留在读取设置阶段');

    store.release(bundleKey);
    await loading.timeout(const Duration(seconds: 5));
    expect(store.reads, [bundleKey], reason: '旧 token / 账号 / 直连凭据键都不应再读');
    expect(st.token, 'jwt-bundle');
    expect(st.username, 'bob');
    expect(st.creds.studentId, '25110001');
    expect(st.loaded, isTrue);
    expect(st.password, isNull);
    expect(store.reads, isNot(contains('password')));
  });

  test('旧安装首次升级仍并发读三项，后台补建一次包，下一次只读包', () async {
    final store = GatedSecureStore(allSecrets());
    SecureStore.I = store;
    SharedPreferences.setMockInitialValues({
      'server_url': 'https://example.test',
      'app_mode': 'server',
      'remember': true,
    });
    final st = AppState.I;
    await st.loadForStartup();
    expect(store.reads, containsAll(['token', 'username', 'direct_creds']));
    expect(st.token, 'jwt-old');
    await tick(8);

    expect(store.values.containsKey(bundleKey), isTrue);
    final bundle = bundleOf(store.values);
    expect(bundle['v'], 1);
    expect(bundle['token'], 'jwt-old');
    expect(bundle['username'], 'alice');
    expect(credsOf(bundle)['studentId'], '25110001');
    expect(credsOf(bundle)['grade'], '2024');
    expect(bundle.containsKey('password'), isFalse, reason: '记住的密码不进关键包');
    final sp = await SharedPreferences.getInstance();
    expect(sp.getBool(bundleReadyKey), isTrue);
    expect(store.reads, isNot(contains('password')));

    store.reads.clear();
    await st.loadForStartup();
    expect(store.reads, [bundleKey], reason: '重启后走单次加密读取');
    expect(st.token, 'jwt-old');
    expect(st.username, 'alice');
    expect(st.creds.password, 'campus-pass');
  });

  test('换服务器和退出后包内 null 生效，重启不复活旧会话', () async {
    final store = GatedSecureStore(allSecrets());
    SecureStore.I = store;
    SharedPreferences.setMockInitialValues({
      'server_url': 'https://old.example',
      'app_mode': 'server',
      'remember': true,
    });
    final st = AppState.I;
    await st.loadForStartup();
    await tick(8);

    await st.setServer('https://new.example');
    var bundle = bundleOf(store.values);
    expect(bundle.containsKey('token'), isTrue);
    expect(bundle['token'], isNull);
    expect(bundle['username'], 'alice');
    expect(store.values.containsKey('token'), isFalse);

    store.reads.clear();
    await st.loadForStartup();
    expect(store.reads, [bundleKey]);
    expect(st.token, isNull, reason: '包内显式 null 是权威退出值，不能回退旧键');
    expect(st.username, 'alice');
    expect(st.password, isNull);

    await st.clearSession(manual: true);
    bundle = bundleOf(store.values);
    expect(bundle['token'], isNull);
    expect(bundle['username'], isNull, reason: '关闭记住后账号也不能从旧缓存复活');
    expect(st.remember, isFalse);

    store.reads.clear();
    await st.loadForStartup();
    expect(store.reads, [bundleKey]);
    expect(st.token, isNull);
    expect(st.username, isNull);
    expect(st.remember, isFalse);
    expect(st.password, isNull);
  });

  test('会话包损坏或字段缺失时回退旧键并重建，不把损坏当登出', () async {
    final store = GatedSecureStore({bundleKey: '{broken', ...allSecrets()});
    SecureStore.I = store;
    SharedPreferences.setMockInitialValues({
      'server_url': 'https://example.test',
      'app_mode': 'server',
      'remember': true,
      bundleReadyKey: true,
    });
    final st = AppState.I;
    await st.loadForStartup();
    expect(store.reads, containsAll(['token', 'username', 'direct_creds']));
    expect(st.token, 'jwt-old');
    expect(st.username, 'alice');
    expect(st.creds.studentId, '25110001');
    expect(st.password, isNull);
    await tick(8);

    final repaired = bundleOf(store.values);
    expect(repaired['token'], 'jwt-old');
    expect(repaired['username'], 'alice');
    expect(credsOf(repaired)['studentId'], '25110001');
    expect(credsOf(repaired)['grade'], '2024');

    store.reads.clear();
    await st.loadForStartup();
    expect(store.reads, [bundleKey]);
    expect(st.token, 'jwt-old');
  });

  test('直连命中会话包只读一次，普通设置保留缓存的服务器字段，切回服务器不再解密', () async {
    final store = GatedSecureStore({
      bundleKey: completeBundle(token: 'jwt-cached', username: 'carol'),
      ...allSecrets(),
    });
    SecureStore.I = store;
    SharedPreferences.setMockInitialValues({
      'server_url': 'https://example.test',
      'app_mode': 'direct',
      'remember': true,
      bundleReadyKey: true,
    });
    final st = AppState.I;
    await st.loadForStartup();
    expect(store.reads, [bundleKey]);
    expect(st.token, isNull, reason: '直连启动不把服务器会话暴露为已加载');
    expect(st.username, isNull);
    expect(st.creds.studentId, '25110001');

    await st.setAutoRefreshTools(false);
    final kept = bundleOf(store.values);
    expect(kept['token'], 'jwt-cached');
    expect(kept['username'], 'carol');
    expect(credsOf(kept)['studentId'], '25110001');
    expect(credsOf(kept)['grade'], '2024');
    expect(store.values['token'], 'jwt-old', reason: '普通设置不覆盖盘上独立密文键');
    expect(store.values['username'], 'alice');

    store.reads.clear();
    await st.setMode(AppMode.server);
    expect(st.token, 'jwt-cached');
    expect(st.username, 'carol');
    expect(store.reads, isEmpty, reason: '会话包已带服务器字段，切回不需要额外平台读取');
    expect(store.values['token'], 'jwt-cached');
    expect(store.values['username'], 'carol');
    expect(store.reads, isNot(contains('password')));
  });
}
