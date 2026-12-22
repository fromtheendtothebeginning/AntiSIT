import 'dart:io';

import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 直连写操作（报名 / 扫码签到 / 培训签到）只提交一次：
/// POST 后即使学校回 302 / 登录页，也不能自动重登再提交，只能按结果未确认提示。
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
    mock.debugSignPostMode = null;
    mock.debugSignPostCalls = 0;
    mock.debugTrainingSignPostCalls = 0;
    mock.debugSignupPostMode = null;
    mock.debugSignupPostCalls = 0;
    mock.debugLastSignupForm = null;
    AppState.I
      ..school = mock.profile()
      ..creds = (CampusCreds()
        ..studentId = MockCampusServer.studentId
        ..password = MockCampusServer.password
        ..payPassword = MockCampusServer.payPassword
        ..dorm = MockCampusServer.dorm
        ..realName = MockCampusServer.realName);
    CampusDirect.I.captchaPrompt = (image, hint, refresh, {error}) async =>
        hint.contains('教务') ? mock.debugJwxtCaptcha! : mock.debugAuthCaptcha!;
  });

  tearDown(() {
    CampusDirect.I.captchaPrompt = null;
  });

  Matcher uncertainFailure() => throwsA(
    isA<ApiError>()
        .having(writeOutcomeUncertain, 'writeOutcomeUncertain', isTrue)
        .having((e) => e.sessionLost, 'sessionLost', isFalse),
  );

  test('扫码签到 POST 返回 302：只提交一次，按结果未确认抛出', () async {
    mock.debugSignPostMode = 'redirect';
    await expectLater(
      CampusDirect.I.activitySignInOrSignOut('hd1', 'act1'),
      uncertainFailure(),
    );
    expect(mock.debugSignPostCalls, 1);
  });

  test('扫码签到 POST 返回 HTML：只提交一次，按结果未确认抛出', () async {
    mock.debugSignPostMode = 'html';
    await expectLater(
      CampusDirect.I.activitySignInOrSignOut('hd1', 'act1'),
      uncertainFailure(),
    );
    expect(mock.debugSignPostCalls, 1);
  });

  test('培训签到 POST 返回 302：只提交一次，按结果未确认抛出', () async {
    mock.debugSignPostMode = 'redirect';
    await expectLater(
      CampusDirect.I.activityTrainingSignIn('hd1', 'px1'),
      uncertainFailure(),
    );
    expect(mock.debugTrainingSignPostCalls, 1);
  });

  test('签到成功路径不受影响', () async {
    final r = await CampusDirect.I.activitySignInOrSignOut('hd1', 'act1');
    expect(r['ok'], isTrue);
    final t = await CampusDirect.I.activityTrainingSignIn('hd1', 'px1');
    expect(t['ok'], isTrue);
    expect(mock.debugSignPostCalls, 1);
    expect(mock.debugTrainingSignPostCalls, 1);
  });

  test('报名 POST 返回 HTML：只提交一次，按结果未确认抛出', () async {
    mock.debugSignupPostMode = 'html';
    await expectLater(
      CampusDirect.I.activitySignup('m001'),
      uncertainFailure(),
    );
    expect(mock.debugSignupPostCalls, 1);
  });

  test('报名取表单时会话过期：提交前可重登一次，真正 POST 仍只一次', () async {
    await CampusDirect.I.score(); // 先建立学工会话
    mock.debugForgetXgSession(); // 学校侧会话过期（客户端还以为自己登录着）
    final r = await CampusDirect.I.activitySignup('m001');
    expect(r['ok'], isTrue);
    expect(((r['data'] as Map?)?['instance_id'] ?? '').toString(), isNotEmpty);
    expect(mock.debugSignupPostCalls, 1, reason: '重登只发生在 GET 取表单阶段，POST 只提交一次');
    expect(mock.debugLastSignupForm?['hdid'], 'm001');
  });
}
