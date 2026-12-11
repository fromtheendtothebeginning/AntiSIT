import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'timetable_config.dart';
import 'timetable_text.dart';

/// 该改哪个学期：显式传入优先（`学年-学期码`，如 `2026-3`）；否则用课表最近显示过的
/// 学期（[TimetableStore.active]，课表页每次切换学期都会写它）；都没有才按今天推断。
/// 「课程表设置」与「调休设置」两页共用这一套，避免入口不同、改到的学期也不同。
(String, String) timetableTargetSemester(String? semesterKey) {
  final p = (semesterKey ?? TimetableStore.instance.active).split('-');
  if (p.length == 2 && p[0].isNotEmpty && p[1].isNotEmpty) {
    return (p[0], p[1]);
  }
  return AppState.inferSemester(DateTime.now());
}

/// 「学期设置」二级页：学期起点（第 1 周周一）与学期周数。
///
/// 课表页「今天」卡的「去设置」、新建学期之后，以及「课程表设置」的学期行都进这一页；
/// 保存后返回，调用方刷新自己的摘要 / 网格。
class TimetableSemesterPage extends StatefulWidget {
  const TimetableSemesterPage({
    super.key,
    required this.xnm,
    required this.xqm,
  });

  final String xnm;
  final String xqm;

  @override
  State<TimetableSemesterPage> createState() => _TimetableSemesterPageState();
}

class _TimetableSemesterPageState extends State<TimetableSemesterPage> {
  SemesterTt get _tt =>
      TimetableStore.instance.semester(widget.xnm, widget.xqm);

  late String _startDate = _tt.startDate;
  late int _weekCount = _tt.weekCount;

  Future<void> _pickStart() async {
    final init = DateTime.tryParse(_startDate) ?? DateTime.now();
    final picked = await showGlassDatePicker(
      context,
      initialDate: init,
      firstDate: DateTime(init.year - 1),
      lastDate: DateTime(init.year + 1),
    );
    if (picked == null || !mounted) return;
    setState(() => _startDate = TimetableStore.iso(picked));
  }

  void _save() {
    final tt = _tt;
    tt.startDate = _startDate;
    tt.weekCount = _weekCount.clamp(1, kMaxSemesterWeeks);
    TimetableStore.instance.save();
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    // 整页监听 AppState：悬浮玻璃顶栏开关改完要连 Scaffold 一起重建。
    return ListenableBuilder(
      listenable: AppState.I,
      builder: (context, _) {
        // 顶栏留白要在建 Scaffold 之前算（body 里的 MediaQuery 已被扣掉状态栏）。
        final topInset = glassTopInset(context);
        return Scaffold(
          extendBodyBehindAppBar: glassTopBarEnabled,
          appBar: glassAppBar(context, title: Text(tts('semester.settings'))),
          body: GlassFadedBody(
            barHeight: topInset,
            child: ListView(
              // 顶部让出悬浮顶栏
              padding: EdgeInsets.fromLTRB(12, 8 + topInset, 12, 24),
              children: [
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.event_outlined),
                        title: Text(tts('semester.start')),
                        subtitle: Text(
                          _startDate.isEmpty
                              ? tts('semester.unset')
                              : _startDate,
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: _pickStart,
                      ),
                      Row(
                        children: [
                          Text(tts('semester.weeks')),
                          Expanded(
                            child: Slider(
                              value: _weekCount.toDouble(),
                              min: 1,
                              max: kMaxSemesterWeeks.toDouble(),
                              divisions: kMaxSemesterWeeks - 1,
                              label: '$_weekCount',
                              onChanged: (v) =>
                                  setState(() => _weekCount = v.round()),
                            ),
                          ),
                          SizedBox(
                            width: 44,
                            child: Text(
                              tts('week.total', [_weekCount]),
                              textAlign: TextAlign.end,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton(
                    onPressed: _save,
                    child: Text(tts('form.save')),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
