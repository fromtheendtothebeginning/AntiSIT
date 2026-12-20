import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'course_select_text.dart';

/// 已选课程二级页：展示当前轮次已选课程，并支持逐门确认退课。
class CourseSelectedPage extends StatefulWidget {
  const CourseSelectedPage({super.key, required this.scope});

  final CourseScope scope;

  @override
  State<CourseSelectedPage> createState() => _CourseSelectedPageState();
}

class _CourseSelectedPageState extends State<CourseSelectedPage> {
  List<SelectedCourse> _courses = const [];
  bool _loading = true;
  String? _error;
  String? _droppingKey;
  bool _changed = false;

  bool get _busy => _droppingKey != null;

  @override
  void initState() {
    super.initState();
    _load();
  }

  String _errText(Object e) => e is ApiError ? e.message : '$e';

  String _key(SelectedCourse c) =>
      '${c.courseId}|${c.sectionId}|${c.id}|${c.name}';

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
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await ApiClient.I.selectedCourses(widget.scope, force: true);
      if (!mounted) return;
      setState(() {
        _courses = list;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _errText(e);
      });
    }
  }

  Future<void> _refresh() async {
    if (_busy) return;
    try {
      final list = await ApiClient.I.selectedCourses(widget.scope, force: true);
      if (!mounted) return;
      setState(() {
        _courses = list;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_courses.isEmpty) {
        setState(() => _error = _errText(e));
      }
      _toast(crs('selected.dropRefreshFailed', [_errText(e)]));
    }
  }

  Future<void> _reloadAfterDrop() async {
    try {
      final latest = await ApiClient.I.selectedCourses(
        widget.scope,
        force: true,
      );
      if (!mounted) return;
      setState(() {
        _courses = latest;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      _toast(crs('selected.dropRefreshFailed', [_errText(e)]));
    }
  }

  Future<void> _drop(SelectedCourse course) async {
    if (_busy) {
      _toast(crs('selected.dropInProgress'));
      return;
    }
    final courseId = course.courseId.trim().isNotEmpty
        ? course.courseId.trim()
        : (course.raw['kch_id'] ?? '').trim();
    final rawToken = (course.raw['do_jxb_id'] ?? '').trim();
    final token = rawToken.isNotEmpty ? rawToken : course.id.trim();
    if (courseId.isEmpty || token.isEmpty) {
      _toast(crs('selected.dropMissingToken'));
      return;
    }
    final teacher = course.teacher.trim().isEmpty
        ? ''
        : crs('selected.dropTeacherSuffix', [course.teacher]);
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(crs('selected.dropConfirmTitle')),
        content: Text(
          crs('selected.dropConfirmBody', [course.name, teacher]) +
              (course.hasSubClasses ? crs('selected.dropConfirmSub') : ''),
          style: const TextStyle(fontSize: 13.5, height: 1.6),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(crs('common.cancel')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: SemColors.danger,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(crs('selected.drop')),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    final key = _key(course);
    setState(() => _droppingKey = key);
    CourseSelectResult? result;
    Object? failure;
    try {
      result = await ApiClient.I.dropCourse(widget.scope, course);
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
        _courses = _courses.where((c) => !_sameCourse(c, course)).toList();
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
    // 结果未确认：绝不重试写请求，改为强制重读已选列表核对。
    _toast(crs('selected.dropUncertain'));
    try {
      final latest = await ApiClient.I.selectedCourses(
        widget.scope,
        force: true,
      );
      if (!mounted) return;
      final still = latest.any((c) => _sameCourse(c, course));
      setState(() {
        _courses = latest;
        if (!still) _changed = true;
        _droppingKey = null;
      });
      if (!still) {
        _toast(crs('selected.dropSuccess', [course.name]));
      } else {
        _toast(crs('selected.dropUncertainStill'));
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _droppingKey = null);
      _toast(crs('selected.dropUncertainRefreshFailed', [_errText(e)]));
    }
  }

  Widget _messageState(String text, {Widget? action}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                height: 1.6,
                color: SemColors.textMuted,
              ),
            ),
            if (action != null) ...[const SizedBox(height: 12), action],
          ],
        ),
      ),
    );
  }

  Widget _content(double topInset) {
    if (_loading && _courses.isEmpty) {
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
    if (_error != null && _courses.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(16, topInset + 60, 16, 24),
        children: [
          _messageState(
            crs('selected.loadFailed'),
            action: FilledButton(
              onPressed: _load,
              child: Text(crs('selected.retry')),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              _error!,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: SemColors.danger),
            ),
          ),
        ],
      );
    }
    if (_courses.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(16, topInset + 60, 16, 24),
        children: [_messageState(crs('selected.empty'))],
      );
    }
    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(12, topInset + 8, 12, 24),
      itemCount: _courses.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, i) => _courseCard(_courses[i]),
    );
  }

  Widget _courseCard(SelectedCourse course) {
    final key = _key(course);
    final dropping = _droppingKey == key;
    final meta = <String>[
      selectedCourseSectionLabel(course),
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
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  course.name,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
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
              ],
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            onPressed: _busy ? null : () => _drop(course),
            style: OutlinedButton.styleFrom(
              foregroundColor: SemColors.danger,
              side: BorderSide(color: SemColors.danger.withValues(alpha: 0.4)),
              minimumSize: const Size(0, 34),
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            child: dropping
                ? SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: SemColors.danger,
                    ),
                  )
                : Text(crs('selected.drop')),
          ),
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
        appBar: glassAppBar(
          context,
          title: Text(crs('selected.title', [widget.scope.name])),
        ),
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
