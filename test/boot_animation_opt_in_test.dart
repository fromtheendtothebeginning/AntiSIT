import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:campus_service/pages/boot_page.dart';
import 'package:campus_service/pages/boot_splash.dart';

/// 单独成文件：显式开启的启动过程会完成整套异步初始化，避免影响同文件的
/// 默认关闭 / 显式关闭用例。
void main() {
  testWidgets('显式开启且设置读完后才创建启动动画', (tester) async {
    SharedPreferences.setMockInitialValues({'boot_animation': true});
    await tester.pumpWidget(const MaterialApp(home: BootPage()));
    expect(find.byType(BootSplash), findsNothing, reason: '偏好未知时先保持静态');
    var shown = false;
    for (var i = 0; i < 60 && !shown; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 5));
      shown = find.byType(BootSplash).evaluate().isNotEmpty;
    }
    expect(shown, isTrue, reason: '读到显式开启后才出现启动动画');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
  });
}
