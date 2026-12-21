import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'course_select_models.dart';
import 'course_select_text.dart';
import 'course_select_ui.dart';

/// 待抢计划二级页：目标、冲突/警告、预览与一键批准。
///
/// 页面内维护待抢目标的本地副本并即时同步给抢课主页面；批准时只返回
/// `true`，由主页面先恢复前台再启动抢课。
class CoursePlanPage extends StatefulWidget {
  const CoursePlanPage({
    super.key,
    required this.initialTargets,
    required this.selected,
    required this.selectedLoading,
    required this.selectedComplete,
    required this.selectedErr,
    required this.onRemove,
    required this.onPreview,
    this.onEditSubClasses,
  });

  final List<CourseGrabTarget> initialTargets;
  final List<CoursePlanEntry> selected;
  final bool selectedLoading;
  final bool selectedComplete;
  final String? selectedErr;
  final ValueChanged<String> onRemove;
  final VoidCallback onPreview;
  final Future<CourseGrabTarget?> Function(CourseGrabTarget)? onEditSubClasses;

  @override
  State<CoursePlanPage> createState() => _CoursePlanPageState();
}

class _CoursePlanPageState extends State<CoursePlanPage> {
  late final List<CourseGrabTarget> _targets = List.of(widget.initialTargets);

  List<CoursePlanEntry> get _planEntries => [
    ...widget.selected,
    ..._targets.map((t) => t.entry),
  ];

  void _remove(String key) {
    if (widget.selectedLoading) return;
    setState(() => _targets.removeWhere((t) => t.entry.key == key));
    widget.onRemove(key);
  }

  void _approve() {
    Navigator.of(context).pop(true);
  }

  Future<void> _editSubClasses(int index) async {
    final edit = widget.onEditSubClasses;
    if (edit == null) return;
    final current = _targets[index];
    final updated = await edit(current);
    if (!mounted || updated == null) return;
    final at = _targets.indexWhere((t) => t.entry.key == current.entry.key);
    if (at >= 0) setState(() => _targets[at] = updated);
  }

  @override
  Widget build(BuildContext context) {
    final topInset = glassTopInset(context);
    final v = validateCoursePlan(_planEntries);
    final missingSubClass = _targets.any((t) => t.needsSubClassChoice);
    final blockers = <String>[
      if (!widget.selectedComplete)
        crs('plan.selectionIncomplete', [widget.selectedErr ?? '']),
      if (missingSubClass) crs('plan.missingSubClass'),
      ...v.errors,
    ];
    final blocked =
        widget.selectedLoading ||
        !widget.selectedComplete ||
        _targets.isEmpty ||
        missingSubClass ||
        !v.ok;
    return Scaffold(
      extendBodyBehindAppBar: glassTopBarEnabled,
      appBar: glassAppBar(context, title: Text(crs('plan.title'))),
      body: GlassFadedBody(
        barHeight: topInset,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(16, topInset + 8, 16, 12),
                children: [
                  AppCard(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        Icon(
                          Icons.checklist_rounded,
                          size: 18,
                          color: SemColors.accent,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            crs('plan.subtitle', [
                              widget.selected.length,
                              _targets.length,
                            ]),
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: SemColors.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (_targets.isEmpty)
                    CourseStateView(
                      icon: Icons.playlist_add_rounded,
                      title: crs('plan.empty'),
                    )
                  else
                    AppCard(
                      padding: const EdgeInsets.fromLTRB(12, 2, 4, 2),
                      child: Column(children: _targetRows(v)),
                    ),
                  if (blockers.isNotEmpty || v.warnings.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 10, bottom: 4),
                      child: Column(
                        children: [
                          if (blockers.isNotEmpty)
                            CourseNotice(
                              icon: Icons.error_outline_rounded,
                              tone: CourseNoticeTone.danger,
                              message: blockers.join('\n'),
                            ),
                          if (blockers.isNotEmpty && v.warnings.isNotEmpty)
                            const SizedBox(height: 6),
                          if (v.warnings.isNotEmpty)
                            CourseNotice(
                              icon: Icons.info_outline_rounded,
                              tone: CourseNoticeTone.warning,
                              message: v.warnings.join('\n'),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            _bottomBar(blocked),
          ],
        ),
      ),
    );
  }

  List<Widget> _targetRows(CoursePlanValidation v) {
    final out = <Widget>[];
    for (var i = 0; i < _targets.length; i++) {
      if (i > 0) out.add(Divider(height: 1, color: SemColors.border));
      final t = _targets[i];
      final cs = v.conflicts
          .where((c) => c.a.key == t.entry.key || c.b.key == t.entry.key)
          .toList();
      final line = t.entry.rawTime.isNotEmpty
          ? t.entry.rawTime
          : t.entry.meetings.map(describeCourseMeeting).join('；');
      out.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t.entry.name +
                          (t.entry.sectionName.isEmpty
                              ? ''
                              : ' · ${t.entry.sectionName}'),
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (line.isNotEmpty || t.entry.teacher.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          [
                            if (t.entry.teacher.isNotEmpty) t.entry.teacher,
                            if (line.isNotEmpty) line,
                          ].join(' · '),
                          style: TextStyle(
                            fontSize: 11.5,
                            color: SemColors.textMuted,
                          ),
                        ),
                      ),
                    if (cs.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(
                          crs('plan.conflictLine', [
                            courseConflictSummary(cs, t.entry),
                          ]),
                          style: TextStyle(
                            fontSize: 11.5,
                            color: SemColors.danger,
                          ),
                        ),
                      ),
                    if (t.section.hasSubClasses) ...[
                      const SizedBox(height: 4),
                      Text(
                        t.subClasses.isEmpty
                            ? crs('subclass.missing')
                            : crs('subclass.summary', [
                                t.subClasses.map((c) => c.label).join('、'),
                              ]),
                        style: TextStyle(
                          fontSize: 11.5,
                          color: t.subClasses.isEmpty
                              ? SemColors.danger
                              : SemColors.textSecondary,
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          onPressed: widget.onEditSubClasses == null
                              ? null
                              : () => _editSubClasses(i),
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            minimumSize: const Size(0, 28),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: Text(
                            t.subClasses.isEmpty
                                ? crs('subclass.choose')
                                : crs('subclass.edit'),
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              IconButton(
                tooltip: crs('plan.remove'),
                onPressed: widget.selectedLoading
                    ? null
                    : () => _remove(t.entry.key),
                icon: const Icon(Icons.remove_circle_outline, size: 20),
              ),
            ],
          ),
        ),
      );
    }
    return out;
  }

  Widget _bottomBar(bool blocked) => CourseBottomBar(
    note: blocked && _targets.isNotEmpty ? crs('plan.blockedReason') : null,
    child: Row(
      children: [
        OutlinedButton.icon(
          onPressed: widget.onPreview,
          icon: const Icon(Icons.calendar_view_week_outlined, size: 18),
          label: Text(crs('plan.preview')),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: FilledButton(
            onPressed: blocked ? null : _approve,
            child: Text(crs('plan.approve', [_targets.length])),
          ),
        ),
      ],
    ),
  );
}
