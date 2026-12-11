import 'dart:async';

import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'course_cloud_service.dart';
import 'course_cloud_text.dart';
import 'course_notify_page.dart';

/// 「课程表设置」里的课程通知方式行：显示当前方式（流体云时带上厂商标签），点开进二级页。
/// 上课提醒据此跳过课程通知；流体云模式由 [CourseCloudService] 把未来 7 天课程窗口交给原生闹钟。
class CourseNotifyTile extends StatefulWidget {
  const CourseNotifyTile({super.key});

  @override
  State<CourseNotifyTile> createState() => _CourseNotifyTileState();
}

class _CourseNotifyTileState extends State<CourseNotifyTile> {
  FluidCloudInfo? _info;

  FluidCloudCapability? get _capability =>
      PluginRegistry.I.capability<FluidCloudCapability>(PluginIds.fluidCloud);

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final info = await _capability?.info();
    if (mounted) setState(() => _info = info);
  }

  Future<void> _open() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const CourseNotifyPage()));
    unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppState.I,
      builder: (context, _) {
        final mode = AppState.I.courseNotifyMode;
        final parts = [
          CourseNotifyMode.label(mode),
          if (mode == CourseNotifyMode.cloud && _info != null) _info!.label,
        ];
        return ListTile(
          leading: const Icon(Icons.notifications_active_outlined),
          title: Text(cc('tile.title')),
          subtitle: Text(
            parts.join(' · '),
            style: const TextStyle(fontSize: 12),
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: _open,
        );
      },
    );
  }
}
