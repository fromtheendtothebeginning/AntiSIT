import 'dart:async';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';

import '../host_text.dart';
import '../update_download.dart';
import 'boot_splash.dart';
import 'home_page.dart';

/// 启动动画的分层装配一轮的时长：至少让它完整播完再进主页（否则最后一层刚弹出就切走）。
/// 动画从偏好读完即挂载，与凭据/插件/课表初始化并行，不再等全部初始化完才起播。
const Duration bootMinShow = bootAssembleDuration;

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

class _BootPageState extends State<BootPage> {
  /// 动画上那行「正在做什么」：每一步开始前更新，让等待有反馈。
  ///
  /// 初始留空：文案表要等 [loadHostText] 读完才有，这里先写字面量的话，
  /// 首帧会闪出一句写死的中文（还绕过了文案表）。
  String _stage = '';

  /// 进主页的最早时刻：动画至少播这么久，避免一闪而过。
  final DateTime _startedAt = DateTime.now();
  static const Duration _minShow = bootMinShow;

  /// 只有读完偏好并确认开启后才挂 [BootSplash]；安全存储、插件与课表初始化不等它。
  ///
  /// 不能直接拿 [AppState.bootAnimation] 决定：偏好是异步读的，首帧里的默认值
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

  /// 依次加载设置、插件清单、课表与插件初始化，然后跳主页。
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
        _animationStartedAt = animationAllowed ? DateTime.now() : null;
      });
    }
    StartupTrace.mark('boot.animationArmed', detail: 'on=$_bootAnimationOn');
    await textDone;
    _setStage(ht('boot.initial'));

    // 设置分两步读：偏好读完只是决定外观；凭据补齐后设置才算就绪。
    bool credsOk = false;
    if (prefsOk) {
      _setStage(ht('boot.readSettings'));
      credsOk = await guard(
        ht('boot.readSettings'),
        AppState.I.loadStartupCredentials(),
      );
    }
    final settingsOk = prefsOk && credsOk;
    StartupTrace.mark('boot.settingsSettled', detail: 'ok=$settingsOk');
    if (settingsOk) {
      // 记住的密码与工具卡速览不挡首屏；各自使用前仍会显式等待，后台预热只是提速。
      unawaited(AppState.I.loadDeferred());
      unawaited(AppState.I.ensureToolCacheLoaded());
    }
    // 插件清单：读启停状态与当前主题，此后底栏、工具宫格、设置项都按启用集合组装
    await step(ht('boot.loadPlugins'), () => PluginRegistry.I.load());
    StartupTrace.mark('boot.pluginsLoaded');
    // 课表要在插件初始化前读出来：流体云 / 上课提醒 / 桌面卡片都靠它在启动时排期
    await step(ht('boot.readTimetable'), () => TimetableStore.instance.load());
    StartupTrace.mark('boot.timetableLoaded');
    await step(ht('boot.initFeatures'), () => PluginRegistry.I.initAll());
    StartupTrace.mark('boot.featuresInitialized');
    // 上一次更新下载的安装包装完就没用了，启动时顺手清扫；不阻塞首屏
    unawaited(UpdateDownloader.I.sweepCache());
    // 动画从真正挂载起至少播完一轮；初始化比动画慢就等初始化，动画比初始化慢才补足剩余时长。
    // 两者是「取较长者」，不再把一轮固定等待加在设置读取/初始化之后。
    // 用户关掉了启动动画就只留一帧过渡，别让人对着空白等。
    final animationOn = _bootAnimationOn;
    final minShow = bootMinShowFor(animationOn);
    final startedAt = animationOn
        ? (_animationStartedAt ?? _startedAt)
        : _startedAt;
    final elapsed = DateTime.now().difference(startedAt);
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
    StartupTrace.mark('boot.routePush.begin');
    Navigator.of(
      context,
    ).pushReplacement(MaterialPageRoute(builder: (_) => const HomePage()));
    StartupTrace.mark('boot.routePush.called');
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
