// 官网展示图 · 真机 / 模拟器截图入口（不参与正式构建，只由 tool/site_shots.sh 调用）
//
// 为什么不在 flutter test 里渲染：测试环境没有真实字体（Ahem 全是方块）也没有 GPU 光栅化，
// 出来的「截图」文字是糊的，只能骗自己。这个入口跑在真机/模拟器上，字体、着色、字体回退
// 全部是设备真实结果，再用 RepaintBoundary.toImage 按 3x 抓成 PNG。
//
// 用法（工具脚本会自动做）：
//   flutter build apk --debug -t tool/site_shots/harness.dart
//   adb install -r build/app/outputs/flutter-apk/app-debug.apk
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
import 'package:campus_service/pages/update_center_page.dart';
import 'package:campus_service/plugins/bootstrap.dart';
import 'package:campus_service/update_check.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:plugin_activities/plugin_activities.dart';
import 'package:plugin_ecard/plugin_ecard.dart';
import 'package:plugin_ext/plugin_ext.dart';
import 'package:plugin_grades/plugin_grades.dart';
import 'package:plugin_timetable/plugin_timetable.dart';
import 'package:plugin_tools/plugin_tools.dart';

/// 官网手机壳的比例：390×844 逻辑像素 @3x，与页面设计稿一致。
const _logicalSize = Size(390, 844);
const _pixelRatio = 3.0;

class _Shot {
  const _Shot(this.name, this.page, {this.demo = true, this.extraMs = 0});
  final String name;
  final Widget Function() page;
  final bool demo;
  final int extraMs;
}

/// 页面清单（与旧 test/site_shots_test.dart 一一对应，多了也没事，导出脚本只取它要的）。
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

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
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
  _Shot? _shot;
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
    // 漏掉它界面上的文案全是 key（today.title / week.dayName 这种）。
    await PluginRegistry.I.load();
    AppState.I.demo = true;
    // 与 main() 一致：登录页/主壳等回调不影响单页截图，但主题插件要靠注册表取色板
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
        _shot = step.shot;
      });
      // 演示数据是异步种的：给足帧和真实时间，等它把卡片铺满再抓
      await _settle(step.shot.extraMs);
      await _capture(step.shot.name, step.palette);
    }
    debugPrint('SITE_SHOTS_DONE');
  }

  /// 等布局稳定：先跑几帧，再按页面自定义的延时等异步演示数据。
  Future<void> _settle(int extraMs) async {
    for (var i = 0; i < 12; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    if (extraMs > 0) {
      await Future<void>.delayed(Duration(milliseconds: extraMs));
    }
    await Future<void>.delayed(const Duration(milliseconds: 400));
  }

  Future<void> _capture(String name, GlassPalette palette) async {
    final boundary =
        _boundary.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null || _outDir == null) {
      debugPrint('SITE_SHOT_FAILED $name');
      return;
    }
    final image = await boundary.toImage(pixelRatio: _pixelRatio);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (data == null) {
      debugPrint('SITE_SHOT_FAILED $name');
      return;
    }
    final suffix = palette.isDark ? 'dark' : 'light';
    final file = File('${_outDir!.path}/$name-$suffix.png');
    await file.writeAsBytes(data.buffer.asUint8List(), flush: true);
    debugPrint('SITE_SHOT $name-$suffix ${file.path}');
  }

  @override
  Widget build(BuildContext context) {
    final shot = _shot;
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
              child: _booted && shot != null
                  ? MaterialApp(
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
                      home: shot.page(),
                    )
                  : const ColoredBox(color: Color(0xFF0B1322)),
            ),
          ),
        ),
      ),
    );
  }
}
