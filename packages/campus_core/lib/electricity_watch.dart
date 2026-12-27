import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_client.dart';
import 'app_state.dart';
import 'core_text.dart';
import 'direct/direct_history.dart';
import 'electricity_forecast.dart';
import 'json_num.dart';
import 'plugin_config.dart';
import 'plugin_i18n.dart';
import 'secure_store.dart';

/// 电费提醒的用户可调设置。
@immutable
class ElectricityReminderSettings {
  const ElectricityReminderSettings({
    required this.enabled,
    required this.lowBalanceYuan,
    required this.warnDaysLeft,
  });

  final bool enabled;
  final double lowBalanceYuan;
  final double warnDaysLeft;

  ElectricityReminderSettings copyWith({
    bool? enabled,
    double? lowBalanceYuan,
    double? warnDaysLeft,
  }) => ElectricityReminderSettings(
    enabled: enabled ?? this.enabled,
    lowBalanceYuan: lowBalanceYuan ?? this.lowBalanceYuan,
    warnDaysLeft: warnDaysLeft ?? this.warnDaysLeft,
  );

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'lowBalanceYuan': lowBalanceYuan,
    'warnDaysLeft': warnDaysLeft,
  };
}

/// [ElectricityWatchService.enable] 的结果。
enum ElectricityEnableResult { ok, initFailed, permissionDenied }

/// 一次电费检查的结果（纯数据，便于测试）。
@immutable
class ElectricityCheckResult {
  const ElectricityCheckResult({
    this.balance,
    this.forecast,
    this.balanceLow = false,
    this.daysLow,
    this.shouldNotify = false,
    this.notified = false,
    this.skipped = false,
    this.error,
  });

  final double? balance;
  final ElectricityForecast? forecast;
  final bool balanceLow;

  /// null = 历史不足、无法判断预计可用时间。
  final bool? daysLow;
  final bool shouldNotify;
  final bool notified;

  /// 没开提醒 / 插件停用 / 演示模式时短路。
  final bool skipped;
  final String? error;
}

/// 一条待通知的正文素材（纯数据，供测试与状态展示）。
@immutable
class ElectricityNotificationContent {
  const ElectricityNotificationContent({
    required this.title,
    required this.body,
  });

  final String title;
  final String body;
}

/// 宿舍电费提醒：余额或预计可用时间低于阈值时发本地通知。
///
/// 检查逻辑放在 core，宿主定时任务可在后台 isolate 直接调用；前台刷新也复用同一套状态机，
/// 保证同一次「跌破」只提醒一次，充值/回升/改阈值/换寝室后重新武装。
class ElectricityWatchService extends ChangeNotifier {
  ElectricityWatchService._();

  static final ElectricityWatchService I = ElectricityWatchService._();

  static const String settingsKey = 'electricity_reminder';
  static const String stateKey = 'electricity_reminder_state';
  static const String _channelId = 'electricity_reminder';

  /// 通知 id 高位沿用 0x6000xxxx，避开上课提醒与拓展通知。
  static const int notifyId = 0x60000010;

  static const double minLowBalanceYuan = 0.01;
  static const double maxLowBalanceYuan = 1000;
  static const double minWarnDaysLeft = 1;
  static const double maxWarnDaysLeft = 365;

  static double get defaultLowBalanceYuan => _positiveOr(
    PluginConfig.doubleOf(kCoreTextId, 'electricity.lowBalanceYuan', 10),
    10,
  );

  static double get defaultWarnDaysLeft => _positiveOr(
    PluginConfig.doubleOf(kCoreTextId, 'electricity.warnDaysLeft', 5),
    5,
  );

  static int get usageWindowDays {
    final v = PluginConfig.intOf(kCoreTextId, 'electricity.usageWindowDays', 7);
    return v > 0 ? v : 7;
  }

  static int get minForecastHours {
    final v = PluginConfig.intOf(
      kCoreTextId,
      'electricity.minForecastHours',
      24,
    );
    return v > 0 ? v : 24;
  }

  static double _positiveOr(double v, double fallback) =>
      v.isFinite && v > 0 ? v : fallback;

  ElectricityReminderSettings _settings = ElectricityReminderSettings(
    enabled: false,
    lowBalanceYuan: defaultLowBalanceYuan,
    warnDaysLeft: defaultWarnDaysLeft,
  );
  _ReminderState _state = const _ReminderState();
  bool _loaded = false;
  Future<void>? _loading;

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _ready = false;

  ElectricityReminderSettings get settings => _settings;
  bool get enabled => _settings.enabled;
  DateTime? get lastCheckAt => _state.lastCheckAt;
  double? get lastBalance => _state.lastBalance;
  double? get lastDaysLeft => _state.lastDaysLeft;
  String? get lastError => _state.lastError;
  bool? get lastLowBalance => _state.lowBalance;
  bool? get lastLowDays => _state.lowDays;

  /// 偏好与上次检查状态是否已读回；未读完前页面不能拿默认阈值展示或评估。
  bool get isLoaded => _loaded;

  /// 读取设置与上次检查状态（幂等，主 isolate 与后台 isolate 各一份）。
  /// 并发调用共用同一次读取，避免第二个调用者拿到还没读完的默认设置。
  Future<void> ensureLoaded() => load();

  Future<void> load() {
    if (_loaded) return Future.value();
    return _loading ??= _load();
  }

  Future<void> _load() async {
    try {
      final sp = await SharedPreferences.getInstance();
      _settings = _decodeSettings(sp.getString(settingsKey));
      _state = _decodeState(sp.getString(stateKey));
    } catch (e) {
      debugPrint('[电费提醒] 读取设置失败：$e');
    }
    _loaded = true;
    _loading = null;
    notifyListeners();
  }

  /// 测试用：清空单例内存状态（每个用例重新 load）。
  @visibleForTesting
  void resetForTest() {
    _loaded = false;
    _loading = null;
    _ready = false;
    _settings = ElectricityReminderSettings(
      enabled: false,
      lowBalanceYuan: defaultLowBalanceYuan,
      warnDaysLeft: defaultWarnDaysLeft,
    );
    _state = const _ReminderState();
  }

  ElectricityReminderSettings _decodeSettings(String? raw) {
    Map<String, dynamic>? j;
    if (raw != null && raw.isNotEmpty) {
      try {
        final v = jsonDecode(raw);
        if (v is Map) j = v.cast<String, dynamic>();
      } catch (_) {}
    }
    final low = asDouble(j?['lowBalanceYuan']);
    final warn = asDouble(j?['warnDaysLeft']);
    return ElectricityReminderSettings(
      enabled: j?['enabled'] == true,
      lowBalanceYuan:
          low != null &&
              low.isFinite &&
              low >= minLowBalanceYuan &&
              low <= maxLowBalanceYuan
          ? low
          : defaultLowBalanceYuan,
      warnDaysLeft:
          warn != null &&
              warn.isFinite &&
              warn >= minWarnDaysLeft &&
              warn <= maxWarnDaysLeft &&
              warn == warn.roundToDouble()
          ? warn
          : defaultWarnDaysLeft,
    );
  }

  _ReminderState _decodeState(String? raw) {
    if (raw == null || raw.isEmpty) return const _ReminderState();
    try {
      final v = jsonDecode(raw);
      if (v is! Map) return const _ReminderState();
      final j = v.cast<String, dynamic>();
      return _ReminderState(
        alertedBalance: j['alertedBalance'] == true,
        alertedDays: j['alertedDays'] == true,
        signature: '${j['signature'] ?? ''}',
        dorm: '${j['dorm'] ?? ''}',
        lastCheckAt: DateTime.tryParse('${j['lastCheckAt'] ?? ''}'),
        lastBalance: asDouble(j['lastBalance']),
        lastDaysLeft: asDouble(j['lastDaysLeft']),
        lastError: j['lastError']?.toString(),
        lowBalance: j['lowBalance'] is bool ? j['lowBalance'] as bool : null,
        lowDays: j['lowDays'] is bool ? j['lowDays'] as bool : null,
      );
    } catch (_) {
      return const _ReminderState();
    }
  }

  Future<void> _saveSettings() async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(settingsKey, jsonEncode(_settings.toJson()));
  }

  Future<void> _saveState() async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(stateKey, jsonEncode(_state.toJson()));
  }

  Future<void> _applySettings(ElectricityReminderSettings next) async {
    _settings = next;
    // 开关/阈值变了就重新武装，下次检查若仍低会再提醒一次。
    _state = _state.copyWith(
      alertedBalance: false,
      alertedDays: false,
      signature: '',
    );
    await _saveSettings();
    await _saveState();
    notifyListeners();
  }

  /// 打开提醒：Android 13+ 先申请通知权限；拒绝或初始化失败则保持关闭。
  Future<ElectricityEnableResult> enable() async {
    await load();
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      await _initNotifyPlugin();
      if (!_ready) return ElectricityEnableResult.initFailed;
      try {
        final android = _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();
        final granted = await android?.requestNotificationsPermission();
        if (granted == false) return ElectricityEnableResult.permissionDenied;
      } catch (e) {
        debugPrint('[电费提醒] 申请通知权限失败：$e');
        return ElectricityEnableResult.permissionDenied;
      }
    }
    await _applySettings(_settings.copyWith(enabled: true));
    return ElectricityEnableResult.ok;
  }

  Future<void> disable() async {
    await load();
    await _applySettings(_settings.copyWith(enabled: false));
  }

  /// 保存阈值；非法（NaN / Infinity / 越界 / 天数非整数）返回 false 且不改设置。
  Future<bool> updateThresholds({
    required double lowBalanceYuan,
    required double warnDaysLeft,
  }) async {
    await load();
    if (!lowBalanceYuan.isFinite ||
        lowBalanceYuan < minLowBalanceYuan ||
        lowBalanceYuan > maxLowBalanceYuan) {
      return false;
    }
    if (!warnDaysLeft.isFinite ||
        warnDaysLeft < minWarnDaysLeft ||
        warnDaysLeft > maxWarnDaysLeft ||
        warnDaysLeft != warnDaysLeft.roundToDouble()) {
      return false;
    }
    await _applySettings(
      _settings.copyWith(
        lowBalanceYuan: lowBalanceYuan,
        warnDaysLeft: warnDaysLeft,
      ),
    );
    return true;
  }

  /// 后台检查或「立即检查」用：自行查询余额与历史后评估。
  Future<ElectricityCheckResult> checkNow() async {
    await load();
    if (!_settings.enabled) return const ElectricityCheckResult(skipped: true);
    if (AppState.I.demo) return const ElectricityCheckResult(skipped: true);
    if (await _pluginDisabled()) {
      return const ElectricityCheckResult(skipped: true);
    }
    try {
      final sp = await SharedPreferences.getInstance();
      final records = readElectricityHistory(sp);
      DateTime? lastTime;
      for (final r in records) {
        final t = parseHistoryTime(r['time']);
        if (t != null && (lastTime == null || t.isAfter(lastTime))) {
          lastTime = t;
        }
      }
      final now = DateTime.now();
      final needRecord =
          lastTime == null ||
          lastTime.year != now.year ||
          lastTime.month != now.month ||
          lastTime.day != now.day;
      final r = await ApiClient.I.electricityQuery(recordHistory: needRecord);
      final rawData = r['data'];
      final data = rawData is Map ? rawData.cast<String, dynamic>() : null;
      var history = const <Map<String, dynamic>>[];
      try {
        final h = await ApiClient.I.electricityHistory(days: usageWindowDays);
        history = ((h['records'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => e.cast<String, dynamic>())
            .toList();
      } catch (_) {
        // 历史拉不到只影响「预计可用时间」，余额阈值提醒仍然有效。
      }
      return evaluate(data: data, history: history);
    } catch (e) {
      _state = _state.copyWith(
        lastCheckAt: DateTime.now(),
        lastError: e is ApiError ? e.message : e.toString(),
      );
      await _saveState();
      notifyListeners();
      return ElectricityCheckResult(error: _state.lastError);
    }
  }

  /// 评估当前数据并（可选）发通知。[deliver] 仅测试注入用。
  Future<ElectricityCheckResult> evaluate({
    required Map<String, dynamic>? data,
    required List<Map<String, dynamic>> history,
    DateTime? now,
    bool notify = true,
    Future<bool> Function(String title, String body)? deliver,
  }) async {
    await load();
    final at = now ?? DateTime.now();
    final balance = asDouble(data?['balance']);
    if (balance == null || !balance.isFinite) {
      _state = _state.copyWith(
        lastCheckAt: at,
        lastError: coreT('electricity.watch.noBalance'),
      );
      await _saveState();
      notifyListeners();
      return ElectricityCheckResult(error: _state.lastError);
    }
    final forecast = forecastElectricity(
      data: data,
      history: history,
      now: at,
      windowDays: usageWindowDays,
      minForecastHours: minForecastHours,
    );
    final balanceLow = balance < _settings.lowBalanceYuan;
    final bool? daysLow = forecast == null
        ? null
        : forecast.daysLeft < _settings.warnDaysLeft;
    final dorm = '${data?['dorm'] ?? ''}';
    final signature =
        '${_settings.enabled}|${_settings.lowBalanceYuan}|${_settings.warnDaysLeft}|$dorm';

    var state = _state;
    if (state.signature != signature) {
      state = state.copyWith(alertedBalance: false, alertedDays: false);
    }
    if (!balanceLow) state = state.copyWith(alertedBalance: false);
    if (daysLow == false) state = state.copyWith(alertedDays: false);
    state = state.copyWith(signature: signature, dorm: dorm);

    final shouldNotify =
        _settings.enabled &&
        ((balanceLow && !state.alertedBalance) ||
            (daysLow == true && !state.alertedDays));
    var notified = false;
    String? lastError;
    if (shouldNotify && notify && !AppState.I.demo) {
      final content = notificationContent(
        balance: balance,
        balanceLow: balanceLow,
        forecast: forecast,
        daysLow: daysLow == true,
        now: at,
      );
      final ok = deliver != null
          ? await deliver(content.title, content.body)
          : await _deliverLocal(content.title, content.body);
      if (ok) {
        notified = true;
        state = state.copyWith(
          alertedBalance: balanceLow ? true : state.alertedBalance,
          alertedDays: daysLow == true ? true : state.alertedDays,
        );
        lastError = null;
      } else {
        lastError = coreT('electricity.watch.notificationFailed');
      }
    }
    state = state.copyWith(
      lastCheckAt: at,
      lastBalance: balance,
      lastDaysLeft: forecast?.daysLeft,
      lastError: lastError,
      lowBalance: balanceLow,
      lowDays: daysLow,
    );
    _state = state;
    await _saveState();
    notifyListeners();
    return ElectricityCheckResult(
      balance: balance,
      forecast: forecast,
      balanceLow: balanceLow,
      daysLow: daysLow,
      shouldNotify: shouldNotify,
      notified: notified,
    );
  }

  /// 通知标题与正文（纯函数，便于按当前阈值断言）。
  ElectricityNotificationContent notificationContent({
    required double balance,
    required bool balanceLow,
    required ElectricityForecast? forecast,
    required bool daysLow,
    required DateTime now,
  }) {
    final parts = <String>[];
    if (balanceLow) {
      parts.add(
        coreT('electricity.watch.balanceLow', [
          balance.toStringAsFixed(2),
          _fmtThreshold(_settings.lowBalanceYuan),
        ]),
      );
    }
    if (daysLow && forecast != null && forecast.daysLeft > 0) {
      parts.add(
        coreT('electricity.watch.daysLow', [
          formatElectricityEmptyAt(forecast.emptyAt, now),
          electricityDaysLeftText(forecast.daysLeft),
        ]),
      );
    }
    return ElectricityNotificationContent(
      title: coreT('electricity.watch.title'),
      body: parts.isEmpty
          ? coreT('electricity.watch.daysUnknown')
          : parts.join('；'),
    );
  }

  Future<bool> _deliverLocal(String title, String body) async {
    await _initNotifyPlugin();
    if (!_ready) return false;
    try {
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        final android = _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();
        final allowed = await android?.areNotificationsEnabled();
        if (allowed == false) return false;
      }
      await _plugin.show(
        notifyId,
        title,
        body,
        NotificationDetails(
          android: AndroidNotificationDetails(
            _channelId,
            coreT('electricity.watch.channelName'),
            channelDescription: coreT('electricity.watch.channelDesc'),
            importance: Importance.high,
            priority: Priority.high,
            category: AndroidNotificationCategory.status,
          ),
        ),
      );
      return true;
    } catch (e) {
      debugPrint('[电费提醒] 发通知失败：$e');
      return false;
    }
  }

  Future<void> _initNotifyPlugin() async {
    if (_ready) return;
    try {
      await _plugin.initialize(
        const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        ),
      );
      await _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.createNotificationChannel(
            AndroidNotificationChannel(
              _channelId,
              coreT('electricity.watch.channelName'),
              description: coreT('electricity.watch.channelDesc'),
              importance: Importance.high,
            ),
          );
      _ready = true;
    } catch (e) {
      debugPrint('[电费提醒] 通知插件初始化失败：$e');
    }
  }

  Future<bool> _pluginDisabled() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final disabled = sp.getStringList('plugin_disabled') ?? const <String>[];
      return disabled.contains('electricity');
    } catch (_) {
      return false;
    }
  }
}

/// 后台 isolate 的入口：装好安全存储、登录态、文案与配置后跑一次电费检查。
Future<String> runElectricityWatchInBackground() async {
  SecureStore.I = FlutterSecureStore();
  await AppState.I.load();
  await PluginI18n.load(kCoreTextId, quiet: true);
  await PluginConfig.load(kCoreTextId, quiet: true);
  final r = await ElectricityWatchService.I.checkNow();
  if (r.error != null) return 'error: ${r.error}';
  if (r.skipped) return 'skipped';
  return 'checked balance=${r.balance} notified=${r.notified}';
}

/// 余额已耗尽时文案。
String electricityDaysLeftText(double daysLeft) {
  if (daysLeft <= 0) return coreT('electricity.watch.usedUp');
  if (daysLeft < 1) return coreT('electricity.watch.lessThanOneDay');
  return coreT('electricity.watch.daysValue', [daysLeft.round()]);
}

/// 预计用完时刻：今天/明天带上 HH:mm，更远只显示月日。
String formatElectricityEmptyAt(DateTime emptyAt, DateTime now) {
  final d = DateTime(emptyAt.year, emptyAt.month, emptyAt.day);
  final n = DateTime(now.year, now.month, now.day);
  final diff = d.difference(n).inDays;
  final hm =
      '${emptyAt.hour.toString().padLeft(2, '0')}:${emptyAt.minute.toString().padLeft(2, '0')}';
  if (diff == 0) return coreT('electricity.watch.today', [hm]);
  if (diff == 1) return coreT('electricity.watch.tomorrow', [hm]);
  if (diff < 0) return coreT('electricity.watch.usedUp');
  return coreT('electricity.watch.date', [emptyAt.month, emptyAt.day]);
}

String _fmtThreshold(double v) =>
    v == v.roundToDouble() ? v.round().toString() : v.toString();

@immutable
class _ReminderState {
  const _ReminderState({
    this.alertedBalance = false,
    this.alertedDays = false,
    this.signature = '',
    this.dorm = '',
    this.lastCheckAt,
    this.lastBalance,
    this.lastDaysLeft,
    this.lastError,
    this.lowBalance,
    this.lowDays,
  });

  final bool alertedBalance;
  final bool alertedDays;
  final String signature;
  final String dorm;
  final DateTime? lastCheckAt;
  final double? lastBalance;
  final double? lastDaysLeft;
  final String? lastError;
  final bool? lowBalance;
  final bool? lowDays;

  _ReminderState copyWith({
    bool? alertedBalance,
    bool? alertedDays,
    String? signature,
    String? dorm,
    DateTime? lastCheckAt,
    double? lastBalance,
    Object? lastDaysLeft = _keep,
    Object? lastError = _keep,
    bool? lowBalance,
    bool? lowDays,
  }) => _ReminderState(
    alertedBalance: alertedBalance ?? this.alertedBalance,
    alertedDays: alertedDays ?? this.alertedDays,
    signature: signature ?? this.signature,
    dorm: dorm ?? this.dorm,
    lastCheckAt: lastCheckAt ?? this.lastCheckAt,
    lastBalance: lastBalance ?? this.lastBalance,
    lastDaysLeft: identical(lastDaysLeft, _keep)
        ? this.lastDaysLeft
        : lastDaysLeft as double?,
    lastError: identical(lastError, _keep)
        ? this.lastError
        : lastError as String?,
    lowBalance: lowBalance ?? this.lowBalance,
    lowDays: lowDays ?? this.lowDays,
  );

  Map<String, dynamic> toJson() => {
    'alertedBalance': alertedBalance,
    'alertedDays': alertedDays,
    'signature': signature,
    'dorm': dorm,
    'lastCheckAt': lastCheckAt?.toIso8601String(),
    'lastBalance': lastBalance,
    'lastDaysLeft': lastDaysLeft,
    'lastError': lastError,
    'lowBalance': lowBalance,
    'lowDays': lowDays,
  };
}

const Object _keep = Object();
