import 'package:flutter/material.dart';

import '../timetable_preview.dart';
import 'capability.dart';

/// 系统分享送达课表插件的一份本地副本。路径由宿主收件后复制到私有缓存。
enum TimetableIntakeKind { image, spreadsheet }

class TimetableIntake {
  const TimetableIntake({
    required this.path,
    required this.displayName,
    required this.mime,
    required this.kind,
  });

  final String path;
  final String displayName;
  final String mime;
  final TimetableIntakeKind kind;
}

/// 课程表插件对外提供的能力：当前只有只读的抢课课表预览。
///
/// 别的插件只通过 `PluginRegistry.I.capability<TimetableCapability>(PluginIds.timetable)`
/// 取用，不 import 课程表包内部页面。
abstract class TimetableCapability implements PluginCapability {
  const TimetableCapability();

  /// 从应用外分享直接打开课表调整。实现压在调用方路由之上，返回时原页面仍在。
  Future<void> openAdjustment(BuildContext context, {TimetableIntake? intake});

  Future<void> openPreview(
    BuildContext context,
    TimetablePreviewData data, {
    Future<TimetablePreviewData> Function()? refresh,
    bool fromCache = false,
  });
}
