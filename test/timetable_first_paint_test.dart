import 'dart:io';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_timetable/plugin_timetable.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 冷启动时课表页「先显示、后刷新」的回归（启动动画放完了不该还在转圈）。
///
/// 历史症状：_init() 里 await 完网络请求（最坏 60s 超时）才把 _booting 置 false，
/// 于是启动页读到的本机课表明明已经就位，用户却要对着转圈等应答。
void main() {
  late HttpServer server;
  late String semester;

  setUp(() async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({});
    await AppState.I.load();
    AppState.I.demo = false;
    AppState.I.creds
      ..studentId = '20230001'
      ..password = 'pw';

    final now = DateTime.now();
    final monday = DateTime(
      now.year,
      now.month,
      now.day,
    ).subtract(Duration(days: now.weekday - 1));
    final startISO = TimetableStore.iso(monday);
    final (xnm, xqm) = AppState.inferSemester(now);
    semester = '$xnm-$xqm';
    TimetableStore.instance.semesters = {
      semester: SemesterTt(
        startDate: startISO,
        weekCount: 20,
        // 有一门课：网格有东西可画，才不会落进「空课表 + 转圈」那个分支
        courses: [
          TtCourse(
            id: 'c1',
            name: '高等数学(下)',
            day: 0,
            slotStart: 0,
            slotEnd: 1,
            weekType: 'all',
            weekStart: 1,
            weekEnd: 20,
          ),
        ],
      ),
    };
    TimetableStore.instance.active = semester;
    // 已经读过本机课表（等同启动页那一遍）：课表页不该再阻止于转圈
    TimetableStore.instance.loaded = true;

    // 本机起一个只接受连接、从不给教务数据的服务：拉周会一直挂着
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      // 不回应：模拟「云端请求迟迟不回来」
    });
  });

  tearDown(() async {
    await server.close(force: true);
    AppState.I.creds = CampusCreds();
  });

  testWidgets('网络请求还没回来，课表页就已经显示网格（不是转圈）', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MaterialApp(home: TimetablePage()));
    // 一帧本地初始化 + 一帧落地；此时后台的教务请求还没回来
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(
      find.byType(CircularProgressIndicator),
      findsNothing,
      reason: '本机课表已就位就不该让用户对着转圈等网络',
    );
    expect(find.byType(AppBar), findsOneWidget, reason: '课表页骨架应当已经画出来');
    expect(find.text('高等数学(下)'), findsWidgets, reason: '本机课程已经画在网格里');

    // 收尾：后台请求挂着的超时定时器（课堂测试时钟是假的，必须走完，
    // 否则测试框架会报「还有 Timer 没结束」）。
    await tester.pump(const Duration(seconds: 61));
    await tester.pump(const Duration(seconds: 61));
  });
}
