import 'dart:ui' show ImageFilter;

import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 底栏滑块自身的拖拽：跟手 + 就近落格（页面区域横滑是另一套，见 home_swipe_test）。
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<List<int>> pumpBar(
    WidgetTester tester, {
    ValueNotifier<double?>? dragPos,
    ValueNotifier<double>? position,
  }) async {
    final picked = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: GlassNavBar(
            items: const [
              GlassNavBarItem(Icons.home_outlined, Icons.home, '课程表'),
              GlassNavBarItem(Icons.qr_code, Icons.qr_code, '校园码'),
              GlassNavBarItem(Icons.build_outlined, Icons.build, '工具'),
            ],
            index: 0,
            dragPosition: dragPos,
            position: position,
            onChanged: picked.add,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return picked;
  }

  testWidgets('把连续位置写出来：页面靠它跟滑块用同一套弹簧动', (tester) async {
    final pos = ValueNotifier<double>(0);
    addTearDown(pos.dispose);
    final picked = await pumpBar(tester, position: pos);
    expect(pos.value, 0, reason: '初始位置 = 当前格');

    await tester.tap(find.text('校园码'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(pos.value, greaterThan(0.05), reason: '弹簧一起步就往外写位置');
    expect(pos.value, lessThan(0.95), reason: '还在路上（写的是连续位置，不是只报终点）');

    await tester.pumpAndSettle();
    expect(pos.value, closeTo(1, 0.01), reason: '最后停在第二格');
    expect(picked, [1]);
  });

  testWidgets('慢拖过一半：落格到第二格并回调', (tester) async {
    final picked = await pumpBar(tester);

    // 滑块是「跟手」的：往右拖 = 去下一格（与页面区域横滑的方向相反，页面那边是翻页直觉）
    await tester.drag(find.text('课程表'), const Offset(200, 0));
    await tester.pumpAndSettle();

    expect(picked, [1], reason: '拖过一半就落到第二格');
  });

  testWidgets('慢拖不到一半：弹回原格，不回调', (tester) async {
    final picked = await pumpBar(tester);

    await tester.drag(find.text('课程表'), const Offset(60, 0));
    await tester.pumpAndSettle();

    expect(picked, isEmpty);
  });

  testWidgets('外壳给的连续位置（页面区域拖动）：滑块按就近高亮，松手交还底栏', (tester) async {
    final dragPos = ValueNotifier<double?>(null);
    addTearDown(dragPos.dispose);
    final picked = await pumpBar(tester, dragPos: dragPos);

    // 1.6 格：滑块停在第二、三格之间，最近的第三格高亮
    dragPos.value = 1.6;
    await tester.pump();
    final third = tester.widget<Icon>(find.byIcon(Icons.build_outlined));
    final first = tester.widget<Icon>(find.byIcon(Icons.home_outlined));
    expect(third.color, SemColors.nav.inkActive, reason: '最近的格子用底栏选中色');
    expect(first.color, SemColors.nav.inkIdle, reason: '离开的格子恢复底栏未选中色');

    dragPos.value = null; // 松手：落点由外壳决定，底栏只负责滑过去
    await tester.pumpAndSettle();
    expect(picked, isEmpty);
  });

  // 滑块必须正好填满底栏内区 56（66 − 边框 2 − 内边距 8）；写死 58 会被 Clip.hardEdge 从底部切平。
  testWidgets('滑块高度 = 底栏内区高度：下边框不会被 Stack 裁掉', (tester) async {
    await pumpBar(tester);
    final stack = find.descendant(
      of: find.byType(GlassNavBar),
      matching: find.byType(Stack),
    );
    final thumb = find.descendant(
      of: find.byType(GlassNavBar),
      matching: find.byWidgetPredicate(
        (w) =>
            w is Container &&
            w.decoration is BoxDecoration &&
            (w.decoration as BoxDecoration).borderRadius ==
                BorderRadius.circular(18),
      ),
    );
    expect(thumb, findsOneWidget);
    expect(
      tester.getSize(thumb).height,
      tester.getSize(stack).height,
      reason: '滑块比 Stack 高就会被裁掉底部，高度要由容器内区决定',
    );
  });

  testWidgets('导航栏实时模糊：裁在胶囊内，强度跟着不透明度动态变化', (tester) async {
    await pumpBar(tester);
    final bar = find.byType(GlassNavBar);
    final backdrop = find.descendant(
      of: bar,
      matching: find.byType(BackdropFilter),
    );
    expect(backdrop, findsOneWidget);
    expect(
      find.ancestor(of: backdrop, matching: find.byType(ClipRRect)),
      findsAtLeastNWidgets(1),
      reason: '模糊必须裁在胶囊圆角里，不能糊到屏幕两侧',
    );
    final fullSigma = glassNavBlurSigma(1.0);
    final full = tester.widget<BackdropFilter>(backdrop).filter;
    expect(
      full,
      equals(ImageFilter.blur(sigmaX: fullSigma, sigmaY: fullSigma)),
    );

    // 走真实的设置路径（含持久化），确认重建后模糊强度跟着变。
    await AppState.I.setNavOpacity(0.3);
    addTearDown(() => AppState.I.setNavOpacity(1.0));
    await tester.pump();
    final lowSigma = glassNavBlurSigma(0.3);
    final low = tester.widget<BackdropFilter>(backdrop).filter;
    expect(lowSigma, greaterThan(fullSigma), reason: '越透越要糊');
    expect(low, equals(ImageFilter.blur(sigmaX: lowSigma, sigmaY: lowSigma)));
  });

  testWidgets('移动期间暂停实时模糊，停稳后恢复；标签颜色仍随最近格子切换', (tester) async {
    await pumpBar(tester);
    final bar = find.byType(GlassNavBar);
    expect(
      find.descendant(of: bar, matching: find.byType(BackdropFilter)),
      findsOneWidget,
      reason: '停稳时保留胶囊内实时模糊',
    );

    await tester.tap(find.text('校园码'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(
      find.descendant(of: bar, matching: find.byType(BackdropFilter)),
      findsNothing,
      reason: '弹簧移动期间改用同皮肤普通渐变面，不逐帧重采样背景',
    );
    expect(find.text('校园码'), findsOneWidget, reason: '标签仍正常显示');

    await tester.pumpAndSettle();
    expect(
      find.descendant(of: bar, matching: find.byType(BackdropFilter)),
      findsOneWidget,
      reason: '停稳后恢复实时模糊',
    );
    expect(
      tester.widget<Text>(find.text('校园码')).style?.color,
      SemColors.nav.inkActive,
    );
  });
}
