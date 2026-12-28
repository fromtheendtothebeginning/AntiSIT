import 'package:campus_core/campus_core.dart';

/// 给拓展的课表接口（ctx.timetable）：
/// 只读、只返回**当前生效学期**的课程 / 日程与作息，不包含成绩、学籍、凭据。
///
/// 课程已经按单双周展开成 weekStart/weekEnd 段（与课表页、桌面卡片同一算法），
/// 拓展不需要理解教务原始周数据。
class ExtTimetable {
  ExtTimetable._();

  /// {semester?} → 课表快照；不传 / 找不到就用当前学期。
  static Future<Map<String, Object?>> snapshot(Object? args) async {
    final store = TimetableStore.instance;
    if (!store.loaded) await store.load();
    final wanted = args is Map ? '${args['semester'] ?? ''}'.trim() : '';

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
        'courses': const <Object?>[],
        'events': const <Object?>[],
        'today': TimetableStore.iso(now),
        'updatedAt': store.updatedAt,
      };
    }

    final week = TimetableStore.locateToday(tt.startDate, tt.weekCount) ?? 0;
    final courses =
        <TtCourse>[
          ...TimetableStore.deriveImported(tt),
          ...tt.courses,
        ].where((c) => c.name.trim().isNotEmpty).toList()..sort((a, b) {
          final d = a.day.compareTo(b.day);
          return d != 0 ? d : a.slotStart.compareTo(b.slotStart);
        });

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
      'courses': [for (final c in courses) _courseJson(c)],
      'effectiveCourses': [
        for (final l in ttProjectLessons(tt))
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
      'events': [for (final e in tt.events) _eventJson(e)],
      'today': TimetableStore.iso(now),
      'updatedAt': store.updatedAt,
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
