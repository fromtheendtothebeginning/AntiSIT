import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'timetable_text.dart';

import 'timetable_ics_service.dart';
import 'timetable_projection.dart';

import 'timetable_calendar.dart';

/// 「导出 / 导入日历」页：把课表（与日程）导出成 iCalendar（`.ics`，RFC 5545），
/// 或把别的日历文件导进来当日程；格式与取舍见 [TimetableIcs]。
class TimetableIcsPage extends StatefulWidget {
  const TimetableIcsPage({super.key, required this.xnm, required this.xqm});

  final String xnm;
  final String xqm;

  /// 分享实现：默认写临时文件 + 系统分享面板；测试里换掉，避免碰平台通道。
  @visibleForTesting
  static Future<void> Function(String text, String fileName)? shareOverride;

  /// 过滤 + 转成课表的日程（[TtEvent]）：学期范围外丢掉，与已有日程重复的丢掉。
  /// 纯函数，便于单测（选文件那一步要走平台通道，测不了）。
  @visibleForTesting
  static ({List<TtEvent> items, String summary}) planImport(
    List<IcsEvent> parsed,
    SemesterTt tt,
  ) => planIcsImport(parsed, tt);

  @override
  State<TimetableIcsPage> createState() => _TimetableIcsPageState();
}

class _TimetableIcsPageState extends State<TimetableIcsPage> {
  SemesterTt get tt => TimetableStore.instance.semester(widget.xnm, widget.xqm);

  final _projection = TimetableProjection();

  IcsScope _scope = IcsScope.week;
  final Set<String> _offCourses = {}; // 取消勾选的课程 id
  final Set<String> _offEvents = {};
  bool _busy = false;

  bool get _hasStart => TimetableStore.semesterStartOf(tt) != null;

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(msg, style: const TextStyle(fontSize: 13)),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  String _buildIcs(List<TtOccurrence> items) => TimetableIcs.encodeOccurrences(
    items,
    calendarName: [
      tts('icsExport.calendarName'),
      if (tt.name.isNotEmpty) tt.name,
      _scope.label,
    ].join(' · '),
  );

  String get _fileName =>
      'antisit-timetable-${TimetableStore.iso(DateTime.now())}-${_scope.name}.ics';

  /// 导出并分享；分享面板不可用时退回复制全文。
  Future<void> _export(List<TtOccurrence> items) async {
    if (items.isEmpty) {
      _toast(tts('icsExport.empty'));
      return;
    }
    setState(() => _busy = true);
    final text = _buildIcs(items);
    try {
      final share = TimetableIcsPage.shareOverride ?? shareIcsFile;
      await share(text, _fileName);
      _toast(tts('icsExport.done', [items.length, _fileName]));
    } catch (e) {
      if (await copyTextToClipboard(text)) {
        _toast(tts('icsExport.shareFailed', [e]));
      } else {
        if (mounted) showErr(context, e, title: tts('icsExport.failed'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 交给系统日历打开：写一份 .ics，唤起设备上的日历 App 自己导入。
  Future<void> _openInCalendar(List<TtOccurrence> items) async {
    if (items.isEmpty) {
      _toast(tts('icsExport.empty'));
      return;
    }
    if (!SystemCalendarOpen.supported) {
      _toast(tts('icsExport.calendarUnsupported'));
      return;
    }
    setState(() => _busy = true);
    try {
      final ok = await SystemCalendarOpen.open(_buildIcs(items), _fileName);
      if (!mounted) return;
      _toast(
        ok
            ? tts('icsExport.calendarHanded', [items.length])
            : tts('icsExport.calendarNoApp'),
      );
    } catch (e) {
      if (mounted) showErr(context, e, title: tts('icsExport.calendarFailed'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copy(String text) async {
    if (await copyTextToClipboard(text)) {
      _toast(tts('icsExport.copiedLines', [text.split('\n').length]));
    } else {
      _toast(tts('icsExport.copyFailed'));
    }
  }

  /// 选一个 .ics，解析后先给出预览，确认后把日程写入本地。
  Future<void> _import() async {
    if (!_hasStart) {
      _toast(tts('icsExport.needStart'));
      return;
    }
    XFile? picked;
    try {
      picked = await openFile(
        acceptedTypeGroups: [
          XTypeGroup(
            label: tts('icsExport.calendarFile'),
            extensions: const ['ics', 'ical'],
          ),
        ],
      );
    } catch (e) {
      if (mounted) {
        showErr(
          context,
          tts('icsExport.pickerFailed', [e]),
          title: tts('icsExport.importFailed'),
        );
      }
      return;
    }
    if (picked == null) return;

    List<IcsEvent> parsed;
    try {
      parsed = TimetableIcs.parse(
        utf8.decode(await picked.readAsBytes(), allowMalformed: true),
      );
    } catch (e) {
      if (mounted) {
        showErr(
          context,
          tts('icsExport.readFailed', [e]),
          title: tts('icsExport.importFailed'),
        );
      }
      return;
    }
    if (!mounted) return;
    if (parsed.isEmpty) {
      _toast(tts('icsExport.noEvents'));
      return;
    }

    final plan = TimetableIcsPage.planImport(parsed, tt);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tts('icsExport.importTitle')),
        content: Text(
          plan.summary,
          style: const TextStyle(fontSize: 13, height: 1.7),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tts('form.cancel')),
          ),
          FilledButton(
            onPressed: plan.items.isEmpty
                ? null
                : () => Navigator.pop(ctx, true),
            child: Text(tts('icsExport.import')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    tt.events.addAll(plan.items);
    await TimetableStore.instance.save();
    if (!mounted) return;
    setState(() {});
    _toast(tts('icsExport.imported', [plan.items.length]));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([AppState.I, TimetableStore.revision]),
      builder: (context, _) {
        // 勾选按课程 id 生效，只建一个勾选框。预览和文件仍保留每一次上课。
        final courses = <String, List<TtLesson>>{};
        for (final lesson in _projection.lessonsFor(tt)) {
          (courses[lesson.id] ??= []).add(lesson);
        }
        final picked = courses.entries
            .where((e) => !_offCourses.contains(e.key))
            .toList();
        final events = tt.events
            .where((e) => !_offEvents.contains(e.id))
            .toList();
        final items = TimetableIcs.occurrences(
          tt: tt,
          courses: [for (final entry in picked) ...entry.value],
          events: events,
          scope: _scope,
          slotStarts: TimetableStore.slotStarts,
          slotEnds: TimetableStore.slotEnds,
        );
        final eventCount = items.where((i) => i.isEvent).length;
        // 顶栏留白要在建 Scaffold 之前算（body 里的 MediaQuery 已被扣掉状态栏）
        final topInset = glassTopInset(context);
        return Scaffold(
          // 顶栏是悬浮玻璃条：内容从它底下穿过去，渐变模糊才有东西可糊
          extendBodyBehindAppBar: glassTopBarEnabled,
          appBar: glassAppBar(context, title: Text(tts('icsExport.title'))),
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
                        tts('icsExport.titleExport'),
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        tts('icsExport.about'),
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.7,
                          color: SemColors.textSecondary,
                        ),
                      ),
                      if (!_hasStart) ...[
                        const SizedBox(height: 8),
                        Text(
                          tts('icsExport.noSemester'),
                          style: TextStyle(
                            fontSize: 12,
                            color: SemColors.danger,
                            height: 1.6,
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      SegmentedButton<IcsScope>(
                        showSelectedIcon: false,
                        style: const ButtonStyle(
                          visualDensity: VisualDensity.compact,
                        ),
                        segments: [
                          for (final s in IcsScope.values)
                            ButtonSegment(value: s, label: Text(s.label)),
                        ],
                        selected: {_scope},
                        onSelectionChanged: (v) =>
                            setState(() => _scope = v.first),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        '${tts('icsExport.range', [_scope.label, items.length])}'
                        '${tts('icsExport.rangeCourses', [items.length - eventCount])}'
                        '${tts('icsExport.rangeEvents', [eventCount])}',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: SemColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: _busy || items.isEmpty
                                  ? null
                                  : () => _export(items),
                              icon: const Icon(
                                Icons.ios_share_rounded,
                                size: 18,
                              ),
                              label: Text(tts('icsExport.share')),
                            ),
                          ),
                          const SizedBox(width: 10),
                          OutlinedButton(
                            onPressed: items.isEmpty
                                ? null
                                : () => _copy(_buildIcs(items)),
                            child: Text(tts('icsExport.copy')),
                          ),
                        ],
                      ),
                      if (SystemCalendarOpen.supported) ...[
                        const SizedBox(height: 8),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.tonalIcon(
                            onPressed: _busy || items.isEmpty
                                ? null
                                : () => _openInCalendar(items),
                            icon: const Icon(
                              Icons.event_available_outlined,
                              size: 18,
                            ),
                            label: Text(tts('icsExport.openInCalendar')),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          tts('icsExport.calendarHelp'),
                          style: TextStyle(
                            fontSize: 11.5,
                            height: 1.6,
                            color: SemColors.textMuted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                _pickCard(
                  title: tts('icsExport.courses', [
                    picked.length,
                    courses.length,
                  ]),
                  empty: tts('icsExport.noCourses'),
                  entries: [
                    for (final entry in courses.entries)
                      (
                        id: entry.key,
                        title: entry.value.first.name,
                        subtitle: _courseSubtitle(entry.value),
                        checked: !_offCourses.contains(entry.key),
                      ),
                  ],
                  off: _offCourses,
                ),
                const SizedBox(height: 10),
                _pickCard(
                  title: tts('icsExport.events', [
                    events.length,
                    tt.events.length,
                  ]),
                  empty: tts('icsExport.noEventsHint'),
                  entries: [
                    for (final e in tt.events)
                      (
                        id: e.id,
                        title: e.name,
                        subtitle: _eventSubtitle(e),
                        checked: !_offEvents.contains(e.id),
                      ),
                  ],
                  off: _offEvents,
                ),
                const SizedBox(height: 10),
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tts('icsExport.importAbout'),
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        tts('icsExport.importHelp'),
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.7,
                          color: SemColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _import,
                        icon: const Icon(Icons.file_open_outlined, size: 18),
                        label: Text(tts('icsExport.pickFile')),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// 一组可勾选条目（课程 / 日程），标题行带全选 / 全不选。
  Widget _pickCard({
    required String title,
    required String empty,
    required List<({String id, String title, String subtitle, bool checked})>
    entries,
    required Set<String> off,
  }) {
    final allOn = entries.isEmpty || entries.every((e) => e.checked);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
              ),
              if (entries.isNotEmpty)
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () => setState(() {
                    off.clear();
                    if (allOn) off.addAll(entries.map((e) => e.id));
                  }),
                  child: Text(
                    allOn
                        ? tts('icsExport.selectNone')
                        : tts('icsExport.selectAll'),
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
            ],
          ),
          if (entries.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                empty,
                style: TextStyle(
                  fontSize: 12,
                  color: SemColors.textMuted,
                  height: 1.6,
                ),
              ),
            )
          else
            for (final e in entries)
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: e.checked,
                title: Text(e.title, style: const TextStyle(fontSize: 13.5)),
                subtitle: Text(
                  e.subtitle,
                  style: const TextStyle(fontSize: 11.5),
                ),
                onChanged: (v) => setState(
                  () => v == true ? off.remove(e.id) : off.add(e.id),
                ),
              ),
        ],
      ),
    );
  }

  /// 重复日程的起止日期片段：MM/DD；空串换成 [empty]（不限 / 学期末）。
  static String _shortDate(String iso, String empty) {
    if (iso.isEmpty) return empty;
    return iso.length >= 10 ? iso.substring(5).replaceAll('-', '/') : iso;
  }

  String _courseSubtitle(List<TtLesson> lessons) {
    final c = lessons.first;
    final weeks = <int, Set<int>>{};
    for (final lesson in lessons) {
      (weeks[lesson.columnDay] ??= {}).add(lesson.week);
    }
    return [
      for (final entry in weeks.entries)
        '${tts('week.dayName', [tts('week.dayNames')[entry.key]])} '
            '${tts('week.slotRange', [c.slotStart + 1, c.slotEnd + 1])} '
            '${describeCourseWeeks(entry.value)}',
      if (c.place.isNotEmpty) c.place,
      if (c.teachers.isNotEmpty) c.teachers,
    ].join(' · ');
  }

  String _eventSubtitle(TtEvent e) {
    final wd = tts('week.dayName', [tts('week.dayNames')[e.day.clamp(0, 6)]]);
    // 自定义重复每段各有星期 / 时段，逐段列出来才说得清。
    final when = !e.isRepeating
        ? '${e.date} $wd'
        : e.isCustomRepeat
        ? e.segments.map((s) => '${s.label}（${s.rangeLabel}）').join('；')
        : [
            '${e.repeatLabel}$wd',
            if (e.repeatStart.isNotEmpty || e.repeatEnd.isNotEmpty)
              '${_shortDate(e.repeatStart, tts('form.any'))} ~ '
                  '${_shortDate(e.repeatEnd, tts('segment.endDateHint'))}',
          ].join(' · ');
    return [
      when,
      if (!e.isCustomRepeat && e.start.isNotEmpty) '${e.start}-${e.end}',
      if (e.place.isNotEmpty) e.place,
      if (e.kind == 'exam') tts('course.exam'),
    ].join(' · ');
  }
}
