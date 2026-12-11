import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'timetable_text.dart';

/// 「上课时间」二级页：11 节的上下课时刻都能改（默认见 [TimetableStore.defaultSlotStarts]）。
///
/// 保存后课表轴、导出日历与上课提醒都用新表；「恢复默认」只改本机作息、页面留在原处，
/// 免得用户还要再进来一次。
class TimetableSlotTimesPage extends StatefulWidget {
  const TimetableSlotTimesPage({super.key});

  @override
  State<TimetableSlotTimesPage> createState() => _TimetableSlotTimesPageState();
}

class _TimetableSlotTimesPageState extends State<TimetableSlotTimesPage> {
  late List<String> _starts = List<String>.from(TimetableStore.slotStarts);
  late List<String> _ends = List<String>.from(TimetableStore.slotEnds);
  String _error = '';

  int _minutesOf(String hhmm) {
    final p = hhmm.split(':');
    return (int.tryParse(p[0]) ?? 0) * 60 +
        (int.tryParse(p.length > 1 ? p[1] : '0') ?? 0);
  }

  TimeOfDay _parse(String hhmm) {
    final p = hhmm.split(':');
    return TimeOfDay(
      hour: int.tryParse(p[0]) ?? 0,
      minute: int.tryParse(p.length > 1 ? p[1] : '0') ?? 0,
    );
  }

  String _fmt(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  Future<void> _pickTime(int index, {required bool start}) async {
    final picked = await showGlassTimePicker(
      context,
      initialTime: _parse(start ? _starts[index] : _ends[index]),
      title: tts('display.slotTime', [
        index + 1,
        tts(start ? 'display.slotStart' : 'display.slotEnd'),
      ]),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (start) {
        _starts[index] = _fmt(picked);
      } else {
        _ends[index] = _fmt(picked);
      }
      _error = '';
    });
  }

  /// 恢复默认：直接写默认表，页面原地刷新（不退出）。
  Future<void> _reset() async {
    await TimetableStore.setSlotTimes();
    if (!mounted) return;
    setState(() {
      _starts = List<String>.from(TimetableStore.slotStarts);
      _ends = List<String>.from(TimetableStore.slotEnds);
      _error = '';
    });
  }

  Future<void> _save() async {
    for (var i = 0; i < _starts.length; i++) {
      if (_minutesOf(_ends[i]) <= _minutesOf(_starts[i])) {
        setState(() => _error = tts('week.slotEndTooEarly', [i + 1]));
        return;
      }
    }
    await TimetableStore.setSlotTimes(starts: _starts, ends: _ends);
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    // 整页监听 AppState：悬浮玻璃顶栏开关改完要连 Scaffold 一起重建。
    return ListenableBuilder(
      listenable: AppState.I,
      builder: (context, _) {
        final topInset = glassTopInset(context);
        return Scaffold(
          extendBodyBehindAppBar: glassTopBarEnabled,
          appBar: glassAppBar(context, title: Text(tts('display.slotTimes'))),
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
                      Text(
                        tts('display.hint'),
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.5,
                          color: SemColors.textMuted,
                        ),
                      ),
                      const SizedBox(height: 4),
                      for (var i = 0; i < _starts.length; i++) _slotRow(i),
                      if (_error.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            _error,
                            style: TextStyle(
                              fontSize: 12,
                              color: SemColors.danger,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _reset,
                        child: Text(tts('display.reset')),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        onPressed: _save,
                        child: Text(tts('form.save')),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _slotRow(int i) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        SizedBox(
          width: 52,
          child: Text(
            tts('week.slot', [i + 1]),
            style: const TextStyle(fontSize: 13),
          ),
        ),
        _timeChip(_starts[i], () => _pickTime(i, start: true)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Text(
            '–',
            style: TextStyle(fontSize: 13, color: SemColors.textMuted),
          ),
        ),
        _timeChip(_ends[i], () => _pickTime(i, start: false)),
      ],
    ),
  );
}

/// 一枚可点的时间胶囊。
Widget _timeChip(String text, VoidCallback onTap) => InkWell(
  borderRadius: BorderRadius.circular(8),
  onTap: onTap,
  child: Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: SemColors.inputFill,
      border: Border.all(color: SemColors.border),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(text, style: const TextStyle(fontSize: 13.5)),
  ),
);
