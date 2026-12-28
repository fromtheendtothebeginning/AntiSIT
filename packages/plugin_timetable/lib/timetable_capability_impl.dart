import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'timetable_preview_page.dart';
import 'timetable_adjust_page.dart';

/// 课程表插件对外暴露的能力实现：打开只读的抢课预览课表。
class TimetableCapabilityImpl extends TimetableCapability {
  const TimetableCapabilityImpl();

  @override
  Future<void> openAdjustment(BuildContext context, {TimetableIntake? intake}) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TimetableAdjustPage(intake: intake),
      ),
    );
  }

  @override
  Future<void> openPreview(
    BuildContext context,
    TimetablePreviewData data, {
    Future<TimetablePreviewData> Function()? refresh,
    bool fromCache = false,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TimetablePreviewPage(
          data: data,
          refresh: refresh,
          fromCache: fromCache,
        ),
      ),
    );
  }
}
