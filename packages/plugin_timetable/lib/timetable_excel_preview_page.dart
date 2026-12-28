import 'package:flutter/material.dart';
import 'package:campus_core/campus_core.dart';

import 'timetable_excel.dart';
import 'timetable_excel_plan.dart';
import 'timetable_semester_page.dart';

/// Excel 应用的确认页。这里只生成草稿；点确认才一次写入目标学期。
class TimetableExcelPreviewPage extends StatefulWidget {
  const TimetableExcelPreviewPage({
    super.key,
    required this.semesterKey,
    required this.fileName,
    required this.fingerprint,
    required this.workbook,
    required this.plan,
  });

  final String? semesterKey;
  final String fileName;
  final String fingerprint;
  final TtExcelWorkbook workbook;
  final TtExcelPlan plan;

  @override
  State<TimetableExcelPreviewPage> createState() =>
      _TimetableExcelPreviewPageState();
}

class _TimetableExcelPreviewPageState extends State<TimetableExcelPreviewPage> {
  late final SemesterTt _tt;
  final Set<String> _old = {};
  final Set<String> _rows = {};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final (xnm, xqm) = timetableTargetSemester(widget.semesterKey);
    _tt = TimetableStore.instance.semester(xnm, xqm);
    for (final g in widget.plan.groups) {
      for (final o in g.originals) {
        _old.add(o.lessonKey);
      }
      for (final e in g.rows) {
        _rows.add('${g.key}|${e.cell}');
      }
    }
  }

  int get _newCount => widget.plan.groups.fold(
    0,
    (n, g) =>
        n + g.rows.where((e) => _rows.contains('${g.key}|${e.cell}')).length,
  );

  int get _oldCount => widget.plan.groups.fold(
    0,
    (n, g) => n + g.originals.where((o) => _old.contains(o.lessonKey)).length,
  );

  bool get _blocked => widget.plan.groups.any((g) => g.warnings.isNotEmpty);

  String _clock(int m) =>
      '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';

  Future<void> _apply() async {
    if (_busy || _blocked) return;
    final selected =
        widget.plan.groups.any(
          (g) => g.rows.any((e) => _rows.contains('${g.key}|${e.cell}')),
        ) ||
        widget.plan.groups.any(
          (g) => g.originals.any((o) => _old.contains(o.lessonKey)),
        );
    if (!selected) return;
    setState(() => _busy = true);
    final beforeGroups = List<TtCourseChangeGroup>.of(_tt.courseChangeGroups);
    final beforeChanges = List<TtCourseChange>.of(_tt.courseChanges);
    // 同源重导：整批替换上次的导入，避免叠出双份课程。
    final existing = _tt.courseChangeGroups
        .where(
          (g) =>
              g.fingerprint == widget.fingerprint && g.fingerprint.isNotEmpty,
        )
        .map((g) => g.id)
        .toSet();
    _tt.courseChangeGroups.removeWhere((g) => existing.contains(g.id));
    _tt.courseChanges.removeWhere((c) => existing.contains(c.groupId));
    final set = buildTtExcelChanges(
      tt: _tt,
      fileName: widget.fileName,
      fingerprint: widget.fingerprint,
      plan: widget.plan,
      selectedOldKeys: _old,
      selectedRowIds: _rows,
    );
    _tt.courseChangeGroups.add(set.group);
    _tt.courseChanges.addAll(set.changes);
    try {
      if (set.changes.isEmpty) throw StateError('没有勾选任何要应用的调整');
      await TimetableStore.instance.save();
      if (mounted) Navigator.pop(context, set.changes.length);
    } catch (_) {
      _tt.courseChangeGroups
        ..clear()
        ..addAll(beforeGroups);
      _tt.courseChanges
        ..clear()
        ..addAll(beforeChanges);
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('保存失败，课表没有改动')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final groups = widget.plan.groups;
    final ignored = widget.plan.ignored;
    final ambiguous = widget.plan.ambiguous;
    return Scaffold(
      appBar: AppBar(title: const Text('确认调整')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
        children: [
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.fileName,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '共解析 ${widget.workbook.entries.length} 条安排，匹配到 ${groups.length} 组、共 ${groups.fold<int>(0, (n, g) => n + g.rows.length)} 条已有课程。确认前不会改动课表。',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.5,
                    color: SemColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '实际日期按目标学期的第 1 周周一推算，不采用工作簿标题里的日期；表内日期不一致时请以这里的日期为准。',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.5,
                    color: SemColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
          if (groups.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('没有找到教师和课程都能对应的安排，课表未改动。'),
            ),
          for (final g in groups) _groupCard(g),
          if (ignored.isNotEmpty || ambiguous.isNotEmpty)
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '未采用的学校安排',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                      color: SemColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '未匹配 ${ignored.length} 行，同教师对应多门课 ${ambiguous.length} 行。只列出摘要，其他班级和教师不会被改动；有歧义的行不会自动选课。',
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.5,
                      color: SemColors.textMuted,
                    ),
                  ),
                  for (final a in ambiguous.take(12))
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(a, style: const TextStyle(fontSize: 12)),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _busy || _blocked ? null : _apply,
            child: Text(
              _busy ? '正在保存…' : '确认应用 $_oldCount 节原安排 → $_newCount 节新安排',
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _blocked ? '有警告的组不能直接应用，请取消后核对文件或课表。' : '确认后立即保存；可在「课表调整」里整批撤销。',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              color: _blocked ? SemColors.danger : SemColors.textMuted,
            ),
          ),
        ],
      ),
    );
  }

  /// 匹配到的本人教务教学班，而不是表内序号。
  String _officialClassText(TtExcelPlanGroup g) {
    final parts = <String>[
      if (g.officialCode.isNotEmpty) '课程代码 ${g.officialCode}',
      if (g.officialClass.isNotEmpty) '教学班 ${g.officialClass}',
    ];
    return parts.isEmpty ? '' : ' · 本人课表：${parts.join(' · ')}';
  }

  Widget _groupCard(TtExcelPlanGroup g) {
    final start = DateTime.parse(_tt.startDate);
    final weekStart = start.add(Duration(days: (g.targetWeek - 1) * 7));
    final weekEnd = weekStart.add(const Duration(days: 6));
    String md(DateTime d) => '${d.month}/${d.day}';
    return AppCard(
      key: ValueKey('excel-group-${g.key}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            g.courseName,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
          ),
          const SizedBox(height: 3),
          Text(
            '${g.courseTeachers}${_officialClassText(g)} · 第 ${g.targetWeek} 周（${md(weekStart)}–${md(weekEnd)}） · 来自《${g.sheetName}》',
            style: TextStyle(fontSize: 12, color: SemColors.textSecondary),
          ),
          const SizedBox(height: 10),
          const Text(
            '新安排',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
          for (final e in g.rows)
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _rows.contains('${g.key}|${e.cell}'),
              onChanged: (v) => setState(() {
                final id = '${g.key}|${e.cell}';
                if (v == true) {
                  _rows.add(id);
                } else {
                  _rows.remove(id);
                }
              }),
              title: Text(_rowText(e, g.targetWeek)),
              subtitle: Text(
                e.code.isEmpty ? e.place : '${e.place} · 表内序号 ${e.code}',
                style: const TextStyle(fontSize: 11),
              ),
            ),
          const SizedBox(height: 8),
          Text(
            '原课表第 ${g.targetWeek} 周（勾选的会被停掉，原课表本身不改）',
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
          if (g.originals.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '该周没有原课次，新安排会作为增课。',
                style: TextStyle(fontSize: 12, color: SemColors.textMuted),
              ),
            ),
          for (final o in g.originals)
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _old.contains(o.lessonKey),
              onChanged: (v) => setState(() {
                if (v == true) {
                  _old.add(o.lessonKey);
                } else {
                  _old.remove(o.lessonKey);
                }
              }),
              title: Text(
                '${_weekday(o.columnDay)} ${_clock(o.startMin)}–${_clock(o.endMin)}',
              ),
              subtitle: Text(
                '${o.dateISO} · ${o.place} · 原时间',
                style: const TextStyle(fontSize: 11),
              ),
            ),
          for (final w in g.warnings)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: SemColors.dangerSoft,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                w,
                style: TextStyle(fontSize: 12, color: SemColors.danger),
              ),
            ),
        ],
      ),
    );
  }

  String _weekday(int d) =>
      const ['周一', '周二', '周三', '周四', '周五', '周六', '周日'][d.clamp(0, 6)];

  String _rowText(TtExcelEntry e, int targetWeek) {
    final date = TimetableStore.dateOfWeekDay(
      _tt.startDate,
      targetWeek,
      e.weekday,
    );
    final s = e.startMin(TimetableStore.slotStarts, TimetableStore.slotEnds);
    final end = e.endMin(TimetableStore.slotStarts, TimetableStore.slotEnds);
    return '${_weekday(e.weekday)} ${TimetableStore.iso(date)}  ${_clock(s)}–${_clock(end)} · ${e.place}';
  }
}
