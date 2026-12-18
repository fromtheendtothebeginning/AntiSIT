import 'package:flutter/material.dart';

import '../timetable_preview.dart';
import 'capability.dart';

/// 课程表插件对外提供的能力：当前只有只读的抢课课表预览。
///
/// 别的插件只通过 `PluginRegistry.I.capability<TimetableCapability>(PluginIds.timetable)`
/// 取用，不 import 课程表包内部页面。
abstract class TimetableCapability implements PluginCapability {
  const TimetableCapability();

  Future<void> openPreview(
    BuildContext context,
    TimetablePreviewData data, {
    Future<TimetablePreviewData> Function()? refresh,
    bool fromCache = false,
  });
}
