import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:shared_preferences/shared_preferences.dart';

import 'direct/proxy_config.dart';
import 'direct/school.dart';
import 'secure_store.dart';
import 'tool_cache.dart';
import 'tool_page_cache.dart';

// 工具页快照（ScoreSnapshot / ToolCache）随本文件一并暴露。
export 'tool_cache.dart';

/// 预测式返回（系统返回手势）的视觉样式。
enum PredictiveBackStyle {
  /// 默认：手势跟手就用默认返回动画的那一套观感（整页位移 + 旧页压暗）。
  slide,

  /// 旧样式：当前页整页淡化并轻微缩小、带圆角滑出，露出下层页（透明背景）。
  fade,
}

/// 全局登录态与设置（内存态 + SharedPreferences 持久化）。
///
/// 只有一种数据通路：本机用校园凭据直接访问学校系统（教务 / 学工 / 校付宝）；
/// [proxy] 是可选出口——填了就让校园请求走它（SOCKS5 或 HTTP(S) 代理），
/// 不填则要求设备本来就在校园网 / 校内 VPN 内。
class AppState extends ChangeNotifier {
  AppState._();
  static final AppState I = AppState._();

  static const localUrl = 'http://127.0.0.1:8000';

  bool loaded = false;
  bool demo = false;

  /// 学校档案（可多个）+ 当前学校 + 校园凭据。
  List<SchoolProfile> schools = [];
  SchoolProfile school = SchoolProfile.sit();
  CampusCreds creds = CampusCreds();

  /// 校园网出口代理（可选）：空 = 直连，要求设备在校园网 / 校内 VPN 内。
  CampusProxyConfig? proxy;

  /// 是否「记住密码并自动重登」：关掉后密码不落盘，掉线时不自动登回。
  bool remember = true;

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

  /// 启动动画开关：关 = 直接进主页，不播开机那几秒的 logo 装配。
  bool bootAnimation = true;

  /// 工具页进入时是否自动刷新；关掉后只展示本机缓存，靠右上角按钮更新。
  bool autoRefreshTools = true;

  /// 校园码换码间隔（秒）：动态付款码每 N 秒重取一张，服务端给的有效期更短时听服务端的。
  int ecardRefreshSeconds = 10;

  /// /status 返回缓存（configured / has_pay_password 等）。
  Map<String, dynamic>? statusInfo;

  /// /score 返回的 student 节点缓存（院系/专业/班级等）。
  Map<String, dynamic>? studentInfo;

  /// 读回持久化的设置与加密凭据，并做旧明文值的迁移。
  Future<void> load() async {
    final sp = await SharedPreferences.getInstance();
    final secure = SecureStore.I;
    demo = kDebugMode && (sp.getBool('demo') ?? false); // 演示模式仅 debug 构建可用
    remember = sp.getBool('remember') ?? true;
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
    bootAnimation = sp.getBool('boot_animation') ?? true;
    autoRefreshTools = sp.getBool('tool_auto_refresh') ?? true;
    ecardRefreshSeconds = (sp.getInt('ecard_refresh_seconds') ?? 10).clamp(
      5,
      30,
    );
    schools = SchoolProfile.decodeList(sp.getString('direct_schools'));
    if (schools.isEmpty) schools = [SchoolProfile.sit()];
    final active = sp.getString('direct_school') ?? '';
    school = schools.firstWhere(
      (s) => s.name == active,
      orElse: () => schools.first,
    );
    creds = CampusCreds.fromJson(
      _decodeObj(await _migrate(secure, sp, 'direct_creds')),
    );
    proxy = _readProxy(await _migrate(secure, sp, 'campus_proxy'));
    await ToolCache.load(); // 工具卡副标题 / 子页首屏直接用上次的快照
    studentInfo ??= ToolCache.score?.student; // 「我的 → 学籍信息」也不必等分数页先加载
    loaded = true;
    // 主题等偏好可能在首帧后才异步加载完成，通知根组件按持久化偏好重建
    notifyListeners();
  }

  static CampusProxyConfig? _readProxy(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    return CampusProxyConfig.fromJson(_decodeObj(raw));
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
    await sp.setBool('remember', remember);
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
    await sp.setBool('boot_animation', bootAnimation);
    await sp.setBool('tool_auto_refresh', autoRefreshTools);
    await sp.setInt('ecard_refresh_seconds', ecardRefreshSeconds);
    await sp.setString('direct_schools', SchoolProfile.encodeList(schools));
    await sp.setString('direct_school', school.name);
    await _putSecure(secure, sp, 'direct_creds', jsonEncode(creds.toJson()));
    // 代理可能带账号密码：与校园凭据一样走加密存储
    await _putSecure(
      secure,
      sp,
      'campus_proxy',
      proxy == null ? null : jsonEncode(proxy!.toJson()),
    );
    // 旧版本按「服务器模式 / 直连模式」分流：那些键不再读，顺手清掉免得回流
    for (final legacy in [
      'app_mode',
      'server_url',
      'token',
      'username',
      'password',
    ]) {
      await sp.remove(legacy);
      await secure.remove(legacy);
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

  /// 学校 / 凭据 / 代理的改动落盘（不改登录态）。
  Future<void> persistDirect() => _persist();

  /// 演示模式开关（仅 debug 构建的入口会调到）。
  Future<void> setDemo(bool v) async {
    demo = v;
    await _persist();
    notifyListeners();
  }

  /// 设置出口代理；[url] 为空表示不使用代理。格式不对抛 [FormatException]。
  Future<void> setProxyUrl(String url) async {
    proxy = CampusProxyConfig.parse(url);
    await _persist();
    notifyListeners();
  }

  Future<void> setRemember(bool v) async {
    remember = v;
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

  /// 启动动画开关。
  Future<void> setBootAnimation(bool v) async {
    if (bootAnimation == v) return;
    bootAnimation = v;
    await _persist();
    notifyListeners();
  }

  /// 工具页进入时是否自动刷新。
  Future<void> setAutoRefreshTools(bool v) async {
    if (autoRefreshTools == v) return;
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

  /// 切换当前学校（保留各校凭据不区分，切换即重新登录）。
  Future<void> setSchool(SchoolProfile s) async {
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

  /// 清除会话；[manual] 为 true（用户主动退出）时连「记住密码」一起关掉，
  /// 否则下次查询会自己登回去。
  Future<void> clearSession({
    bool keepCreds = true,
    bool manual = false,
  }) async {
    statusInfo = null;
    studentInfo = null;
    if (manual) {
      remember = false;
      creds.password = '';
    } else if (!keepCreds) {
      creds = CampusCreds();
    }
    await ToolPageCache.clearAll();
    await ToolCache.clear();
    await _persist();
    notifyListeners();
  }

  /// 退出登录：清校园密码与支付密码（保留学号/寝室/姓名便于再次登录）。
  /// [manual] 为 true 时连「记住密码」一起关掉，否则下次查询会自己登回去。
  Future<void> clearDirectSession({bool manual = false}) async {
    creds.password = '';
    creds.payPassword = '';
    if (manual) remember = false;
    statusInfo = null;
    studentInfo = null;
    await ToolPageCache.clearAll();
    await ToolCache.clear();
    await _persist();
    notifyListeners();
  }

  bool get loggedIn => demo || creds.hasLogin;
  bool get hasCreds => creds.hasLogin;

  /// 按日期推算当前学年学期：xqm 3=第一学期，12=第二学期（正方约定）。
  static (String, String) inferSemester(DateTime now) {
    final y = now.year, m = now.month;
    if (m >= 9) return ('$y', '3');
    if (m >= 3 && m <= 8) return ('${y - 1}', '12');
    return ('${y - 1}', '3');
  }
}
