import 'dart:io';

import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 回归：正方账号密码被拒时改走统一身份认证（新生在正方侧没有可用密码）；本地模拟服务跑真 HTTP / 真加密。
void main() {
  final mock = MockCampusServer.instance;

  setUpAll(() async {
    HttpOverrides.global = null;
    await mock.start();
  });
  tearDownAll(() async => mock.stop());
  setUp(() async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({});
    await mock.stop();
    await mock.start();
    await CampusDirect.I.disconnect();
    mock.debugJwxtNativeLoginPosts = 0;
  });
  tearDown(() {
    mock.debugJwxtPasswordLoginRejected = false;
    mock.debugJwxtNoSsoEntry = false;
  });

  JwxtClient newClient() =>
      JwxtClient(mock.baseUrl, authBase: '${mock.baseUrl}/authserver');

  test('登录页里的统一身份认证入口能被解析（含相对链接）', () {
    final entries = JwxtClient.ssoEntries(
      '<a id="authLogin" href="/jwglxt/xtgl/login_ssologin.html">统一身份认证登录</a>'
      '<input type="hidden" name="csrftoken" value="x"/>'
      '<script>var u="javascript:void(0)"</script>',
    );
    expect(entries, contains('/jwglxt/xtgl/login_ssologin.html'));
  });

  test('入口写在脚本里（没有 href）也能解析出 authserver 地址', () {
    final entries = JwxtClient.ssoEntries(
      '<a href="javascript:void(0)" onclick="go()">统一身份认证</a>'
      '<script>function go(){location.href="https://authserver.sit.edu.cn/authserver/login?service=x"}</script>',
    );
    expect(entries.any((e) => e.contains('authserver/login?service=')), isTrue);
  });

  test('配置统一认证后只用 CAS 登录，不提交教务原生密码表单', () async {
    mock.debugJwxtPasswordLoginRejected = true;
    final c = newClient();
    addTearDown(c.dispose);

    // 第一步就直接是统一认证的验证码，不再先拿它去试正方账号密码。
    final png = await c.prepareLogin(
      MockCampusServer.studentId,
      MockCampusServer.password,
    );
    expect(c.usingCasLogin, isTrue);
    expect(png.sublist(0, 4), [
      0x89,
      0x50,
      0x4E,
      0x47,
    ], reason: '返回的应是统一认证验证码图');
    await c.completeLogin(mock.debugAuthCaptcha!);
    expect(c.loggedIn, isTrue);
    expect(await c.checkSession(), isTrue);
    expect(mock.debugJwxtNativeLoginPosts, 0, reason: '统一身份认证密码不能提交给正方登录表单');

    final all = await c.grades(MockCampusServer.studentId);
    expect(all['count'], 6);
    final kb = await c.kbcx(MockCampusServer.studentId, '2026', '3', 1);
    expect(kb['courses'] as List, isNotEmpty);
    expect(kb['nj'], '2026');
    final exams = await c.exams('2026', '3');
    expect(exams.length, 3);
  });

  test('统一认证验证码输错 → 报验证码错；换一张后仍能登录', () async {
    mock.debugJwxtPasswordLoginRejected = true;
    final c = newClient();
    addTearDown(c.dispose);

    expect(await c.enableCasLogin(), isTrue);
    await c.prepareLogin(MockCampusServer.studentId, MockCampusServer.password);
    await expectLater(
      () => c.completeLogin('0000'),
      throwsA(
        isA<ApiError>().having((e) => e.message, 'message', contains('验证码')),
      ),
    );

    // 失败后重新打开入口（execution 令牌已换新），用新验证码继续
    await c.prepareLogin(MockCampusServer.studentId, MockCampusServer.password);
    await c.completeLogin(mock.debugAuthCaptcha!);
    expect(c.loggedIn, isTrue);
    expect(mock.debugJwxtNativeLoginPosts, 0);
  });

  test('配置了统一认证但没有入口 → 报错且不降级提交教务密码', () async {
    mock.debugJwxtPasswordLoginRejected = true;
    mock.debugJwxtNoSsoEntry = true;
    final c = newClient();
    addTearDown(c.dispose);

    await expectLater(
      () =>
          c.prepareLogin(MockCampusServer.studentId, MockCampusServer.password),
      throwsA(
        isA<ApiError>().having(
          (e) => e.message,
          'message',
          contains('统一身份认证入口'),
        ),
      ),
    );
    expect(await c.enableCasLogin(), isFalse);
    expect(c.usingCasLogin, isFalse);
    expect(c.loggedIn, isFalse);
    expect(mock.debugJwxtNativeLoginPosts, 0);
  });

  group('CampusDirect：教务直接用统一认证换票', () {
    void useMockSchool() {
      AppState.I
        ..school = mock.profile()
        ..creds = (CampusCreds()
          ..studentId = MockCampusServer.studentId
          ..password = MockCampusServer.password
          ..payPassword = MockCampusServer.payPassword
          ..dorm = MockCampusServer.dorm
          ..realName = MockCampusServer.realName);
    }

    test('只弹统一认证验证码；教务会话过期可凭统一认证会话静默换票', () async {
      useMockSchool();
      mock.debugJwxtPasswordLoginRejected = true;
      final hints = <String>[];
      final errors = <String?>[];
      CampusDirect.I.captchaPrompt = (image, hint, refresh, {error}) async {
        hints.add(hint);
        errors.add(error);
        return mock.debugAuthCaptcha!;
      };

      final week = await CampusDirect.I.timetableWeek('2026', '3', 1);
      expect(week['courses'] as List, isNotEmpty);
      expect(hints, ['统一身份认证验证码']);
      expect(errors.single, isNull);
      expect(mock.debugJwxtNativeLoginPosts, 0);
      expect((await CampusDirect.I.jwxtCookies()).isNotEmpty, isTrue);

      // 只弄丢教务侧会话，统一认证会话仍有效：再次查询不应再问密码或验证码。
      mock.debugForgetJwxtSession();
      CampusDirect.I.forgetLoginState();
      final again = await CampusDirect.I.timetableWeek('2026', '3', 1);
      expect(again['courses'] as List, isNotEmpty);
      expect(hints.length, 1);
      expect(mock.debugJwxtNativeLoginPosts, 0);
    });
  });
}
