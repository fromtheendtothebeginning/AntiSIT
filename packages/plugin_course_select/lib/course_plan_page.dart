import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'course_select_models.dart';
import 'course_select_text.dart';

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
  });

  final List<CourseGrabTarget> initialTargets;
  final List<CoursePlanEntry> selected;
  final bool selectedLoading;
  final bool selectedComplete;
  final String? selectedErr;
  final ValueChanged<String> onRemove;
  final VoidCallback onPreview;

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

  @override
  Widget build(BuildContext context) {
    final topInset = glassTopInset(context);
    final v = validateCoursePlan(_planEntries);
    final blocked =
        widget.selectedLoading ||
        !widget.selectedComplete ||
        _targets.isEmpty ||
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
                  Text(
                    crs('plan.subtitle', [
                      widget.selected.length,
                      _targets.length,
                    ]),
                    style: TextStyle(fontSize: 12, color: SemColors.textMuted),
                  ),
                  const SizedBox(height: 8),
                  if (_targets.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: Center(
                        child: Text(
                          crs('plan.empty'),
                          style: TextStyle(color: SemColors.textMuted),
                        ),
                      ),
                    )
                  else
                    ..._targetRows(v),
                  if (v.errors.isNotEmpty ||
                      v.warnings.isNotEmpty ||
                      !widget.selectedComplete)
                    Padding(
                      padding: const EdgeInsets.only(top: 6, bottom: 4),
                      child: Text(
                        [
                          if (!widget.selectedComplete)
                            crs('plan.selectionIncomplete', [
                              widget.selectedErr ?? '',
                            ]),
                          ...v.errors,
                          ...v.warnings,
                        ].join('\n'),
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.5,
                          color: v.errors.isNotEmpty || !widget.selectedComplete
                              ? SemColors.danger
                              : SemColors.info,
                        ),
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

  Widget _bottomBar(bool blocked) => SafeArea(
    top: false,
    child: Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      decoration: BoxDecoration(
        color: SemColors.card,
        border: Border(top: BorderSide(color: SemColors.border)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (blocked && _targets.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                crs('plan.blockedReason'),
                style: TextStyle(fontSize: 11.5, color: SemColors.textMuted),
              ),
            ),
          Row(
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
        ],
      ),
    ),
  );
}
