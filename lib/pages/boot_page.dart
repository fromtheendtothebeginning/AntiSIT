import 'dart:async';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';

import '../background_tasks.dart';
import '../host_text.dart';
import '../update_download.dart';
import 'boot_splash.dart';
import 'home_page.dart';

/// 启动动画的分层装配一轮的时长：至少让它完整播完再进主页（否则最后一层刚弹出就切走）。
/// 动画从偏好读完即挂载，与凭据/插件/课表初始化并行，不再等全部初始化完才起播。
const Duration bootMinShow = bootAssembleDuration;

/// 关闭启动动画后，初始化完成即可展示主页。
const Duration bootMinShowWhenOff = Duration.zero;

/// 仅在开启动画时等待装配完成。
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

class _BootPageState extends State<BootPage> {
  /// 动画上那行「正在做什么」：每一步开始前更新，让等待有反馈。
  ///
  /// 初始留空：文案表要等 [loadHostText] 读完才有，这里先写字面量的话，
  /// 首帧会闪出一句写死的中文（还绕过了文案表）。
  String _stage = '';

  bool _ready = false;

  /// 只有读完偏好并确认开启后才挂 [BootSplash]；安全存储、插件与课表初始化不等它。
  ///
  /// 不能直接拿 [AppState.bootAnimation] 决定：偏好是异步读的，首帧里的默认值
  /// 不代表用户选择，过去关闭后仍会先闪出动画正是这个原因。
  bool _bootAnimationOn = false;

  final Stopwatch _animationTime = Stopwatch();

  @override
  void initState() {
    super.initState();
    _boot();
  }

  void _setStage(String text) {
    if (!mounted || _stage == text) return;
    setState(() => _stage = text);
  }

  /// 加载本机设置和插件资源，等课表就绪后初始化插件。
  ///
  /// 每一步都可能因为本机数据损坏 / 单个插件 init 抛错而失败。启动页是唯一入口，
  /// **任何一步失败都不能把用户永久锁在转圈页**：记下第一个失败、继续往下走，
  /// 保证「打开 App 至少能进主页」。
  Future<void> _boot() async {
    StartupTrace.mark('boot._boot.begin');
    Object? bootError;
    StackTrace? bootStack;
    Future<bool> guard(String name, Future<void> work) async {
      try {
        await work;
        return true;
      } catch (e, s) {
        bootError ??= e;
        bootStack ??= s;
        debugPrint('[启动] $name 失败，继续启动：$e\n$s');
        return false;
      }
    }

    Future<bool> step(String name, Future<void> Function() run) {
      _setStage(name);
      return guard(name, run());
    }

    // 文案与偏好并行：偏好先回来就能决定是否挂动画，不用等宿主编译文案；
    // 文案读完前 _stage 保持空串，不把 key 露在启动页上。
    final textDone = guard('启动文案', loadHostText());
    final prefsDone = guard('读取设置偏好', AppState.I.loadStartupPreferences());
    final prefsOk = await prefsDone;
    StartupTrace.mark('boot.prefsSettled', detail: 'ok=$prefsOk');
    if (mounted) {
      // 偏好一回来就挂动画：安全存储解密期间动画已经在播，不再先对着纯色底干等。
      final animationAllowed = prefsOk && AppState.I.bootAnimation;
      setState(() {
        _bootAnimationOn = animationAllowed;
        if (animationAllowed) _animationTime.start();
      });
    }
    StartupTrace.mark('boot.animationArmed', detail: 'on=$_bootAnimationOn');
    // 资源读取不依赖登录态。各自立即挂上错误处理，避免并发任务提前失败时漏报。
    final credentials = prefsOk
        ? guard('读取登录凭据', AppState.I.loadStartupCredentials())
        : Future.value(false);
    final plugins = guard('加载插件', PluginRegistry.I.load());
    await textDone;
    _setStage(ht('boot.readSettings'));
    final settingsOk = await credentials;
    StartupTrace.mark('boot.settingsSettled', detail: 'ok=$settingsOk');
    _setStage(ht('boot.loadPlugins'));
    await plugins;
    StartupTrace.mark('boot.pluginsLoaded');
    // 课表要在插件初始化前读出来：流体云 / 上课提醒 / 桌面卡片都靠它在启动时排期
    await step(ht('boot.readTimetable'), () => TimetableStore.instance.load());
    StartupTrace.mark('boot.timetableLoaded');
    // 插件初始化按需等在各页入口，启动页只负责把它们并发发起：全局副作用照常跑，
    // 但任何一个慢插件都不再挡住主界面。单个插件异常已在注册表内部隔离。
    unawaited(
      PluginRegistry.I.initAll().catchError((Object e, StackTrace s) {
        debugPrint('[启动] 插件初始化调度失败：$e\n$s');
      }),
    );
    StartupTrace.mark('boot.featuresStarted');
    // 动画从真正挂载起至少播完一轮；初始化比动画慢就等初始化，动画比初始化慢才补足剩余时长。
    // 两者是「取较长者」，不再把一轮固定等待加在设置读取/初始化之后。
    final minShow = bootMinShowFor(_bootAnimationOn);
    _animationTime.stop();
    final elapsed = _animationTime.elapsed;
    StartupTrace.mark(
      'boot.gate',
      detail:
          'elapsed=${elapsed.inMilliseconds}ms min=${minShow.inMilliseconds}ms '
          'wait=${elapsed < minShow ? (minShow - elapsed).inMilliseconds : 0}ms',
    );
    if (elapsed < minShow) {
      final sw = StartupTrace.enabled ? (Stopwatch()..start()) : null;
      await Future<void>.delayed(minShow - elapsed);
      if (sw != null) {
        StartupTrace.record('boot.animationWait', sw.elapsedMicroseconds);
      }
    }
    if (!mounted) return;
    if (bootError != null) {
      // 报给崩溃日志（release 下不进 UI），但不拦启动
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: bootError!,
          stack: bootStack,
          library: 'antisit boot',
          context: ErrorDescription('启动初始化'),
        ),
      );
    }
    // 原地换成主页，保留根路由的正常返回行为，省去一次整屏滑入。
    StartupTrace.mark('boot.ready');
    setState(() => _ready = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(startBackgroundTasks());
      if (settingsOk) unawaited(AppState.I.loadDeferred());
      unawaited(UpdateDownloader.I.sweepCache());
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_ready) return const HomePage();
    // 关掉动效不等于关掉加载界面：首帧起就有静态品牌面，文案读完后再补上阶段。
    if (!_bootAnimationOn) {
      return StartupLoadingView(stage: _stage);
    }
    return Scaffold(
      body: BootSplash(stage: _stage, minShow: bootMinShow),
    );
  }
}
