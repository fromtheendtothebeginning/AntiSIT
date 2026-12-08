import 'dart:io';

import 'package:campus_core/campus_core.dart';
import 'package:campus_service/pages/profile_identity.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 「我的」顶部身份卡：自定义名称与头像都只存本机，改完立即生效。
void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppState.I.load();
    AppState.I.mode = AppMode.server;
  });

  /// 只 pump 卡片本身：它内部会听 AppState，改名 / 换头像后自己重绘。
  Future<void> pumpCard(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(builder: (ctx) => ProfileIdentityCard(st: AppState.I)),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('默认显示模式文案；改名后显示自定义名称，模式降为小字', (tester) async {
    await pumpCard(tester);
    expect(find.text('服务器模式'), findsOneWidget);

    await AppState.I.setDisplayName('我的昵称');
    await tester.pump();
    expect(find.text('我的昵称'), findsOneWidget);
    expect(find.text('服务器模式'), findsOneWidget, reason: '模式文案还在，只是降成小字');
    // 没有头像时用名称首字母兜底（服务器模式不再放通用人像）。
    expect(find.text('我'), findsOneWidget);
    final sp = await SharedPreferences.getInstance();
    expect(sp.getString('profile_display_name'), '我的昵称');
  });

  testWidgets('点名字弹改名弹窗，保存后落盘；全空白恢复默认', (tester) async {
    await pumpCard(tester);
    await tester.tap(find.text('服务器模式'));
    // 输入框聚焦后有光标闪烁定时器：这里不能用 pumpAndSettle，否则会一直等下去。
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('修改名称'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '小明');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(AppState.I.displayName, '小明');
    expect(find.text('小明'), findsOneWidget);
    final sp = await SharedPreferences.getInstance();
    expect(sp.getString('profile_display_name'), '小明');

    await AppState.I.setDisplayName('   ');
    expect(AppState.I.displayName, isNull, reason: '全空白 = 恢复默认');
    await tester.pump();
    expect(find.text('服务器模式'), findsOneWidget);
  });

  testWidgets('直连模式没有自定义名称时用学校首字母兜底', (tester) async {
    AppState.I.mode = AppMode.direct;
    await pumpCard(tester);
    expect(find.text('直连模式 · 上海应用技术大学'), findsOneWidget);
    expect(find.text('上'), findsOneWidget);
  });

  // 头像文件本身不在 widget 测试里解码（Image.file 在测试环境会等真实 IO），
  // 这里只验证「路径可持久化」与「恢复默认会删本机副本」。
  test('头像路径可持久化；恢复默认会删文件并清空路径', () async {
    final dir = Directory.systemTemp.createTempSync('avatar');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final file = File('${dir.path}/a.png')..writeAsBytesSync([1, 2, 3]);

    await AppState.I.setAvatarPath(file.path);
    final sp = await SharedPreferences.getInstance();
    expect(sp.getString('profile_avatar_path'), file.path);

    await clearProfileAvatar();
    expect(AppState.I.avatarPath, isNull);
    expect(sp.getString('profile_avatar_path'), isNull);
    expect(file.existsSync(), isFalse, reason: '本机副本要一起删掉');
  });
}
