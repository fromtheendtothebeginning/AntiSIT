import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'timetable_cards.dart';
import 'timetable_grid.dart';
import 'timetable_nav.dart';
import 'timetable_shell.dart';
import 'timetable_text.dart';

/// 抢课预览课表：只读，只显示周数，不显示日期与调休。
///
/// 复用主课程表的周/日网格、翻页与底部导航，差异只在数据来源（不落盘、
/// 不读写 TimetableStore）、表头不显示日期、不套用调休，也没有编辑入口。
class TimetablePreviewPage extends StatefulWidget {
  const TimetablePreviewPage({
    super.key,
    required this.data,
    this.refresh,
    this.fromCache = false,
  });

  final TimetablePreviewData data;
  final Future<TimetablePreviewData> Function()? refresh;
  final bool fromCache;

  @override
  State<TimetablePreviewPage> createState() => _TimetablePreviewPageState();
}

class _TimetablePreviewPageState extends State<TimetablePreviewPage> {
  late TimetablePreviewData _data;
  late List<TtCourse> _courses;
  late Map<String, TimetablePreviewCourse> _meta;
  final PageController _pc = PageController();
  final PageController _dayPc = PageController();
  final List<GlobalKey> _dayProbeKeys = List.generate(7, (_) => GlobalKey());
  int _shownWeek = 1;
  int _shownDay = 0;
  bool _dayView = false;
  bool _fromCache = false;
  bool _refreshing = false;
  bool _refreshFailed = false;
  double _dayPagerH = 0;

  int get _weekCount => _data.weekCount.clamp(1, kCoursePlanMaxWeeks);

  @override
  void initState() {
    super.initState();
    _data = widget.data;
    _fromCache = widget.fromCache;
    _rebuildCourses();
    if (widget.refresh != null &&
        widget.fromCache &&
        AppState.I.autoRefreshTools) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_refresh());
      });
    }
  }

  void _rebuildCourses() {
    final built = _expandPreviewCourses(_data);
    _courses = built.$1;
    _meta = built.$2;
  }

  void _clampView() {
    _shownWeek = _shownWeek.clamp(1, _weekCount);
    _shownDay = _shownDay.clamp(0, 6);
  }

  void _syncControllers() {
    if (!mounted) return;
    final week = (_shownWeek - 1).clamp(0, _weekCount - 1);
    if (_pc.hasClients) _pc.jumpToPage(week);
    if (_dayView && _dayPc.hasClients) {
      final day = ((_shownWeek - 1) * 7 + _shownDay).clamp(
        0,
        _weekCount * 7 - 1,
      );
      _dayPc.jumpToPage(day);
    }
  }

  Future<void> _refresh() async {
    final refresh = widget.refresh;
    if (refresh == null || _refreshing) return;
    setState(() {
      _refreshing = true;
      _refreshFailed = false;
    });
    try {
      final data = await refresh();
      if (!mounted) return;
      setState(() {
        _data = data;
        _fromCache = false;
        _refreshing = false;
        _refreshFailed = false;
        _rebuildCourses();
        _clampView();
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncControllers());
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _refreshing = false;
        _refreshFailed = true;
      });
    }
  }

  @override
  void dispose() {
    _pc.dispose();
    _dayPc.dispose();
    super.dispose();
  }

  /// 上游的周次集合可能是不连续的：按连续段拆成 TtCourse 行，
  /// 网格的 coversWeek 才能准确判断每周是否出现。
  static (List<TtCourse>, Map<String, TimetablePreviewCourse>)
  _expandPreviewCourses(TimetablePreviewData data) {
    final out = <TtCourse>[];
    final meta = <String, TimetablePreviewCourse>{};
    var n = 0;
    for (final c in data.courses) {
      final ws = c.weeks.toList()..sort();
      if (ws.isEmpty) {
        final id = 'pv-${n++}';
        meta[id] = c;
        out.add(
          TtCourse(
            id: id,
            name: c.name,
            place: c.place,
            teachers: c.teachers,
            day: c.day,
            slotStart: c.startSlot,
            slotEnd: c.endSlot,
            weekType: 'all',
            weekStart: 1,
            weekEnd: 1,
            code: c.code,
            clazz: c.sectionName,
          ),
        );
        continue;
      }
      var start = ws.first;
      var prev = ws.first;
      void emit() {
        final id = 'pv-${n++}';
        meta[id] = c;
        out.add(
          TtCourse(
            id: id,
            name: c.name,
            place: c.place,
            teachers: c.teachers,
            day: c.day,
            slotStart: c.startSlot,
            slotEnd: c.endSlot,
            weekType: 'all',
            weekStart: start,
            weekEnd: prev,
            code: c.code,
            clazz: c.sectionName,
          ),
        );
      }

      for (var i = 1; i < ws.length; i++) {
        if (ws[i] == prev + 1) {
          prev = ws[i];
          continue;
        }
        emit();
        start = ws[i];
        prev = ws[i];
      }
      emit();
    }
    return (out, meta);
  }

  TimetablePreviewCourse? _metaOf(TtCourse c) => _meta[c.id];

  void _toggleView() {
    if (!_dayView) {
      setState(() => _dayView = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_dayPc.hasClients) return;
        final target = ((_shownWeek - 1) * 7 + _shownDay).clamp(
          0,
          _weekCount * 7 - 1,
        );
        _dayPc.jumpToPage(target);
      });
    } else {
      setState(() => _dayView = false);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_pc.hasClients) return;
        _pc.jumpToPage((_shownWeek - 1).clamp(0, _weekCount - 1));
      });
    }
  }

  void _goWeek(int week) {
    final target = week.clamp(1, _weekCount) - 1;
    if (_pc.hasClients) {
      _pc.animateToPage(
        target,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
      );
    } else {
      setState(() => _shownWeek = target + 1);
    }
  }

  void _goDay(int week, int day) {
    final idx = ((week - 1) * 7 + day).clamp(0, _weekCount * 7 - 1);
    if (_dayPc.hasClients) {
      _dayPc.animateToPage(
        idx,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _measureDayPager() {
    if (!mounted || !_dayView) return;
    var maxH = 0.0;
    for (final key in _dayProbeKeys) {
      final box = key.currentContext?.findRenderObject() as RenderBox?;
      if (box != null && box.hasSize) maxH = math.max(maxH, box.size.height);
    }
    if (maxH > 0 && (maxH - _dayPagerH).abs() > 0.5) {
      setState(() => _dayPagerH = maxH);
    }
  }

  Widget _weekPager() => buildWeekPager(
    controller: _pc,
    weekCount: _weekCount,
    onPageChanged: (i) => setState(() => _shownWeek = i + 1),
    gridBuilder: (week) => buildWeekGrid(
      tt: SemesterTt(weekCount: _weekCount),
      week: week,
      todayWeek: null,
      allCourses: _courses,
      loggedIn: true,
      directMode: true,
      previewMode: true,
      onCourseTap: (c, _) => _showCourse(c),
      onEventTap: (_) {},
    ),
  );

  Widget _dayPager(double width) => buildDayPager(
    controller: _dayPc,
    width: width,
    height: _dayPagerH == 0 ? 320 : _dayPagerH,
    weekCount: _weekCount,
    probeWeek: _shownWeek,
    probeKeys: _dayProbeKeys,
    onPageChanged: (idx) => setState(() {
      _shownWeek = idx ~/ 7 + 1;
      _shownDay = idx % 7;
    }),
    bodyBuilder: _dayBody,
  );

  Widget _dayBody(int week, int day) => buildDayBody(
    tt: SemesterTt(weekCount: _weekCount),
    allCourses: _courses,
    week: week,
    day: day,
    todayWeek: null,
    onCourseTap: (c, _) => _showCourse(c),
    onEventTap: (_) {},
  );

  String _sourceLabel(String kind) => switch (kind) {
    'target' => tts('preview.source.target'),
    'attached' => tts('preview.source.attached'),
    _ => tts('preview.source.selected'),
  };

  void _showCourse(TtCourse c) {
    final m = _metaOf(c);
    if (m == null) return;
    final color = switch (m.kind) {
      'target' => SemColors.accent,
      'attached' => SemColors.info,
      _ => SemColors.textSecondary,
    };
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      m.name,
                      style: Theme.of(ctx).textTheme.titleLarge,
                    ),
                  ),
                  Capsule(_sourceLabel(m.kind), color: color),
                ],
              ),
              const SizedBox(height: 12),
              _row(tts('course.time'), _previewMeetingLine(m)),
              if (m.weeksInferred)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    tts('preview.inferredOne'),
                    style: TextStyle(fontSize: 12, color: SemColors.info),
                  ),
                ),
              _row(tts('course.place'), m.place.isEmpty ? '-' : m.place),
              _row(
                tts('course.teachers'),
                m.teachers.isEmpty ? '-' : m.teachers,
              ),
              if (m.sectionName.isNotEmpty)
                _row(tts('course.class'), m.sectionName),
              if (m.code.isNotEmpty) _row(tts('course.code'), m.code),
            ],
          ),
        ),
      ),
    );
  }

  String _previewMeetingLine(TimetablePreviewCourse m) {
    final slot = m.startSlot == m.endSlot
        ? '第${m.startSlot + 1}节'
        : '第${m.startSlot + 1}-${m.endSlot + 1}节';
    final weeks = m.weeks.isEmpty ? '' : ' · ${describeCourseWeeks(m.weeks)}';
    return '${kCourseWeekdayNames[m.day.clamp(0, 6)]} $slot$weeks';
  }

  Widget _row(String k, String v) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 64,
          child: Text(
            k,
            style: TextStyle(fontSize: 12.5, color: SemColors.textMuted),
          ),
        ),
        Expanded(
          child: Text(v, style: const TextStyle(fontSize: 13.5, height: 1.45)),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final topInset = glassTopInset(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      extendBodyBehindAppBar: glassTopBarEnabled,
      appBar: glassAppBar(
        context,
        title: Text(_data.title, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            onPressed: _toggleView,
            icon: Icon(
              _dayView
                  ? Icons.calendar_view_week_rounded
                  : Icons.calendar_view_day_rounded,
            ),
            tooltip: tts(_dayView ? 'view.week' : 'view.day'),
          ),
        ],
      ),
      body: GlassFadedBody(
        barHeight: topInset,
        child: Stack(
          children: [
            Positioned.fill(
              child: SingleChildScrollView(
                padding: EdgeInsets.only(
                  top: topInset + 6,
                  bottom: 90 + bottomInset,
                ),
                child: Column(
                  children: [
                    if (widget.refresh != null)
                      ToolRefreshBar(
                        refreshing: _refreshing,
                        fromCache: _fromCache,
                        failed: _refreshFailed,
                        onRefresh: () => unawaited(_refresh()),
                      ),
                    if (_data.inferredWeeks)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: Text(
                          tts('preview.inferred'),
                          style: TextStyle(fontSize: 12, color: SemColors.info),
                        ),
                      ),
                    if (_dayView)
                      LayoutBuilder(
                        builder: (context, cons) {
                          WidgetsBinding.instance.addPostFrameCallback(
                            (_) => _measureDayPager(),
                          );
                          return _dayPager(cons.maxWidth);
                        },
                      )
                    else
                      _weekPager(),
                  ],
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 12 + bottomInset,
              child: _dayView
                  ? buildDayNav(
                      shownWeek: _shownWeek,
                      shownDay: _shownDay,
                      weekCount: _weekCount,
                      onGoDay: _goDay,
                      onTitleTap: () {},
                    )
                  : buildWeekNav(
                      shownWeek: _shownWeek,
                      weekCount: _weekCount,
                      onPrev: _shownWeek > 1
                          ? () => _goWeek(_shownWeek - 1)
                          : null,
                      onNext: _shownWeek < _weekCount
                          ? () => _goWeek(_shownWeek + 1)
                          : null,
                      onTitleTap: () {},
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
