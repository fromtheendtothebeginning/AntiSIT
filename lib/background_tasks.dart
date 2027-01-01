import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:workmanager/workmanager.dart';

import 'package:campus_core/campus_core.dart';
import 'android_startup_preferences.dart';

/// 两种提醒共用一个 WorkManager 周期任务，在主页首帧后按开关排期。
/// 目前承担两件事：二课新活动检查与宿舍电费低余额提醒。
///
/// 只在 Android 上真正跑（iOS 的周期任务由系统按使用习惯调度，本项目没发 iOS 包）；
/// 桌面端没有 WorkManager，注册与检查都直接跳过。
const String activityWatchTaskName = 'antisit.activity_watch';
const String activityWatchUniqueName = 'antisit.activity_watch';

/// 每小时间隔（系统允许的最小值是 15 分钟，我们按需求取 1 小时）。
const Duration activityWatchInterval = Duration(hours: 1);

/// 后台调度是否可用：真机 Android 才有 WorkManager，测试与桌面端一律不装。
bool get backgroundTasksSupported => !kIsWeb && Platform.isAndroid;

/// WorkManager 的回调调度器：必须放在顶层并打上 entry-point 标注，
/// 后台 isolate 靠回调句柄找到它（不能做成闭包，闭包进不了后台进程）。
@pragma('vm:entry-point')
void backgroundCallbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    installStartupPreferences();
    if (task == activityWatchTaskName) await runReminderChecks();
    // 业务失败不让系统无限重试同一轮。
    return true;
  });
}

bool get _watchActivities {
  final rule = ActivityWatchService.I.rule;
  return rule.enabled && rule.categoryCount > 0;
}

/// 旧版本的排期可能在冷启动时已到期。先检查本机开关，避免无事可做的
/// 后台 isolate 和前台同时初始化安全存储、解密会话、读取缓存。
Future<void> runReminderChecks() async {
  try {
    await ActivityWatchService.I.ensureLoaded();
    if (_watchActivities) {
      final summary = await runActivityWatchInBackground();
      debugPrint('[后台] 二课活动检查：$summary');
    }
  } catch (e, s) {
    debugPrint('[后台] 二课活动检查失败：$e\n$s');
  }
  try {
    await ElectricityWatchService.I.ensureLoaded();
    if (ElectricityWatchService.I.enabled) {
      final summary = await runElectricityWatchInBackground();
      debugPrint('[后台] 电费提醒检查：$summary');
    }
  } catch (e, s) {
    debugPrint('[后台] 电费提醒检查失败：$e\n$s');
  }
}

/// 进程内只监听一次。两种提醒都关掉时也要撤销旧版本留下的排期。
class ReminderSchedule {
  ReminderSchedule(this._apply);

  final Future<void> Function(bool enabled) _apply;
  bool? _scheduled;
  Future<void> _pending = Future.value();
  Future<void> get settled => _pending;

  Future<void> start() async {
    await Future.wait([
      ActivityWatchService.I.ensureLoaded(),
      ElectricityWatchService.I.ensureLoaded(),
    ]);
    ActivityWatchService.I.addListener(_sync);
    ElectricityWatchService.I.addListener(_sync);
    _sync();
    await _pending;
  }

  void _sync() {
    final needed = _watchActivities || ElectricityWatchService.I.enabled;
    if (_scheduled == needed) return;
    _scheduled = needed;
    // 用户快速切换时，上一轮注册必须在下一轮撤销之前结束。
    _pending = _pending.then((_) => _apply(needed)).catchError((Object e) {
      if (_scheduled == needed) _scheduled = null;
      debugPrint('[后台] 更新定时任务失败：$e');
    });
  }

  void dispose() {
    ActivityWatchService.I.removeListener(_sync);
    ElectricityWatchService.I.removeListener(_sync);
  }
}

final _schedule = ReminderSchedule(_applySchedule);
Future<void>? _starting;

Future<void> startBackgroundTasks() async {
  if (!backgroundTasksSupported) return;
  try {
    await (_starting ??= _schedule.start());
  } catch (e) {
    _starting = null;
    debugPrint('[后台] 读取提醒开关失败：$e');
  }
}

Future<void> _applySchedule(bool enabled) async {
  if (!enabled) {
    await Workmanager().cancelByUniqueName(activityWatchUniqueName);
    return;
  }
  await Workmanager().initialize(backgroundCallbackDispatcher);
  await Workmanager().registerPeriodicTask(
    activityWatchUniqueName,
    activityWatchTaskName,
    frequency: activityWatchInterval,
    initialDelay: const Duration(minutes: 3),
    constraints: Constraints(requiresBatteryNotLow: true),
    existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
  );
  debugPrint('[后台] 已注册每 ${activityWatchInterval.inMinutes} 分钟一次的提醒检查');
}
