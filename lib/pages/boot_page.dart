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

/// 启动页只等待本地偏好、首屏资源和课表。账号功能自行等待凭据恢复。
///
/// 有 token 直接用（401 时请求层自动续期 / 重登），未登录由各页面的门控引导。
class BootPage extends StatefulWidget {
  const BootPage({super.key, this.onReady, this.onFirstScreen});

  final VoidCallback? onReady;
  final VoidCallback? onFirstScreen;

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
      if (animationAllowed) widget.onFirstScreen?.call();
    }
    StartupTrace.mark('boot.animationArmed', detail: 'on=$_bootAnimationOn');
    // 先标记会话待恢复，避免主页误判成游客。开动画时利用播放时间解密，
    // 关动画时把平台通道留给首屏，直到主页绘制完成再开始解密。
    final firstFrame = Completer<void>();
    final credentials = prefsOk
        ? guard(
            '读取登录凭据',
            AppState.I.loadStartupCredentials(
              startAfter: _bootAnimationOn ? null : firstFrame.future,
            ),
          )
        : Future.value(false);
    final registry = PluginRegistry.I;
    final plugins = guard('加载插件', registry.loadForStartup());
    final timetable = guard(
      '读取课表',
      TimetableStore.instance.load(deferScheduling: true),
    );
    await textDone;
    _setStage(ht('boot.loadPlugins'));
    await plugins;
    StartupTrace.mark('boot.pluginsLoaded');
    _setStage(ht('boot.readTimetable'));
    await timetable;
    StartupTrace.mark('boot.timetableLoaded');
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
    if (!mounted) {
      firstFrame.complete();
      return;
    }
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
    widget.onReady?.call();
    setState(() => _ready = true);
    if (!_bootAnimationOn) widget.onFirstScreen?.call();
    await WidgetsBinding.instance.endOfFrame;
    firstFrame.complete();
    if (!mounted) return;
    unawaited(ToolPageCache.migrateAfterFirstFrame());
    // 其余插件（包括上课提醒、流体云）在课表就绪后各自完成一次初始化。
    unawaited(guard('插件初始化', registry.initAll()));
    StartupTrace.mark('boot.featuresStarted');
    if (TimetableStore.instance.loaded) TimetableStore.syncHomeWidget();
    unawaited(UpdateDownloader.I.sweepCache());
    final settingsOk = await credentials;
    // 避免到期的后台任务与前台同时访问安全存储。
    unawaited(startBackgroundTasks());
    StartupTrace.mark('boot.settingsSettled', detail: 'ok=$settingsOk');
    if (StartupTrace.enabled) {
      debugPrint(
        '[启动计时] boot.settingsSettled ${StartupTrace.nowMs.toStringAsFixed(1)}ms ok=$settingsOk',
      );
    }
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
