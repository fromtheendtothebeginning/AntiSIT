import 'dart:async';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';

import '../host_text.dart';
import '../update_download.dart';
import 'boot_splash.dart';
import 'home_page.dart';

/// 启动动画的分层装配约 1.3s：至少让它播完再进主页（否则最后一层绿环刚弹出就切走）。
const Duration bootMinShow = Duration(milliseconds: 1100);

/// 关掉启动动画时不久等：初始化本来就跑完大半，等下去只是对着纯色底发呆。
const Duration bootMinShowWhenOff = Duration(milliseconds: 120);

/// 启动页至少停留多久：开动画就等装配播完，关了只留一帧过渡。
@visibleForTesting
Duration bootMinShowFor(bool animationOn) =>
    animationOn ? bootMinShow : bootMinShowWhenOff;

/// 启动页：播启动动画，同时异步加载本地设置、插件清单、课表与插件初始化，然后进主页。
///
/// 有 token 直接用（401 时请求层自动续期 / 重登），未登录由各页面的门控引导。
class BootPage extends StatefulWidget {
  const BootPage({super.key});

  @override
  State<BootPage> createState() => _BootPageState();
}

/// 失败汇总的固定顺序（也是启动准备各步骤的声明顺序）。
const List<String> _bootStepOrder = [
  'hostText',
  'settings',
  'registry',
  'folder',
  'timetable',
  'init',
];

class _BootFailure {
  const _BootFailure(this.error, this.stack);

  final Object error;
  final StackTrace stack;
}

class _BootPageState extends State<BootPage> {
  /// 动画上那行「正在做什么」：每一步开始前更新，让等待有反馈。
  ///
  /// 初始留空：文案表要等 [loadHostText] 读完才有，这里先写字面量的话，
  /// 首帧会闪出一句写死的中文（还绕过了文案表）。
  String _stage = '';

  /// 进主页的最早时刻：动画至少播这么久，避免一闪而过。
  final DateTime _startedAt = DateTime.now();
  static const Duration _minShow = bootMinShow;

  /// 只有读完设置并确认开启后才挂 [BootSplash]。
  ///
  /// 不能直接拿 [AppState.bootAnimation] 决定：设置是异步读的，首帧里的默认值
  /// 不代表用户选择，过去关闭后仍会先闪出动画正是这个原因。
  bool _bootAnimationOn = false;

  /// 动画真正开播的时刻；关闭后仍按 [_startedAt] 计算短暂过渡。
  DateTime? _animationStartedAt;

  @override
  void initState() {
    super.initState();
    _boot();
  }

  void _setStage(String text) {
    if (!mounted || _stage == text) return;
    setState(() => _stage = text);
  }

  /// 启动准备：先同时发起互不依赖的读取，再按真正的前置关系等待。
  ///
  /// 文案 / 设置 / 插件注册表 / 插件目录互不依赖，一开始就同时发起。
  /// 课表读完后会按「插件是否启用」重排提醒 / 桌面卡片，所以必须等注册表的
  /// 启停状态读稳了再开始；课表与注册表都就绪后才初始化插件。
  /// 插件目录可以和前面的读取、后面的初始化重叠。总耗时因此取决于最慢的
  /// 依赖链，而不是各步耗时相加。
  ///
  /// 每一步都可能因为本机数据损坏 / 单个插件 init 抛错而失败。启动页是唯一入口，
  /// **任何一步失败都不能把用户永久锁在转圈页**：记下失败、继续往下走，
  /// 保证「打开 App 至少能进主页」。汇总时按固定步骤顺序取第一个失败，
  /// 不随并发完成顺序改变。
  Future<void> _boot() async {
    StartupTrace.mark('boot.enter');
    final failures = <String, _BootFailure>{};
    Future<bool> guard(
      String id,
      String label,
      Future<void> Function() run,
    ) async {
      if (label.isNotEmpty) _setStage(label);
      try {
        await StartupTrace.spanAsync('boot.$id', run);
        return true;
      } catch (e, s) {
        failures.putIfAbsent(id, () => _BootFailure(e, s));
        debugPrint('[启动] ${label.isEmpty ? id : label} 失败，继续启动：$e\n$s');
        return false;
      }
    }

    // 同时发起：文案、设置、注册表、插件目录互不依赖。
    // 文案读完前阶段文案为空串，所以这几个的 label 先不写，等到 await 时再切换。
    // 课表不在这里发起：它的 load 末尾会按注册表的启用状态重排提醒与桌面卡片，
    // 必须等注册表读完停用记录，否则会按「还没读到停用记录」的错误状态去排期。
    final hostText = guard('hostText', '', loadHostText);
    final settings = guard('settings', '', () => AppState.I.load());
    final registry = guard('registry', '', () => PluginRegistry.I.load());
    final folder = guard('folder', '', () => PluginFolderCatalog.I.load());

    // 文案先行：宿主的启动早于任何插件，所以这张表由这里自己读（不靠插件的 init）。
    await hostText;
    _setStage(ht('boot.initial'));
    _setStage(ht('boot.readSettings'));
    final settingsOk = await settings;
    // 设置读完才决定要不要动画；读失败也按关闭处理，不能把默认值当用户选择。
    final animationAllowed = settingsOk && AppState.I.bootAnimation;
    if (mounted) {
      setState(() {
        _bootAnimationOn = animationAllowed;
        _animationStartedAt = animationAllowed ? DateTime.now() : null;
      });
    }
    // 插件清单：读启停状态与当前主题，此后底栏、工具宫格、设置项都按启用集合组装
    _setStage(ht('boot.loadPlugins'));
    await registry;
    // 课表要在插件初始化前读出来：流体云 / 上课提醒 / 桌面卡片都靠它在启动时排期
    _setStage(ht('boot.readTimetable'));
    await guard('timetable', '', () => TimetableStore.instance.load());
    // 初始化只依赖「注册表已读 + 课表已读」；目录与它重叠，最晚进主页前等到。
    final init = guard(
      'init',
      ht('boot.initFeatures'),
      () => PluginRegistry.I.initAll(),
    );
    await folder;
    await init;
    // 上一次更新下载的安装包装完就没用了，启动时顺手清扫；不阻塞首屏
    unawaited(UpdateDownloader.I.sweepCache());
    // 动画至少播完一轮再进主页（剩下的初始化本来就已经异步跑完了）；
    // 用户关掉了启动动画就只留一帧过渡，别让人对着空白等。
    final animationOn = _bootAnimationOn;
    final minShow = bootMinShowFor(animationOn);
    final startedAt = animationOn
        ? (_animationStartedAt ?? _startedAt)
        : _startedAt;
    final elapsed = DateTime.now().difference(startedAt);
    if (elapsed < minShow) {
      await Future<void>.delayed(minShow - elapsed);
    }
    if (!mounted) return;
    for (final id in _bootStepOrder) {
      final failure = failures[id];
      if (failure != null) {
        // 报给崩溃日志（release 下不进 UI），但不拦启动
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: failure.error,
            stack: failure.stack,
            library: 'antisit boot',
            context: ErrorDescription('启动初始化'),
          ),
        );
        break;
      }
    }
    StartupTrace.mark('boot.toHome');
    Navigator.of(
      context,
    ).pushReplacement(MaterialPageRoute(builder: (_) => const HomePage()));
    // 下一帧就是主页首帧：在这里打点并输出一次完整汇总（仅 STARTUP_TRACE 开启时）。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      StartupTrace.mark('home.firstFrame');
      StartupTrace.report('主页首帧');
    });
  }

  @override
  Widget build(BuildContext context) {
    // 关掉启动动画：只留一层纯色底（同一块背景色，不闪白），马上进主页。
    if (!_bootAnimationOn) {
      return ColoredBox(
        color: SemColors.bg,
        child: Center(
          child: Text(
            _stage,
            style: TextStyle(fontSize: 12, color: SemColors.textMuted),
          ),
        ),
      );
    }
    return Scaffold(
      body: BootSplash(stage: _stage, minShow: _minShow),
    );
  }
}
