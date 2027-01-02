import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:shared_preferences/shared_preferences.dart';

import 'usage_tip.dart';
import 'core_text.dart';
import 'course_select_cache.dart';
import 'direct/school.dart';
import 'ecard_bills_cache.dart';
import 'plugin_i18n.dart';
import 'secure_store.dart';
import 'startup_trace.dart';
import 'tool_cache.dart';
import 'tool_page_cache.dart';

// 工具页快照（ScoreSnapshot / ElectricitySnapshot / ToolCache）随本文件一并暴露。
export 'tool_cache.dart';

/// 数据来源模式：
/// - server：服务器账号登录远程服务器，由服务器代连校园内网（原模式）
/// - direct：用校园凭据直接访问学校系统，不走服务器，需设备在校园网 / 校内 VPN 内
enum AppMode { server, direct }

/// 预测式返回（系统返回手势）的视觉样式。
enum PredictiveBackStyle {
  /// 默认：手势跟手就用默认返回动画的那一套观感（整页位移 + 旧页压暗）。
  slide,

  /// 旧样式：当前页整页淡化并轻微缩小、带圆角滑出，露出下层页（透明背景）。
  fade,
}

/// 全局登录态与设置（内存态 + SharedPreferences 持久化）。
/// 服务器模式登录 = 服务器账号换 30 天 JWT；直连模式登录 = 本机保存的校园凭据。
class AppState extends ChangeNotifier {
  AppState._();
  static final AppState I = AppState._();

  static const localUrl = 'http://127.0.0.1:8000';

  bool loaded = false;
  bool demo = false;
  AppMode mode = AppMode.server;

  /// 会话代次：每次登录、退出、换账号、换服务器或切换模式都递增。
  /// 异步的刷新 / 自动重登在写回前比对它，过期结果一律丢弃，
  /// 避免注销后把 token「复活」或把旧账号的 token 写给新账号 / 新服务器。
  int sessionEpoch = 0;

  String serverUrl = ''; // 空 = 尚未配置，引导去「连接设置」填写

  String? token; // JWT，持久化（30 天有效，服务重启不失效）
  String? username;
  String? password; // 仅勾选「记住密码」时持久化
  bool remember = true;

  /// 「我的」页顶部自定义的显示名称与头像路径（本机偏好，退出登录也不清）。
  ///
  /// 都为空 = 仍显示原来的「服务器模式 / 直连模式 · 学校」与默认头像。
  String? displayName;
  String? avatarPath;

  /// 外观模式：跟随系统 / 浅色 / 深色。
  ThemeMode themeMode = ThemeMode.system;

  /// 课表：是否把「已上完」的课淡化。
  bool dimCompleted = true;

  /// 课程通知方式：`none` 不通知 / `popup` 弹窗通知 / `cloud` 流体云通知。
  String courseNotifyMode = 'popup';

  /// 界面是否实时跟着滑块切换：开 = 拖动时连续滑动并在拖过一半时切换，关 = 松手落位后切换。
  bool followSlider = true;

  /// 预测式返回动画开关：关 = 手势期间画面不动，松手按普通返回。
  bool predictiveBack = true;

  /// 预测式返回的视觉样式（见 [PredictiveBackStyle]）。
  PredictiveBackStyle predictiveBackStyle = PredictiveBackStyle.slide;

  /// 顶栏是否用「悬浮玻璃」样式：开 = 顶栏浮在内容上，靠近它的内容被模糊。
  bool glassTopBar = true;

  /// 底部导航栏的不透明度（0.30–1.00）：1 = 色板原样（最实），越小越透（看得到底下内容）。
  ///
  /// 只缩放「面 / 滑块 / 描边」的 alpha，字色不跟着变：调到最透时字仍然读得清，
  /// 不会出现「越滑越看不清」那种只有单一令牌管不到的情况。
  double navOpacity = 1.0;
  bool _navOpacityDirty = false;

  // ── 加密字段的加载状态 ──
  // 直连模式启动时不必解密仅服务器会话使用的 token / username / password；
  // 密码在首次真正需要（自动重登、登录页回填）时才读。Known 表示内存值已经
  // 读回或由用户操作写成权威值，_persist 只写这些字段，避免把未加载的 null
  // 写回加密存储。Gen 用来丢弃过期的在途读取，防止覆盖刚写入的新值。
  int _tokenGen = 0;
  int _usernameGen = 0;
  int _passwordGen = 0;
  int _credsGen = 0;
  bool _tokenKnown = false;
  bool _usernameKnown = false;
  bool _passwordKnown = false;
  bool _credsKnown = false;
  Future<void>? _passwordLoading;
  Future<void>? _serverSessionLoading;

  /// 旧明文迁移的写入串行执行；普通读取不受影响。
  static Future<void> _migrationTail = Future<void>.value();

  // ── 启动关键凭据会话包 ──
  // token、账号与直连凭据本来要分别跨三次平台通道读取。把已读到的部分合并为
  // 一个加密 JSON 包，正常启动只读这一项；旧版本的独立密文键继续同步写入，
  // 既作兼容回退，也供旧版本降级后读取。包只是副本，字段可缺省，缺哪项才回退读旧键。
  static const _sessionBundleKey = 'session_bundle_v1';
  static const _sessionBundleReadyKey = 'session_bundle_v1_ready';
  static Future<void> _bundleWriteTail = Future<void>.value();
  String? _bundleSig;
  bool _bundleTokenCached = false;
  String? _bundleTokenValue;
  bool _bundleUsernameCached = false;
  String? _bundleUsernameValue;

  /// 启动动画开关：默认关闭；关 = 直接进主页，不播开机那几秒的 logo 装配。
  ///
  /// 名字写全（boot / startup）而不是 `animation`：以后再加别的动画开关时
  /// 不必改名，键名也不会跟已有存档撞。
  bool bootAnimation = false;

  /// 工具页进入时是否自动刷新；关掉后只展示本机缓存，靠右上角按钮更新。
  bool autoRefreshTools = true;

  /// 校园码换码间隔（秒）：动态付款码每 N 秒重取一张，服务端给的有效期更短时听服务端的。
  int ecardRefreshSeconds = 10;

  /// 直连模式：学校档案（可多个）+ 当前学校 + 校园凭据。
  List<SchoolProfile> schools = [];
  SchoolProfile school = SchoolProfile.sit();
  CampusCreds creds = CampusCreds();

  /// /status 返回缓存（configured / has_pay_password / auto_captcha 等）。
  Map<String, dynamic>? statusInfo;

  /// /score 返回的 student 节点缓存（院系/专业/班级等）。
  Map<String, dynamic>? studentInfo;

  bool get direct => mode == AppMode.direct;

  /// 偏好读取用到的实例：两步式启动里让凭据读取复用同一份，不再走一次平台通道。
  SharedPreferences? _startupPrefs;

  /// 启动第一步：只读 SharedPreferences 里的轻量偏好（含启动动画开关、主题、模式）。
  ///
  /// 读完即可决定是否挂启动动画，不用等安全存储解密。这里不置 [loaded]、不通知监听者：
  /// 半读状态不能当成可用的登录态，必须等 [loadStartupCredentials] 把凭据补齐。
  Future<void> loadStartupPreferences() async {
    StartupTrace.mark('state.prefs.begin');
    loaded = false;
    final sp = await SharedPreferences.getInstance();
    _startupPrefs = sp;
    TipProgress.instance.load(sp);
    StartupTrace.mark('state.prefs.instance');
    serverUrl = sp.getString('server_url') ?? '';
    demo = kDebugMode && (sp.getBool('demo') ?? false); // 演示模式仅 debug 构建可用
    remember = sp.getBool('remember') ?? true;
    displayName = sp.getString('profile_display_name');
    avatarPath = sp.getString('profile_avatar_path');
    themeMode = switch (sp.getString('theme_mode')) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    dimCompleted = sp.getBool('dim_completed') ?? true;
    final cn = sp.getString('course_notify_mode');
    courseNotifyMode = cn == 'none' || cn == 'cloud' ? cn! : 'popup';
    followSlider = sp.getBool('follow_slider') ?? true;
    predictiveBack = sp.getBool('predictive_back') ?? true;
    predictiveBackStyle = PredictiveBackStyle.values.firstWhere(
      (v) => v.name == sp.getString('predictive_back_style'),
      orElse: () => PredictiveBackStyle.slide,
    );
    glassTopBar = sp.getBool('glass_top_bar') ?? true;
    navOpacity = ((sp.getDouble('nav_opacity') ?? 1.0).clamp(0.30, 1.0));
    bootAnimation = sp.getBool('boot_animation') ?? false;
    autoRefreshTools = sp.getBool('tool_auto_refresh') ?? true;
    ecardRefreshSeconds = (sp.getInt('ecard_refresh_seconds') ?? 10).clamp(
      5,
      30,
    );
    mode = sp.getString('app_mode') == 'direct'
        ? AppMode.direct
        : AppMode.server;
    schools = SchoolProfile.decodeList(sp.getString('direct_schools'));
    if (schools.isEmpty) schools = [SchoolProfile.sit()];
    final active = sp.getString('direct_school') ?? '';
    school = schools.firstWhere(
      (s) => s.name == active,
      orElse: () => schools.first,
    );
    StartupTrace.mark(
      'state.prefs.end',
      detail:
          'animation=${bootAnimation ? 'on' : 'off'} mode=${direct ? 'direct' : 'server'}',
    );
  }

  /// 仅在冷启动恢复会话期间非空。账号功能等待读取结束，本地课表可以先显示。
  /// 失败时也解除等待，由调用方处理错误，页面按实际登录态降级。
  Future<void>? get pendingCredentials => _pendingCredentials;
  Future<void>? _pendingCredentials;

  /// 开启动画时与装配并行；静态启动时由宿主传入主页首帧，避免争用平台通道。
  Future<void> loadStartupCredentials({Future<void>? startAfter}) async {
    final settled = Completer<void>();
    _pendingCredentials = settled.future;
    try {
      if (startAfter != null) await startAfter;
      await _readStartupCredentials();
      // 已加密的密码留到登录回填或 401 重登再读。旧版本遗留的明文仍及时迁移。
      if (_startupPrefs?.containsKey('password') == true) {
        unawaited(ensureSavedPassword());
      }
      loaded = true;
      StartupTrace.mark('state.credentials.loaded');
    } finally {
      _pendingCredentials = null;
      settled.complete();
      notifyListeners();
    }
  }

  /// 启动关键路径：两步合并的兼容入口（备份恢复/测试沿用），不等待密码和工具缓存。
  Future<void> loadForStartup() async {
    StartupTrace.mark('state.loadForStartup.begin');
    await loadStartupPreferences();
    await _readStartupCredentials();
    loaded = true;
    notifyListeners();
    StartupTrace.mark('state.loadForStartup.end');
  }

  /// 完整读取：后台任务、备份恢复与测试沿用；包含延后密码、工具缓存与契约层文案。
  Future<void> load() async {
    await loadStartupPreferences();
    await _readStartupCredentials();
    await loadDeferred();
    await ensureToolCacheLoaded();
    // 契约层自己的文案表在这里就装好：后台 isolate 只跑 AppState.load()（不跑
    // PluginRegistry.load），二课提醒的通知标题 / 渠道名也要能取到中文。
    await PluginI18n.load(kCoreTextId);
    loaded = true;
    notifyListeners();
  }

  /// 关键路径之后可在后台预热：仅服务器模式需要记住的密码，且按代次丢弃过期结果。
  Future<void> loadDeferred() => ensureSavedPassword();

  /// 记住的服务器密码只在使用前解密（401 自动重登、登录页回填）；并发调用共用一次读取。
  Future<void> ensureSavedPassword({bool forServerLogin = false}) {
    if ((!forServerLogin && direct) || !remember || _passwordKnown) {
      return Future<void>.value();
    }
    final running = _passwordLoading;
    if (running != null) return running;
    final gen = _passwordGen;
    late final Future<void> task;
    task = () async {
      try {
        final v = await _migrate(
          SecureStore.I,
          await SharedPreferences.getInstance(),
          'password',
        );
        if (gen != _passwordGen || !remember) return;
        password = v;
        _passwordKnown = true;
      } catch (_) {
        // 解密失败按没有记住密码处理；不标记已知，下次需要时还能重试。
      } finally {
        if (identical(_passwordLoading, task)) _passwordLoading = null;
      }
    }();
    _passwordLoading = task;
    return task;
  }

  /// 成绩/电费速览缓存按功能加载；顺带填入二课达标线等默认年级来源。
  Future<void> ensureToolCacheLoaded() async {
    await ToolCache.ensureLoaded();
    studentInfo ??= ToolCache.score?.student;
  }

  Future<void> _readStartupCredentials() async {
    StartupTrace.mark('state.credentials.begin');
    final sp = _startupPrefs ?? await SharedPreferences.getInstance();
    _startupPrefs = sp;
    final secure = SecureStore.I;

    // 作废上一次加载/在途读取，并进入“尚未读入”状态。
    final tokenGen = ++_tokenGen;
    final usernameGen = ++_usernameGen;
    final passwordGen = ++_passwordGen;
    final credsGen = ++_credsGen;
    _tokenKnown = false;
    _usernameKnown = false;
    _passwordKnown = false;
    _credsKnown = false;
    _passwordLoading = null;
    _serverSessionLoading = null;
    _bundleSig = null;
    _bundleTokenCached = false;
    _bundleTokenValue = null;
    _bundleUsernameCached = false;
    _bundleUsernameValue = null;
    token = null;
    username = null;
    password = null;
    creds = CampusCreds();

    final directMode = mode == AppMode.direct;
    final readToken = !directMode;
    final readUsername = !directMode && remember;
    // 已建好会话包的安装只跨一次平台通道；包内缺少的字段才回退独立密文键。
    // 旧安装（没有 ready 标记）仍先并发读三个旧键，读完在后台补建包，不给
    // 首次升级的启动路径额外增加一次读或写。密码始终不在这里等待。
    Map<String, dynamic>? bundle;
    if (sp.getBool(_sessionBundleReadyKey) == true) {
      try {
        final sw = StartupTrace.enabled ? (Stopwatch()..start()) : null;
        final raw = await secure.read(_sessionBundleKey);
        if (sw != null) {
          StartupTrace.record(
            'state.secureBundle',
            sw.elapsedMicroseconds,
            detail: 'session_bundle_v1',
          );
        }
        bundle = _decodeSessionBundle(raw);
      } catch (_) {
        // 包不可用时按旧格式继续；盘上的独立密文键仍在同步更新。
      }
    }
    if (bundle != null) {
      _bundleSig = jsonEncode(bundle);
      if (bundle.containsKey('token')) {
        _bundleTokenCached = true;
        _bundleTokenValue = bundle['token'] as String?;
      }
      if (bundle.containsKey('username')) {
        _bundleUsernameCached = true;
        _bundleUsernameValue = bundle['username'] as String?;
      }
    }
    final bool hasBundleToken = bundle?.containsKey('token') ?? false;
    final bool hasBundleUsername = bundle?.containsKey('username') ?? false;
    final bool hasBundleCreds = bundle?.containsKey('direct_creds') ?? false;
    // 敏感值走加密存储；早期版本留在明文 SharedPreferences 里的旧值一次性迁入。
    final tokenF = readToken && !hasBundleToken
        ? _migrate(secure, sp, 'token')
        : Future<String?>.value(bundle?['token'] as String?);
    final usernameF = readUsername && !hasBundleUsername
        ? _migrate(secure, sp, 'username')
        : Future<String?>.value(bundle?['username'] as String?);
    final credsF = hasBundleCreds
        ? Future<String?>.value(bundle!['direct_creds'] as String?)
        : _migrate(secure, sp, 'direct_creds');
    final values = await Future.wait<String?>([tokenF, usernameF, credsF]);
    StartupTrace.mark('state.credentials.values');
    if (readToken && tokenGen == _tokenGen) {
      token = values[0];
      _tokenKnown = true;
    }
    if (readUsername && usernameGen == _usernameGen) {
      username = values[1];
      _usernameKnown = true;
    }
    if (credsGen == _credsGen) {
      creds = CampusCreds.fromJson(_decodeObj(values[2]));
      _credsKnown = true;
    }
    // passwordGen 本次未加载，但递增可让上一轮的延后读取失效。
    assert(passwordGen == _passwordGen);
    if (!directMode) {
      // 服务器会话两个字段都已权威读回（包命中或旧的独立读取回退）。
      _bundleTokenCached = true;
      _bundleTokenValue = values[0];
      if (readUsername) {
        _bundleUsernameCached = true;
        _bundleUsernameValue = values[1];
      }
      unawaited(_syncSessionBundle(secure, sp));
    }
    StartupTrace.mark('state.credentials.end');
  }

  /// 直连启动时跳过的服务器会话字段，在切回服务器模式前补读。
  Future<void> _ensureServerSession() {
    if (_tokenKnown && (!remember || _usernameKnown)) {
      return Future<void>.value();
    }
    final running = _serverSessionLoading;
    if (running != null) return running;
    late final Future<void> task;
    task = () async {
      try {
        final sp = await SharedPreferences.getInstance();
        final secure = SecureStore.I;
        final tokenF = _tokenKnown
            ? Future<void>.value()
            : _bundleTokenCached
            ? () async {
                final gen = ++_tokenGen;
                final v = _bundleTokenValue;
                if (gen != _tokenGen) return;
                token = v;
                _tokenKnown = true;
              }()
            : () async {
                final gen = ++_tokenGen;
                final v = await _migrate(secure, sp, 'token');
                if (gen != _tokenGen) return;
                token = v;
                _tokenKnown = true;
                _bundleTokenCached = true;
                _bundleTokenValue = v;
              }();
        final usernameF = (!remember || _usernameKnown)
            ? Future<void>.value()
            : _bundleUsernameCached
            ? () async {
                final gen = ++_usernameGen;
                final v = _bundleUsernameValue;
                if (gen != _usernameGen) return;
                username = v;
                _usernameKnown = true;
              }()
            : () async {
                final gen = ++_usernameGen;
                final v = await _migrate(secure, sp, 'username');
                if (gen != _usernameGen) return;
                username = v;
                _usernameKnown = true;
                _bundleUsernameCached = true;
                _bundleUsernameValue = v;
              }();
        await Future.wait([tokenF, usernameF]);
        unawaited(_syncSessionBundle(secure, sp));
      } catch (_) {
        // 读不到按未登录处理；切模式本身不能失败。
      } finally {
        if (identical(_serverSessionLoading, task)) {
          _serverSessionLoading = null;
        }
      }
    }();
    _serverSessionLoading = task;
    return task;
  }

  /// 服务器登录页回填前调用：即便当前处于直连模式，也补齐记住的服务器账号密码。
  Future<void> ensureServerLoginLoaded() async {
    await Future.wait([
      _ensureServerSession(),
      ensureSavedPassword(forServerLogin: true),
    ]);
  }

  /// 加密存储优先；它没有而明文 SharedPreferences 里有（旧版本写入的）→
  /// 采用明文值、写入加密存储、删掉明文。
  static Future<String?> _migrate(
    SecureStore secure,
    SharedPreferences sp,
    String key,
  ) async {
    final v = await secure.read(key);
    if (v != null && v.isNotEmpty) return v;
    final legacy = sp.getString(key);
    if (legacy == null || legacy.isEmpty) return null;
    final write = _migrationTail.then((_) async {
      await secure.write(key, legacy);
      await sp.remove(key);
    });
    _migrationTail = write.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {},
    );
    await write;
    return legacy;
  }

  static Map<String, dynamic>? _decodeObj(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final j = jsonDecode(raw);
      return j is Map ? j.cast<String, dynamic>() : null;
    } catch (_) {
      return null;
    }
  }

  /// 会话包只接受本版本结构；任一部分损坏就整包弃用，改走旧键，绝不把损坏值
  /// 写成退出登录。字段值为 null 也是权威值（例如已换服务器 / 清空 token）。
  static Map<String, dynamic>? _decodeSessionBundle(String? raw) {
    final j = _decodeObj(raw);
    if (j == null || j['v'] != 1) return null;
    for (final key in ['token', 'username']) {
      final v = j[key];
      if (j.containsKey(key) && v != null && (v is! String || v.isEmpty)) {
        return null;
      }
    }
    if (j.containsKey('direct_creds')) {
      final v = j['direct_creds'];
      if (v is! String || v.isEmpty) return null;
    }
    return j;
  }

  /// 当前内存里已知（或启动时从包中缓存、随后未改动）的会话字段组成副本。
  /// 不包含记住的密码；未加载的字段不写，避免覆盖盘上权威值。
  Map<String, Object?>? _sessionBundlePayload() {
    final out = <String, Object?>{'v': 1};
    if (_tokenKnown) {
      out['token'] = token;
    } else if (_bundleTokenCached) {
      out['token'] = _bundleTokenValue;
    }
    if (_usernameKnown) {
      out['username'] = remember ? username : null;
    } else if (!remember) {
      out['username'] = null;
    } else if (_bundleUsernameCached) {
      out['username'] = _bundleUsernameValue;
    }
    if (_credsKnown) out['direct_creds'] = jsonEncode(creds.toJson());
    return out.length > 1 ? out : null;
  }

  /// 串行更新加密会话包；普通设置不改凭据时签名相同，不产生额外写盘。
  Future<void> _syncSessionBundle(SecureStore secure, SharedPreferences sp) {
    // 权威内存值（含清空 / 关闭记住）立即成为包缓存，避免同一进程里先后
    // 关闭再开启记住时从旧缓存复活已删除的账号。
    if (_tokenKnown) {
      _bundleTokenCached = true;
      _bundleTokenValue = token;
    }
    if (!remember) {
      _bundleUsernameCached = true;
      _bundleUsernameValue = null;
    } else if (_usernameKnown) {
      _bundleUsernameCached = true;
      _bundleUsernameValue = username;
    }
    final payload = _sessionBundlePayload();
    if (payload == null) return Future<void>.value();
    final encoded = jsonEncode(payload);
    if (encoded == _bundleSig) return Future<void>.value();
    _bundleSig = encoded;
    final write = _bundleWriteTail.then((_) async {
      try {
        await secure.write(_sessionBundleKey, encoded);
        await sp.setBool(_sessionBundleReadyKey, true);
      } catch (_) {
        // 包只是加速副本：写失败下次回退独立键；清掉签名让后续改动重试。
        if (_bundleSig == encoded) _bundleSig = null;
      }
    });
    _bundleWriteTail = write;
    return write;
  }

  Future<void> _persist() async {
    final sp = await SharedPreferences.getInstance();
    final secure = SecureStore.I;
    await sp.setBool('demo', demo);
    await sp.setString('server_url', serverUrl);
    await sp.setBool('remember', remember);
    if (displayName == null || displayName!.isEmpty) {
      await sp.remove('profile_display_name');
    } else {
      await sp.setString('profile_display_name', displayName!);
    }
    if (avatarPath == null || avatarPath!.isEmpty) {
      await sp.remove('profile_avatar_path');
    } else {
      await sp.setString('profile_avatar_path', avatarPath!);
    }
    await sp.setString('theme_mode', switch (themeMode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      _ => 'system',
    });
    await sp.setBool('dim_completed', dimCompleted);
    await sp.setString('course_notify_mode', courseNotifyMode);
    await sp.setBool('follow_slider', followSlider);
    await sp.setBool('predictive_back', predictiveBack);
    await sp.setString('predictive_back_style', predictiveBackStyle.name);
    await sp.setBool('glass_top_bar', glassTopBar);
    await sp.setDouble('nav_opacity', navOpacity);
    await sp.setBool('boot_animation', bootAnimation);
    await sp.setBool('tool_auto_refresh', autoRefreshTools);
    await sp.setInt('ecard_refresh_seconds', ecardRefreshSeconds);
    await sp.setString('app_mode', direct ? 'direct' : 'server');
    await sp.setString('direct_schools', SchoolProfile.encodeList(schools));
    await sp.setString('direct_school', school.name);
    // 仅写已读入 / 已由用户设置的加密字段；未加载的字段保持盘上原值。
    if (_credsKnown) {
      await _putSecure(secure, sp, 'direct_creds', jsonEncode(creds.toJson()));
    }
    if (_tokenKnown) await _putSecure(secure, sp, 'token', token);
    if (!remember) {
      await _putSecure(secure, sp, 'username', null);
      await _putSecure(secure, sp, 'password', null);
    } else {
      if (_usernameKnown) await _putSecure(secure, sp, 'username', username);
      if (_passwordKnown) await _putSecure(secure, sp, 'password', password);
    }
    await _syncSessionBundle(secure, sp);
  }

  /// 敏感值写加密存储；顺带清掉早期版本可能留在明文里的同名 key。值为 null / 空表示删除。
  static Future<void> _putSecure(
    SecureStore secure,
    SharedPreferences sp,
    String key,
    String? value,
  ) async {
    if (value != null && value.isNotEmpty) {
      await secure.write(key, value);
    } else {
      await secure.remove(key);
    }
    await sp.remove(key);
  }

  /// 直连模式的学校 / 凭据改动落盘（不改登录 token）。
  Future<void> persistDirect() => _persist();

  Future<void> setMode(AppMode m) async {
    // 直连启动时没有解密服务器会话字段；切回服务器前先补齐，避免把未登录误当退出。
    if (mode != m && m == AppMode.server) await _ensureServerSession();
    if (mode != m) sessionEpoch++;
    mode = m;
    await _persist();
    notifyListeners();
  }

  /// 登录成功后写入会话；[remember] 为 false 时密码只留在内存。
  Future<bool> saveLogin({
    required String token,
    required String username,
    String? password,
    int? expectedEpoch,
  }) async {
    // 刷新 / 自动重登是异步完成的：调用方捕获了发起时的代次，
    // 期间用户注销或换了账号/服务器就不能再写回。
    if (expectedEpoch != null && sessionEpoch != expectedEpoch) return false;
    // 只有真的换账号才清工具页缓存：token 续期 / 掉线自动重登也走这里，
    // 每次都清会把用户上次看过的数据全抹掉，再进二级页就只剩转圈。
    final switchedAccount =
        username.isNotEmpty &&
        this.username != null &&
        this.username != username;
    sessionEpoch++;
    ++_tokenGen;
    this.token = token;
    _tokenKnown = true;
    ++_usernameGen;
    this.username = username;
    _usernameKnown = true;
    if (password != null && password.isNotEmpty) {
      ++_passwordGen;
      _passwordLoading = null;
      this.password = password;
      _passwordKnown = true;
    }
    demo = false;
    if (switchedAccount) {
      await ToolPageCache.clearAll();
      await ToolCache.clear();
      EcardBillsCache.I.clear();
      CourseSelectCache.I.clear();
    }
    await _persist();
    notifyListeners();
    return true;
  }

  Future<void> setDemo(bool v) async {
    if (demo != v) sessionEpoch++;
    demo = v;
    if (v) {
      ++_tokenGen;
      token = null;
      _tokenKnown = true;
    }
    EcardBillsCache.I.clear();
    CourseSelectCache.I.clear();
    await _persist();
    notifyListeners();
  }

  /// 服务器地址（服务器模式）：自动补协议、去尾部斜杠。
  static String normalizeServer(String raw) {
    var s = raw.trim();
    if (s.isEmpty) return s;
    final hasScheme = s.startsWith('http://') || s.startsWith('https://');
    final host = s.split('://').last.split('/').first.split(':').first;
    final isIp = RegExp(r'^\d{1,3}(\.\d{1,3}){3}$').hasMatch(host);
    final isLocal = host == 'localhost' || host == '127.0.0.1';
    if (!hasScheme) s = (isIp || isLocal) ? 'http://$s' : 'https://$s';
    return s.replaceAll(RegExp(r'/+$'), '');
  }

  Future<void> setServer(String url) async {
    final next = normalizeServer(url);
    if (next == serverUrl) return;
    // 换服务器就是换会话：旧 JWT 不能发给新主机，记住的旧密码也不能
    // 在新服务器 401 后拿去自动重登。用户名留在内存里方便重新填写。
    serverUrl = next;
    sessionEpoch++;
    ++_tokenGen;
    token = null;
    _tokenKnown = true;
    ++_passwordGen;
    _passwordLoading = null;
    password = null;
    _passwordKnown = true;
    statusInfo = null;
    studentInfo = null;
    await ToolPageCache.clearAll();
    await ToolCache.clear();
    EcardBillsCache.I.clear();
    CourseSelectCache.I.clear();
    await _persist();
    notifyListeners();
  }

  Future<void> setRemember(bool v) async {
    remember = v;
    await _persist();
    notifyListeners();
  }

  /// 改「我的」顶部显示名称；空白 / null = 恢复默认模式文案。
  Future<void> setDisplayName(String? name) async {
    final n = name?.trim();
    final next = (n == null || n.isEmpty) ? null : n;
    if (next == displayName) return;
    displayName = next;
    await _persist();
    notifyListeners();
  }

  /// 改自定义头像的本机文件路径；null / 空 = 恢复默认头像。
  Future<void> setAvatarPath(String? path) async {
    final next = (path == null || path.isEmpty) ? null : path;
    if (next == avatarPath) return;
    avatarPath = next;
    await _persist();
    notifyListeners();
  }

  Future<void> setThemeMode(ThemeMode m) async {
    themeMode = m;
    await _persist();
    notifyListeners();
  }

  /// 「外观」滑块拖动中的实时深浅（0 = 全浅色、1 = 全深色）；null = 没在拖。
  /// **不持久化**：它只是拖动时的预览。
  double? appearancePreviewDark;

  /// 拖动「外观」滑块时更新预览：量化到 5% 一步再通知，避免每帧重建整站配色。
  void setAppearancePreview(double? v) {
    if (v == null) {
      if (appearancePreviewDark == null) return;
      appearancePreviewDark = null;
      notifyListeners();
      return;
    }
    final q = (v * 20).round() / 20; // 0.05 一步
    if (appearancePreviewDark == q) return;
    appearancePreviewDark = q;
    notifyListeners();
  }

  /// 课表：是否淡化「已上完」的课。
  Future<void> setDimCompleted(bool v) async {
    dimCompleted = v;
    await _persist();
    notifyListeners();
  }

  /// 课程通知方式（`none` / `popup` / `cloud`）。
  Future<void> setCourseNotifyMode(String v) async {
    if (courseNotifyMode == v) return;
    courseNotifyMode = v;
    await _persist();
    notifyListeners();
  }

  /// 界面是否实时跟着滑块切换。
  Future<void> setFollowSlider(bool v) async {
    followSlider = v;
    await _persist();
    notifyListeners();
  }

  /// 预测式返回动画开关。
  Future<void> setPredictiveBack(bool v) async {
    predictiveBack = v;
    await _persist();
    notifyListeners();
  }

  /// 预测式返回样式。
  Future<void> setPredictiveBackStyle(PredictiveBackStyle v) async {
    if (predictiveBackStyle == v) return;
    predictiveBackStyle = v;
    await _persist();
    notifyListeners();
  }

  /// 顶栏是否用悬浮玻璃样式。
  Future<void> setGlassTopBar(bool v) async {
    if (glassTopBar == v) return;
    glassTopBar = v;
    await _persist();
    notifyListeners();
  }

  /// 底栏不透明度：限制在 0.30–1.00（再透字就压不住了）。
  ///
  /// 滑块拖动过程用 [previewNavOpacity] 只改内存并通知重建；松手时 [commitNavOpacity]
  /// 才落盘一次，避免每挪一格都把全部设置与安全存储写一遍。
  Future<void> setNavOpacity(double v) async {
    final q = _quantizeNavOpacity(v);
    if ((navOpacity - q).abs() < 0.0001) {
      if (!_navOpacityDirty) return;
      _navOpacityDirty = false;
      await _persist();
      notifyListeners();
      return;
    }
    navOpacity = q;
    _navOpacityDirty = false;
    await _persist();
    notifyListeners();
  }

  double _quantizeNavOpacity(double v) =>
      (v.clamp(0.30, 1.0) * 100).round() / 100; // 1% 一步

  /// 滑块拖动中的预览：即时通知界面，但不写盘。
  void previewNavOpacity(double v) {
    final q = _quantizeNavOpacity(v);
    if ((navOpacity - q).abs() < 0.0001) return;
    navOpacity = q;
    _navOpacityDirty = true;
    notifyListeners();
  }

  /// 滑块松手：若拖动改过值，落盘一次。
  Future<void> commitNavOpacity() async {
    if (!_navOpacityDirty) return;
    _navOpacityDirty = false;
    await _persist();
  }

  /// 启动动画开关。
  Future<void> setBootAnimation(bool v) async {
    if (bootAnimation == v) return;
    bootAnimation = v;
    await _persist();
    notifyListeners();
  }

  /// 工具页进入时是否自动刷新。
  Future<void> setAutoRefreshTools(bool v) async {
    autoRefreshTools = v;
    await _persist();
    notifyListeners();
  }

  /// 校园码换码间隔，限制在 5–30 秒。
  Future<void> setEcardRefreshSeconds(int v) async {
    ecardRefreshSeconds = v.clamp(5, 30);
    await _persist();
    notifyListeners();
  }

  /// 直连模式：切换当前学校（保留各校凭据不区分，切换即重新登录）。
  Future<void> setSchool(SchoolProfile s) async {
    if (school.name != s.name) sessionEpoch++;
    school = s;
    await _persist();
    notifyListeners();
  }

  /// 新增 / 更新学校档案（按名称匹配覆盖）。
  Future<void> upsertSchool(SchoolProfile s) async {
    final i = schools.indexWhere((e) => e.name == s.name);
    if (i >= 0) {
      schools[i] = s;
    } else {
      schools.add(s);
    }
    if (school.name == s.name) school = s;
    await _persist();
    notifyListeners();
  }

  Future<void> removeSchool(String name) async {
    schools.removeWhere((e) => e.name == name);
    if (schools.isEmpty) schools = [SchoolProfile.sit()];
    if (school.name == name) school = schools.first;
    await _persist();
    notifyListeners();
  }

  /// 清除会话；[manual] 为 true（用户主动退出）时连记住密码一起关掉，
  /// 否则下次 401 会用加密存储里的旧密码自动重登。
  Future<void> clearSession({
    bool keepCreds = true,
    bool manual = false,
  }) async {
    sessionEpoch++;
    ++_tokenGen;
    token = null;
    _tokenKnown = true;
    statusInfo = null;
    studentInfo = null;
    if (manual) {
      // 主动退出：密码与自动重登都清掉（服务器地址 / 用户名仍保留，方便重新登录）
      remember = false;
      ++_passwordGen;
      _passwordLoading = null;
      password = null;
      _passwordKnown = true;
    } else if (!keepCreds) {
      ++_usernameGen;
      ++_passwordGen;
      _passwordLoading = null;
      username = null;
      _usernameKnown = true;
      password = null;
      _passwordKnown = true;
    }
    await ToolPageCache.clearAll();
    await ToolCache.clear();
    EcardBillsCache.I.clear();
    CourseSelectCache.I.clear();
    await _persist();
    notifyListeners();
  }

  /// 直连模式退出：清校园密码（保留学号/寝室/姓名便于再次登录）。
  /// [manual] 为 true 时连记住密码一起关掉，否则下次查询会自己登回去。
  Future<void> clearDirectSession({bool manual = false}) async {
    sessionEpoch++;
    ++_credsGen;
    _credsKnown = true;
    creds.password = '';
    creds.payPassword = '';
    if (manual) remember = false;
    statusInfo = null;
    studentInfo = null;
    await ToolPageCache.clearAll();
    await ToolCache.clear();
    EcardBillsCache.I.clear();
    CourseSelectCache.I.clear();
    await _persist();
    notifyListeners();
  }

  bool get loggedIn => demo || (direct ? creds.hasLogin : token != null);
  bool get hasCreds =>
      (username ?? '').isNotEmpty && (password ?? '').isNotEmpty;

  /// 按日期推算当前学年学期：xqm 3=第一学期，12=第二学期（正方约定）。
  static (String, String) inferSemester(DateTime now) {
    final y = now.year, m = now.month;
    if (m >= 9) return ('$y', '3');
    if (m >= 3 && m <= 8) return ('${y - 1}', '12');
    return ('${y - 1}', '3');
  }
}
