import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'timetable_text.dart';

import 'timetable_config.dart';

/// 需要登录的功能先过这一关：未登录时给一句提示并返回 false。
bool ensureLoggedIn(BuildContext context) {
  if (AppState.I.loggedIn) return true;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        AppState.I.direct ? tts('import.needCreds') : tts('import.needLogin'),
      ),
      behavior: SnackBarBehavior.floating,
    ),
  );
  return false;
}

// 拉取某周教务课表并入本地 store 的唯一入口是 importSemesterCourses：
// 课表**不再**在进入页面 / 翻周时自动补拉，学校请求只由用户手动导入触发。

/// 逐周读取，结束后一次性应用。首周失败不动旧课表，中途出错保留还没读到的周。
Future<({int lastWeek, String? error})> loadSemesterWeeks({
  required String xnm,
  required String xqm,
  required int maxWeeks,
  required Future<Map<String, dynamic>> Function(int week) fetch,
}) async {
  final weeks = <String, List<TtCourse>>{};
  String? error;
  String? grade;
  String? startDate;
  for (var w = 1; w <= maxWeeks; w++) {
    try {
      final resp = await fetch(w);
      final courses = ((resp['courses'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(TtCourse.fromJson)
          .toList();
      if (w == 1) {
        for (final d in (resp['dates'] as List?) ?? const []) {
          if (d is Map && '${d['xqj']}' == '1') {
            final date = '${d['rq'] ?? ''}';
            if (DateTime.tryParse(date) != null) startDate = date;
            break;
          }
        }
      }
      final nj = resp['nj'];
      if (nj is String && nj.isNotEmpty) grade = nj;
      weeks['$w'] = courses;
    } on ApiError catch (e) {
      if (weeks.isEmpty || !e.message.contains('没有课表')) error = e.message;
      break;
    } catch (e) {
      error = e.toString();
      break;
    }
  }
  if (weeks.isNotEmpty) {
    // 拉取期间云同步可能替换了整个学期对象。落盘时再取，保留最新手动课程和设置。
    final tt = TimetableStore.instance.semester(xnm, xqm);
    final previous = (tt.jwxtWeeks, tt.startDate, tt.weekCount);
    tt.jwxtWeeks = error == null ? weeks : {...tt.jwxtWeeks, ...weeks};
    if (tt.startDate.isEmpty && startDate != null) tt.startDate = startDate;
    tt.weekCount = math.max(tt.weekCount, weeks.length).clamp(1, maxWeeks);
    final manual = AppState.I.direct ? AppState.I.creds.grade.trim() : '';
    try {
      await TimetableStore.instance.save(
        importedGrade: manual.isNotEmpty ? manual : grade,
      );
    } catch (e) {
      tt.jwxtWeeks = previous.$1;
      tt.startDate = previous.$2;
      tt.weekCount = previous.$3;
      return (lastWeek: 0, error: e.toString());
    }
  }
  return (lastWeek: weeks.length, error: error);
}

/// 学期周数按教务数据里的最大周次补齐。
void fixSemesterWeekCount(SemesterTt tt) {
  final maxWeek = tt.jwxtWeeks.keys
      .map(int.tryParse)
      .whereType<int>()
      .fold(0, (a, b) => b > a ? b : a);
  if (maxWeek > tt.weekCount) {
    tt.weekCount = maxWeek.clamp(1, kMaxSemesterWeeks);
    TimetableStore.instance.save();
  }
}

/// 教务全量导入：逐周拉取当前学期课表并覆盖本机教务数据，返回最后成功导入的周次。
Future<int> importSemesterCourses(
  BuildContext context, {
  required String xnm,
  required String xqm,
  required int maxWeeks,
}) async {
  if (!ensureLoggedIn(context)) return 0;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(tts('import.title')),
      content: Text(
        tts('import.confirm', [
          xnm,
          tts(xqm == '3' ? 'import.termFirst' : 'import.termSecond'),
        ]),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(tts('form.cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(tts('import.start')),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return 0;

  final progress = ValueNotifier(tts('import.connecting'));
  final popper = ValueNotifier(false);
  unawaited(
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        canPop: false,
        child: ValueListenableBuilder(
          valueListenable: popper,
          builder: (ctx, done, _) => AlertDialog(
            title: Text(done ? tts('import.done') : tts('import.running')),
            content: ValueListenableBuilder(
              valueListenable: progress,
              builder: (ctx, msg, _) => Row(
                children: [
                  if (!done)
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  if (!done) const SizedBox(width: 12),
                  Expanded(
                    child: Text(msg, style: const TextStyle(fontSize: 13.5)),
                  ),
                ],
              ),
            ),
            actions: [
              if (done)
                FilledButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(tts('import.ok')),
                ),
            ],
          ),
        ),
      ),
    ),
  );

  final (:lastWeek, :error) = await loadSemesterWeeks(
    xnm: xnm,
    xqm: xqm,
    maxWeeks: maxWeeks,
    fetch: (w) {
      progress.value = tts('import.progress', [w]);
      return ApiClient.I.timetableWeek(xnm, xqm, w);
    },
  );
  popper.value = true;
  progress.value = lastWeek > 0
      ? (error == null
            ? tts('import.doneWeeks', [lastWeek])
            : tts('import.interrupted', [lastWeek, error]))
      : tts('import.failed', [error]);
  return lastWeek;
}

/// 导入考试安排为本地日程事件（重复的自动跳过）。
Future<void> importExamEvents(
  BuildContext context, {
  required String xnm,
  required String xqm,
  required SemesterTt tt,
  required VoidCallback onChanged,
}) async {
  if (!ensureLoggedIn(context)) return;
  try {
    final r = await ApiClient.I.exams(xnm, xqm);
    final exams = ((r['exams'] as List?) ?? const [])
        .cast<Map<String, dynamic>>();
    final added = TimetableStore.addExamEvents(tt, exams);
    await TimetableStore.instance.save();
    if (!context.mounted) return;
    onChanged();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          added > 0
              ? tts('import.examsDone', [added, exams.length - added])
              : tts('import.examsNone'),
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  } catch (e) {
    if (context.mounted) showErr(context, e, title: tts('import.examsFailed'));
  }
}

/// 学期选择器：成绩学期列表 + 推断的当前学期 + 本地已有学期；可返回「新建学期」。
Future<({String xnm, String xqm, bool isNew})?> showSemesterPicker(
  BuildContext context, {
  required String xnm,
  required String xqm,
}) async {
  // 选项 = 推断的当前学期 + 本地已有数据的学期。
  // 教务的学期列表（成绩接口）要联网，而课表只允许「手动导入」联网，所以这里不读；
  // 教务里有、本机还没有的学期走「新建学期」（选学年 + 学期码）再导入。
  final opts = <(String xnm, String xqm, String label)>[];
  void addOpt(String xn, String xq, {String? label}) {
    if (xn.isEmpty || xq.isEmpty) return;
    if (opts.any((o) => o.$1 == xn && o.$2 == xq)) return;
    opts.add((
      xn,
      xq,
      label ??
          tts('import.termLabel', [
            xn,
            int.tryParse(xn) != null ? int.parse(xn) + 1 : '?',
            tts(
              xq == '3'
                  ? 'import.termFirst'
                  : xq == '12'
                  ? 'import.termSecond'
                  : 'import.termShort',
            ),
          ]),
    ));
  }

  final inferred = AppState.inferSemester(DateTime.now());
  addOpt(inferred.$1, inferred.$2);
  for (final k in TimetableStore.instance.semesters.keys) {
    final p = k.split('-');
    if (p.length == 2) addOpt(p[0], p[1]);
  }
  opts.sort((a, b) => '${b.$1}-${b.$2}'.compareTo('${a.$1}-${a.$2}')); // 新 → 旧

  if (!context.mounted) return null;
  final t = await showModalBottomSheet<Object?>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(
                tts('import.chooseSemester'),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            if (opts.isEmpty) _genericSemesterPicker(ctx, xnm: xnm, xqm: xqm),
            for (final o in opts)
              ListTile(
                title: Text(o.$3),
                trailing: (o.$1 == xnm && o.$2 == xqm)
                    ? Icon(Icons.check, color: SemColors.accent)
                    : null,
                onTap: () => Navigator.pop(ctx, {'xnm': o.$1, 'xqm': o.$2}),
              ),
            const Divider(height: 1),
            ListTile(
              leading: Icon(Icons.add_circle_outline, color: SemColors.accent),
              title: Text(
                tts('import.newSemester'),
                style: TextStyle(color: SemColors.accent),
              ),
              subtitle: Text(
                tts('import.newSemesterHint'),
                style: const TextStyle(fontSize: 12),
              ),
              onTap: () => Navigator.pop(ctx, const {'new': true}),
            ),
          ],
        ),
      ),
    ),
  );
  if (t is Map && t['new'] == true) {
    return (xnm: '', xqm: '', isNew: true);
  }
  String? nxnm, nxqm;
  if (t is Map<String, dynamic>) {
    nxnm = '${t['xnm']}';
    nxqm = '${t['xqm']}';
  } else if (t is List && t.length == 2) {
    nxnm = '${t[0]}';
    nxqm = '${t[1]}';
  }
  if (nxnm == null || nxqm == null) return null;
  return (xnm: nxnm, xqm: nxqm, isNew: false);
}

/// 新建学期选择器：选学年 + 学期码，返回选中的学期（未确认返回 null）。
Future<({String xnm, String xqm})?> showNewSemesterPicker(
  BuildContext context, {
  required String xnm,
  required String xqm,
}) async {
  final created = await showModalBottomSheet<List<String>>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(
              tts('import.newSemester'),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          _genericSemesterPicker(
            ctx,
            xnm: xnm,
            xqm: xqm,
            confirmLabel: tts('import.create'),
          ),
        ],
      ),
    ),
  );
  if (created == null || created.length != 2) return null;
  if (created[0].isEmpty || created[1].isEmpty) return null;
  return (xnm: created[0], xqm: created[1]);
}

/// 未登录（无学期列表）时的通用选择器：学年 + 学期码。
Widget _genericSemesterPicker(
  BuildContext ctx, {
  required String xnm,
  required String xqm,
  String? confirmLabel,
}) {
  final now = DateTime.now().year;
  final years = [for (var y = now - 3; y <= now; y++) '$y'];
  var year = years.contains(xnm) ? xnm : years.last;
  var xq = xqm;
  return StatefulBuilder(
    builder: (ctx, setS) => Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: year,
                  decoration: InputDecoration(
                    labelText: tts('import.year'),
                    isDense: true,
                  ),
                  items: [
                    for (final y in years)
                      DropdownMenuItem(
                        value: y,
                        child: Text(
                          tts('import.yearLabel', [y, int.parse(y) + 1]),
                        ),
                      ),
                  ],
                  onChanged: (v) => setS(() => year = v!),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: xq,
                  decoration: InputDecoration(
                    labelText: tts('import.term'),
                    isDense: true,
                  ),
                  items: [
                    DropdownMenuItem(
                      value: '3',
                      child: Text(tts('import.term1')),
                    ),
                    DropdownMenuItem(
                      value: '12',
                      child: Text(tts('import.term2')),
                    ),
                  ],
                  onChanged: (v) => setS(() => xq = v!),
                ),
              ),
            ],
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: () => Navigator.pop(ctx, [year, xq]),
            child: Text(confirmLabel ?? tts('import.confirmText')),
          ),
        ),
      ],
    ),
  );
}
