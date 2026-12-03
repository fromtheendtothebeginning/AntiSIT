import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

void main() {
  setUpExtensionEnv();

  group('情侣课表（内置 Cordis 拓展）', () {
    test('清单：id / 权限 / 入口都在，且能被 CordisBundleLoader 加载', () async {
      final item = kBuiltinExtensions.firstWhere(
        (e) => e.id == 'builtin.couple-timetable',
      );
      expect(item.runtime, ExtensionItem.runtimeCordis);
      expect(item.builtin, isTrue);
      expect(item.icon, 'line:favorite');
      expect(
        item.permissions,
        containsAll(['storage', 'timetable', 'couple', 'camera']),
      );

      final page = await CordisBundleLoader.load(item, appVersion: '1.48.3');
      expect(page.html, contains('正在启动「情侣课表」'));
      expect(page.html, contains('timetable.get'), reason: '课表接口已注入');
      expect(page.html, contains('couple.invite'), reason: '配对接口已注入');
      expect(page.html, contains('couple.join'), reason: '加入配对接口已注入');
      expect(page.html, contains('scan.open'), reason: '相机扫码接口已注入');
      expect(page.html, contains('ui.qr'), reason: '二维码接口已注入');
      expect(page.html, contains('antisit'), reason: '页面由拓展桥接启动');
    });
  });
}
