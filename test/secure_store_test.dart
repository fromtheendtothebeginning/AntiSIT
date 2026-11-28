import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:campus_core/campus_core.dart';

void main() {
  late MemorySecureStore store;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = MemorySecureStore();
    SecureStore.I = store;
    // 单例回到干净状态：清掉上一个测试留下的登录态与代理
    final st = AppState.I;
    st.remember = true;
    st.creds = CampusCreds();
    st.proxy = null;
  });

  tearDown(() => SecureStore.I = MemorySecureStore());

  test('旧明文 SharedPreferences 里的凭据一次性迁入加密存储并删除明文', () async {
    SharedPreferences.setMockInitialValues({
      'flutter.direct_creds':
          '{"studentId":"20230001","password":"xg-pw","payPassword":"pay-pw"}',
      'flutter.campus_proxy': '{"kind":"http","host":"10.0.0.2","port":8888}',
      'flutter.remember': true,
    });
    await AppState.I.load();
    expect(AppState.I.creds.password, 'xg-pw');
    expect(AppState.I.creds.payPassword, 'pay-pw');
    expect(AppState.I.proxy?.host, '10.0.0.2');
    expect(AppState.I.proxy?.port, 8888);

    final sp = await SharedPreferences.getInstance();
    expect(sp.containsKey('direct_creds'), isFalse, reason: '明文凭据应被删除');
    expect(sp.containsKey('campus_proxy'), isFalse, reason: '明文代理应被删除');
    expect(store.mem['direct_creds'], contains('pay-pw'));
    expect(store.mem['campus_proxy'], contains('10.0.0.2'));
  });

  test('加密存储已有值时优先于明文（明文是残留也不采用）', () async {
    store.mem['direct_creds'] = '{"studentId":"new","password":"new-pw"}';
    SharedPreferences.setMockInitialValues({
      'flutter.direct_creds': '{"studentId":"stale","password":"stale-pw"}',
    });
    await AppState.I.load();
    expect(AppState.I.creds.studentId, 'new');
  });

  test('凭据与代理都只落加密存储，明文 SharedPreferences 不出现', () async {
    await AppState.I.load();
    AppState.I.creds
      ..studentId = '20230001'
      ..password = 'campus-pw';
    await AppState.I.setProxyUrl('socks5://user:pass@10.0.0.2:1080');
    await AppState.I.persistDirect();
    final sp = await SharedPreferences.getInstance();
    expect(sp.containsKey('direct_creds'), isFalse);
    expect(sp.containsKey('campus_proxy'), isFalse);
    expect(store.mem['direct_creds'], contains('campus-pw'));
    expect(store.mem['campus_proxy'], contains('1080'));
  });

  test('清除直连会话后支付密码不在加密存储里', () async {
    store.mem['direct_creds'] =
        '{"studentId":"1","password":"x","payPassword":"pay"}';
    await AppState.I.load();
    await AppState.I.clearDirectSession();
    expect(store.mem['direct_creds'], isNot(contains('payPassword":"pay"')));
  });

  group('主动退出登录不该被自动重登救回来', () {
    test('退出后密码与「记住密码」一起清掉，学号保留', () async {
      await AppState.I.load();
      await AppState.I.setRemember(true);
      AppState.I.creds
        ..studentId = '20230001'
        ..password = 'campus-pw'
        ..dorm = '24号楼1016';
      await AppState.I.persistDirect();
      expect(AppState.I.hasCreds, isTrue);

      await AppState.I.clearSession(manual: true);

      expect(AppState.I.hasCreds, isFalse);
      expect(AppState.I.remember, isFalse, reason: '自动重登开关要一起关掉');
      expect(AppState.I.creds.studentId, '20230001', reason: '学号保留');
      expect(AppState.I.creds.dorm, '24号楼1016', reason: '寝室保留');
      expect(store.mem.containsKey('password'), isFalse);
      final sp = await SharedPreferences.getInstance();
      expect(sp.getBool('remember'), isFalse, reason: '「记住密码」落盘为关');
    });

    test('非主动退出仍保留密码', () async {
      await AppState.I.load();
      await AppState.I.setRemember(true);
      AppState.I.creds
        ..studentId = 'u'
        ..password = 'pw';
      await AppState.I.persistDirect();

      await AppState.I.clearSession();

      expect(AppState.I.remember, isTrue, reason: '非主动退出不动自动重登开关');
      expect(AppState.I.creds.password, 'pw', reason: '密码继续留在内存与加密存储里');
    });
  });
}
