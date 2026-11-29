import 'core_text.dart';
import 'json_num.dart';

/// 一段重复安排：从 [from] 到 [to]（含两端，YYYY-MM-DD）这段日子里，
/// [weekdays]（0=周一）的这几天、[start]~[end]（HH:mm）这个时段。
///
/// 一条日程可以有多段，彼此错开着来：
///   · 「每周一周二」= 一段，weekdays = [0, 1]；
///   · 「单周周一、双周周二」= 两段，时段相同、日期错开，各自挑单 / 双周；
///   · 「3/1~4/30 单周周一 9:00-10:00，双周周二 14:00-15:00」= 两段，
///     from/to 相同，weekdays / parity / 时段各不相同。
///
/// 老数据没有这个字段：单段日程由 repeat + day + repeatStart / repeatEnd + 自身时刻
/// 现推一段（见 TtEvent.segments），升级后课表不变形。
class TtEventSegment {
  TtEventSegment({
    required List<int> weekdays,
    required this.start,
    required this.end,
    this.parity = parityAll,
    this.from = '',
    this.to = '',
  }) : weekdays = normWeekdays(weekdays);

  /// 这段里要出现的星期（0=周一；升序、去重、至少一个）。
  final List<int> weekdays;

  /// 这段自己的时刻（HH:mm；空串 = 整天，按 00:00–23:59 摆）。
  final String start;
  final String end;

  /// 单双周：all / odd / even。
  final String parity;

  /// 这段的日子范围（含两端）；空 = 从学期起点到学期末。
  final String from;
  final String to;

  static const String parityAll = 'all';
  static const String parityOdd = 'odd';
  static const String parityEven = 'even';

  /// 单双周选项（值, 中文名）：中文名走文案表，所以是 getter 而不是 const。
  static List<(String, String)> get parityOptions => [
    (parityAll, coreT('parity.all')),
    (parityOdd, coreT('parity.odd')),
    (parityEven, coreT('parity.even')),
  ];

  /// 星期归一：越界丢掉、去重、升序；一个都不剩时退回周一。
  static List<int> normWeekdays(List<int> raw) {
    final set = <int>{
      for (final w in raw)
        if (w >= 0 && w <= 6) w,
    };
    if (set.isEmpty) set.add(0);
    return set.toList()..sort();
  }

  /// 单双周的中文名（每周 / 单周 / 双周）。
  String get parityLabel => switch (parity) {
    parityOdd => coreT('parity.odd'),
    parityEven => coreT('parity.even'),
    _ => coreT('parity.all'),
  };

  /// 星期们的短名：周一 / 周一·周二 / 周一·二·三。
  String get weekdaysLabel {
    final names = coreT('picker.weekNames');
    if (weekdays.length == 1) {
      return coreT('parity.day', [names[weekdays.first]]);
    }
    if (weekdays.length <= 3) {
      return weekdays.map((w) => coreT('parity.day', [names[w]])).join('·');
    }
    return coreT('parity.daySlash', [weekdays.map((w) => names[w]).join('/')]);
  }

  /// 整段说明：「周一 14:00~15:30」「单周周二 09:00~10:00」。
  String get label {
    final head = parity == parityAll
        ? weekdaysLabel
        : '$parityLabel$weekdaysLabel';
    final span = start.isEmpty ? '' : '$start${end.isEmpty ? '' : '~$end'}';
    return [head, if (span.isNotEmpty) span].join(' ');
  }

  /// 日期范围说明（空 = 不限起止）。
  String get rangeLabel => from.isEmpty && to.isEmpty
      ? coreT('parity.anyRange')
      : coreT('parity.range', [
          from.isEmpty ? coreT('parity.any') : from,
          to.isEmpty ? coreT('parity.semesterEnd') : to,
        ]);

  TtEventSegment copyWith({
    List<int>? weekdays,
    String? start,
    String? end,
    String? parity,
    String? from,
    String? to,
  }) => TtEventSegment(
    weekdays: weekdays ?? this.weekdays,
    start: start ?? this.start,
    end: end ?? this.end,
    parity: parity ?? this.parity,
    from: from ?? this.from,
    to: to ?? this.to,
  );

  factory TtEventSegment.fromJson(Map<String, dynamic> j) => TtEventSegment(
    weekdays: ((j['weekdays'] as List?) ?? const [])
        .map((v) => asInt(v) ?? -1)
        .where((i) => i >= 0 && i <= 6)
        .toList(),
    start: '${j['start'] ?? ''}',
    end: '${j['end'] ?? ''}',
    parity: normParity('${j['parity'] ?? ''}'),
    from: '${j['from'] ?? ''}',
    to: '${j['to'] ?? ''}',
  );

  Map<String, dynamic> toJson() => {
    'weekdays': weekdays,
    'start': start,
    'end': end,
    'parity': parity,
    if (from.isNotEmpty) 'from': from,
    if (to.isNotEmpty) 'to': to,
  };

  static String normParity(String s) {
    final t = s.trim();
    return t == parityOdd || t == parityEven ? t : parityAll;
  }
}
