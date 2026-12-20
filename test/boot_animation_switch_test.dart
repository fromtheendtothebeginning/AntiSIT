import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:campus_core/campus_core.dart';
import 'package:campus_service/pages/boot_page.dart';
import 'package:campus_service/pages/boot_splash.dart';

/// 启动动画开关：关掉后启动页不久等（也不播 logo），开关本身要能落盘。
void main() {
  test('最少停留时长：开动画等装配播完，关了只留一帧过渡', () {
    expect(bootMinShowFor(true), bootMinShow);
    expect(bootMinShowFor(false), bootMinShowWhenOff);
    expect(bootMinShowWhenOff, lessThan(const Duration(milliseconds: 300)));
  });

  test('默认关闭；设置项落盘：显式开关读回来保持原值', () async {
    SharedPreferences.setMockInitialValues({});
    await AppState.I.load();
    expect(AppState.I.bootAnimation, isFalse, reason: '没存过开关时默认关闭');
    await AppState.I.setBootAnimation(true);
    var sp = await SharedPreferences.getInstance();
    expect(sp.getBool('boot_animation'), isTrue);
    await AppState.I.load();
    expect(AppState.I.bootAnimation, isTrue, reason: '用户显式开启要保留');
    await AppState.I.setBootAnimation(false);
    sp = await SharedPreferences.getInstance();
    expect(sp.getBool('boot_animation'), isFalse);
    await AppState.I.load();
    expect(AppState.I.bootAnimation, isFalse, reason: '用户显式关闭要保留');
  });

  testWidgets('没存开关时启动首帧起都不挂载动画，静默进主页', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MaterialApp(home: BootPage()));
    for (var i = 0; i < 60; i++) {
      expect(find.byType(BootSplash), findsNothing);
      expect(find.byKey(const ValueKey('boot-plate')), findsNothing);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 2));
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
  });

  testWidgets('显式关闭时即便偏好读取尚未完成也不偷播动画', (tester) async {
    SharedPreferences.setMockInitialValues({'boot_animation': false});
    await tester.pumpWidget(const MaterialApp(home: BootPage()));
    expect(find.byType(BootSplash), findsNothing, reason: '第一次构建不能按默认值播');
    for (var i = 0; i < 60; i++) {
      expect(find.byType(BootSplash), findsNothing);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 3));
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
  });
}
