import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_evaluate/plugin_evaluate.dart';
import 'package:plugin_ext/plugin_ext.dart';
import 'package:plugin_theme_glass/plugin_theme_glass.dart';
import 'package:plugin_webview/plugin_webview.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 组 1（顶栏适配）回归：#10 切换器收起后不能画到顶栏上、#14 刷新圈从顶栏底边开始、#12 拓展页留白随开关重算、#15 评教表单穿过顶栏。
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ExtensionStore.I = ExtensionStore();
    ExtensionStore.builtins = const [];
    PluginRegistry.I = PluginRegistry(
      features: const [WebViewPlugin(), ExtPlugin()],
      themes: const [GlassTheme()],
      capabilities: const {PluginIds.webview: WebViewCapabilityImpl()},
    );
    addTearDown(() => AppState.I.glassTopBar = true);
  });

  /// 切换器 + 够长可滚的内容。header 用纯红，方便按像素查「有没有画到顶栏区」。
  Widget tabsHost({required double topInset}) => MaterialApp(
    home: Scaffold(
      appBar: AppBar(title: const Text('标题')),
      body: FloatingTabsHeader(
        topInset: topInset,
        header: const SizedBox(
          height: 32,
          child: ColoredBox(color: Color(0xFFFF0000)),
        ),
        child: ListView(
          padding: EdgeInsets.only(top: topInset),
          children: const [SizedBox(height: 4000, child: Text('内容'))],
        ),
      ),
    ),
  );

  /// 往上滚一大段，把切换器收起来。
  Future<void> collapse(WidgetTester tester) async {
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();
  }

  /// 取整屏像素：返回 (width, data)。
  Future<(int, ByteData)> grab(WidgetTester tester, GlobalKey key) async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final bytes = await tester.runAsync(() async {
      final image = await boundary.toImage();
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      return data!;
    });
    return (boundary.size.width.round(), bytes!);
  }

  group('#10 切换器收起后不越界到顶栏', () {
    testWidgets('收起时整块移出自己那格，且靠外层 ClipRect 裁住', (tester) async {
      tester.view.physicalSize = const Size(1080, 2000);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(tabsHost(topInset: 0));
      await tester.pumpAndSettle();
      await collapse(tester);

      final slide = tester.widget<AnimatedSlide>(
        find.byType(AnimatedSlide).first,
      );
      expect(slide.offset.dy, lessThan(-1.0), reason: '收起要整块移出自身盒子');
      // 位移是相对自身高度的比例，关掉顶栏后只剩 48 高（48×1.05 ≈ 50px）；位移发生在 paint 期，Stack 的 clip 管不住，必须靠外层 ClipRect。
      expect(
        find.ancestor(
          of: find.byType(AnimatedSlide).first,
          matching: find.byType(ClipRect),
        ),
        findsOneWidget,
        reason: '收起依赖 paint 期位移，外层必须有 ClipRect 才裁得住',
      );
    });

    testWidgets('关掉悬浮顶栏（topInset=0）：收起后顶栏区没有药丸像素', (tester) async {
      tester.view.physicalSize = const Size(1080, 2000);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);

      final key = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(key: key, child: tabsHost(topInset: 0)),
      );
      await tester.pumpAndSettle();
      await collapse(tester);

      final (w, bytes) = await grab(tester, key);
      // 药丸是纯红：红通道远高于绿蓝，顶栏底色与标题文字都「红≈绿」。
      int pillPixels() {
        var n = 0;
        for (var y = 0; y < kToolbarHeight; y += 2) {
          for (var x = 0; x < w; x += 2) {
            final o = (y * w + x) * 4;
            final r = bytes.getUint8(o);
            final g = bytes.getUint8(o + 1);
            if (r > 140 && r - g > 120) n++;
          }
        }
        return n;
      }

      expect(pillPixels(), 0, reason: '顶栏区画出了红色切换器：收起时没被裁掉');
    });

    testWidgets('开着悬浮顶栏时：展开可见、收起后顶栏区干净', (tester) async {
      tester.view.physicalSize = const Size(1080, 2000);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);

      final key = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(key: key, child: tabsHost(topInset: 80)),
      );
      await tester.pumpAndSettle();

      // 展开：药丸贴在顶栏（80）下沿（切换器的玻璃面用 ClipRRect 裁圆，不再有 BackdropFilter）
      expect(
        tester.getRect(find.byType(ClipRRect).first).top,
        greaterThanOrEqualTo(80 - 0.5),
        reason: '展开时贴在顶栏下沿',
      );
      final (w, before) = await grab(tester, key);
      int pillPixels(ByteData b) {
        var n = 0;
        for (var y = 0; y < kToolbarHeight; y += 2) {
          for (var x = 0; x < w; x += 2) {
            final o = (y * w + x) * 4;
            final r = b.getUint8(o);
            final g = b.getUint8(o + 1);
            if (r > 140 && r - g > 120) n++;
          }
        }
        return n;
      }

      // 展开态药丸在 80 以下，顶栏区不该有它（基准）
      expect(pillPixels(before), 0);

      await collapse(tester);
      final (_, after) = await grab(tester, key);
      expect(pillPixels(after), 0, reason: '收起后顶栏区不能有药丸');
    });
  });

  group('#14 下拉刷新圈从顶栏底边开始', () {
    testWidgets('RefreshIndicator 的 edgeOffset = glassTopInset', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(viewPadding: EdgeInsets.only(top: 24)),
            child: Builder(
              builder: (context) {
                final topInset = glassTopInset(context);
                return Scaffold(
                  extendBodyBehindAppBar: glassTopBarEnabled,
                  appBar: glassAppBar(context, title: const Text('标题')),
                  body: RefreshIndicator(
                    edgeOffset: topInset,
                    onRefresh: () async {},
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: const [SizedBox(height: 900)],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );

      expect(
        tester
            .widget<RefreshIndicator>(find.byType(RefreshIndicator))
            .edgeOffset,
        24 + kToolbarHeight,
      );
    });

    testWidgets('评教列表把顶栏留白同时交给列表 padding 与 edgeOffset', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EvaluateListView(
              targets: const [],
              summary: const EvalSummary(),
              topPadding: 80,
              onRefresh: () async {},
            ),
          ),
        ),
      );
      expect(
        tester
            .widget<RefreshIndicator>(find.byType(RefreshIndicator))
            .edgeOffset,
        80,
      );
      expect(
        (tester.widget<ListView>(find.byType(ListView)).padding as EdgeInsets)
            .top,
        88,
        reason: '列表顶部 = 8 基础间距 + 顶栏留白',
      );
    });
  });

  group('#15 评教表单内容穿过顶栏', () {
    test('表单列表的 padding 里含顶栏留白（不是外层 Padding 顶下来）', () {
      const inset = 24 + kToolbarHeight;
      expect(evaluateFormListPadding(inset).top, 8 + inset);
    });

    test('关掉悬浮顶栏时留白归零（普通 AppBar 自己占位）', () {
      expect(evaluateFormListPadding(0).top, 8);
    });

    test('底部操作条的留白进列表 padding（悬浮底栏自己不吃布局高度）', () {
      // 底部基础间距 24 + 悬浮底栏留白：列表最后一行要能滚到胶囊上面
      expect(evaluateFormListPadding(80, bottomInset: 66).bottom, 24 + 66);
    });
  });

  group('#15 底部操作条与顶栏共用悬浮开关', () {
    Widget host({required double viewPaddingBottom}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(
          viewPadding: EdgeInsets.only(bottom: viewPaddingBottom),
        ),
        child: Builder(
          builder: (context) => Scaffold(
            body: const SizedBox.shrink(),
            bottomNavigationBar: glassBottomBar(
              context,
              child: const Text('保存 / 提交评教'),
            ),
          ),
        ),
      ),
    );

    testWidgets('开关打开：操作条是玻璃胶囊（不做实时模糊）', (tester) async {
      await tester.pumpWidget(host(viewPaddingBottom: 0));
      // issue #20：实时模糊（BackdropFilter）每帧都要离屏重采样，转场掉帧；
      // 玻璃面改成渐变遮罩，同样是胶囊 + 描边，只是不再有那个图层。
      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.text('保存 / 提交评教'), findsOneWidget);
    });

    testWidgets('开关关闭：退回普通底条，不再画玻璃', (tester) async {
      await AppState.I.setGlassTopBar(false);
      await tester.pumpWidget(host(viewPaddingBottom: 0));
      expect(
        find.byType(BackdropFilter),
        findsNothing,
        reason: '关掉悬浮玻璃后底条不该再有毛玻璃',
      );
      expect(find.text('保存 / 提交评教'), findsOneWidget);
    });

    test('玻璃面跟随底栏不透明度：只淡面与描边，文字不参与', () {
      final full = glassBottomBarColors(1.0);
      final faded = glassBottomBarColors(0.3);
      expect(full.$2.a, greaterThan(0.3), reason: '色板卡面本身可能带一点透明');
      expect(faded.$2.a, closeTo(full.$2.a * 0.3, 0.001), reason: '面按不透明度淡出');
      expect(faded.$3.a, closeTo(full.$3.a * 0.3, 0.02), reason: '描边一起淡');
      expect(faded.$1.a, closeTo(full.$1.a * 0.3, 0.02), reason: '上沿高光一起淡');
    });

    test('100% 时底条与主导航栏同面同描边（不再用 55% 的卡面）', () {
      SemColors.p = GlassPalette.light;
      addTearDown(() => SemColors.p = GlassPalette.light);
      final full = glassBottomBarColors(1.0);
      final nav = GlassPalette.light.nav;
      expect(full.$1, nav.faceTop, reason: '上沿高光取主导航栏的');
      expect(full.$2, nav.face, reason: '面取主导航栏的');
      expect(full.$3, nav.border);
      expect(full.$2.a, greaterThan(0.9), reason: '不再是 55% 的玻璃卡面，正文不会透上来');
    });

    test('深色：底条与深色主导航栏同面（墨底 94%）', () {
      SemColors.p = GlassPalette.dark;
      addTearDown(() => SemColors.p = GlassPalette.light);
      final full = glassBottomBarColors(1.0);
      expect(full.$2, GlassPalette.dark.nav.face);
      expect(full.$1, GlassPalette.dark.nav.faceTop);
      expect(full.$3, GlassPalette.dark.nav.border);
    });

    testWidgets('不透明度调到 30% 时操作条真的变透明', (tester) async {
      await AppState.I.setNavOpacity(0.3);
      addTearDown(() => AppState.I.setNavOpacity(1.0));
      await tester.pumpWidget(host(viewPaddingBottom: 0));
      await tester.pump();

      final want = glassBottomBarColors(0.3).$2.a;
      final alphas = <double>[];
      for (final c in tester.widgetList<Container>(find.byType(Container))) {
        final d = c.decoration;
        if (d is BoxDecoration && d.gradient is LinearGradient) {
          alphas.addAll((d.gradient as LinearGradient).colors.map((e) => e.a));
        }
      }
      expect(
        alphas.any((a) => (a - want).abs() < 0.02),
        isTrue,
        reason: '玻璃面实际用了 30% 不透明度',
      );
    });

    testWidgets('glassBottomInset 随开关与手势条安全区变化', (tester) async {
      late double on;
      late double off;
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              viewPadding: EdgeInsets.only(bottom: 24),
            ),
            child: Builder(
              builder: (context) {
                on = glassBottomInset(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      // 按钮 44 + 胶囊留白 22 + 手势条 24
      expect(on, 44 + kGlassBottomBarChrome + 24);

      await AppState.I.setGlassTopBar(false);
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              viewPadding: EdgeInsets.only(bottom: 24),
            ),
            child: Builder(
              builder: (context) {
                off = glassBottomInset(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      expect(off, 0, reason: '普通底栏自己占位，内容不需要额外留白');
    });
  });

  group('#12 拓展页留白跟随开关重算', () {
    testWidgets('切「悬浮玻璃顶栏」后拓展页顶部留白立刻重算', (tester) async {
      tester.view.physicalSize = const Size(1080, 2200);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        const MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(viewPadding: EdgeInsets.only(top: 24)),
            child: ExtensionsPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      double padTop() {
        final scroll = tester.widget<SingleChildScrollView>(
          find.byType(SingleChildScrollView),
        );
        return (scroll.padding as EdgeInsets).top;
      }

      expect(
        padTop(),
        20 + 24 + kToolbarHeight,
        reason: '开了悬浮顶栏：内容要让出状态栏 + 标题栏',
      );

      // 走真实路径改开关并通知：以前 topInset 算在 builder 外面，通知只重建 builder、不重算留白。
      await AppState.I.setGlassTopBar(false);
      await tester.pumpAndSettle();
      expect(padTop(), 20, reason: '关掉悬浮顶栏后留白要归零');
    });
  });

  group('顶部切换器跟主导航栏同一套玻璃面', () {
    /// 切换器 + 够长可滚的内容；胶囊面是这里唯一带线性渐变的 Container。
    Widget tabsHost() => MaterialApp(
      home: Scaffold(
        body: FloatingTabsHeader(
          topInset: 0,
          header: GlassTabs(
            flat: true,
            labels: const ['活动广场', '我的报名'],
            index: 0,
            onChanged: (_) {},
          ),
          child: ListView(children: const [SizedBox(height: 2000)]),
        ),
      ),
    );

    Finder pillFace() => find
        .descendant(
          of: find.byType(FloatingTabsHeader),
          matching: find.byWidgetPredicate(
            (w) =>
                w is Container &&
                w.decoration is BoxDecoration &&
                (w.decoration! as BoxDecoration).gradient is LinearGradient,
          ),
        )
        .first;

    LinearGradient faceGradient(WidgetTester tester) =>
        ((tester.widget<Container>(pillFace())).decoration! as BoxDecoration)
                .gradient!
            as LinearGradient;

    testWidgets('胶囊面取主导航栏的面：100% 时不透正文，调低不透明度一起变透', (tester) async {
      SemColors.p = GlassPalette.light;
      addTearDown(() async {
        await AppState.I.setNavOpacity(1.0);
        SemColors.p = GlassPalette.light;
      });
      await tester.pumpWidget(tabsHost());
      await tester.pumpAndSettle();

      final nav = GlassPalette.light.nav;
      var gradient = faceGradient(tester);
      expect(gradient.colors.first, nav.faceTop);
      expect(gradient.colors.last, nav.face);
      expect(
        gradient.colors.last.a,
        greaterThan(0.9),
        reason: '不再用 55% 的卡面，下面的卡片正文不会透上来',
      );

      // 拖「导航栏不透明度」：面 / 描边按同一比例淡出，和首页底栏行为一致。
      await AppState.I.setNavOpacity(0.5);
      await tester.pump();
      gradient = faceGradient(tester);
      final faded = nav.withOpacity(0.5);
      expect(gradient.colors.first, faded.faceTop);
      expect(gradient.colors.last, faded.face);
    });

    testWidgets('胶囊里的选中滑块取导航栏描边（白面白滑块靠淡墨线分界）', (tester) async {
      SemColors.p = GlassPalette.light;
      addTearDown(() => SemColors.p = GlassPalette.light);
      await tester.pumpWidget(tabsHost());
      await tester.pumpAndSettle();

      final thumb = find.byWidgetPredicate((w) {
        if (w is! Container) return false;
        final d = w.decoration;
        if (d is! BoxDecoration) return false;
        final b = d.border;
        return b is Border && b.top.color == GlassPalette.light.nav.thumbBorder;
      });
      expect(thumb, findsOneWidget, reason: '滑块没跟主导航栏那套描边');
    });

    testWidgets('深色：胶囊面与滑块描边都取深色主导航栏', (tester) async {
      SemColors.p = GlassPalette.dark;
      addTearDown(() => SemColors.p = GlassPalette.light);
      await tester.pumpWidget(tabsHost());
      await tester.pumpAndSettle();

      final dark = GlassPalette.dark.nav;
      final gradient = faceGradient(tester);
      expect(gradient.colors.first, dark.faceTop);
      expect(gradient.colors.last, dark.face);

      final thumb = find.byWidgetPredicate((w) {
        if (w is! Container) return false;
        final d = w.decoration;
        if (d is! BoxDecoration) return false;
        final b = d.border;
        return b is Border && b.top.color == dark.thumbBorder;
      });
      expect(thumb, findsOneWidget);
    });
  });
}
