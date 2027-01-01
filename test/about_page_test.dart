import 'package:campus_core/campus_core.dart';
import 'package:campus_service/pages/about_page.dart';
import 'package:campus_service/pages/gpl_license_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:plugin_feedback/plugin_feedback.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 「我的 → 关于AntiSIT」：更新与迁移、备案号、GPL 协议二级页与 feedback 插件条目。
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PluginRegistry.I = PluginRegistry();
    PackageInfo.setMockInitialValues(
      appName: 'AntiSIT',
      packageName: 'top.anticraft.campus',
      version: '1.13.5',
      buildNumber: '92',
      buildSignature: '',
    );
  });

  tearDown(() {
    PluginRegistry.I = PluginRegistry();
  });

  Future<void> pumpAbout(WidgetTester tester, {String? beian}) async {
    tester.view.physicalSize = const Size(1080, 3200);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: AboutPage(beian: beian)));
    await tester.pumpAndSettle();
  }

  testWidgets('只在主动打开退出记录后查询，复制仅含时间和系统数值摘要', (tester) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const system = MethodChannel('antisit/system');
    var queries = 0;
    String? clipboard;
    messenger.setMockMethodCallHandler(system, (call) async {
      expect(call.method, 'recentProcessExits');
      queries++;
      return [
        {
          'time': 1767225600000,
          'reason': 4,
          'status': 0,
          'importance': 100,
          'pss': 1234,
          'description': 'private',
        },
      ];
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(system, null);
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    });
    await pumpAbout(tester);
    expect(queries, 0);
    await tester.tap(find.text('应用退出记录'));
    await tester.pumpAndSettle();
    expect(queries, 1);
    expect(clipboard, isNull);
    await tester.tap(find.text('复制记录'));
    await tester.pumpAndSettle();
    expect(clipboard, contains('应用异常'));
    expect(clipboard, contains('reason=4'));
    expect(clipboard, contains('PSS=1234 KiB'));
    expect(clipboard, isNot(contains('private')));
  });

  testWidgets('备案号配置了就显示，未配置则整条隐藏', (tester) async {
    await pumpAbout(tester, beian: '豫ICP备2026032132号-2A');
    expect(find.text('备案号'), findsOneWidget);
    expect(find.text('豫ICP备2026032132号-2A'), findsOneWidget);
    expect(find.text('GPL-3.0 开源协议'), findsOneWidget);
    expect(find.text('更新与迁移'), findsOneWidget);

    await pumpAbout(tester, beian: '');
    expect(find.text('备案号'), findsNothing);
    expect(find.textContaining('ICP备'), findsNothing);
    expect(find.text('GPL-3.0 开源协议'), findsOneWidget);
  });

  testWidgets('点击 GPL 协议进入二级页，离线显示协议原文', (tester) async {
    await pumpAbout(tester, beian: '');
    await tester.tap(find.text('GPL-3.0 开源协议'));
    await tester.pumpAndSettle();

    expect(find.byType(GplLicensePage), findsOneWidget);
    final body = tester.widget<SelectableText>(find.byType(SelectableText));
    expect(body.data, contains('GNU GENERAL PUBLIC LICENSE'));
    expect(body.data, contains('Version 3, 29 June 2007'));
  });

  testWidgets('Gitee 仓库入口常驻关于页，不依赖反馈插件且只显示一条', (tester) async {
    await pumpAbout(tester, beian: '');
    expect(find.byKey(const ValueKey('about-gitee')), findsOneWidget);
    expect(find.text('Gitee 仓库'), findsOneWidget);
    expect(find.text('gitee.com/ender123/AntiSIT'), findsOneWidget);

    PluginRegistry.I = PluginRegistry(features: const [FeedbackPlugin()]);
    await pumpAbout(tester, beian: '');
    expect(find.byKey(const ValueKey('about-gitee')), findsOneWidget);
    expect(find.text('Gitee 仓库'), findsOneWidget);
    expect(find.text('提交 Issue'), findsOneWidget);
  });

  testWidgets('点击 Gitee 仓库用外部浏览器打开正确地址，成功不复制不提示', (tester) async {
    String? launchedUrl;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/url_launcher'),
          (call) async {
            launchedUrl = (call.arguments as Map)['url'] as String?;
            return true;
          },
        );
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/url_launcher'),
            null,
          ),
    );
    await pumpAbout(tester, beian: '');
    await tester.tap(find.byKey(const ValueKey('about-gitee')));
    await tester.pumpAndSettle();
    expect(launchedUrl, 'https://gitee.com/ender123/AntiSIT');
    expect(find.text('已复制 Gitee 链接'), findsNothing);
  });

  testWidgets('Gitee 链接打不开时复制完整地址并提示', (tester) async {
    String? clipboard;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            clipboard = (call.arguments as Map)['text'] as String?;
            return null;
          }
          if (call.method == 'Clipboard.getData') {
            return <String, dynamic>{'text': clipboard};
          }
          return null;
        });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/url_launcher'),
          (call) async {
            throw PlatformException(code: 'test-no-browser');
          },
        );
    addTearDown(() {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/url_launcher'),
        null,
      );
    });
    await pumpAbout(tester, beian: '');
    await tester.tap(find.byKey(const ValueKey('about-gitee')));
    await tester.pumpAndSettle();
    expect(clipboard, 'https://gitee.com/ender123/AntiSIT');
    expect(find.text('已复制 Gitee 链接'), findsOneWidget);
  });

  testWidgets('feedback 插件的三种方式直接拆开显示在关于页，不再有「提交反馈」入口', (tester) async {
    PluginRegistry.I = PluginRegistry(features: const [FeedbackPlugin()]);
    await pumpAbout(tester, beian: '');
    expect(find.text('提交反馈'), findsNothing);
    expect(find.text('提交 Issue'), findsOneWidget);
    expect(find.text('提交 PR'), findsOneWidget);
    expect(find.text('Fork 成自己的项目'), findsOneWidget);
  });
}
