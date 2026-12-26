import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 记录同时处于在途状态的读取：用来验证 AppState 不再逐个等待安全存储。
class _TrackingSecureStore implements SecureStore {
  _TrackingSecureStore(Map<String, String> initial) : values = {...initial};

  final Map<String, String> values;
  final Set<String> inFlight = <String>{};
  final List<String> reads = <String>[];
  int maxInFlight = 0;

  @override
  Future<String?> read(String key) async {
    reads.add(key);
    inFlight.add(key);
    if (inFlight.length > maxInFlight) maxInFlight = inFlight.length;
    // 留出足够时间让其他读取也发起来；真实设备上对应 Keystore 的解密等待。
    await Future<void>.delayed(const Duration(milliseconds: 20));
    inFlight.remove(key);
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() => SecureStore.I = MemorySecureStore());

  test('token / 直连凭据 / 用户名 / 密码同时发起读取，值仍正确落位', () async {
    final store = _TrackingSecureStore({
      'token': 'jwt-token',
      'direct_creds': '{}',
      'username': 'student',
      'password': 'secret',
    });
    SecureStore.I = store;
    SharedPreferences.setMockInitialValues({'remember': true});

    await AppState.I.load();

    expect(store.reads.toSet(), {
      'token',
      'direct_creds',
      'username',
      'password',
    });
    expect(store.maxInFlight, 4, reason: '四个独立 key 应在同一批同时在途，而不是读完一个再发下一个');
    expect(AppState.I.token, 'jwt-token');
    expect(AppState.I.username, 'student');
    expect(AppState.I.password, 'secret');
    expect(AppState.I.loaded, isTrue);
  });

  test('没勾记住密码时不读用户名与密码', () async {
    final store = _TrackingSecureStore({
      'token': 'jwt-token',
      'direct_creds': '{}',
      'username': 'student',
      'password': 'secret',
    });
    SecureStore.I = store;
    SharedPreferences.setMockInitialValues({'remember': false});

    await AppState.I.load();

    expect(store.reads.toSet(), {'token', 'direct_creds'});
    expect(store.maxInFlight, 2);
  });

  test('旧版本留在明文偏好里的 token 仍迁入安全存储并删除明文', () async {
    final store = _TrackingSecureStore({});
    SecureStore.I = store;
    SharedPreferences.setMockInitialValues({'token': 'legacy-token'});

    await AppState.I.load();

    expect(AppState.I.token, 'legacy-token');
    expect(store.values['token'], 'legacy-token');
    final sp = await SharedPreferences.getInstance();
    expect(sp.getString('token'), isNull, reason: '迁移完成后明文必须删掉');
  });
}
