part of 'course_select_page.dart';

/// 课程数据加载（轮次 / 课程分页 / 教学班）、已选快照、计划与抢课调度。
mixin _CourseSelectService on State<CourseSelectPage> {
  /// 当前选课轮次（页面实现）。
  CourseScope? get _scope;

  /// 当前模式能拿选课数据（页面实现）。
  bool get _canSelect;

  bool _loadingScopes = true;
  String? _scopesErr;
  List<CourseScope> _scopes = [];
  int _scopeIndex = 0;

  final TextEditingController _search = TextEditingController();
  String _keyword = '';
  List<CourseOffer> _offers = [];
  bool _loadingOffers = false;
  String? _offersErr;
  bool _hasMore = false;
  int _offersSeq = 0;

  final Map<String, List<CourseSection>> _sections = {};
  final Set<String> _loadingSections = {};
  final Map<String, String> _sectionErrors = {};
  String? _expanded;
  final Map<String, String> _selectedTeacher = {};

  List<CoursePlanEntry> _selected = [];
  bool _selectedLoading = false;
  bool _selectedComplete = false;
  String? _selectedErr;

  final List<CourseGrabTarget> _targets = [];

  Timer? _runTimer;
  List<CourseGrabTarget> _queue = [];
  int _queueIndex = 0;
  int _runAttempt = 0;
  bool _runActive = false;
  bool _runBusy = false;
  bool _runPreparing = false;
  bool _stopRequested = false;
  String _runText = '';

  /// 提交间隔与总次数上限（默认值在 assets/config.json 的 grab.*，这里只是兜底）。
  static const int _grabIntervalMsDefault = 1500;
  static const int _grabMaxAttemptsDefault = 120;

  static int get _grabIntervalMs => PluginConfig.intOf(
    kCourseSelectTextId,
    'grab.intervalMs',
    _grabIntervalMsDefault,
  );

  static int get _grabMaxAttempts => PluginConfig.intOf(
    kCourseSelectTextId,
    'grab.maxAttempts',
    _grabMaxAttemptsDefault,
  );

  List<CoursePlanEntry> get _planEntries => [
    ..._selected,
    ..._targets.map((t) => t.entry),
  ];

  CoursePlanValidation get _planValidation => validateCoursePlan(_planEntries);

  CourseGrabTarget? get _currentRunTarget =>
      _runActive && _queueIndex >= 0 && _queueIndex < _queue.length
      ? _queue[_queueIndex]
      : null;

  String _errorText(Object e) => e is ApiError ? e.message : e.toString();

  /// 直连教务连不上时，把上应大外网需要校园网 / VPN 的用法说清楚。
  String _connectHint(String message) {
    if (!AppState.I.direct) return message;
    if (!RegExp(r'超时|无法连接|连接失败|网络').hasMatch(message)) {
      return message;
    }
    return '$message\n${crs('page.campusNetworkHint')}';
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 4),
        ),
      );
  }

  /// 加载选课轮次；成功后同时拉课程列表和全轮次已选状态。
  Future<void> _loadScopes({bool force = false}) async {
    if (!_canSelect) {
      setState(() => _loadingScopes = false);
      return;
    }
    setState(() {
      _loadingScopes = true;
      _scopesErr = null;
    });
    try {
      final scopes = await ApiClient.I.courseScopes(force: force);
      if (!mounted) return;
      setState(() {
        _scopes = scopes;
        _scopeIndex = 0;
        _loadingScopes = false;
        _offers = [];
        _offersErr = null;
        _hasMore = false;
        _sections.clear();
        _sectionErrors.clear();
        _expanded = null;
        _selectedTeacher.clear();
      });
      if (scopes.isEmpty) {
        await _loadSelectionState(force: force);
        return;
      }
      await Future.wait([
        _loadOffers(reset: true, force: force),
        _loadSelectionState(force: force),
      ]);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _scopesErr = _errorText(e);
        _loadingScopes = false;
      });
    }
  }

  /// 刷新当前轮的课程与全部已选课程。
  Future<void> _refreshAll() async {
    if (!_canSelect) return;
    await Future.wait([
      _loadOffers(reset: true, force: true),
      _loadSelectionState(force: true),
    ]);
  }

  /// 分页加载课程（reset = 从头，more = 追加）。
  Future<void> _loadOffers({
    bool reset = false,
    bool more = false,
    bool force = false,
  }) async {
    final scope = _scope;
    if (scope == null || _loadingOffers) return;
    final seq = ++_offersSeq;
    setState(() {
      _loadingOffers = true;
      _offersErr = null;
      if (reset) {
        _offers = [];
        _hasMore = false;
        _sections.clear();
        _sectionErrors.clear();
        _expanded = null;
        _selectedTeacher.clear();
      }
    });
    try {
      final start = reset ? 0 : _offers.length;
      final list = await ApiClient.I.courseOffers(
        scope,
        keyword: _keyword,
        start: start,
        force: force,
      );
      if (!mounted || seq != _offersSeq) return;
      setState(() {
        _offers = reset ? list : [..._offers, ...list];
        _hasMore = list.length >= 50;
      });
    } catch (e) {
      if (!mounted || seq != _offersSeq) return;
      setState(() => _offersErr = _errorText(e));
    } finally {
      if (mounted && seq == _offersSeq) {
        setState(() => _loadingOffers = false);
      }
    }
  }

  /// 加载某门课的教学班；已缓存且非 force 时不重复请求。
  Future<void> _loadSections(CourseOffer offer, {bool force = false}) async {
    final key = _keyOf(offer);
    if (!force && _sections.containsKey(key)) return;
    if (_loadingSections.contains(key)) return;
    setState(() {
      _loadingSections.add(key);
      _sectionErrors.remove(key);
    });
    try {
      final list = await ApiClient.I.courseSections(offer, force: force);
      if (!mounted) return;
      setState(() => _sections[key] = list);
    } catch (e) {
      if (!mounted) return;
      setState(() => _sectionErrors[key] = _errorText(e));
    } finally {
      if (mounted) setState(() => _loadingSections.remove(key));
    }
  }

  /// 课程在教学班缓存里的键（轮次 + 课程 id）。
  String _keyOf(CourseOffer offer) => courseGroupKey(offer);

  /// 切换选课轮次：清空列表与教学班缓存后重新拉。
  void _switchScope(int index) {
    if (index == _scopeIndex) return;
    setState(() {
      _scopeIndex = index;
      _offers = [];
      _offersErr = null;
      _hasMore = false;
      _sections.clear();
      _sectionErrors.clear();
      _expanded = null;
      _selectedTeacher.clear();
    });
    _loadOffers(reset: true);
  }

  /// 按当前输入框内容搜索。
  void _searchNow() {
    _keyword = _search.text.trim();
    _loadOffers(reset: true);
  }

  /// 读取全部轮次的已选课程；任一轮失败都标记不完整。
  Future<void> _loadSelectionState({bool force = false}) async {
    if (!mounted) return;
    setState(() => _selectedLoading = true);
    final snap = await loadSelectionSnapshot(_scopes, force: force);
    if (!mounted) return;
    setState(() {
      _selected = [...snap.entries];
      _selectedComplete = snap.complete;
      _selectedErr = snap.error;
      _selectedLoading = false;
    });
  }

  String _conflictSummary(List<CourseConflict> cs, CoursePlanEntry self) =>
      courseConflictSummary(cs, self);

  List<CourseConflict> _conflictsOf(CoursePlanEntry entry) {
    final all = [..._selected, ..._targets.map((t) => t.entry), entry];
    return findCourseConflicts(
      all,
    ).where((c) => c.a.key == entry.key || c.b.key == entry.key).toList();
  }

  /// 加入待抢计划：先挡掉已选、重复、同课多班和确定冲突。
  Future<void> _addTarget(CourseGrabTarget target) async {
    if (_runActive) return;
    final e = target.entry;
    if (_selected.any(
      (s) =>
          (e.sectionId.isNotEmpty && s.sectionId == e.sectionId) ||
          (s.scopeId == e.scopeId &&
              e.offerId.isNotEmpty &&
              s.offerId == e.offerId),
    )) {
      _toast(crs('plan.alreadySelected', [e.name]));
      return;
    }
    if (_targets.any((t) => t.entry.sectionId == e.sectionId)) {
      _toast(crs('plan.duplicate', [e.name]));
      return;
    }
    if (_targets.any(
      (t) => t.entry.scopeId == e.scopeId && t.entry.offerId == e.offerId,
    )) {
      _toast(crs('plan.oneSectionOnly', [e.name]));
      return;
    }
    final conflicts = _conflictsOf(e);
    if (conflicts.isNotEmpty) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(crs('plan.conflictTitle')),
          content: Text(
            crs('plan.conflictBody', [e.name, _conflictSummary(conflicts, e)]),
            style: const TextStyle(fontSize: 13.5, height: 1.6),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(crs('common.cancel')),
            ),
          ],
        ),
      );
      return;
    }
    setState(() => _targets.add(target));
    _toast(crs('plan.added', [e.name]));
  }

  void _removeTarget(String key) {
    if (_runActive) return;
    setState(() => _targets.removeWhere((t) => t.entry.key == key));
  }

  /// 打开只读预览课表（已选 + 待抢）。
  Future<void> _openPreview() async {
    if (_selectedLoading) {
      _toast(crs('preview.waitSelection'));
      return;
    }
    if (!_selectedComplete) {
      _toast(crs('preview.selectionIncomplete', [_selectedErr ?? '']));
      return;
    }
    final cap = PluginRegistry.I.capability<TimetableCapability>(
      PluginIds.timetable,
    );
    if (cap == null) {
      _toast(crs('preview.unavailable'));
      return;
    }
    final data = buildTimetablePreview(_planEntries);
    await cap.openPreview(context, data);
  }

  /// 一键批准计划：先校验，再开始执行。
  void _approvePlan() {
    if (_runActive || _selectedLoading) return;
    if (!_selectedComplete) {
      _toast(crs('plan.selectionIncomplete', [_selectedErr ?? '']));
      return;
    }
    if (_targets.isEmpty) {
      _toast(crs('plan.empty'));
      return;
    }
    final v = _planValidation;
    if (!v.ok) {
      _toast(v.errors.join('\n'));
      return;
    }
    _startRun(List<CourseGrabTarget>.from(_targets));
  }

  /// 抢课前确认：说明提交间隔、冲突提醒，以及结果不确定时立刻停手。
  Future<void> _confirmGrab(CourseOffer offer, CourseSection section) async {
    if (_runActive) return;
    final scope = _scope;
    if (scope == null) return;
    final target = CourseGrabTarget(
      scope: scope,
      offer: offer,
      section: section,
      entry: targetPlanEntry(scope, offer, section),
    );
    final conflicts = _conflictsOf(target.entry);
    final warning = conflicts.isEmpty
        ? ''
        : '\n\n${crs('plan.conflictWarning', [_conflictSummary(conflicts, target.entry)])}';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(crs('grab.confirmTitle')),
        content: Text(
          crs('grab.confirmBody', [
                offer.name,
                section.name.isEmpty
                    ? crs('grab.defaultSection')
                    : section.name,
                _grabIntervalMs ~/ 1000,
              ]) +
              warning,
          style: const TextStyle(fontSize: 13.5, height: 1.6),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(crs('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(crs('grab.start')),
          ),
        ],
      ),
    );
    if (ok == true && mounted) _startRun([target]);
  }

  /// 开始串行提交一个或多个目标（立即先跑第一个）。
  void _startRun(List<CourseGrabTarget> targets) {
    if (_runActive || targets.isEmpty) return;
    _runTimer?.cancel();
    setState(() {
      _queue = List<CourseGrabTarget>.from(targets);
      _queueIndex = 0;
      _runAttempt = 0;
      _runActive = true;
      _runBusy = false;
      _runPreparing = false;
      _stopRequested = false;
      _runText = crs('grab.preparing');
    });
    _runTimer = Timer.periodic(
      Duration(milliseconds: _grabIntervalMs),
      (_) => _runTick(),
    );
    _runTick();
  }

  /// 重新拉最新教学班，保证用当下的提交令牌而不是很久以前缓存的。
  Future<CourseGrabTarget> _refreshTarget(CourseGrabTarget target) async {
    final list = await ApiClient.I.courseSections(target.offer, force: true);
    for (final s in list) {
      if (s.id == target.section.id ||
          (target.section.selectionId.isNotEmpty &&
              s.selectionId == target.section.selectionId)) {
        return target.withSection(s);
      }
    }
    throw ApiError(crs('grab.sectionGone'));
  }

  /// 单次提交：只按结果码决定继续等待还是整批停下。
  Future<void> _runTick() async {
    if (!_runActive || _runBusy || _runPreparing) return;
    if (_queue.isEmpty || _queueIndex >= _queue.length) {
      _finishRun(message: crs('grab.done'), success: true);
      return;
    }
    if (_runAttempt >= _grabMaxAttempts) {
      _finishRun(message: crs('grab.maxAttempts', [_grabMaxAttempts]));
      return;
    }
    var target = _queue[_queueIndex];
    // 每次提交尝试前都重新拉最新教学班：do_jxb_id 是随列表刷新的提交令牌，
    // 满员重试时不能拿上一次查询缓存的旧令牌。
    // 刷新期间也占住执行槽：周期定时器不能再进一轮，避免并发刷新/重复提交。
    _runPreparing = true;
    setState(() => _runText = crs('grab.preparingTarget', [target.entry.name]));
    try {
      final fresh = await _refreshTarget(target);
      if (!mounted || !_runActive) return;
      if (_stopRequested) {
        _finishRun(message: crs('grab.stopped'));
        return;
      }
      target = fresh;
      _queue[_queueIndex] = target;
    } catch (e) {
      if (!mounted) return;
      _finishRun(message: crs('grab.refreshFailed', [_errorText(e)]));
      return;
    } finally {
      _runPreparing = false;
    }
    setState(() {
      _runBusy = true;
      _runAttempt++;
      _runText = crs('grab.attemptingWithTarget', [
        target.entry.name,
        _queueIndex + 1,
        _queue.length,
        _runAttempt,
      ]);
    });
    try {
      final CourseSelectResult result;
      try {
        result = await ApiClient.I.selectCourse(target.offer, target.section);
      } catch (e) {
        if (!mounted) return;
        final msg = _errorText(e);
        final uncertain = RegExp(
          crs('grab.uncertainPattern'),
          caseSensitive: false,
        ).hasMatch(msg);
        _finishRun(
          message: uncertain ? crs('grab.uncertainShort', [msg]) : msg,
        );
        return;
      }
      if (!mounted) return;
      switch (result.status) {
        case CourseSelectStatus.success:
        case CourseSelectStatus.alreadySelected:
          await _afterSuccess(target, result);
        case CourseSelectStatus.noCapacity:
          if (_stopRequested) {
            _finishRun(message: crs('grab.stopped'));
            return;
          }
          setState(
            () => _runText = crs('grab.full', [
              _runAttempt,
              result.message.isEmpty ? '' : '\n${result.message}',
            ]),
          );
          if (_runAttempt >= _grabMaxAttempts) {
            _finishRun(message: crs('grab.maxAttempts', [_grabMaxAttempts]));
          }
        case CourseSelectStatus.roundClosed:
          _finishRun(
            message: result.message.isEmpty
                ? crs('grab.closed')
                : result.message,
          );
        case CourseSelectStatus.needCaptcha:
          _finishRun(
            message: result.message.isEmpty
                ? crs('grab.captcha')
                : result.message,
          );
        case CourseSelectStatus.sessionExpired:
          _finishRun(message: crs('grab.expired'));
        case CourseSelectStatus.conflict:
        case CourseSelectStatus.creditLimit:
          _finishRun(
            message: result.message.isEmpty
                ? crs('grab.rejected')
                : result.message,
          );
          await _loadSelectionState(force: true);
        case CourseSelectStatus.networkRetryable:
        case CourseSelectStatus.unknown:
          _finishRun(
            message: crs('grab.uncertain', [
              result.message.isEmpty ? '' : '\n${result.message}',
            ]),
          );
      }
    } finally {
      if (mounted && _runActive) setState(() => _runBusy = false);
    }
  }

  String _identityOf(CoursePlanEntry e) =>
      e.sectionId.isNotEmpty ? e.sectionId : e.key;

  /// 提交成功：刷新已选，补录新出现的附带课程，再决定是否继续下一个目标。
  Future<void> _afterSuccess(
    CourseGrabTarget target,
    CourseSelectResult result,
  ) async {
    final before = _selected.map(_identityOf).toSet();
    await _loadSelectionState(force: true);
    if (!mounted) return;
    final extras = _selected
        .where(
          (s) =>
              !before.contains(_identityOf(s)) &&
              s.sectionId != target.entry.sectionId &&
              s.sectionId != target.section.selectionId,
        )
        .map((s) => s.name)
        .toSet()
        .toList();
    _targets.removeWhere(
      (t) =>
          t.entry.sectionId == target.entry.sectionId ||
          t.entry.key == target.entry.key,
    );
    final base = result.message.isEmpty ? crs('grab.success') : result.message;
    final extrasText = extras.isEmpty
        ? ''
        : '；${crs('grab.attached', [extras.join('、')])}';
    final msg = '$base：${target.entry.name}$extrasText';
    if (!_selectedComplete) {
      _finishRun(
        message: crs('grab.verifyFailed', [msg, _selectedErr ?? '']),
        success: true,
      );
      return;
    }
    if (_queueIndex + 1 >= _queue.length || _stopRequested) {
      _finishRun(message: msg, success: true);
      return;
    }
    final remaining = _queue.sublist(_queueIndex + 1);
    final v = validateCoursePlan([
      ..._selected,
      ...remaining.map((t) => t.entry),
    ]);
    if (!v.ok) {
      _finishRun(
        message: crs('grab.partial', [
          _queueIndex + 1,
          _queue.length,
          v.errors.first,
        ]),
        success: true,
      );
      return;
    }
    setState(() {
      _queueIndex++;
      _runAttempt = 0;
      _runBusy = false;
      _runText = crs('grab.nextTarget', [_queueIndex + 1, _queue.length]);
    });
  }

  /// 停止抢课：正在提交时标记停止，等这次在途结果返回后再报告，不丢结果。
  void _stopRun({String? message}) {
    if (!_runActive) return;
    if (_runBusy) {
      setState(() {
        _stopRequested = true;
        _runText = crs('grab.stopping');
      });
      return;
    }
    _finishRun(message: message ?? crs('grab.stopped'));
  }

  /// 结束整批执行；非 silent 且有结果时弹出提示。
  void _finishRun({
    String? message,
    bool success = false,
    bool silent = false,
  }) {
    _runTimer?.cancel();
    _runTimer = null;
    final wasActive = _runActive;
    _runActive = false;
    _runBusy = false;
    _runPreparing = false;
    _stopRequested = false;
    _queue = [];
    _queueIndex = 0;
    _runAttempt = 0;
    _runText = '';
    if (mounted) setState(() {});
    if (!silent && wasActive && message != null && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(message),
            behavior: SnackBarBehavior.floating,
            backgroundColor: success ? SemColors.success : null,
            duration: Duration(seconds: success ? 3 : 5),
          ),
        );
    }
  }
}
