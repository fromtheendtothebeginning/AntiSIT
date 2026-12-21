import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'course_selected_models.dart';
import 'course_select_text.dart';
import 'course_select_ui.dart';

/// 统一的已选课程二级页：跨轮次平铺展示选上、待选、被筛与未知状态，
/// 支持逐门确认退课；被筛行只读，任一来源不完整时降级只读但保留已读到的行。
class CourseSelectedPage extends StatefulWidget {
  const CourseSelectedPage({super.key, this.scope, this.scopes = const []});

  /// 兼容旧调用：只读一个轮次。
  final CourseScope? scope;

  /// 当前选课页的全部轮次；非空时优先于 [scope]，都为空时只读被筛课程。
  final List<CourseScope> scopes;

  List<CourseScope> get targetScopes => scopes.isNotEmpty
      ? scopes
      : (scope == null ? const <CourseScope>[] : [scope!]);

  @override
  State<CourseSelectedPage> createState() => _CourseSelectedPageState();
}

class _CourseSelectedPageState extends State<CourseSelectedPage> {
  List<SelectedCourseEntry> _activeEntries = const [];
  List<SelectedCourse> _rejectedRows = const [];
  List<String> _scopeErrors = const [];
  String? _screenedError;
  bool _activeLoading = true;
  bool _screenedLoading = true;
  bool _checking = false;
  String? _droppingKey;
  bool _changed = false;
  int _seq = 0;
  SelectedCourseStatusFilter _statusFilter = SelectedCourseStatusFilter.all;

  bool get _busy => _droppingKey != null || _checking;
  bool get _loading => _activeLoading || _screenedLoading || _checking;
  bool get _readOnly =>
      _scopeErrors.isNotEmpty ||
      _screenedError != null ||
      _activeLoading ||
      _screenedLoading;
  bool get _hasWarnings => _scopeErrors.isNotEmpty || _screenedError != null;

  /// 两个来源的当前快照按既有证据规则合并；不读取旧一代的数据。
  List<SelectedCourseEntry> get _entries => mergeSelectedCourseEntries(
    active: _activeEntries,
    rejected: _rejectedRows,
  );

  String get _errorSummary => [
    if (_scopeErrors.isNotEmpty) _scopeErrors.join('；'),
    if (_screenedError != null) '被筛课程：$_screenedError',
  ].join('\n');

  String _statusFilterLabel(SelectedCourseStatusFilter filter) =>
      switch (filter) {
        SelectedCourseStatusFilter.all => crs('selected.filterAll'),
        SelectedCourseStatusFilter.accepted => crs('selected.filterAccepted'),
        SelectedCourseStatusFilter.pending => crs('selected.filterPending'),
        SelectedCourseStatusFilter.rejected => crs('selected.filterRejected'),
        SelectedCourseStatusFilter.unknown => crs('selected.filterUnknown'),
      };

  Widget _statusFilters() => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        for (final filter in SelectedCourseStatusFilter.values)
          ChoiceChip(
            key: ValueKey('selected-status-filter-${filter.name}'),
            label: Text(_statusFilterLabel(filter)),
            selected: _statusFilter == filter,
            onSelected: (_) => setState(() => _statusFilter = filter),
            labelStyle: const TextStyle(fontSize: 12),
            visualDensity: VisualDensity.compact,
          ),
      ],
    ),
  );

  @override
  void initState() {
    super.initState();
    _load();
  }

  String _errText(Object e) => e is ApiError ? e.message : '$e';

  String _key(SelectedCourseEntry entry) {
    final c = entry.course;
    return '${entry.scope?.id ?? '-'}|${c.courseId}|${c.sectionId}|${c.id}|'
        '${c.raw['jxbmc'] ?? ''}|${c.name}|${entry.state.name}';
  }

  bool _sameCourse(SelectedCourse a, SelectedCourse b) {
    if (a.courseId.isNotEmpty && a.courseId == b.courseId) {
      if (a.sectionId.isNotEmpty && b.sectionId.isNotEmpty) {
        return a.sectionId == b.sectionId;
      }
      return true;
    }
    return a.name.isNotEmpty && a.name == b.name && a.teacher == b.teacher;
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }

  Future<void> _load() async {
    await _startLoad();
  }

  Future<void> _refresh() async {
    if (_busy) return;
    await _startLoad();
  }

  /// 新一代强刷：同时启动两个独立来源。先清空上一代快照，失败来源不保留旧值，
  /// 避免刷新期间用旧轮次与新筛除结果混出错误的课程状态。
  Future<int> _startLoad() async {
    final seq = ++_seq;
    final scopes = List<CourseScope>.unmodifiable(widget.targetScopes);
    setState(() {
      _activeEntries = const [];
      _rejectedRows = const [];
      _scopeErrors = const [];
      _screenedError = null;
      _activeLoading = true;
      _screenedLoading = true;
      _checking = false;
    });
    await Future.wait([_loadActive(seq, scopes), _loadScreened(seq)]);
    return seq;
  }

  /// 已选课程：每个轮次独立并发并在返回时立即落状态。
  /// 某个轮次失败只移除该轮次并记录错误，不取消其它轮次，也不碰被筛来源。
  Future<void> _loadActive(int seq, List<CourseScope> scopes) async {
    if (scopes.isEmpty) {
      if (!mounted || seq != _seq) return;
      setState(() => _activeLoading = false);
      return;
    }
    final slots = List<List<SelectedCourseEntry>?>.filled(scopes.length, null);
    final errors = List<String?>.filled(scopes.length, null);
    List<SelectedCourseEntry> collected() => [
      for (final slot in slots)
        if (slot != null) ...slot,
    ];
    await Future.wait([
      for (var i = 0; i < scopes.length; i++)
        () async {
          final scope = scopes[i];
          try {
            final rows = await ApiClient.I.selectedCourses(scope, force: true);
            if (!mounted || seq != _seq) return;
            slots[i] = [
              for (final row in rows)
                SelectedCourseEntry(scope: scope, course: row),
            ];
            setState(() => _activeEntries = List.unmodifiable(collected()));
          } catch (e) {
            if (!mounted || seq != _seq) return;
            slots[i] = const [];
            errors[i] = '${scope.name}：${_errText(e)}';
            setState(() {
              _activeEntries = List.unmodifiable(collected());
              _scopeErrors = List.unmodifiable(errors.whereType<String>());
            });
          }
        }(),
    ]);
    if (!mounted || seq != _seq) return;
    setState(() => _activeLoading = false);
  }

  /// 被筛课程：只调专门筛除查询，不依赖也不等待任何选课轮次。
  Future<void> _loadScreened(int seq) async {
    try {
      final rows = await ApiClient.I.screenedOutCourses();
      if (!mounted || seq != _seq) return;
      setState(() {
        _rejectedRows = List.unmodifiable(rows);
        _screenedError = null;
        _screenedLoading = false;
      });
    } catch (e) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _rejectedRows = const [];
        _screenedError = _errText(e);
        _screenedLoading = false;
      });
    }
  }

  Future<void> _reloadAfterDrop() async {
    final seq = await _startLoad();
    if (!mounted || seq != _seq) return;
    if (_hasWarnings) {
      _toast(crs('selected.dropRefreshFailed', [_errorSummary]));
    }
  }

  Future<void> _drop(SelectedCourseEntry entry) async {
    final course = entry.course;
    final scope = entry.scope;
    if (_busy) {
      _toast(crs('selected.dropInProgress'));
      return;
    }
    if (_loading) return;
    if (_readOnly) {
      _toast(crs('selected.dropReadOnly'));
      return;
    }
    if (scope == null || !entry.canDrop) {
      _toast(crs('selected.dropUnavailable'));
      return;
    }
    final teacher = course.teacher.trim().isEmpty
        ? ''
        : crs('selected.dropTeacherSuffix', [course.teacher]);
    final sure = await showCourseConfirmDialog(
      context,
      title: crs('selected.dropConfirmTitle'),
      content: Text(
        crs('selected.dropConfirmBody', [course.name, teacher]) +
            (course.hasSubClasses ? crs('selected.dropConfirmSub') : ''),
        style: const TextStyle(fontSize: 13.5, height: 1.6),
      ),
      confirmLabel: crs('selected.drop'),
      destructive: true,
    );
    if (!sure || !mounted) return;
    final key = _key(entry);
    setState(() => _droppingKey = key);
    CourseSelectResult? result;
    Object? failure;
    try {
      result = await ApiClient.I.dropCourse(scope, course);
    } catch (e) {
      failure = e;
    }
    if (!mounted) return;
    if (failure != null) {
      final status = failure is ApiError ? failure.code : null;
      if (status == 401) {
        setState(() => _droppingKey = null);
        _toast(crs('selected.dropSessionExpired'));
        return;
      }
      if (status == 202) {
        setState(() => _droppingKey = null);
        _toast(crs('selected.dropNotSubmitted'));
        return;
      }
      if (status == 404 || !writeOutcomeUncertain(failure)) {
        setState(() => _droppingKey = null);
        final msg = status == 404
            ? crs('selected.dropServerOutdated')
            : _errText(failure);
        _toast(crs('selected.dropFailed', [msg]));
        return;
      }
      result = null;
    }
    if (result != null && result.status == CourseSelectStatus.success) {
      setState(() {
        _activeEntries = _activeEntries
            .where((e) => !_sameCourse(e.course, course))
            .toList(growable: false);
        _rejectedRows = _rejectedRows
            .where((e) => !_sameCourse(e, course))
            .toList(growable: false);
        _changed = true;
      });
      _toast(crs('selected.dropSuccess', [course.name]));
      await _reloadAfterDrop();
      if (!mounted) return;
      setState(() => _droppingKey = null);
      return;
    }
    if (result != null && result.status == CourseSelectStatus.sessionExpired) {
      setState(() => _droppingKey = null);
      _toast(crs('selected.dropSessionExpired'));
      return;
    }
    if (result != null &&
        result.status != CourseSelectStatus.unknown &&
        result.status != CourseSelectStatus.networkRetryable) {
      setState(() => _droppingKey = null);
      final msg = result.message.trim().isNotEmpty
          ? result.message.trim()
          : crs('selected.loadFailed');
      _toast(crs('selected.dropFailed', [msg]));
      return;
    }
    // 结果未确认：绝不重试写请求，改为同时强读已选与筛除状态核对。
    // 只有两个来源都完整成功，才能判断课程是否已消失；任一失败都保留原行与
    // 待核对状态，不把「没读到」当成退课成功。
    _toast(crs('selected.dropUncertain'));
    final seq = ++_seq;
    setState(() => _checking = true);
    final snap = await loadSelectedCoursesOverview(widget.targetScopes);
    if (!mounted || seq != _seq) return;
    if (!snap.complete) {
      setState(() {
        _checking = false;
        _droppingKey = null;
      });
      _toast(crs('selected.dropUncertainRefreshFailed', [snap.errorSummary]));
      return;
    }
    final still = snap.entries.any((e) => _sameCourse(e.course, course));
    setState(() {
      _activeEntries = snap.active;
      _rejectedRows = snap.rejected;
      _scopeErrors = const [];
      _screenedError = null;
      _checking = false;
      if (!still) _changed = true;
      _droppingKey = null;
    });
    if (!still) {
      _toast(crs('selected.dropSuccess', [course.name]));
    } else {
      _toast(crs('selected.dropUncertainStill'));
    }
  }

  Widget _notice(String message) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: CourseNotice(
      icon: Icons.lock_outline_rounded,
      tone: CourseNoticeTone.warning,
      message: message,
      action: TextButton(
        onPressed: _busy ? null : _load,
        style: TextButton.styleFrom(
          visualDensity: VisualDensity.compact,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        child: Text(crs('selected.retry')),
      ),
    ),
  );

  Widget _degradedBanners() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_scopeErrors.isNotEmpty)
        _notice(crs('selected.partialReadOnly', [_scopeErrors.join('；')])),
      if (_screenedError != null)
        _notice(crs('selected.screenedReadOnly', [_screenedError!])),
    ],
  );

  Widget _content(double topInset) {
    if (_loading && _entries.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(16, topInset + 80, 16, 24),
        children: [
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(height: 10),
                Text(
                  crs('selected.loading'),
                  style: TextStyle(fontSize: 13, color: SemColors.textMuted),
                ),
              ],
            ),
          ),
        ],
      );
    }
    if (_hasWarnings && _entries.isEmpty) {
      final onlyScreenedFailed = _scopeErrors.isEmpty && _screenedError != null;
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(16, topInset + 60, 16, 24),
        children: [
          CourseStateView(
            icon: Icons.cloud_off_rounded,
            title: crs(
              onlyScreenedFailed
                  ? 'selected.screenedLoadFailed'
                  : 'selected.loadFailed',
            ),
            detail: _errorSummary,
            tone: CourseNoticeTone.danger,
            action: FilledButton(
              onPressed: _load,
              child: Text(crs('selected.retry')),
            ),
          ),
        ],
      );
    }
    final entries = _entries;
    final visibleEntries = filterSelectedCourseEntries(entries, _statusFilter);
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(12, topInset + 8, 12, 24),
      children: [
        if (_hasWarnings) _degradedBanners(),
        if (entries.isNotEmpty) _statusFilters(),
        if (entries.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 52, 4, 24),
            child: CourseStateView(
              icon: Icons.playlist_add_check_circle_outlined,
              title: crs('selected.empty'),
            ),
          )
        else if (visibleEntries.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 52, 4, 24),
            child: CourseStateView(
              icon: Icons.filter_alt_off_rounded,
              title: crs('selected.noStatusMatch', [
                _statusFilterLabel(_statusFilter),
              ]),
            ),
          )
        else
          for (var i = 0; i < visibleEntries.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            _courseCard(visibleEntries[i]),
          ],
      ],
    );
  }

  Widget _statusChip(CourseEnrollmentState state) {
    final (label, color, soft) = switch (state) {
      CourseEnrollmentState.accepted => (
        crs('selected.statusAccepted'),
        SemColors.success,
        SemColors.successSoft,
      ),
      CourseEnrollmentState.pending => (
        crs('selected.statusPending'),
        SemColors.warning,
        SemColors.warning.withValues(alpha: 0.14),
      ),
      CourseEnrollmentState.rejected => (
        crs('selected.statusRejected'),
        SemColors.danger,
        SemColors.dangerSoft,
      ),
      CourseEnrollmentState.unknown => (
        crs('selected.statusUnknown'),
        SemColors.textSecondary,
        SemColors.neutralSoft,
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: soft,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.26)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          height: 1.25,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }

  Widget _courseCard(SelectedCourseEntry entry) {
    final course = entry.course;
    final key = _key(entry);
    final dropping = _droppingKey == key;
    final sectionLabel = selectedCourseSectionLabel(course);
    final actionable = entry.canDrop && !_readOnly && !_loading;
    final meta = <String>[
      if (course.hasSubClasses) crs('selected.hasSubClasses'),
      if (course.teacher.trim().isNotEmpty)
        crs('offer.teacher', [course.teacher.trim()]),
      if (course.time.trim().isNotEmpty)
        crs('offer.time', [course.time.trim()]),
      if (course.location.trim().isNotEmpty)
        crs('offer.location', [course.location.trim()]),
      if (course.credit.trim().isNotEmpty)
        crs('offer.credit', [course.credit.trim()]),
    ];
    return AppCard(
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  course.name,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: SemColors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _statusChip(entry.state),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            sectionLabel,
            style: TextStyle(
              fontSize: 13,
              height: 1.45,
              fontWeight: FontWeight.w500,
              color: SemColors.textPrimary,
            ),
          ),
          for (final line in meta)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                line,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.45,
                  color: SemColors.textSecondary,
                ),
              ),
            ),
          if (actionable) ...[
            const SizedBox(height: 8),
            Divider(height: 1, color: SemColors.border),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton(
                onPressed: _busy ? null : () => _drop(entry),
                style: OutlinedButton.styleFrom(
                  foregroundColor: SemColors.danger,
                  side: BorderSide(
                    color: SemColors.danger.withValues(alpha: 0.4),
                  ),
                  minimumSize: const Size(0, 34),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (dropping)
                      SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: SemColors.danger,
                        ),
                      )
                    else
                      const Icon(Icons.remove_circle_outline_rounded, size: 16),
                    const SizedBox(width: 5),
                    Text(crs('selected.drop')),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final topInset = glassTopInset(context);
    return PopScope<bool>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_busy) {
          _toast(crs('selected.dropInProgress'));
          return;
        }
        Navigator.of(context).pop(_changed);
      },
      child: Scaffold(
        extendBodyBehindAppBar: glassTopBarEnabled,
        appBar: glassAppBar(context, title: Text(crs('selected.title'))),
        body: GlassFadedBody(
          barHeight: topInset,
          child: RefreshIndicator(
            onRefresh: _refresh,
            edgeOffset: topInset,
            child: _content(topInset),
          ),
        ),
      ),
    );
  }
}
