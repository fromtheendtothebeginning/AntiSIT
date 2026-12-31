import 'dart:io';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_timetable/plugin_timetable.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 课表不再在「进入 / 翻周 / 切学期」时向学校要数据：只有用户手动「教务导入课表」联网。
///
/// 用 campus_core 的本地模拟学校（按真实学校协议应答）驱动直连客户端：
/// 每个发到学校的请求都会进 [MockCampusServer.debugRequests]，请求数就是断言依据。
void main() {
  final mock = MockCampusServer.instance;
  late String xnm;
  late String xqm;
  late int captchaPrompts;

  setUp(() async {
    HttpOverrides.global = null; // 保险：别让测试框架换掉 HttpClient，真请求要发出去
    SharedPreferences.setMockInitialValues({});
    await mock.stop();
    await mock.start();
    await AppState.I.load();
    AppState.I.demo = false;
    AppState.I.mode = AppMode.direct;
    AppState.I.school = mock.profile();
    AppState.I.creds = CampusCreds()
      ..studentId = MockCampusServer.studentId
      ..password = MockCampusServer.password
      ..payPassword = MockCampusServer.payPassword
      ..realName = MockCampusServer.realName
      ..dorm = MockCampusServer.dorm
      ..grade = MockCampusServer.grade;
    CampusDirect.I.disconnect();
    CampusDirect.I.captchaPrompt = null;
    captchaPrompts = 0;

    final now = DateTime.now();
    final (xn, xq) = AppState.inferSemester(now);
    xnm = xn;
    xqm = xq;
    final monday = DateTime(
      now.year,
      now.month,
      now.day,
    ).subtract(Duration(days: now.weekday - 1));
    TimetableStore.instance
      ..semesters = {
        '$xnm-$xqm': SemesterTt(
          startDate: TimetableStore.iso(monday),
          weekCount: 4,
        ),
      }
      ..active = '$xnm-$xqm'
      ..updatedAt = 0
      ..loaded = true;
  });

  tearDown(() async {
    CampusDirect.I.captchaPrompt = null;
    await CampusDirect.I.disconnect();
    await mock.stop();
  });

  Future<void> pumpPage(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: TimetablePage()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  /// 真实 socket 只在 [WidgetTester.runAsync] 里推进；同时给假时钟一点时间，
  /// 让弹窗进出场动画能走完（否则 showDialog 的 Future 永远不完成）。
  Future<void> settleIo(WidgetTester tester, {int rounds = 12}) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// HttpClient 会挂一个 15s 的空闲连接回收定时器：测试结束前走完它，
  /// 免得报「A Timer is still pending」。
  Future<void> flushHttpIdle(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 16));
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('进入课表页不向学校发任何请求', (tester) async {
    await pumpPage(tester);
    await settleIo(tester, rounds: 16);

    expect(mock.debugRequests, isEmpty, reason: '进入页面不该自动探活 / 拉本学期课表');
    await flushHttpIdle(tester);
  });

  testWidgets('翻到下一周也不再拉课表', (tester) async {
    await pumpPage(tester);
    await settleIo(tester);

    await tester.tap(find.byIcon(Icons.chevron_right));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await settleIo(tester, rounds: 16);

    expect(mock.debugRequests, isEmpty, reason: '翻周只显示本机已有数据');
    await flushHttpIdle(tester);
  });

  testWidgets('只有手动「教务导入课表」才请求学校', (tester) async {
    CampusDirect.I.captchaPrompt = (image, hint, refresh, {error}) async {
      captchaPrompts++;
      return hint.contains('教务')
          ? mock.debugJwxtCaptcha
          : mock.debugAuthCaptcha;
    };

    await pumpPage(tester);
    await settleIo(tester);
    expect(mock.debugRequests, isEmpty, reason: '进入时仍然不联网');

    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    expect(find.text('教务导入课表'), findsOneWidget, reason: '手动导入入口必须还在');
    final revision = TimetableStore.revision.value;

    await tester.tap(find.text('教务导入课表'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('开始导入'));
    await tester.pump();
    // 确认弹窗要真的退场（假时钟不推进的话 showDialog 的 Future 永远不完成）
    await tester.pump(const Duration(milliseconds: 400));

    final tt = TimetableStore.instance.semester(xnm, xqm);
    for (var i = 0; i < 300 && tt.jwxtWeeks.isEmpty; i++) {
      await settleIo(tester, rounds: 1);
    }

    expect(captchaPrompts, greaterThan(0), reason: '导入要登教务，验证码是必要一步');
    expect(
      mock.debugRequests.any(
        (r) => r.contains('/jwglxt/kbcx/xskbcxMobile_cxXsKb.html'),
      ),
      isTrue,
      reason: '导入会按周拉课表',
    );
    expect(tt.jwxtWeeks, isNotEmpty, reason: '导入结果要落进本机课表');

    // 收尾到「导入完成」，别把进度弹窗留在测试末尾
    for (var i = 0; i < 300 && find.text('导入完成').evaluate().isEmpty; i++) {
      await settleIo(tester, rounds: 1);
    }
    if (find.text('导入完成').evaluate().isNotEmpty) {
      await tester.tap(find.text('好的'));
      await tester.pump(const Duration(milliseconds: 400));
    }
    expect(tt.jwxtWeeks.length, greaterThan(1));
    expect(TimetableStore.revision.value, revision + 1, reason: '整批周数据只保存一次');
    await flushHttpIdle(tester);
  });

  testWidgets('切换学期不再向教务读学期列表', (tester) async {
    await pumpPage(tester);
    await settleIo(tester);

    await tester.tap(find.byIcon(Icons.arrow_drop_down));
    await tester.pumpAndSettle();
    await settleIo(tester, rounds: 6);

    expect(mock.debugRequests, isEmpty, reason: '学期选择器只列本机已有学期');
    expect(find.text('新建学期'), findsOneWidget, reason: '教务里有、本机没有的学期走新建');
    await flushHttpIdle(tester);
  });
}
