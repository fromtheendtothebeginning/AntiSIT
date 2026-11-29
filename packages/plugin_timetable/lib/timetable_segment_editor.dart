import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'timetable_config.dart';
import 'timetable_text.dart';

/// 表单里的固定高度：切「单次 / 重复」时，下面那一排「每周 / 每两周 / 每月」
/// 的位置不许挪（见 [RepeatSwitcherSlot]）。
double get kRepeatSwitcherHeight => TtConfig.value.repeatSwitcherHeight;

/// 一条固定高度的空位：让「单次 / 重复」切换时下方那一排不跳到别处。
///
/// 老表单里「每周 / 每两周 / 每月」只在「重复」时出现，切一次整块内容就往上顶一截，
/// 手指还停在原地，却已经按到了另一个控件。这里给「单次」也留同样高的位置。
class RepeatSwitcherSlot extends StatelessWidget {
  const RepeatSwitcherSlot({super.key, required this.child});

  /// null = 这一档没有第二排，就空着等高的位置。
  final Widget? child;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: kRepeatSwitcherHeight + 12,
    child: Align(
      alignment: Alignment.topLeft,
      child: child ?? const SizedBox.shrink(),
    ),
  );
}

/// 固定高度的表单槽位：同一块位置在两种状态下放不同的控件（单次放「日期」、
/// 重复放「星期」/「每月几号」），而且高度一致——切换时下面的内容不会上下跳。
class FormSlot extends StatelessWidget {
  const FormSlot({super.key, required this.height, required this.child});

  final double height;

  /// null = 这一档这个位置空着（自定义重复的星期在段里选）。
  final Widget? child;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: Align(alignment: Alignment.topLeft, child: child),
  );
}

/// 重复条件的编辑区：一串「段」，每段 = 星期几 + 单双周 + 时段 + 日期范围。
///
/// 「每周一周二」= 一段、星期选两个；「单周周一 + 双周周二」= 两段；
/// 「3/1~4/30 单周周一 9:00-10:00，双周周二 14:00-15:00」= 两段，各带自己的时刻与范围。
class SegmentEditor extends StatelessWidget {
  const SegmentEditor({
    super.key,
    required this.segments,
    required this.onChanged,
    required this.onPickTime,
    required this.onPickDate,
  });

  final List<TtEventSegment> segments;
  final ValueChanged<List<TtEventSegment>> onChanged;

  /// (第几段, 是否是结束时刻) → 选时间。
  final void Function(int index, bool isEnd) onPickTime;

  /// (第几段, 是否是结束日期) → 选日期范围的那一头。
  final void Function(int index, bool isEnd) onPickDate;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < segments.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          _segmentCard(context, i, segments[i]),
        ],
        const SizedBox(height: 6),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () {
              final last = segments.isEmpty ? null : segments.last;
              onChanged([
                ...segments,
                TtEventSegment(
                  weekdays: const [0],
                  start: last?.start ?? '',
                  end: last?.end ?? '',
                  parity: TtEventSegment.parityAll,
                  from: last?.from ?? '',
                  to: last?.to ?? '',
                ),
              ]);
            },
            icon: const Icon(Icons.add_rounded, size: 18),
            label: Text(tts('segment.add')),
          ),
        ),
      ],
    );
  }

  /// 一段的编辑卡：星期多选 + 单双周 + 时段 + 日期范围。
  Widget _segmentCard(BuildContext context, int i, TtEventSegment seg) {
    void update(TtEventSegment next) {
      final list = [...segments];
      list[i] = next;
      onChanged(list);
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
      decoration: BoxDecoration(
        color: SemColors.inputFill,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: SemColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Text(
                segments.length == 1
                    ? tts('segment.weekdays')
                    : tts('segment.weekdaysN', [i + 1]),
                style: TextStyle(fontSize: 11.5, color: SemColors.textMuted),
              ),
              const Spacer(),
              if (segments.length > 1)
                IconButton(
                  onPressed: () {
                    final list = [...segments]..removeAt(i);
                    onChanged(list);
                  },
                  icon: Icon(Icons.close, size: 16, color: SemColors.textMuted),
                  tooltip: tts('segment.remove'),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 28,
                    minHeight: 28,
                  ),
                ),
            ],
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (var w = 0; w < 7; w++)
                _pickChip(
                  label: tts('week.dayName', [tts('week.dayNames')[w]]),
                  selected: seg.weekdays.contains(w),
                  onTap: () {
                    final next = {...seg.weekdays};
                    if (next.contains(w)) {
                      // 至少留一天：全取消时停在当前这一天。
                      if (next.length > 1) next.remove(w);
                    } else {
                      next.add(w);
                    }
                    update(seg.copyWith(weekdays: next.toList()));
                  },
                ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            children: [
              for (final (v, l) in TtEventSegment.parityOptions)
                _pickChip(
                  label: l,
                  selected: seg.parity == v,
                  onTap: () => update(seg.copyWith(parity: v)),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: GlassPicker(
                  label: tts('segment.startTime'),
                  value: seg.start,
                  hint: tts('segment.allDay'),
                  onTap: () => onPickTime(i, false),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: GlassPicker(
                  label: tts('segment.endTime'),
                  value: seg.end,
                  hint: tts('segment.allDay'),
                  onTap: () => onPickTime(i, true),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: GlassPicker(
                  label: tts('segment.startDate'),
                  value: seg.from,
                  hint: tts('segment.startDateHint'),
                  onTap: () => onPickDate(i, false),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: GlassPicker(
                  label: tts('segment.endDate'),
                  value: seg.to,
                  hint: tts('segment.endDateHint'),
                  onTap: () => onPickDate(i, true),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// 一枚可点选的胶囊（星期 / 单双周共用）。
  Widget _pickChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(9),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? SemColors.accentSoft : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color: selected
                ? SemColors.accent.withValues(alpha: 0.55)
                : SemColors.border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? SemColors.accent : SemColors.textSecondary,
          ),
        ),
      ),
    );
  }
}
