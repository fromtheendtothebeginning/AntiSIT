import 'dart:async';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/widgets.dart';

import 'course_cloud_text.dart';

/// 课程通知方式（与 [AppState.courseNotifyMode] 的字符串一一对应）。
abstract final class CourseNotifyMode {
  /// 不通知：课程通知全部关闭（日程 / 考试提醒不受影响）。
  static const none = 'none';

  /// 弹窗通知：原有「上课提醒」的系统通知。
  static const popup = 'popup';

  /// 流体云通知：课前亮起常驻倒计时，下课前收起。
  static const cloud = 'cloud';

  static String label(String mode) => switch (mode) {
    none => cc('tile.none'),
    cloud => cc('tile.cloud'),
    _ => cc('tile.popup'),
  };
}

/// 能力实现：课表保存后调它重排流体云（[TimetableStore] 按插件 id 取用）。
class CourseCloudSyncImpl implements CourseCloudCapability {
  const CourseCloudSyncImpl();

  @override
  Future<void> sync() => CourseCloudService.I.sync();
}

/// 「流体云课程通知」的调度中心：算出未来 7 天的课程窗口，整批交给 [FluidCloudCapability] 排期，
/// 其它模式把已排窗口清掉；弹窗模式仍归上课提醒插件，两边靠 [AppState.courseNotifyMode] 互斥。
class CourseCloudService with WidgetsBindingObserver {
  CourseCloudService._();
  static final CourseCloudService I = CourseCloudService._();

  bool _attached = false;

  /// 监听前后台：回到前台时对一次排期——过期的窗口会被清掉，正在上的课补亮。
  void attach() {
    if (_attached) return;
    try {
      WidgetsBinding.instance.addObserver(this);
      _attached = true;
    } catch (_) {
      // 测试环境没有 WidgetsBinding：跳过
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(sync());
  }

  /// 课前多少分钟亮起（与上课提醒一致）；数值在 `assets/config.json`。
  static int get leadMinutes =>
      PluginConfig.intOf(kCourseCloudTextId, 'leadMinutes', 15);

  /// 只排未来这么多天（与上课提醒一致，控制原生闹钟数量）。
  static int get horizonDays =>
      PluginConfig.intOf(kCourseCloudTextId, 'horizonDays', 7);

  /// 最多排多少个窗口。
  static int get maxWindows =>
      PluginConfig.intOf(kCourseCloudTextId, 'maxWindows', 60);

  FluidCloudCapability? get _cloud =>
      PluginRegistry.I.capability<FluidCloudCapability>(PluginIds.fluidCloud);

  ReminderCapability? get _reminder =>
      PluginRegistry.I.capability<ReminderCapability>(PluginIds.reminder);

  /// 按当前模式同步：流体云模式重排窗口，其它模式清空。
  Future<void> sync() async {
    final cloud = _cloud;
    if (cloud == null) return;
    // 启动早期插件先于课表加载：此时 semesters 为空不代表没课，schedule([]) 会清掉
    // 上一次排好的原生闹钟，流体云就再也不亮了。
    if (!TimetableStore.instance.loaded) return;
    if (AppState.I.courseNotifyMode != CourseNotifyMode.cloud) {
      await cloud.clear();
      return;
    }
    await cloud.schedule(planWindows(TimetableStore.instance, DateTime.now()));
  }

  /// 切换课程通知方式：落盘 → 申请通知权限（流体云）→ 重排两边。
  Future<void> setMode(String mode) async {
    if (mode != CourseNotifyMode.none &&
        mode != CourseNotifyMode.popup &&
        mode != CourseNotifyMode.cloud) {
      return;
    }
    await AppState.I.setCourseNotifyMode(mode);
    if (mode == CourseNotifyMode.cloud) {
      await _cloud?.requestPermission();
    }
    await sync();
    // 上课提醒按新模式重排：不通知 / 流体云时它跳过课程通知，只留日程与考试。
    await _reminder?.reschedule();
  }

  /// 立刻亮一条 1 分钟的窗口（设置面板里预览流体云样式用）。
  /// 返回 false = 系统没让发（通知权限 / 渠道被关），调用方给用户一句提示。
  Future<bool> preview() async {
    final cloud = _cloud;
    if (cloud == null) return false;
    final info = await cloud.info();
    if (!info.notificationsEnabled) {
      // 授权弹窗是异步的：授完权 info 可能还没刷新，仍尝试发一次，失败由调用方提示。
      await cloud.requestPermission();
    }
    final now = DateTime.now();
    return cloud.show(
      FluidCloudWindow(
        id: 'preview',
        title: cc('demo.previewTitle'),
        subtitle: cc('demo.previewSubtitle'),
        startAt: now.millisecondsSinceEpoch,
        endAt: now.add(const Duration(minutes: 1)).millisecondsSinceEpoch,
        leadMinutes: 0,
        // 预览固定带一条「下节课」，让用户看清正文长什么样。
        nextPlace: cc('demo.nextPlace'),
        nextTitle: cc('demo.nextTitle'),
      ),
    );
  }

  /// 未来 [horizonDays] 天内的课程窗口（纯函数，便于测试）。
  /// 与课表页 / 上课提醒同规则：调休换算后的实际上课日、单双周、节次起止（用户改过作息用改过的）。
  /// 已开始但未下课的课也收进来，切到流体云模式时能立刻亮当前这节。
  static List<FluidCloudWindow> planWindows(
    TimetableStore store,
    DateTime now, {
    int? lead,
    int? horizon,
    int? max,
  }) {
    final leadM = lead ?? leadMinutes;
    final horizonDaysM = horizon ?? horizonDays;
    final maxWindowsM = max ?? maxWindows;
    if (TimetableStore.slotStarts.isEmpty || TimetableStore.slotEnds.isEmpty) {
      return const [];
    }
    final until = now.add(Duration(days: horizonDaysM));
    final out = <FluidCloudWindow>[];
    final seen = <String>{};

    for (final tt in store.semesters.values) {
      final start = DateTime.tryParse(tt.startDate);
      if (start == null || tt.weekCount <= 0) continue;
      final semester0 = DateTime(start.year, start.month, start.day);
      final fromOffset = now.difference(semester0);
      final untilOffset = until.difference(semester0);
      if (untilOffset <= Duration.zero ||
          fromOffset >= Duration(days: tt.weekCount.clamp(1, 60) * 7)) {
        continue;
      }
      // 按学期起点的相对时间过滤，只为窗口内的课次构造绝对时刻。
      for (final c in ttProjectLessons(tt)) {
        if (c.name.trim().isEmpty) continue;
        final begin = c.startOffset;
        final end = c.endOffset;
        if (end <= fromOffset || begin >= untilOffset) continue;
        final startAt = semester0.add(begin);
        final endAt = semester0.add(end);
        final key = '${c.name}|${c.place}|${startAt.toIso8601String()}';
        if (!seen.add(key)) continue;
        final range = '${_hhmm(c.startMin)}–${_hhmm(c.endMin)}';
        out.add(
          FluidCloudWindow(
            id: '${c.name}|${c.day}|${c.slotStart}|${startAt.millisecondsSinceEpoch}',
            title: c.name,
            subtitle: c.place.trim().isEmpty
                ? range
                : '${c.place.trim()} · $range',
            startAt: startAt.millisecondsSinceEpoch,
            endAt: endAt.millisecondsSinceEpoch,
            leadMinutes: leadM,
          ),
        );
      }
    }
    out.sort((a, b) => a.startAt.compareTo(b.startAt));
    return out.length > maxWindowsM ? out.sublist(0, maxWindowsM) : out;
  }

  static String _hhmm(int minutes) =>
      '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';
}
