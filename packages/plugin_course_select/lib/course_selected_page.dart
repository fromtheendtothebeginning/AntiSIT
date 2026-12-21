import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'course_selected_models.dart';
import 'course_select_text.dart';
import 'course_select_ui.dart';

/// 统一的已选课程二级页：跨轮次平铺展示选上、待选、被筛与未知状态，
/// 支持逐门确认退课；被筛行只读，部分轮次读取失败时整页降级只读。
class CourseSelectedPage extends StatefulWidget {
  const CourseSelectedPage({super.key, this.scope, this.scopes = const []});

  /// 兼容旧调用：只读一个轮次。
  final CourseScope? scope;

  /// 当前选课页的全部轮次；非空时优先于 [scope]。
  final List<CourseScope> scopes;

  List<CourseScope> get targetScopes => scopes.isNotEmpty ? scopes : [scope!];

  @override
  State<CourseSelectedPage> createState() => _CourseSelectedPageState();
}

class _CourseSelectedPageState extends State<CourseSelectedPage> {
  List<SelectedCourseEntry> _entries = const [];
  List<String> _scopeErrors = const [];
  bool _loading = true;
  String? _error;
  String? _droppingKey;
  bool _changed = false;
  int _seq = 0;

  bool get _busy => _droppingKey != null;
  bool get _readOnly => _scopeErrors.isNotEmpty;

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
    final seq = ++_seq;
    setState(() {
      _loading = true;
      _error = null;
      _scopeErrors = const [];
    });
    try {
      final snap = await loadSelectedCoursesOverview(widget.targetScopes);
      if (!mounted || seq != _seq) return;
      setState(() {
        _entries = snap.entries;
        _scopeErrors = snap.scopeErrors;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _entries = const [];
        _scopeErrors = const [];
        _loading = false;
        _error = _errText(e);
      });
    }
  }

  Future<void> _refresh() async {
    if (_busy) return;
    final seq = ++_seq;
    setState(() => _loading = true);
    try {
      final snap = await loadSelectedCoursesOverview(widget.targetScopes);
      if (!mounted || seq != _seq) return;
      setState(() {
        _entries = snap.entries;
        _scopeErrors = snap.scopeErrors;
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || seq != _seq) return;
      // 状态查询失败后不保留旧课程，避免把过期的待选/被筛结果继续当真。
      setState(() {
        _entries = const [];
        _scopeErrors = const [];
        _loading = false;
        _error = _errText(e);
      });
    }
  }

  Future<void> _reloadAfterDrop() async {
    final seq = ++_seq;
    if (mounted) setState(() => _loading = true);
    try {
      final snap = await loadSelectedCoursesOverview(widget.targetScopes);
      if (!mounted || seq != _seq) return;
      setState(() {
        _entries = snap.entries;
        _scopeErrors = snap.scopeErrors;
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || seq != _seq) return;
      setState(() => _loading = false);
      _toast(crs('selected.dropRefreshFailed', [_errText(e)]));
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
        _entries = _entries
            .where((e) => !_sameCourse(e.course, course))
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
    // 结果未确认：绝不重试写请求，改为强制重读已选与筛除状态核对。
    _toast(crs('selected.dropUncertain'));
    final seq = ++_seq;
    setState(() => _loading = true);
    try {
      final snap = await loadSelectedCoursesOverview(widget.targetScopes);
      if (!mounted || seq != _seq) return;
      final still = snap.entries.any((e) => _sameCourse(e.course, course));
      setState(() {
        _entries = snap.entries;
        _scopeErrors = snap.scopeErrors;
        _error = null;
        _loading = false;
        if (!still) _changed = true;
        _droppingKey = null;
      });
      if (!still) {
        _toast(crs('selected.dropSuccess', [course.name]));
      } else {
        _toast(crs('selected.dropUncertainStill'));
      }
    } catch (e) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _loading = false;
        _droppingKey = null;
      });
      _toast(crs('selected.dropUncertainRefreshFailed', [_errText(e)]));
    }
  }

  Widget _degradedBanner() => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: CourseNotice(
      icon: Icons.lock_outline_rounded,
      tone: CourseNoticeTone.warning,
      message: crs('selected.partialReadOnly', [_scopeErrors.join('；')]),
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
    if (_error != null && _entries.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(16, topInset + 60, 16, 24),
        children: [
          CourseStateView(
            icon: Icons.cloud_off_rounded,
            title: crs('selected.loadFailed'),
            detail: _error,
            tone: CourseNoticeTone.danger,
            action: FilledButton(
              onPressed: _load,
              child: Text(crs('selected.retry')),
            ),
          ),
        ],
      );
    }
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(12, topInset + 8, 12, 24),
      children: [
        if (_readOnly) _degradedBanner(),
        if (_entries.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 52, 4, 24),
            child: CourseStateView(
              icon: Icons.playlist_add_check_circle_outlined,
              title: crs('selected.empty'),
            ),
          )
        else
          for (var i = 0; i < _entries.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            _courseCard(_entries[i]),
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
