import 'timetable_adjustments.dart';
import 'timetable_store.dart';

/// 本机课表只读快照。按日查询只返回当天实际课次与日程，不泄露其它日期的备注。
///
/// 课程已经按单双周展开成 weekStart/weekEnd 段（与课表页、桌面卡片同一算法），
/// 拓展不需要理解教务原始周数据。
class TimetableSnapshot {
  TimetableSnapshot._();

  /// 不传 semester 时用当前学期，明确指定不存在的学期则返回空快照。
  static Future<Map<String, Object?>> snapshot(Object? args) async {
    final store = TimetableStore.instance;
    if (!store.loaded) await store.load();
    final wanted = args is Map ? '${args['semester'] ?? ''}'.trim() : '';
    final date = args is Map ? args['date'] as String? : null;

    var key = wanted;
    if (key.isEmpty) key = store.active;
    if (key.isEmpty && store.semesters.isNotEmpty) {
      key = store.semesters.keys.first;
    }
    final tt = key.isEmpty ? null : store.semesters[key];
    final now = DateTime.now();

    if (tt == null) {
      return {
        'semester': {
          'key': key,
          'name': '',
          'startDate': '',
          'weekCount': 0,
          'week': 0,
        },
        'semesters': _semesterList(store),
        'slots': {
          'starts': TimetableStore.slotStarts,
          'ends': TimetableStore.slotEnds,
        },
        if (date == null) 'courses': const <Object?>[],
        'effectiveCourses': const <Object?>[],
        if (date != null) 'date': date,
        'events': const <Object?>[],
        'today': TimetableStore.iso(now),
        'updatedAt': store.updatedAt,
      };
    }

    final week = TimetableStore.locateToday(tt.startDate, tt.weekCount) ?? 0;
    final courses = date != null
        ? <TtCourse>[]
        : (<TtCourse>[
            ...TimetableStore.deriveImported(tt),
            ...tt.courses,
          ].where((c) => c.name.trim().isNotEmpty).toList()..sort((a, b) {
            final d = a.day.compareTo(b.day);
            return d != 0 ? d : a.slotStart.compareTo(b.slotStart);
          }));
    final day = date == null ? null : DateTime.parse(date);

    return {
      'semester': {
        'key': key,
        'name': store.semesterLabel(key) ?? tt.name,
        'startDate': tt.startDate,
        'weekCount': tt.weekCount,
        'week': week,
      },
      'semesters': _semesterList(store),
      'slots': {
        'starts': TimetableStore.slotStarts,
        'ends': TimetableStore.slotEnds,
      },
      if (date == null) 'courses': [for (final c in courses) _courseJson(c)],
      if (date != null) 'date': date,
      'effectiveCourses': [
        for (final l in ttProjectLessons(tt))
          if (date == null || l.dateISO == date)
            {
              ..._courseJson(l),
              'lessonKey': l.lessonKey,
              'week': l.week,
              'columnDay': l.columnDay,
              'date': l.dateISO,
              'startMin': l.startMin,
              'endMin': l.endMin,
              'adjusted': l.adjusted,
            },
      ],
      'events': [
        for (final e in tt.events)
          if (day == null)
            _eventJson(e)
          else if (TimetableStore.eventOccursOn(tt, e, day))
            _occurrence(tt, e, day),
      ],
      'today': TimetableStore.iso(now),
      'updatedAt': store.updatedAt,
    };
  }

  static Map<String, Object?> _occurrence(
    SemesterTt tt,
    TtEvent e,
    DateTime date,
  ) {
    final start = TimetableStore.semesterStartOf(tt);
    final (from, to) = start == null
        ? (e.start, e.end)
        : e.timeOn(date, semesterStart: start);
    return {
      'date': TimetableStore.iso(date),
      'name': e.name,
      'place': e.place,
      'start': from,
      'end': to,
      'kind': e.kind,
      'seat': e.seat,
      'note': e.note,
    };
  }

  static List<Map<String, Object?>> _semesterList(TimetableStore store) => [
    for (final entry in store.semesters.entries)
      {
        'key': entry.key,
        'name': store.semesterLabel(entry.key) ?? entry.value.name,
        'startDate': entry.value.startDate,
        'weekCount': entry.value.weekCount,
      },
  ];

  static Map<String, Object?> _courseJson(TtCourse c) => {
    'id': c.id,
    'name': c.name,
    'place': c.place,
    'teachers': c.teachers,
    'day': c.day,
    'slotStart': c.slotStart,
    'slotEnd': c.slotEnd,
    'weekType': c.weekType,
    'weekStart': c.weekStart,
    'weekEnd': c.weekEnd,
    'code': c.code,
    'clazz': c.clazz,
  };

  static Map<String, Object?> _eventJson(TtEvent e) => {
    'id': e.id,
    'name': e.name,
    'place': e.place,
    'date': e.date,
    'day': e.day,
    'start': e.start,
    'end': e.end,
    'seat': e.seat,
    'note': e.note,
    'kind': e.kind,
    'repeat': e.repeat,
    'repeatStart': e.repeatStart,
    'repeatEnd': e.repeatEnd,
    // 自定义重复的每一段（星期 / 单双周 / 各段时间与日期范围）：
    // 情侣课表用它判「TA 的这条日程今天几点到几点」，缺省时按每周日程退化。
    if (e.segments.isNotEmpty)
      'segments': [
        for (final s in e.segments)
          {
            'weekdays': s.weekdays,
            'start': s.start,
            'end': s.end,
            'parity': s.parity,
            'from': s.from,
            'to': s.to,
          },
      ],
  };
}
