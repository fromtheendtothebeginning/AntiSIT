import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'package:campus_core/campus_core.dart';

import 'reminder_text.dart';

/// 「上课提醒」插件的 id；用字面量而不是 import 插件文件（插件可删，服务是基础设施）。
/// 课表页要用它判断「提醒按钮该不该出现」，所以是公开的。
const String reminderPluginId = PluginIds.reminder;

/// 一条待排期的上课提醒（纯数据，便于单测）。
@immutable
class ClassReminder {
  const ClassReminder({
    required this.id,
    required this.at,
    this.course,
    this.event,
  }) : assert(course != null || event != null, 'course or event');

  final int id; // 通知 id（按课次去重、稳定）
  final DateTime at; // 提前 leadMinutes 的本机时刻

  /// 课程提醒；与 [event] 二选一。
  final TtCourse? course;

  /// 日程 / 考试提醒；与 [course] 二选一。
  final TtEvent? event;

  bool get isEvent => event != null;
  String get title => course?.name ?? event?.name ?? '';
  String get place => course?.place ?? event?.place ?? '';

  /// 日程备注（课程没有）：日程提醒的正文要把备注一起带上。
  String get note => event?.note ?? '';

  /// 开始时刻（分钟）：课程看小节，日程看它自己的 HH:MM。
  int get startMinutes => course != null
      ? ClassReminderService.classStartMinutes(course!)
      : ClassReminderService.hhmm(event!.start);

  @override
  bool operator ==(Object other) =>
      other is ClassReminder && other.id == id && other.at == at;

  @override
  int get hashCode => Object.hash(id, at);
}

/// 上课提醒：把课表里的每节课换算成「上课前 N 分钟」的本地定时通知。
/// 用本地通知而非后台轮询：系统闹钟到点拉起，App 被杀 / 在后台 / 断网都能弹。
/// 排期在每次打开 App、课表改动后重排（幂等覆盖），重启后由 ScheduledNotificationBootReceiver 恢复。
class ClassReminderService extends ChangeNotifier {
  ClassReminderService._();
  static final ClassReminderService I = ClassReminderService._();

  static const String _spKey = 'class_reminder_on';
  static const String _channelId = 'class_reminder';
  static String get _channelName => rt('service.title');
  static String get _channelDesc => rt('service.channelName');

  /// 提前分钟数（需求：上课前 15 分钟）。
  static int get leadMinutes =>
      PluginConfig.intOf('plugin_reminder', 'leadMinutes', 15);

  /// 一次最多排多少条（每学期 20 周 × 每周若干节，够覆盖未来一个多月；避免排期过多）。
  static const int maxScheduled = 64;

  /// 排期最远看多少天（超出不排，下次打开 App 再补）。
  static int get horizonDays =>
      PluginConfig.intOf('plugin_reminder', 'horizonDays', 30);

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _enabled = false;
  bool _ready = false;
  bool _timeZonesReady = false;

  bool get enabled => _enabled;

  /// 读记在 SharedPreferences 里的开关（只有通知一件事要存，不动 AppState 的结构）。
  Future<void> loadEnabled() async {
    final sp = await SharedPreferences.getInstance();
    final enabled = sp.getBool(_spKey) ?? false;
    if (enabled == _enabled) return;
    _enabled = enabled;
    notifyListeners();
  }

  Future<void> _setEnabled(bool v) async {
    _enabled = v;
    final sp = await SharedPreferences.getInstance();
    await sp.setBool(_spKey, v);
    notifyListeners();
  }

  /// 单次课的开始时刻（含日期）。[startDate] 为第 1 周周一（yyyy-MM-dd）。
  static DateTime? classStart(String startDate, int week, TtCourse c) {
    final start = DateTime.tryParse(startDate);
    if (start == null) return null;
    final day = dateOfWeekWeek(start, week, c.day);
    final hhmm = classStartMinutes(c);
    return day.add(Duration(minutes: hhmm));
  }

  static DateTime dateOfWeekWeek(DateTime startDate, int week, int dayIndex) =>
      DateTime(
        startDate.year,
        startDate.month,
        startDate.day,
      ).add(Duration(days: (week - 1) * 7 + dayIndex));

  /// 该课在第 [week] 周是否开课（周次范围 + 单双周）。
  static bool meetsIn(TtCourse c, int week) {
    if (week < c.weekStart || week > c.weekEnd) return false;
    return switch (c.weekType) {
      'odd' => week.isOdd,
      'even' => week.isEven,
      _ => true,
    };
  }

  /// 该课的上课时刻（分钟）：读课表当前生效的作息，用户改过作息提醒就跟着变。
  static int classStartMinutes(TtCourse c) {
    if (c is TtLesson) return c.startMin;
    final starts = TimetableStore.slotStarts;
    if (starts.isEmpty) return 0;
    return hhmm(starts[c.slotStart.clamp(0, starts.length - 1)]);
  }

  /// 生成 [from, from+horizonDays) 内未到期的提醒，按时间升序，最多 [maxScheduled] 条；
  /// 多学期重复收录的课按「名称 + 时刻」去重。
  /// 排期按调休换算后的实际上课日走（与课表页同规则）：off 不排，follow 按被借星期的课表排。
  static List<ClassReminder> plan(
    TimetableStore store,
    DateTime from, {
    int? leadMinutes,
    int? horizonDays,
    int? maxScheduled,
  }) {
    // 可调参数从配置读（缺省值见 assets/config.json）：默认值不能写成 const，
    // 所以用 null 表示「没传，取当前的配置值」。
    final lead = leadMinutes ?? ClassReminderService.leadMinutes;
    final horizon = horizonDays ?? ClassReminderService.horizonDays;
    final maxCount = maxScheduled ?? ClassReminderService.maxScheduled;
    final until = from.add(Duration(days: horizon));
    final out = <ClassReminder>[];
    final seen = <String>{};
    for (final tt in store.semesters.values) {
      final start = DateTime.tryParse(tt.startDate);
      if (start == null || tt.weekCount <= 0) continue;
      final courses = ttProjectLessons(tt);
      for (var w = 1; w <= tt.weekCount; w++) {
        for (var di = 0; di < 7; di++) {
          // 这一天实际按星期几的课表上课；放假（off）返回 null。
          final eff = effectiveDay(tt, w, di);
          if (eff == null) continue;
          for (final c in courses) {
            if (c.name.trim().isEmpty || c.week != w || c.columnDay != di) {
              continue;
            }
            final day = dateOfWeekWeek(start, w, di);
            final at = day
                .add(Duration(minutes: classStartMinutes(c)))
                .subtract(Duration(minutes: lead));
            if (at.isBefore(from) || !at.isBefore(until)) continue;
            final key = '${c.name}|${c.place}|${at.toIso8601String()}';
            if (!seen.add(key)) continue;
            out.add(
              ClassReminder(id: notificationIdFor(c, at), course: c, at: at),
            );
          }
        }
      }
      // 日程 / 考试：单次按那一天排一次；重复日程逐日过 occursOn
      // （每周 / 每两周 / 每月都走同一套），不受调休影响——它是日历事件，不是课。
      // 没写开始时刻的全天日程不排（没有「提前多少分钟」可算）。
      final semester0 = DateTime(start.year, start.month, start.day);
      final semesterEnd = semester0.add(
        Duration(days: tt.weekCount.clamp(1, 60) * 7 - 1),
      );
      for (final e in tt.events) {
        if (e.name.trim().isEmpty) continue;
        DateTime atOf(DateTime day) {
          // 自定义重复：当天命中哪一段，就按那一段的开始时刻提醒。
          final startText = e.isCustomRepeat
              ? (e.segmentOn(day, semesterStart: semester0)?.start ?? '')
              : e.start;
          final sm = hhmm(startText);
          if (sm < 0) return DateTime.fromMicrosecondsSinceEpoch(0);
          return day
              .add(Duration(minutes: sm))
              .subtract(Duration(minutes: lead));
        }

        if (!e.isRepeating && hhmm(e.start) < 0) continue;
        if (!e.isRepeating) {
          final d = DateTime.tryParse(e.date);
          if (d != null) {
            final at = atOf(DateTime(d.year, d.month, d.day));
            if (at.isBefore(from) || !at.isBefore(until)) continue;
            final key = '${e.name}|${e.place}|${at.toIso8601String()}';
            if (!seen.add(key)) {
              continue;
            }
            out.add(
              ClassReminder(
                id: notificationIdForEvent(e, at),
                at: at,
                event: e,
              ),
            );
          }
          continue;
        }
        // 只扫「排期窗口 ∩ 学期」这段日子，重复日程一天一天判
        final firstDay = from.isBefore(semester0) ? semester0 : from;
        final lastDay = until.isAfter(semesterEnd) ? semesterEnd : until;
        var day = DateTime(firstDay.year, firstDay.month, firstDay.day);
        while (!day.isAfter(lastDay)) {
          if (e.occursOn(day, semesterStart: semester0)) {
            final at = atOf(day);
            if (at.year <= 1970) {
              day = day.add(const Duration(days: 1));
              continue;
            }
            if (!at.isBefore(from) && at.isBefore(until)) {
              if (seen.add('${e.name}|${e.place}|${at.toIso8601String()}')) {
                out.add(
                  ClassReminder(
                    id: notificationIdForEvent(e, at),
                    at: at,
                    event: e,
                  ),
                );
              }
            }
          }
          day = day.add(const Duration(days: 1));
        }
      }
    }
    out.sort((a, b) => a.at.compareTo(b.at));
    return out.length > maxCount ? out.sublist(0, maxCount) : out;
  }

  /// 第 [week] 周第 [dayIndex] 列（0=周一）实际按星期几上课；调休放假返回 null。
  /// 与课表页 _colEffDay 同规则，两边必须一致。
  static int? effectiveDay(SemesterTt tt, int week, int dayIndex) {
    if (tt.startDate.isEmpty) return dayIndex;
    final iso = TimetableStore.iso(
      TimetableStore.dateOfWeekDay(tt.startDate, week, dayIndex),
    );
    for (final a in tt.adjustments) {
      if (a.date != iso) continue;
      return a.type == 'off' ? null : a.day;
    }
    return dayIndex;
  }

  static int notificationIdFor(TtCourse c, DateTime at) =>
      _hash('${c.name}|${c.day}|${c.slotStart}|${at.toIso8601String()}');

  /// 日程的排期 id：按「名称 + 日期/重复规则 + 时刻」定，重排时稳定、不同场次不撞。
  static int notificationIdForEvent(TtEvent e, DateTime at) => _hash(
    '${e.name}|${e.date}|${e.day}|${e.start}|'
    '${e.repeat}|${e.repeatStart}|${at.toIso8601String()}',
  );

  static int _hash(String s) {
    var h = 17;
    for (final unit in s.codeUnits) {
      h = (h * 31 + unit) & 0x3fffffff;
    }
    return h;
  }

  /// 初始化插件（幂等）。失败只记日志，不让提醒功能影响启动。
  Future<void> init() async {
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
              _channelName,
              description: _channelDesc,
              importance: Importance.high,
            ),
          );
      _ready = true;
    } catch (e) {
      debugPrint('[上课提醒] 通知插件初始化失败：$e');
    }
  }

  /// 本机时区：优先设备时区名，取不到就按当前 UTC 偏移量匹配等价时区。
  /// 中国固定 +08:00、无夏令时，偏移量足够准确。
  static tz.Location _localLocation() {
    final name = DateTime.now().timeZoneName;
    for (final candidate in [name, if (name == 'CST') 'Asia/Shanghai']) {
      try {
        return tz.getLocation(candidate);
      } catch (_) {}
    }
    final offset = DateTime.now().timeZoneOffset;
    for (final l in tz.timeZoneDatabase.locations.values) {
      if (l.currentTimeZone.offset == offset.inMilliseconds) return l;
    }
    debugPrint('[上课提醒] 设备时区 "$name" 不可识别，按 UTC 处理（提醒时刻可能偏移）');
    return tz.getLocation('UTC');
  }

  /// 重新排期：清空本 App 排过的通知，再按当前课表排未来 [horizonDays] 天的提醒。
  /// 课表还没读出来时不能清空：那次 plan() 为空，「清空 + 排 0 条」会删光用户已排好的提醒，
  /// 而之后只有「保存课表」才重排，于是不刷新课表的那次启动之后提醒就再也不来了。
  Future<void> reschedule() async {
    await init();
    if (!_ready) return;
    try {
      // 关闭时只清旧排期，跳过未来一个月的课程计算。
      final pluginEnabled = PluginRegistry.I.isEnabled(reminderPluginId);
      final planned = _enabled && pluginEnabled
          ? plan(TimetableStore.instance, DateTime.now())
          : const <ClassReminder>[];
      // 「不通知 / 流体云通知」模式下课程提醒由别人接管：这里只留日程与考试，避免重复弹。
      // 模式存在 AppState 里，本包不依赖那个插件包，直接比字符串。
      final reminders = forMode(planned, AppState.I.courseNotifyMode);
      final action = actionFor(
        enabled: _enabled,
        pluginEnabled: pluginEnabled,
        storeHasSemesters: TimetableStore.instance.semesters.isNotEmpty,
        planned: reminders.length,
      );
      if (action == ReminderAction.skip) {
        debugPrint('[上课提醒] 课表尚未读出来，保留现有排期不动');
        return;
      }
      // 只有真正创建定时通知才用得到完整时区库。在撤销旧闹钟前完成初始化。
      if (reminders.isNotEmpty && !_timeZonesReady) {
        tzdata.initializeTimeZones();
        tz.setLocalLocation(_localLocation());
        _timeZonesReady = true;
      }
      await _plugin.cancelAll();
      if (action == ReminderAction.clearOnly || reminders.isEmpty) return;
      // 精确闹钟（setExactAndAllowWhileIdle）在未授权机型上会直接抛异常、导致一条都排不上，
      // 所以先探一次权限，不允许就降级成不精确闹钟——差几分钟，但提醒能到。
      final mode = await _scheduleMode();
      for (final r in reminders) {
        await _plugin.zonedSchedule(
          r.id,
          '${r.title} ${rt(r.isEvent ? 'service.titleEvent' : 'service.titleClass')}',
          body(r, leadMinutes),
          tz.TZDateTime.from(r.at, tz.local),
          NotificationDetails(
            android: AndroidNotificationDetails(
              _channelId,
              _channelName,
              channelDescription: _channelDesc,
              importance: Importance.high,
              priority: Priority.high,
              category: AndroidNotificationCategory.reminder,
            ),
          ),
          androidScheduleMode: mode,
        );
      }
      debugPrint(
        '[上课提醒] 已排期 ${reminders.length} 条（未来 $horizonDays 天，'
        '${mode == AndroidScheduleMode.exactAllowWhileIdle ? '精确' : '不精确'}闹钟）',
      );
    } catch (e) {
      // 排期异常不让提醒功能炸掉页面。
      debugPrint('[上课提醒] 排期失败：$e');
    }
  }

  /// 按课程通知方式过滤要排的提醒：只有「弹窗通知」模式才排课程；
  /// 「不通知 / 流体云通知」只留日程与考试，课程那一路交给对应模式处理。
  @visibleForTesting
  static List<ClassReminder> forMode(List<ClassReminder> all, String mode) =>
      mode == 'popup'
      ? all
      : [
          for (final r in all)
            if (r.course == null) r,
        ];

  /// 这次 [reschedule] 该做什么——纯函数，rule 越直白越好测。
  @visibleForTesting
  static ReminderAction actionFor({
    required bool enabled,
    required bool pluginEnabled,
    required bool storeHasSemesters,
    required int planned,
  }) {
    // 关掉开关、或插件被停用 / 从清单删掉 → 只清空。
    if (!enabled || !pluginEnabled) return ReminderAction.clearOnly;
    // 课表还没读出来（store 里一个学期都没有）：清空等于把用户已排好的提醒删光，
    // 且当场排不出新的。宁可什么都不做——store.load() 完会再调一次。
    if (!storeHasSemesters && planned == 0) return ReminderAction.skip;
    return ReminderAction.reschedule;
  }

  /// 能否用精确闹钟；取不到（非 Android / 插件不支持）时按不能处理，宁可不精确也别排不上。
  Future<AndroidScheduleMode> _scheduleMode() async {
    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      final ok = await android?.canScheduleExactNotifications();
      if (ok == true) return AndroidScheduleMode.exactAllowWhileIdle;
    } catch (e) {
      debugPrint('[上课提醒] 精确闹钟权限探活失败，改用不精确闹钟：$e');
    }
    return AndroidScheduleMode.inexactAllowWhileIdle;
  }

  /// 通知正文：「HH:MM 上课 / 开始 · 地点 · 备注（N 分钟后）」，日程的备注也要带上。
  /// 公开供测试同源断言。
  static String body(ClassReminder r, int lead) {
    final extra = [
      if (r.place.isNotEmpty) r.place,
      if (r.note.isNotEmpty) r.note,
    ].join(' · ');
    return rt('service.body', [
      _hhmm(r.startMinutes),
      rt(r.isEvent ? 'service.startWord' : 'service.classWord'),
      extra.isEmpty ? '' : ' · $extra',
      lead,
    ]);
  }

  static String _hhmm(int minutes) =>
      '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';

  /// 'HH:MM' → 分钟；空串 / 解析不出返回 -1。
  static int hhmm(String v) {
    final p = v.trim().split(':');
    if (p.length != 2) return -1;
    final h = int.tryParse(p[0]);
    final m = int.tryParse(p[1]);
    if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) return -1;
    return h * 60 + m;
  }

  /// 打开提醒：Android 13+ 需要通知权限，精确闹钟在部分机型需要用户授权。
  /// 返回 null 表示成功，否则返回要展示给用户的提示。
  Future<String?> enable() async {
    await init();
    if (!_ready) return rt('service.initFailed');
    AndroidFlutterLocalNotificationsPlugin? android;
    try {
      android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
    } catch (_) {}
    try {
      final granted = await android?.requestNotificationsPermission();
      if (granted == false) {
        return rt('service.noPermission');
      }
      final canExact = await android?.canScheduleExactNotifications();
      if (canExact == false) {
        await android?.requestExactAlarmsPermission();
        final after = await android?.canScheduleExactNotifications();
        if (after == false) {
          await _setEnabled(true);
          await reschedule();
          return rt('service.noExactAlarm') + rt('service.exactAlarmHint');
        }
      }
    } catch (e) {
      debugPrint('[上课提醒] 权限申请异常：$e');
    }
    await _setEnabled(true);
    await reschedule();
    return null;
  }

  /// 关闭提醒：清掉已排期的通知。
  Future<void> disable() async {
    await _setEnabled(false);
    await reschedule();
  }

  /// 跳设置页用的通道（原生侧见 android/.../MainActivity.kt）。非 Android 恒为 null。
  static const _systemChannel = MethodChannel('antisit/system');

  /// 提醒自检：能弹出还依赖通知权限、精确闹钟、后台不被省电策略掐死；探测失败一律返回 null。
  /// 这里不初始化通知插件：查权限只走平台实现，而 initialize() 在测试环境会挂住。
  Future<ReminderHealth> health() async {
    AndroidFlutterLocalNotificationsPlugin? android;
    try {
      // 测试 / 桌面端没有注册平台实现，这个 getter 自己会抛，所以它也得在 try 里。
      android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
    } catch (_) {}
    bool? notifications;
    bool? exact;
    bool? battery;
    try {
      notifications = await android?.areNotificationsEnabled();
    } catch (_) {}
    try {
      exact = await android?.canScheduleExactNotifications();
    } catch (_) {}
    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        battery = await _systemChannel.invokeMethod<bool>(
          'isIgnoringBatteryOptimizations',
        );
      }
    } catch (_) {}
    return ReminderHealth(
      notifications: notifications,
      exactAlarm: exact,
      batteryUnrestricted: battery,
      planned: plan(TimetableStore.instance, DateTime.now()).length,
    );
  }

  /// 去系统里允许「精确闹钟」（Android 12+；部分机型必须用户手动开）。
  Future<void> openExactAlarmSettings() async {
    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      await android?.requestExactAlarmsPermission();
    } catch (e) {
      debugPrint('[上课提醒] 打开精确闹钟设置失败：$e');
    }
  }

  /// 去系统里把通知打开（被拒过之后只能从设置页开）。返回 false = 这个 ROM 没有对应页面。
  Future<bool> openNotificationSettings() =>
      _openSystem('openNotificationSettings');

  /// 去「电池优化」列表页，把本 App 设为不优化。
  Future<bool> openBatterySettings() =>
      _openSystem('openBatteryOptimizationSettings');

  /// 去应用信息页（各家 ROM 的省电策略 / 自启动开关都在这里）。
  Future<bool> openAppInfoSettings() => _openSystem('openAppInfoSettings');

  Future<bool> _openSystem(String method) async {
    if (defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return await _systemChannel.invokeMethod<bool>(method) ?? false;
    } catch (e) {
      debugPrint('[上课提醒] 打开系统设置页失败（$method）：$e');
      return false;
    }
  }
}

/// [ClassReminderService.reschedule] 的三种打算。
enum ReminderAction {
  /// 什么都不做：还不能判断（课表还没读出来），别把已有排期清掉。
  skip,

  /// 只清空：提醒被关掉，或「上课提醒」插件被停用 / 从清单删掉。
  clearOnly,

  /// 清空后按当前课表重排。
  reschedule,
}

/// 上课提醒的「能不能真的弹出来」自检结果。
/// 每项 null = 该平台没有这个概念 / 这次没探测出来。
@immutable
class ReminderHealth {
  const ReminderHealth({
    this.notifications,
    this.exactAlarm,
    this.batteryUnrestricted,
    this.planned = 0,
  });

  /// 通知权限（Android 13+ 需用户授权）。
  final bool? notifications;

  /// 能否用精确闹钟（Android 12+；不允许就只能用不精确闹钟，可能晚几分钟）。
  final bool? exactAlarm;

  /// 是否已被排除在电池优化之外（false = 省电策略可能在后台掐掉提醒）。
  final bool? batteryUnrestricted;

  /// 按当前课表，未来 [ClassReminderService.horizonDays] 天会排多少条提醒。
  final int planned;

  /// 三项都没问题。
  bool get allGood =>
      notifications != false &&
      exactAlarm != false &&
      batteryUnrestricted != false;

  /// 需要用户去系统里处理的项数（探测不到的项不算，那不是问题）。
  int get issueCount => [
    notifications == false,
    exactAlarm == false,
    batteryUnrestricted == false,
  ].where((bad) => bad).length;

  /// 摘要用的第一处问题；都正常返回 null。
  String? get firstIssue {
    if (notifications == false) return rt('health.noNotify');
    if (exactAlarm == false) return rt('health.noExactAlarm');
    if (batteryUnrestricted == false) return rt('health.backgroundRestricted');
    return null;
  }
}
