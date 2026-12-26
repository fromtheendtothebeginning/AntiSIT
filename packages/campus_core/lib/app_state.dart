import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:shared_preferences/shared_preferences.dart';

import 'core_text.dart';
import 'course_select_cache.dart';
import 'direct/school.dart';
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

  /// 底栏可见不透明度：滑块拖动只更新它，不触发全局 [AppState] 通知。
  final ValueNotifier<double> navOpacityVisual = ValueNotifier<double>(1.0);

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

  /// 读回持久化的设置与加密凭据，并做旧明文值的迁移。
  Future<void> load() async {
    final sp = await SharedPreferences.getInstance();
    final secure = SecureStore.I;
    // 敏感值走加密存储；早期版本留在明文 SharedPreferences 里的旧值一次性迁入。
    // 每次安全存储读取都要跨平台通道并解密，几个 key 互相独立：先全部发起，
    // 与下面的普通偏好读取重叠，最后再逐个收口。迁移仍按 key 各自完成。
    Future<String?> readSecret(String key) => StartupTrace.spanAsync(
      'state.secure.$key',
      () => _migrate(secure, sp, key),
    );
    final rememberRead = sp.getBool('remember') ?? true;
    final tokenRead = readSecret('token');
    final credsRead = readSecret('direct_creds');
    final usernameRead = rememberRead
        ? readSecret('username')
        : Future<String?>.value();
    final passwordRead = rememberRead
        ? readSecret('password')
        : Future<String?>.value();
    // 工具卡快照 / 契约层文案与登录态无关，也一起读。
    final cacheRead = StartupTrace.spanAsync('state.toolCache', ToolCache.load);
    final coreTextRead = StartupTrace.spanAsync(
      'state.coreText',
      () => PluginI18n.load(kCoreTextId),
    );

    serverUrl = sp.getString('server_url') ?? '';
    demo = kDebugMode && (sp.getBool('demo') ?? false); // 演示模式仅 debug 构建可用
    remember = rememberRead;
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
    navOpacityVisual.value = navOpacity;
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

    token = await tokenRead;
    creds = CampusCreds.fromJson(_decodeObj(await credsRead));
    if (remember) {
      username = await usernameRead;
      password = await passwordRead;
    }
    await cacheRead; // 工具卡副标题 / 子页首屏直接用上次的快照
    studentInfo ??= ToolCache.score?.student; // 二课达标线等默认年级用，不必等分数页先加载
    // 契约层自己的文案表在这里就装好：后台 isolate 只跑 AppState.load()（不跑
    // PluginRegistry.load），二课提醒的通知标题 / 渠道名也要能取到中文。
    await coreTextRead;
    loaded = true;
    // 主题等偏好可能在首帧后才异步加载完成，通知根组件按持久化偏好重建
    notifyListeners();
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
    await secure.write(key, legacy);
    await sp.remove(key);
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
    await _putSecure(secure, sp, 'direct_creds', jsonEncode(creds.toJson()));
    await _putSecure(secure, sp, 'token', token);
    if (remember && username != null && password != null) {
      await _putSecure(secure, sp, 'username', username!);
      await _putSecure(secure, sp, 'password', password!);
    } else {
      await _putSecure(secure, sp, 'username', null);
      await _putSecure(secure, sp, 'password', null);
    }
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

  /// 普通偏好的单键写队列：设置项先改内存并通知界面，再各自落盘。
  /// 队列用显式待办列表串行执行：空闲时立即开工（不额外绕一圈 Future.then），
  /// 单项失败只记日志，不阻断后续写入。
  final List<({Future<void> Function() write, Completer<void> done})>
  _prefWrites = [];
  bool _prefWriting = false;

  Future<void> _enqueuePrefWrite(Future<void> Function() write) {
    final done = Completer<void>();
    _prefWrites.add((write: write, done: done));
    unawaited(_drainPrefWrites());
    return done.future;
  }

  Future<void> _drainPrefWrites() async {
    if (_prefWriting) return;
    _prefWriting = true;
    try {
      while (_prefWrites.isNotEmpty) {
        final item = _prefWrites.removeAt(0);
        try {
          await item.write();
        } catch (e, s) {
          debugPrint('[设置] 写入偏好失败（仅影响下次启动读回）：$e\n$s');
        }
        if (!item.done.isCompleted) item.done.complete();
      }
    } finally {
      _prefWriting = false;
    }
  }

  Future<void> _savePref(String key, Object? value) =>
      _enqueuePrefWrite(() async {
        final sp = await SharedPreferences.getInstance();
        switch (value) {
          case null:
            await sp.remove(key);
          case bool v:
            await sp.setBool(key, v);
          case int v:
            await sp.setInt(key, v);
          case double v:
            await sp.setDouble(key, v);
          case String v:
            await sp.setString(key, v);
          case List<String> v:
            await sp.setStringList(key, v);
          default:
            throw ArgumentError.value(value, key, '不支持的偏好类型');
        }
      });

  /// 直连模式的学校 / 凭据改动落盘（不改登录 token）。
  Future<void> persistDirect() => _persist();

  Future<void> setMode(AppMode m) async {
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
    this.token = token;
    this.username = username;
    if (password != null && password.isNotEmpty) this.password = password;
    demo = false;
    if (switchedAccount) {
      await ToolPageCache.clearAll();
      await ToolCache.clear();
      CourseSelectCache.I.clear();
    }
    await _persist();
    notifyListeners();
    return true;
  }

  Future<void> setDemo(bool v) async {
    if (demo != v) sessionEpoch++;
    demo = v;
    if (v) token = null;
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
    token = null;
    password = null;
    statusInfo = null;
    studentInfo = null;
    await ToolPageCache.clearAll();
    await ToolCache.clear();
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
    notifyListeners();
    await _savePref('profile_display_name', next);
  }

  /// 改自定义头像的本机文件路径；null / 空 = 恢复默认头像。
  Future<void> setAvatarPath(String? path) async {
    final next = (path == null || path.isEmpty) ? null : path;
    if (next == avatarPath) return;
    avatarPath = next;
    notifyListeners();
    await _savePref('profile_avatar_path', next);
  }

  Future<void> setThemeMode(ThemeMode m) async {
    themeMode = m;
    notifyListeners();
    await _savePref('theme_mode', switch (m) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      _ => 'system',
    });
  }

  /// 「外观」滑块拖动中的实时深浅（0 = 全浅色、1 = 全深色）；null = 没在拖。
  /// **不持久化**，也不通知整个 AppState：只有根组件订阅它来插值主题。
  final ValueNotifier<double?> appearancePreview = ValueNotifier<double?>(null);

  double? get appearancePreviewDark => appearancePreview.value;

  /// 兼容直接灌值（测试重置用）；正常拖动走 [setAppearancePreview] 的量化。
  set appearancePreviewDark(double? v) => appearancePreview.value = v;

  /// 拖动「外观」滑块时更新预览：量化到 5% 一步再通知根组件，避免每帧重建整站配色。
  void setAppearancePreview(double? v) {
    if (v == null) {
      if (appearancePreview.value == null) return;
      appearancePreview.value = null;
      return;
    }
    final q = (v * 20).round() / 20; // 0.05 一步
    if (appearancePreview.value == q) return;
    appearancePreview.value = q;
  }

  /// 课表：是否淡化「已上完」的课。
  Future<void> setDimCompleted(bool v) async {
    dimCompleted = v;
    notifyListeners();
    await _savePref('dim_completed', v);
  }

  /// 课程通知方式（`none` / `popup` / `cloud`）。
  Future<void> setCourseNotifyMode(String v) async {
    if (courseNotifyMode == v) return;
    courseNotifyMode = v;
    notifyListeners();
    await _savePref('course_notify_mode', v);
  }

  /// 界面是否实时跟着滑块切换。
  Future<void> setFollowSlider(bool v) async {
    followSlider = v;
    notifyListeners();
    await _savePref('follow_slider', v);
  }

  /// 预测式返回动画开关。
  Future<void> setPredictiveBack(bool v) async {
    predictiveBack = v;
    notifyListeners();
    await _savePref('predictive_back', v);
  }

  /// 预测式返回样式。
  Future<void> setPredictiveBackStyle(PredictiveBackStyle v) async {
    if (predictiveBackStyle == v) return;
    predictiveBackStyle = v;
    notifyListeners();
    await _savePref('predictive_back_style', v.name);
  }

  /// 顶栏是否用悬浮玻璃样式。
  Future<void> setGlassTopBar(bool v) async {
    if (glassTopBar == v) return;
    glassTopBar = v;
    notifyListeners();
    await _savePref('glass_top_bar', v);
  }

  /// 底栏不透明度：限制在 0.30–1.00（再透字就压不住了）。
  ///
  /// 滑块拖动过程用 [previewNavOpacity] 只改内存并刷新底栏可见值；松手时
  /// [commitNavOpacity] 才落盘一次，并且只写这一个偏好键。
  Future<void> setNavOpacity(double v) async {
    final q = _quantizeNavOpacity(v);
    if ((navOpacity - q).abs() < 0.0001) {
      if (!_navOpacityDirty) return;
      _navOpacityDirty = false;
      notifyListeners();
      await _savePref('nav_opacity', q);
      return;
    }
    navOpacity = q;
    _navOpacityDirty = false;
    navOpacityVisual.value = q;
    notifyListeners();
    await _savePref('nav_opacity', q);
  }

  double _quantizeNavOpacity(double v) =>
      (v.clamp(0.30, 1.0) * 100).round() / 100; // 1% 一步

  /// 滑块拖动中的预览：只刷新底栏可见值，不写盘、不通知整个 AppState。
  void previewNavOpacity(double v) {
    final q = _quantizeNavOpacity(v);
    if ((navOpacity - q).abs() < 0.0001) return;
    navOpacity = q;
    _navOpacityDirty = true;
    navOpacityVisual.value = q;
  }

  /// 滑块松手：若拖动改过值，只把最终值写盘一次。
  Future<void> commitNavOpacity() async {
    if (!_navOpacityDirty) return;
    _navOpacityDirty = false;
    await _savePref('nav_opacity', navOpacity);
  }

  /// 启动动画开关。
  Future<void> setBootAnimation(bool v) async {
    if (bootAnimation == v) return;
    bootAnimation = v;
    notifyListeners();
    await _savePref('boot_animation', v);
  }

  /// 工具页进入时是否自动刷新。
  Future<void> setAutoRefreshTools(bool v) async {
    autoRefreshTools = v;
    notifyListeners();
    await _savePref('tool_auto_refresh', v);
  }

  /// 校园码换码间隔，限制在 5–30 秒。
  Future<void> setEcardRefreshSeconds(int v) async {
    ecardRefreshSeconds = v.clamp(5, 30);
    notifyListeners();
    await _savePref('ecard_refresh_seconds', ecardRefreshSeconds);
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
    token = null;
    statusInfo = null;
    studentInfo = null;
    if (manual) {
      // 主动退出：密码与自动重登都清掉（服务器地址 / 用户名仍保留，方便重新登录）
      remember = false;
      password = null;
    } else if (!keepCreds) {
      username = null;
      password = null;
    }
    await ToolPageCache.clearAll();
    await ToolCache.clear();
    CourseSelectCache.I.clear();
    await _persist();
    notifyListeners();
  }

  /// 直连模式退出：清校园密码（保留学号/寝室/姓名便于再次登录）。
  /// [manual] 为 true 时连记住密码一起关掉，否则下次查询会自己登回去。
  Future<void> clearDirectSession({bool manual = false}) async {
    sessionEpoch++;
    creds.password = '';
    creds.payPassword = '';
    if (manual) remember = false;
    statusInfo = null;
    studentInfo = null;
    await ToolPageCache.clearAll();
    await ToolCache.clear();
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
