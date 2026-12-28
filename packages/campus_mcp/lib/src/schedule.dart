/// 官方时间文本解析（与 App 的 course_plan.dart 同一口径的纯 Dart 子集）。
library;

const int maxWeeks = 40;
const int defaultWeeks = 20;
const List<String> weekdayNames = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

class CourseMeeting {
  const CourseMeeting({
    required this.day,
    required this.startSlot,
    required this.endSlot,
    required this.weeks,
    required this.weeksInferred,
  });
  final int day;
  final int startSlot;
  final int endSlot;
  final Set<int> weeks;
  final bool weeksInferred;

  bool conflictsWith(CourseMeeting other) {
    if (day != other.day) return false;
    if (endSlot < other.startSlot || other.endSlot < startSlot) return false;
    return weeks.intersection(other.weeks).isNotEmpty;
  }

  Map<String, dynamic> toJson() => {
    'weekday': weekdayNames[day.clamp(0, 6)],
    'startPeriod': startSlot + 1,
    'endPeriod': endSlot + 1,
    'weeks': weeks.toList()..sort(),
    'weeksInferred': weeksInferred,
  };
}

List<CourseMeeting> parseMeetings(String raw) {
  final text = raw.replaceAll(RegExp(r'[\r\n;；]+'), ' ').trim();
  if (text.isEmpty) return const [];
  final fallback = {
    for (var w = 1; w <= defaultWeeks.clamp(1, maxWeeks); w++) w,
  };
  final starts = RegExp(r'(?:周|星期)\s*([一二三四五六日天])').allMatches(text).toList();
  if (starts.isEmpty) return const [];
  final out = <CourseMeeting>[];
  for (var i = 0; i < starts.length; i++) {
    final from = i == 0 ? 0 : starts[i].start;
    final to = i + 1 < starts.length ? starts[i + 1].start : text.length;
    final chunk = text.substring(from, to);
    final day = _weekday(starts[i].group(1)!);
    final period = RegExp(
      r'第?\s*(\d{1,2})\s*(?:[-~至到,，、]\s*(\d{1,2}))?\s*节',
    ).firstMatch(chunk);
    if (period == null) continue;
    final a = int.tryParse(period.group(1)!) ?? 0;
    final b = int.tryParse(period.group(2) ?? '') ?? a;
    final start = (a < b ? a : b) - 1;
    final end = (a > b ? a : b) - 1;
    if (start < 0 || end >= 11) continue;
    final weeks = <int>{};
    var ownParity = false;
    final weekRe = RegExp(
      r'(\d{1,2}(?:\s*[-~至到]\s*\d{1,2})?(?:\s*[,，、]\s*\d{1,2}(?:\s*[-~至到]\s*\d{1,2})?)*)\s*周'
      r'(?:\s*(?:[（(]\s*([单双])\s*[)）]|([单双])周))?',
    );
    for (final m in weekRe.allMatches(chunk)) {
      final tokenWeeks = <int>{};
      for (final part in m.group(1)!.split(RegExp(r'[,，、]'))) {
        final r = RegExp(
          r'^\s*(\d{1,2})\s*(?:[-~至到]\s*(\d{1,2}))?\s*$',
        ).firstMatch(part);
        if (r == null) continue;
        final x = int.parse(r.group(1)!);
        final y = int.tryParse(r.group(2) ?? '') ?? x;
        final lo = x < y ? x : y;
        final hi = x > y ? x : y;
        for (var w = lo; w <= hi && w <= maxWeeks; w++) {
          if (w >= 1) tokenWeeks.add(w);
        }
      }
      final marker = (m.group(2) ?? m.group(3) ?? '').trim();
      if (marker == '单') {
        ownParity = true;
        tokenWeeks.removeWhere((w) => w.isEven);
      } else if (marker == '双') {
        ownParity = true;
        tokenWeeks.removeWhere((w) => w.isOdd);
      }
      weeks.addAll(tokenWeeks);
    }
    var inferred = false;
    if (weeks.isEmpty) {
      weeks.addAll(fallback);
      inferred = true;
    }
    if (!ownParity) {
      final odd =
          chunk.contains('单周') || RegExp(r'[（(]\s*单\s*[)）]').hasMatch(chunk);
      final even =
          chunk.contains('双周') || RegExp(r'[（(]\s*双\s*[)）]').hasMatch(chunk);
      if (odd && !even) weeks.removeWhere((w) => w.isEven);
      if (even && !odd) weeks.removeWhere((w) => w.isOdd);
    }
    if (weeks.isEmpty) {
      weeks.addAll(fallback);
      inferred = true;
    }
    out.add(
      CourseMeeting(
        day: day,
        startSlot: start,
        endSlot: end,
        weeks: Set.unmodifiable(weeks),
        weeksInferred: inferred,
      ),
    );
  }
  out.sort((a, b) {
    final d = a.day.compareTo(b.day);
    return d != 0 ? d : a.startSlot.compareTo(b.startSlot);
  });
  return out;
}

int _weekday(String s) => switch (s) {
  '一' => 0,
  '二' => 1,
  '三' => 2,
  '四' => 3,
  '五' => 4,
  '六' => 5,
  _ => 6,
};

String describeMeeting(CourseMeeting m) {
  final slot = m.startSlot == m.endSlot
      ? '${m.startSlot + 1}'
      : '${m.startSlot + 1}-${m.endSlot + 1}';
  final list = m.weeks.toList()..sort();
  final parts = <String>[];
  var start = list.first;
  var prev = list.first;
  for (var i = 1; i < list.length; i++) {
    final w = list[i];
    if (w == prev + 1) {
      prev = w;
      continue;
    }
    parts.add(start == prev ? '$start' : '$start-$prev');
    start = w;
    prev = w;
  }
  parts.add(start == prev ? '$start' : '$start-$prev');
  return '${weekdayNames[m.day.clamp(0, 6)]} $slot节（${parts.join(',')}周）';
}
