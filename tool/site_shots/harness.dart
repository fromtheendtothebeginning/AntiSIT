// 官网展示图 · 真机 / 模拟器截图入口（不参与正式构建，只由 tool/site_shots.sh 调用）
//
// 为什么不在 flutter test 里渲染：测试环境没有真实字体（Ahem 全是方块）也没有 GPU 光栅化，
// 出来的「截图」文字是糊的，只能骗自己。这个入口跑在真机/模拟器上，字体、着色、字体回退
// 全部是设备真实结果，再用 RepaintBoundary.toImage 按 3x 抓成 PNG。
//
// WebView 这类平台视图不在 Flutter 图层里，toImage 抓不到：那几张改成「打印 SITE_SCREENCAP
// 标记 → 宿主 adb screencap → 写 ack 文件」的握手，脚本见 tool/site_shots.sh。
//
// 用法（工具脚本会自动做）：
//   flutter build apk --debug -t tool/site_shots/harness.dart --dart-define=SITE_SHOT_SET=site
//   adb shell monkey -p top.anticraft.campus_service 1
//   产物：/sdcard/Android/data/top.anticraft.campus_service/files/site_shots/*.png
//
// 每张图抓完会打一行 SITE_SHOT <name>，全部完成打 SITE_SHOTS_DONE，脚本据此判断时机。
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:campus_core/campus_core.dart';
import 'package:campus_service/host_text.dart';
import 'package:campus_service/main.dart';
import 'package:campus_service/pages/plugin_manager_page.dart';
import 'package:campus_service/pages/update_center_page.dart';
import 'package:campus_service/plugins/bootstrap.dart';
import 'package:campus_service/update_check.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:plugin_activities/plugin_activities.dart';
import 'package:plugin_ai/plugin_ai.dart';
import 'package:plugin_appearance/plugin_appearance.dart';
import 'package:plugin_ecard/plugin_ecard.dart';
import 'package:plugin_electricity/plugin_electricity.dart';
import 'package:plugin_ext/market/market_page.dart';
import 'package:plugin_ext/plugin_ext.dart';
import 'package:plugin_grades/plugin_grades.dart';
import 'package:plugin_theme_bamboo/plugin_theme_bamboo.dart';
import 'package:plugin_theme_glass/plugin_theme_glass.dart';
import 'package:plugin_theme_ink/plugin_theme_ink.dart';
import 'package:plugin_timetable/plugin_timetable.dart';
import 'package:plugin_tools/plugin_tools.dart';

/// 官网手机壳的比例：390×844 逻辑像素 @3x，与页面设计稿一致。
const _logicalSize = Size(390, 844);
const _pixelRatio = 3.0;

/// site = 站内 8 页（dark / light 两套）；extra = 分镜要补的页面（多为 dark 单张）。
const _setName = String.fromEnvironment('SITE_SHOT_SET', defaultValue: 'site');

/// 只跑名字里含这个片段的补拍项（空 = 全跑），单张调参时省时间。
const _only = String.fromEnvironment('SITE_SHOT_ONLY', defaultValue: '');

/// 工坊流式截图用的模型 Key：由 `--dart-define=AI_KEY=…` 传入，仓库里不落盘。
const _aiKey = String.fromEnvironment('AI_KEY', defaultValue: '');
const _aiProvider = String.fromEnvironment(
  'AI_PROVIDER',
  defaultValue: 'deepseek',
);
const _aiModel = String.fromEnvironment(
  'AI_MODEL',
  defaultValue: 'deepseek-flash',
);

class _Shot {
  const _Shot(this.name, this.page, {this.demo = true, this.extraMs = 0});
  final String name;
  final Widget Function() page;
  final bool demo;
  final int extraMs;
}

/// 分镜补拍项：配色按 id 取，交互在页面稳定之后跑。
class _Extra {
  const _Extra(
    this.name,
    this.page, {
    this.palettes = const ['dark'],
    this.demo = false,
    this.extraMs = 1200,
    this.interact,
    this.afterInteractMs = 300,
    this.burstMs = const <int>[],
    this.screencap = false,
    this.hostPrep = false,
  });

  final String name;
  final Widget Function() page;
  final List<String> palettes;
  final bool demo;
  final int extraMs;

  /// 页面渲染稳定后要做的动作（点开弹窗、把滑块拖到中途不放…）。
  final Future<void> Function()? interact;

  /// 交互后等多少毫秒再抓帧（弹簧动画中途抓帧用）。
  final int afterInteractMs;

  /// 非空时：交互后按这些毫秒数连拍（挑一帧用），文件名带 `@<ms>`。
  final List<int> burstMs;

  /// 平台视图（WebView）：Flutter 图层抓不到，交给宿主 adb screencap。
  final bool screencap;

  /// 抓屏前先让宿主操作（在 WebView 里输入并发送），完成后宿主再截图。
  final bool hostPrep;
}

/// 页面清单（站内展示用，与旧 test/site_shots_test.dart 一一对应）。
final _shots = <_Shot>[
  _Shot('timetable', () => const TimetablePage()),
  _Shot('ecard', () => const EcardPage(), extraMs: 1200),
  _Shot('grades', () => const GradesPage()),
  _Shot('gpa-calculator', () => const GpaCalculatorPage(), extraMs: 800),
  _Shot('activities', () => const ActivitiesPage()),
  // 拓展页不种演示数据：官网展示不想出现「演示记事本」这种假卡片
  _Shot('extensions', () => const ExtensionsPage(), extraMs: 800, demo: false),
  _Shot('tools', () => const ToolsPage(), extraMs: 800),
];

/// 分镜补拍清单：缺哪张加哪张，脚本只取它要的。
final _extras = <_Extra>[
  // 1) 插件管理：默认全启用，依赖图可见
  _Extra('plugin-manager', () => const PluginManagerPage(), extraMs: 1500),
  // 2) 插件市场：联网加载签名目录
  _Extra('market', () => const MarketPage(), extraMs: 5000),
  // 3) 市场 · 安装确认（权限清单）
  _Extra(
    'market-install',
    () => const MarketPage(),
    extraMs: 5000,
    interact: _openInstallDialog,
  ),
  // 4) 外观：深浅滑块停在中途（拖住不放才有插值态）
  _Extra(
    'appearance',
    () => const AppearanceSettingsPage(),
    extraMs: 900,
    interact: _holdAppearanceMiddle,
    afterInteractMs: 170,
    burstMs: const [90, 150, 210, 280, 360],
  ),
  // 5) 工具页 × 三套主题
  _Extra(
    'tools-theme-glass-dark',
    () => const ToolsPage(),
    palettes: const ['glass'],
    demo: true,
    extraMs: 1200,
  ),
  _Extra(
    'tools-theme-ink-dark',
    () => const ToolsPage(),
    palettes: const ['ink'],
    demo: true,
    extraMs: 1200,
  ),
  _Extra(
    'tools-theme-bamboo-dark',
    () => const ToolsPage(),
    palettes: const ['bamboo'],
    demo: true,
    extraMs: 1200,
  ),
  // 6) AI 设置：提供商选择器展开
  _Extra(
    'ai-providers',
    () => const AiSettingsPage(),
    extraMs: 900,
    interact: _openProviderPicker,
  ),
  // 7) 电费：余额 + 折线图
  _Extra(
    'electricity',
    () => const ElectricityPage(),
    palettes: const ['dark', 'light'],
    demo: true,
    extraMs: 2200,
  ),
  // 8b) 工坊对话流式输出：宿主代为输入并发送，抓流式中途的一帧
  _Extra(
    'workshop-streaming',
    () => const ExtensionsPage(),
    extraMs: 2500,
    interact: _openWorkshop,
    screencap: true,
    hostPrep: true,
  ),
  // 8) 拓展工坊（内置拓展，WebView 平台视图）
  _Extra(
    'workshop',
    () => const ExtensionsPage(),
    extraMs: 2500,
    interact: _openWorkshop,
    screencap: true,
  ),
];

GlassPalette _paletteFor(String id) => switch (id) {
  'light' => GlassPalette.light,
  'glass' => const GlassTheme().palette(Brightness.dark),
  'ink' => const InkTheme().palette(Brightness.dark),
  'bamboo' => const BambooTheme().palette(Brightness.dark),
  _ => GlassPalette.dark,
};

/// 页面里找一个元素（按 widget 类型 / 文案），给合成点击用。
Element? _findElement(bool Function(Element) test) {
  Element? found;
  void visit(Element e) {
    if (found != null) return;
    if (test(e)) {
      found = e;
      return;
    }
    e.visitChildren(visit);
  }

  final root = WidgetsBinding.instance.rootElement;
  if (root != null) visit(root);
  return found;
}

Offset? _centerOf(Element? el) {
  final box = el?.renderObject;
  if (box is! RenderBox || !box.hasSize) return null;
  return box.localToGlobal(box.size.center(Offset.zero));
}

/// 合成一次点击：直接喂给 GestureBinding，与真手指走同一条命中测试。
Future<bool> _tapText(
  String text, {
  bool contains = false,
  int waitAfterMs = 450,
}) async {
  final el = _findElement((e) {
    final w = e.widget;
    if (w is! Text) return false;
    final data = w.data ?? '';
    return contains ? data.contains(text) : data == text;
  });
  final center = _centerOf(el);
  if (center == null) return false;
  final binding = GestureBinding.instance;
  const pointer = 7;
  binding.handlePointerEvent(
    PointerDownEvent(pointer: pointer, position: center),
  );
  await Future<void>.delayed(const Duration(milliseconds: 40));
  binding.handlePointerEvent(
    PointerUpEvent(pointer: pointer, position: center),
  );
  await Future<void>.delayed(const Duration(milliseconds: 450));
  return true;
}

/// 市场第一张卡片的「安装」：点开后会弹安装确认（权限清单）。
Future<void> _openInstallDialog() async {
  for (var i = 0; i < 6; i++) {
    if (await _tapText('安装')) return;
    await Future<void>.delayed(const Duration(milliseconds: 500));
  }
}

/// AI 设置：点提供商选择器，展开可选的多家提供商。
Future<void> _openProviderPicker() async {
  final el = _findElement((e) => e.widget is GlassPicker);
  final center = _centerOf(el);
  if (center == null) return;
  final binding = GestureBinding.instance;
  const pointer = 8;
  binding.handlePointerEvent(
    PointerDownEvent(pointer: pointer, position: center),
  );
  await Future<void>.delayed(const Duration(milliseconds: 40));
  binding.handlePointerEvent(
    PointerUpEvent(pointer: pointer, position: center),
  );
  await Future<void>.delayed(const Duration(milliseconds: 700));
}

/// 外观：滚到「深浅色」控件，先在深色落位，再点「浅色」——弹簧回弹途中滑块正好停在
/// 浅/深之间，界面配色同步插值（`界面实时跟着滑块切换` 默认开）。
/// 合成拖拽进不了 GestureDetector（试过 PointerAdded/Move，值一直是 2.0），所以改用动画中途帧。
Future<void> _holdAppearanceMiddle() async {
  final el = _findElement((e) {
    final w = e.widget;
    return w is GlassTabs && w.labels.contains('深色');
  });
  if (el == null) {
    debugPrint('SITE_DBG appearance tabs-not-found');
    return;
  }
  await Scrollable.ensureVisible(
    el,
    duration: const Duration(milliseconds: 400),
    alignment: 0.5,
  );
  await Future<void>.delayed(const Duration(milliseconds: 500));
  await _tapText('深色');
  await Future<void>.delayed(const Duration(milliseconds: 700));
  // 不等待：抓帧交给 afterInteractMs（170ms，弹簧走到一半）
  await _tapText('浅色', waitAfterMs: 0);
}

/// 工坊：从拓展页点进内置「拓展工坊」（WebView）。
Future<void> _openWorkshop() async {
  final ok = await _tapText('拓展工坊', contains: true);
  debugPrint('SITE_WORKSHOP_TAP $ok');
  // Cordis 页面要读本地 bundle、起 WebView 内核，给足时间
  await Future<void>.delayed(const Duration(seconds: 12));
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  // 平台视图那几张要靠宿主机 screencap：把系统栏藏掉，截出来就只有 App。
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  runApp(const _HarnessApp());
}

class _HarnessApp extends StatefulWidget {
  const _HarnessApp();

  @override
  State<_HarnessApp> createState() => _HarnessAppState();
}

class _HarnessAppState extends State<_HarnessApp> {
  final _boundary = GlobalKey();
  GlassPalette _palette = GlassPalette.dark;
  Widget Function()? _page;
  String _name = '';
  bool _booted = false;
  Directory? _outDir;

  @override
  void initState() {
    super.initState();
    unawaited(_boot());
  }

  Future<void> _boot() async {
    // 宿主文案最先读（boot_page 的第一步）：漏了它「检查更新」页整屏都是 update.* key
    await loadHostText();
    await AppState.I.load();
    AppState.I.demo = true;
    PluginRegistry.I = buildAppRegistry();
    // 真机启动时这一步由 boot 流程做：读回启停状态 + 预加载全部插件文案表。
    await PluginRegistry.I.load();
    AppState.I.demo = true;
    if (_aiKey.isNotEmpty) {
      final c = AiVision.I.config.copy()
        ..enabled = true
        ..providerId = _aiProvider
        ..model = _aiModel;
      c.setApiKey(_aiKey);
      await AiVision.I.save(c);
      debugPrint(
        'SITE_AI_CONFIG ${c.providerId} / ${c.model} ready=${c.ready}',
      );
    }
    final base =
        await getExternalStorageDirectory() ??
        await getApplicationDocumentsDirectory();
    _outDir = Directory('${base.path}/site_shots')..createSync(recursive: true);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    if (!mounted) return;
    setState(() => _booted = true);
    unawaited(_run());
  }

  /// 更新页要注入一份假的 Release 列表：稳定版更高、内测版更高，展示「双渠道」观感。
  void _seedUpdatePage() {
    // 截图入口不是测试，但这两个钩子就是给「不联网展示真实观感」用的
    // ignore: invalid_use_of_visible_for_testing_member
    UpdateChecker.I.reset();
    UpdateChecker.I.current = '1.47.4';
    // ignore: invalid_use_of_visible_for_testing_member
    UpdateChecker.I.debugFetch = () async => [
      {
        'tag_name': 'v1.48.0',
        'html_url':
            'https://github.com/fromtheendtothebeginning/AntiSIT/releases/tag/v1.48.0',
        'body': '### 本次更新\n- 检查更新改成二级页面',
        'assets': const [],
      },
      {
        'tag_name': 'v1.49.0-dev.1',
        'html_url':
            'https://github.com/fromtheendtothebeginning/AntiSIT/releases/tag/v1.49.0-dev.1',
        'body': '### 本次更新\n- 内测版新功能',
        'assets': const [],
      },
    ];
  }

  Future<void> _run() async {
    if (_setName == 'extra') {
      await _runExtras();
    } else {
      await _runSite();
    }
    debugPrint('SITE_SHOTS_DONE');
  }

  Future<void> _runSite() async {
    final plan = <({_Shot shot, GlassPalette palette})>[];
    for (final palette in [GlassPalette.dark, GlassPalette.light]) {
      for (final shot in _shots) {
        plan.add((shot: shot, palette: palette));
      }
      plan.add((
        shot: _Shot(
          'update',
          () => const UpdateCenterPage(autoPrompt: false),
          demo: false,
          extraMs: 800,
        ),
        palette: palette,
      ));
    }

    for (final step in plan) {
      if (!mounted) return;
      AppState.I.demo = step.shot.demo;
      SemColors.p = step.palette;
      if (step.shot.name == 'update') _seedUpdatePage();
      setState(() {
        _palette = step.palette;
        _page = step.shot.page;
        _name = '${step.shot.name}-${step.palette.isDark ? 'dark' : 'light'}';
      });
      await _settle(step.shot.extraMs);
      await _capture(
        '${step.shot.name}-${step.palette.isDark ? 'dark' : 'light'}',
        '${step.shot.name}-${step.palette.isDark ? 'dark' : 'light'}',
      );
    }
  }

  Future<void> _runExtras() async {
    for (final shot in _extras) {
      if (_only.isNotEmpty && !shot.name.contains(_only)) continue;
      for (final id in shot.palettes) {
        if (!mounted) return;
        final palette = _paletteFor(id);
        // 单配色：名字本身已带后缀（tools-theme-ink-dark）；双配色才拼 -dark/-light
        final name = shot.palettes.length == 1
            ? (id == 'dark' ? '${shot.name}-dark' : shot.name)
            : '${shot.name}-$id';
        AppState.I.demo = shot.demo;
        // 深/浅两套要连 App 的 themeMode 一起切：只改 SemColors 时，
        // 页面里按主题取色的文字会保持上一套配色（浅底白字，看不清）。
        await AppState.I.setThemeMode(
          palette.isDark ? ThemeMode.dark : ThemeMode.light,
        );
        SemColors.p = palette;
        setState(() {
          _palette = palette;
          _page = shot.page;
          _name = name;
        });
        await _settle(shot.extraMs);
        if (shot.interact != null) {
          await shot.interact!();
          if (shot.burstMs.isNotEmpty) {
            var prev = 0;
            for (final ms in shot.burstMs) {
              await _waitFrames(ms - prev);
              prev = ms;
              await _capture('$name@$ms', '$name@$ms');
            }
            continue;
          }
          await _waitFrames(shot.afterInteractMs);
        } else {
          await _waitFrames(300);
        }
        if (shot.screencap) {
          if (shot.hostPrep) {
            await _awaitHost('SITE_STREAM_PREP $name', '$name-prep');
          }
          await _requestScreencap(name);
        } else {
          await _capture(name, name);
        }
      }
    }
  }

  /// 等布局稳定：先跑几帧，再按页面自定义的延时等异步数据（网络 / 图表 / 列表）。
  Future<void> _settle(int extraMs) async {
    for (var i = 0; i < 12; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    if (extraMs > 0) {
      await Future<void>.delayed(Duration(milliseconds: extraMs));
    }
    await Future<void>.delayed(const Duration(milliseconds: 400));
  }

  /// 只等指定毫秒并发几帧（不额外加压，弹簧/过渡动画中途抓帧要准）。
  Future<void> _waitFrames(int ms) async {
    var left = ms;
    while (left > 0) {
      await Future<void>.delayed(const Duration(milliseconds: 16));
      left -= 16;
    }
  }

  Future<void> _capture(String name, String label) async {
    final boundary =
        _boundary.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null || _outDir == null) {
      debugPrint('SITE_SHOT_FAILED $label');
      return;
    }
    final image = await boundary.toImage(pixelRatio: _pixelRatio);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (data == null) {
      debugPrint('SITE_SHOT_FAILED $label');
      return;
    }
    final file = File('${_outDir!.path}/$name.png');
    await file.writeAsBytes(data.buffer.asUint8List(), flush: true);
    debugPrint('SITE_SHOT $label ${file.path}');
  }

  /// 与宿主的握手：打印标记，等宿主写完 ack 文件再往下走。
  Future<void> _awaitHost(String marker, String ackName) async {
    final ack = File('${_outDir!.path}/ack-$ackName');
    if (ack.existsSync()) ack.deleteSync();
    debugPrint(marker);
    final deadline = DateTime.now().add(const Duration(seconds: 60));
    while (DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      if (ack.existsSync()) return;
    }
    debugPrint('SITE_TIMEOUT $ackName');
  }

  /// 平台视图截图握手：打印标记等宿主抓屏，宿主写完 ack 文件再继续。
  Future<void> _requestScreencap(String label) async {
    await _awaitHost('SITE_SCREENCAP $label', label);
    debugPrint('SITE_SHOT $label screencap');
  }

  @override
  Widget build(BuildContext context) {
    final page = _page;
    // 每张图换一个 key：整棵 MaterialApp（含 Navigator）重建，上一张的弹窗不会串到下一张
    final appKey = ValueKey<String>('app-$_name');
    return ColoredBox(
      color: Colors.black,
      child: Center(
        child: SizedBox(
          width: _logicalSize.width,
          height: _logicalSize.height,
          child: MediaQuery(
            data: const MediaQueryData(
              size: _logicalSize,
              padding: EdgeInsets.zero,
              viewPadding: EdgeInsets.zero,
              viewInsets: EdgeInsets.zero,
              devicePixelRatio: _pixelRatio,
              textScaler: TextScaler.noScaling,
            ),
            child: RepaintBoundary(
              key: _boundary,
              child: _booted && page != null
                  ? MaterialApp(
                      key: appKey,
                      debugShowCheckedModeBanner: false,
                      theme: buildAppTheme(_palette),
                      themeMode: _palette.isDark
                          ? ThemeMode.dark
                          : ThemeMode.light,
                      locale: appLocale,
                      supportedLocales: appSupportedLocales,
                      localizationsDelegates: appLocalizationsDelegates,
                      builder: (c, child) =>
                          GlassBackground(wells: const [], child: child!),
                      home: Builder(builder: (c) => page()),
                    )
                  : const ColoredBox(color: Color(0xFF0B1322)),
            ),
          ),
        ),
      ),
    );
  }
}
