import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_timetable/plugin_timetable.dart';
import 'package:plugin_timetable/timetable_shell.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 自定义课表背景：状态持久化（路径 + 淡显程度）、换图 / 清除时删旧副本、设置页入口与恢复默认。
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TtBackground.I.debugFill();
  });

  test('load 读回路径与淡显，未设置时为默认值', () async {
    SharedPreferences.setMockInitialValues({
      'flutter.tt_background_path': '/tmp/a.jpg',
      'flutter.tt_background_opacity': 0.3,
    });
    await TtBackground.I.load();
    expect(TtBackground.I.path, '/tmp/a.jpg');
    expect(TtBackground.I.opacity, closeTo(0.3, 1e-9));
  });

  test('未设置时 load 落回默认淡显', () async {
    await TtBackground.I.load();
    expect(TtBackground.I.path, isNull);
    expect(TtBackground.I.opacity, TtBackground.defaultOpacity);
  });

  test('set 清除背景时从存档移除路径键', () async {
    SharedPreferences.setMockInitialValues({
      'flutter.tt_background_path': '/tmp/a.jpg',
    });
    await TtBackground.I.load();
    await TtBackground.I.set(null);
    final sp = await SharedPreferences.getInstance();
    expect(
      sp.getString('tt_background_path'),
      isNull,
      reason: '清除后不该残留路径（注意 mock 键没有 flutter. 前缀差异，见下方对照）',
    );
  });

  test('setOpacity 夹紧到允许区间并落盘', () async {
    await TtBackground.I.load();
    await TtBackground.I.setOpacity(0.9);
    expect(TtBackground.I.opacity, TtBackground.maxOpacity);
    await TtBackground.I.setOpacity(0.01);
    expect(TtBackground.I.opacity, TtBackground.minOpacity);
  });

  test('copyIntoAppDir：拷贝到应用目录，失败返回 null', () async {
    // 路径不存在 → 拷贝失败 → null（不抛异常、不挡课表）
    final saved = await TtBackground.I.copyIntoAppDir(
      '/nonexistent/dir/pic.png',
    );
    expect(saved, isNull);
  });

  test('set 换图会删掉旧副本', () async {
    final dir = await Directory.systemTemp.createTemp('ttbg');
    final old = File('${dir.path}/old.png')..writeAsBytesSync([1, 2, 3]);
    final neu = File('${dir.path}/new.png')..writeAsBytesSync([4, 5, 6]);
    await TtBackground.I.set(old.path);
    await TtBackground.I.set(neu.path);
    expect(await old.exists(), isFalse, reason: '旧副本应被清理');
    expect(await neu.exists(), isTrue);
    await TtBackground.I.set(null);
    expect(await neu.exists(), isFalse, reason: '清除背景也应删副本');
    await dir.delete(recursive: true);
  });

  testWidgets('冷启动读取已有背景时按屏幕限制解码尺寸，保留原图比例', (tester) async {
    SharedPreferences.setMockInitialValues({
      'tt_background_path': '/tmp/bg.jpg',
    });
    await TtBackground.I.load();
    tester.view.physicalSize = const Size(1440, 3200);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => buildTimetableBody(
              context: context,
              topInset: 0,
              dayView: false,
              onDayViewLayout: () {},
              todayCard: () => const SizedBox.shrink(),
              examStrip: () => const SizedBox.shrink(),
              pagerBuilder: (_) => const SizedBox.shrink(),
              navBar: () => const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );
    final image = tester.widget<Image>(find.byType(Image));
    expect(image.fit, BoxFit.cover);
    final provider = image.image as ResizeImage;
    expect(provider.policy, ResizeImagePolicy.fit);
    expect(provider.width, 2048);
    expect(provider.height, 2048);
    expect((provider.imageProvider as FileImage).file.path, '/tmp/bg.jpg');
  });

  testWidgets('课程表设置页的「课表背景」入口进二级页，页里可恢复默认', (tester) async {
    await TtBackground.I.load();
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: TimetableSettingsPage()));
    await tester.pumpAndSettle();

    expect(find.text('课表背景'), findsOneWidget);
    expect(find.text('默认（跟随主题底色）'), findsOneWidget);

    await tester.tap(find.text('课表背景'));
    await tester.pumpAndSettle();
    expect(
      find.byType(TimetableBackgroundPage),
      findsOneWidget,
      reason: '不再弹小窗',
    );
    expect(find.text('选择图片'), findsOneWidget);
    expect(
      tester.widget<Slider>(find.byType(Slider)).onChanged,
      isNull,
      reason: '没有背景图时淡显滑块不可用',
    );
    expect(
      tester.widget<ListTile>(find.widgetWithText(ListTile, '恢复默认')).enabled,
      isFalse,
    );

    // 有背景图后：滑块可用、可恢复默认
    await TtBackground.I.set('/tmp/bg.jpg');
    await tester.pumpAndSettle();
    final preview =
        tester.widget<Image>(find.byType(Image)).image as ResizeImage;
    expect(preview.policy, ResizeImagePolicy.fit);
    expect(preview.width, lessThanOrEqualTo(1080));
    expect(preview.height, lessThanOrEqualTo(1080));
    expect(tester.widget<Slider>(find.byType(Slider)).onChanged, isNotNull);
    expect(
      tester.widget<ListTile>(find.widgetWithText(ListTile, '恢复默认')).enabled,
      isTrue,
    );

    // 页面里点「恢复默认」立即清空（不退出页面）
    await tester.tap(find.text('恢复默认'));
    await tester.pumpAndSettle();
    expect(TtBackground.I.path, isNull);
    expect(find.byType(TimetableBackgroundPage), findsOneWidget);
  });
}
