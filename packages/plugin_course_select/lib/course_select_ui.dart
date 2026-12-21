import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'course_select_text.dart';

enum CourseNoticeTone { info, warning, danger, success }

/// 选课流程内的统一提示条：信息、警告和错误共用布局与近实色层级。
class CourseNotice extends StatelessWidget {
  const CourseNotice({
    super.key,
    required this.message,
    this.icon,
    this.tone = CourseNoticeTone.info,
    this.action,
  });

  final String message;
  final IconData? icon;
  final CourseNoticeTone tone;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final color = switch (tone) {
      CourseNoticeTone.info => SemColors.accent,
      CourseNoticeTone.warning => SemColors.info,
      CourseNoticeTone.danger => SemColors.danger,
      CourseNoticeTone.success => SemColors.success,
    };
    return Container(
      decoration: BoxDecoration(
        color: Color.alphaBlend(color.withValues(alpha: 0.08), SemColors.card),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.22)),
      ),
      padding: EdgeInsets.fromLTRB(10, 8, action == null ? 10 : 4, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (icon != null) ...[
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(icon, size: 16, color: color),
            ),
            const SizedBox(width: 7),
          ],
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.45,
                color: tone == CourseNoticeTone.danger
                    ? SemColors.danger
                    : SemColors.textSecondary,
              ),
            ),
          ),
          if (action != null) action!,
        ],
      ),
    );
  }
}

/// 空结果、失败等整块状态：保持标题、说明和操作按钮的固定层级。
class CourseStateView extends StatelessWidget {
  const CourseStateView({
    super.key,
    required this.icon,
    required this.title,
    this.detail,
    this.action,
    this.tone = CourseNoticeTone.info,
  });

  final IconData icon;
  final String title;
  final String? detail;
  final Widget? action;
  final CourseNoticeTone tone;

  @override
  Widget build(BuildContext context) {
    final color = switch (tone) {
      CourseNoticeTone.info => SemColors.accent,
      CourseNoticeTone.warning => SemColors.info,
      CourseNoticeTone.danger => SemColors.danger,
      CourseNoticeTone.success => SemColors.success,
    };
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 22, color: color),
            ),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: SemColors.textPrimary,
              ),
            ),
            if (detail != null && detail!.trim().isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                detail!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.55,
                  color: tone == CourseNoticeTone.danger
                      ? SemColors.danger
                      : SemColors.textMuted,
                ),
              ),
            ],
            if (action != null) ...[const SizedBox(height: 14), action!],
          ],
        ),
      ),
    );
  }
}

/// 固定在底部的实色操作栏，避免滚动内容从按钮后透出。
class CourseBottomBar extends StatelessWidget {
  const CourseBottomBar({
    super.key,
    required this.child,
    this.note,
    this.surfaceKey,
  });

  final Widget child;
  final String? note;
  final Key? surfaceKey;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        key: surfaceKey,
        decoration: BoxDecoration(
          color: Color.alphaBlend(SemColors.card, SemColors.bg),
          border: Border(top: BorderSide(color: SemColors.border)),
        ),
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (note != null && note!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  note!,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.4,
                    color: SemColors.textMuted,
                  ),
                ),
              ),
            child,
          ],
        ),
      ),
    );
  }
}

/// 弹层统一标题区（取消按钮固定在最右）。
class CourseSheetHeader extends StatelessWidget {
  const CourseSheetHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.onClose,
    this.icon,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final VoidCallback? onClose;
  final IconData? icon;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (icon != null) ...[
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(icon, size: 18, color: SemColors.accent),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: SemColors.textPrimary,
                  ),
                ),
                if (subtitle != null && subtitle!.trim().isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    style: TextStyle(fontSize: 12, color: SemColors.textMuted),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) trailing!,
          if (onClose != null)
            IconButton(
              tooltip: crs('common.close'),
              onPressed: onClose,
              icon: const Icon(Icons.close_rounded, size: 20),
            ),
        ],
      ),
    );
  }
}

/// 统一的确认弹窗：危险操作使用红色确认，取消始终是普通文本按钮。
Future<bool> showCourseConfirmDialog(
  BuildContext context, {
  required String title,
  required Widget content,
  required String confirmLabel,
  bool destructive = false,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: destructive
          ? Icon(Icons.warning_amber_rounded, color: SemColors.danger)
          : null,
      title: Text(title),
      content: content,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(crs('common.cancel')),
        ),
        FilledButton(
          style: destructive
              ? FilledButton.styleFrom(
                  backgroundColor: SemColors.danger,
                  foregroundColor: Colors.white,
                )
              : null,
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return ok == true;
}
