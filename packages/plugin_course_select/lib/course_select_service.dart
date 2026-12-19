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
  List<CourseOffer> _rawOffers = [];
  String _teacherQuery = '';
  List<String> _teacherLockNames = [];
  bool _teacherFallbackAvailable = false;
  bool _teacherScanActive = false;
  int _teacherScanTotal = 0;
  int _teacherScanDone = 0;
  int _teacherScanFailed = 0;
  bool _teacherScanLimited = false;

  final Map<String, List<CourseSection>> _sections = {};
  final Set<String> _loadingSections = {};
  final Map<String, String> _sectionErrors = {};
  String? _expanded;
  final Map<String, String> _selectedTeacher = {};

  List<CoursePlanEntry> _selected = [];
  bool _selectedLoading = true;
  bool _selectedComplete = false;
  String? _selectedErr;
  int _selectionSeq = 0;
  bool _hasCachedData = false;
  bool _cacheWasComplete = false;
  bool _fromCache = false;
  bool _selectedFromCache = false;

  final List<CourseGrabTarget> _targets = [];

  Timer? _runTimer;
  List<CourseGrabTarget> _queue = [];
  int _queueIndex = 0;
  int _runAttempt = 0;
  bool _runActive = false;
  bool _runBusy = false;
  bool _runPreparing = false;
  bool _starting = false;
  bool _stopRequested = false;
  String _runText = '';

  /// 提交间隔与总次数上限（默认值在 assets/config.json 的 grab.*，这里只是兜底）。
  static const int _grabIntervalMsDefault = 1500;
  static const int _grabMaxAttemptsDefault = 120;
  static const int _teacherScanLimit = 200;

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

  bool get _hasMissingSubClassChoice =>
      _targets.any((t) => t.needsSubClassChoice);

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

  bool get _hasVisibleData =>
      _hasCachedData ||
      _scopes.isNotEmpty ||
      _offers.isNotEmpty ||
      _selected.isNotEmpty;

  bool get _refreshing =>
      _loadingScopes ||
      _loadingOffers ||
      _selectedLoading ||
      _loadingSections.isNotEmpty;

  bool get _refreshFailed =>
      _scopesErr != null ||
      _offersErr != null ||
      (_selectedErr != null && !_selectedLoading);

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

  /// 启动：先恢复上一次落盘界面，再按设置决定是否自动刷新。
  Future<void> _bootstrap() async {
    final restored = await _restorePageCache();
    if (!mounted) return;
    if (restored && _cacheWasComplete && !AppState.I.autoRefreshTools) return;
    await _loadScopes(force: restored, keepVisible: restored);
  }

  Future<bool> _restorePageCache() async {
    if (!_canSelect || AppState.I.demo) return false;
    final scopesCache = await CourseSelectPageCache.readScopes();
    if (!mounted || scopesCache == null) return false;
    final scopes = scopesCache.scopes;
    final index = scopes.isEmpty
        ? 0
        : scopesCache.scopeIndex.clamp(0, scopes.length - 1);
    final activeScope = scopes.isEmpty ? null : scopes[index];
    final selectedCache = await CourseSelectPageCache.readSelected();
    SelectionSnapshot? selectionSnap;
    var selectedComplete = false;
    if (selectedCache != null) {
      selectedComplete = scopes.every(
        (scope) => selectedCache.containsKey(courseScopeCacheKey(scope)),
      );
      selectionSnap = selectionSnapshotFromCourses(
        scopes,
        selectedCache,
        complete: selectedComplete,
      );
    }
    final view = activeScope == null
        ? null
        : await CourseSelectPageCache.readScopeView(activeScope);
    if (!mounted) return false;
    final expanded = view?.expanded;
    final sections = view?.sections;
    setState(() {
      _scopes = scopes;
      _scopeIndex = index;
      _resetTeacherSearchState();
      _offers = view?.offers ?? const [];
      _rawOffers = view?.offers ?? const [];
      _hasMore = view?.hasMore ?? false;
      _sections.clear();
      _sectionErrors.clear();
      _loadingSections.clear();
      _selectedTeacher.clear();
      _expanded = null;
      if (expanded != null && sections != null) {
        _expanded = expanded;
        _sections[expanded] = [...sections];
      }
      if (selectionSnap != null) {
        _selected = [...selectionSnap.entries];
        _selectedComplete = selectedComplete;
        _selectedErr = null;
      } else {
        _selected = [];
        _selectedComplete = false;
        _selectedErr = null;
      }
      _selectedLoading = false;
      _selectedFromCache = selectionSnap != null;
      _loadingScopes = false;
      _loadingOffers = false;
      _hasCachedData = true;
      _fromCache = true;
      _cacheWasComplete =
          selectionSnap != null &&
          selectedComplete &&
          (activeScope == null || view != null);
    });
    return true;
  }

  /// 加载选课轮次；成功后同时拉课程列表和全轮次已选状态。
  Future<void> _loadScopes({
    bool force = false,
    bool keepVisible = false,
  }) async {
    if (!_canSelect) {
      if (mounted) setState(() => _loadingScopes = false);
      return;
    }
    final oldKey = _scope == null ? null : courseScopeCacheKey(_scope!);
    setState(() {
      _loadingScopes = true;
      _scopesErr = null;
    });
    try {
      final scopes = await ApiClient.I.courseScopes(force: force);
      if (!mounted) return;
      var newIndex = 0;
      if (keepVisible && oldKey != null) {
        final match = scopes.indexWhere(
          (scope) => courseScopeCacheKey(scope) == oldKey,
        );
        if (match >= 0) newIndex = match;
      }
      final preserve =
          keepVisible &&
          _keyword.isEmpty &&
          oldKey != null &&
          newIndex < scopes.length &&
          courseScopeCacheKey(scopes[newIndex]) == oldKey;
      setState(() {
        _scopes = scopes;
        _scopeIndex = newIndex;
        _loadingScopes = false;
        if (!preserve) {
          _offers = [];
          _offersErr = null;
          _hasMore = false;
          _sections.clear();
          _sectionErrors.clear();
          _loadingSections.clear();
          _expanded = null;
          _selectedTeacher.clear();
          _resetTeacherSearchState();
        }
      });
      unawaited(_writeScopesCache());
      if (!mounted) return;
      if (scopes.isEmpty) {
        await _loadSelectionState(force: force);
        if (mounted && _selectedComplete && _selectedErr == null) {
          setState(() => _fromCache = false);
        }
        return;
      }
      await Future.wait([
        _loadOffers(reset: true, force: force, preserveVisible: preserve),
        _loadSelectionState(force: force),
      ]);
      if (!mounted) return;
      if (preserve && _offersErr == null) await _refreshExpandedSection();
      if (!mounted) return;
      if (_offersErr == null && _selectedComplete && _selectedErr == null) {
        setState(() => _fromCache = false);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _scopesErr = _errorText(e);
        _loadingScopes = false;
      });
    }
  }

  /// 刷新当前轮次；重拉轮次但保留当前界面，直到新数据到达。
  Future<void> _refreshAll() async {
    if (!_canSelect) return;
    await _loadScopes(force: true, keepVisible: true);
  }

  Future<void> _writeScopesCache() {
    return CourseSelectPageCache.writeScopes(
      CachedCourseScopes(
        scopes: List.unmodifiable(_scopes),
        scopeIndex: _scopeIndex,
      ),
    );
  }

  /// 只缓存默认未搜索视图；搜索/教师结果不覆盖它。
  Future<void> _writeScopeCache() async {
    final scope = _scope;
    if (scope == null || _keyword.isNotEmpty) return;
    final expanded = _expanded;
    final sections = expanded == null ? null : _sections[expanded];
    await CourseSelectPageCache.writeScopeView(
      scope,
      CachedScopeView(
        offers: List.unmodifiable(_rawOffers),
        hasMore: _hasMore,
        expanded: expanded,
        sections: sections == null ? null : List.unmodifiable(sections),
      ),
    );
  }

  Future<void> _refreshExpandedSection() async {
    final key = _expanded;
    if (key == null) return;
    CourseOffer? offer;
    for (final candidate in [..._offers, ..._rawOffers]) {
      if (courseGroupKey(candidate) == key) {
        offer = candidate;
        break;
      }
    }
    if (offer == null) return;
    await _loadSections(offer, force: true);
  }

  /// 清空教师搜索/兜底扫描的派生状态（不碰课程列表本身）。
  void _resetTeacherSearchState() {
    _rawOffers = [];
    _teacherQuery = '';
    _teacherLockNames = [];
    _teacherFallbackAvailable = false;
    _teacherScanActive = false;
    _teacherScanTotal = 0;
    _teacherScanDone = 0;
    _teacherScanFailed = 0;
    _teacherScanLimited = false;
  }

  /// 分页加载课程（reset = 从头，more = 追加）。
  ///
  /// 关键词命中教师时，学校返回的课程行往往不含教师，需要按教学班把教师
  /// 匹配出来并锁定；普通课程名搜索不会预加载教学班。
  Future<void> _loadOffers({
    bool reset = false,
    bool more = false,
    bool force = false,
    bool preserveVisible = false,
  }) async {
    final scope = _scope;
    if (scope == null) return;
    if (!reset && _loadingOffers) return;
    final seq = ++_offersSeq;
    final keyword = _keyword;
    final keepVisible = reset && preserveVisible && keyword.isEmpty;
    setState(() {
      _loadingOffers = true;
      _offersErr = null;
      if (reset && !keepVisible) {
        _offers = [];
        _hasMore = false;
        _sections.clear();
        _sectionErrors.clear();
        _expanded = null;
        _selectedTeacher.clear();
        _resetTeacherSearchState();
      }
    });
    try {
      final start = reset ? 0 : _rawOffers.length;
      final list = await ApiClient.I.courseOffers(
        scope,
        keyword: keyword,
        start: start,
        force: force,
      );
      if (!mounted || seq != _offersSeq) return;
      final raw = reset ? list : [..._rawOffers, ...list];
      final resolved = await _resolveKeywordOffers(raw, keyword, seq);
      if (!mounted || seq != _offersSeq || resolved == null) return;
      setState(() {
        _rawOffers = raw;
        _hasMore = list.length >= 50;
        _offers = resolved.offers;
        _teacherQuery = resolved.teacherMode ? keyword : '';
        _teacherLockNames = resolved.teacherMode ? resolved.teachers : const [];
        if (reset) {
          _selectedTeacher.clear();
          final expanded = _expanded;
          if (expanded != null &&
              !resolved.offers.any(
                (offer) => courseGroupKey(offer) == expanded,
              )) {
            _sections.remove(expanded);
            _sectionErrors.remove(expanded);
            _expanded = null;
          }
        }
        if (resolved.teacherMode) {
          for (final entry in resolved.locks.entries) {
            final previous = _selectedTeacher[entry.key];
            _selectedTeacher[entry.key] =
                !reset &&
                    previous != null &&
                    resolved.teachers.contains(previous)
                ? previous
                : entry.value;
          }
        }
        _teacherScanActive = false;
        _teacherScanFailed = resolved.failed;
        _teacherScanLimited = false;
        _teacherFallbackAvailable = reset && keyword.isNotEmpty && raw.isEmpty;
        if (resolved.hardError) {
          _offers = [];
          _offersErr = crs('search.teacherCheckFailed', [resolved.failed]);
        }
      });
      if (keyword.isEmpty && !resolved.teacherMode) {
        unawaited(_writeScopeCache());
      }
    } catch (e) {
      if (!mounted || seq != _offersSeq) return;
      setState(() => _offersErr = _errorText(e));
    } finally {
      if (mounted && seq == _offersSeq) {
        setState(() => _loadingOffers = false);
      }
    }
  }

  /// 并发预加载课程组对应的教学班（每组只拉一次，缓存已有的跳过）。
  Future<void> _preloadSearchSections(
    List<CourseOffer> offers,
    int seq, {
    bool force = false,
  }) async {
    final unique = <String, CourseOffer>{};
    for (final offer in offers) {
      unique.putIfAbsent(_keyOf(offer), () => offer);
    }
    final list = unique.values.toList();
    var index = 0;
    Future<void> worker() async {
      while (true) {
        if (!mounted || seq != _offersSeq) return;
        final i = index++;
        if (i >= list.length) return;
        await _loadSections(list[i], force: force, seq: seq);
      }
    }

    await Future.wait([for (var i = 0; i < 4; i++) worker()]);
  }

  int _uniqueOfferGroupCount(List<CourseOffer> offers) {
    final keys = <String>{};
    for (final offer in offers) {
      keys.add(_keyOf(offer));
    }
    return keys.length;
  }

  int _missingSectionGroups(List<CourseOffer> offers) {
    final keys = <String>{};
    var missing = 0;
    for (final offer in offers) {
      final key = _keyOf(offer);
      if (keys.add(key) && !_sections.containsKey(key)) missing++;
    }
    return missing;
  }

  List<String> _teacherNamesInOffers(List<CourseOffer> offers) {
    final names = <String>[];
    final seen = <String>{};
    final keys = <String>{};
    for (final offer in offers) {
      final key = _keyOf(offer);
      if (!keys.add(key)) continue;
      for (final section in _sections[key] ?? const <CourseSection>[]) {
        for (final name in teacherNamesOf(section.teacher)) {
          if (seen.add(name.trim().toLowerCase())) names.add(name);
        }
      }
    }
    return names;
  }

  _ResolvedOffers _filterOffersByTeachers(
    List<CourseOffer> raw,
    List<String> teachers, {
    int? failed,
  }) {
    final out = <CourseOffer>[];
    final locks = <String, String>{};
    for (final offer in raw) {
      final key = _keyOf(offer);
      final sections = _sections[key] ?? const <CourseSection>[];
      final present = teacherNamesFromSections(sections);
      String? chosen;
      for (final teacher in teachers) {
        final wanted = teacher.trim().toLowerCase();
        if (present.any((name) => name.trim().toLowerCase() == wanted)) {
          chosen = teacher;
          break;
        }
      }
      if (chosen == null) continue;
      out.add(offer);
      locks[key] = chosen;
    }
    return _ResolvedOffers(
      offers: out,
      teacherMode: teachers.isNotEmpty,
      teachers: teachers,
      locks: locks,
      failed: failed ?? _missingSectionGroups(raw),
      hardError: false,
    );
  }

  String _selectedConflictMessage(
    CoursePlanEntry selected,
    CoursePlanEntry target,
  ) => crs(
    sameCoursePlanSection(selected, target)
        ? 'plan.alreadySelected'
        : 'plan.sameCourseSelected',
    [target.name],
  );

  Future<_ResolvedOffers?> _resolveKeywordOffers(
    List<CourseOffer> raw,
    String keyword,
    int seq,
  ) async {
    if (keyword.trim().isEmpty) {
      return _ResolvedOffers(
        offers: raw,
        teacherMode: false,
        teachers: const [],
        locks: const {},
        failed: 0,
        hardError: false,
      );
    }
    if (_teacherQuery.isNotEmpty && _teacherLockNames.isNotEmpty) {
      await _preloadSearchSections(raw, seq);
      if (!mounted || seq != _offersSeq) return null;
      return _filterOffersByTeachers(raw, _teacherLockNames);
    }
    final q = keyword.trim().toLowerCase();
    bool nameMatches(CourseOffer offer) =>
        offer.name.trim().toLowerCase().contains(q);
    final nonName = [
      for (final offer in raw)
        if (!nameMatches(offer)) offer,
    ];
    if (nonName.isEmpty) {
      return _ResolvedOffers(
        offers: raw,
        teacherMode: false,
        teachers: const [],
        locks: const {},
        failed: 0,
        hardError: false,
      );
    }
    await _preloadSearchSections(nonName, seq);
    if (!mounted || seq != _offersSeq) return null;
    final firstMatches = matchingTeacherNames(
      _teacherNamesInOffers(nonName),
      keyword,
    );
    if (firstMatches.isEmpty) {
      final failed = _missingSectionGroups(nonName);
      final hasNameMatch = raw.any(nameMatches);
      return _ResolvedOffers(
        offers: raw,
        teacherMode: false,
        teachers: const [],
        locks: const {},
        failed: failed,
        hardError:
            !hasNameMatch &&
            nonName.isNotEmpty &&
            failed == _uniqueOfferGroupCount(nonName),
      );
    }
    // 已经是教师搜索：课程名碰巧命中的课程也必须按教学班教师过滤。
    await _preloadSearchSections(raw, seq);
    if (!mounted || seq != _offersSeq) return null;
    final matches = matchingTeacherNames(_teacherNamesInOffers(raw), keyword);
    if (matches.isEmpty) {
      return _ResolvedOffers(
        offers: raw,
        teacherMode: false,
        teachers: const [],
        locks: const {},
        failed: _missingSectionGroups(raw),
        hardError: false,
      );
    }
    return _filterOffersByTeachers(raw, matches);
  }

  /// 加载某门课的教学班；已缓存且非 force 时不重复请求。
  ///
  /// [seq] 供搜索/兜底扫描使用：等待期间若用户已发起新搜索，旧响应不再写入
  /// 缓存，避免切换关键词或轮次后被旧教学班列表覆盖。
  Future<void> _loadSections(
    CourseOffer offer, {
    bool force = false,
    int? seq,
  }) async {
    final key = _keyOf(offer);
    if (!force && _sections.containsKey(key)) return;
    if (seq == null && _loadingSections.contains(key)) return;
    setState(() {
      _loadingSections.add(key);
      _sectionErrors.remove(key);
    });
    try {
      final list = await ApiClient.I.courseSections(offer, force: force);
      if (!mounted) return;
      if (seq != null && seq != _offersSeq) return;
      setState(() => _sections[key] = list);
      if (seq == null && _expanded == key) {
        unawaited(_writeScopeCache());
      }
    } catch (e) {
      if (!mounted) return;
      if (seq != null && seq != _offersSeq) return;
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
    final scope = _scopes[index];
    final seq = ++_offersSeq;
    setState(() {
      _scopeIndex = index;
      _offers = [];
      _offersErr = null;
      _hasMore = false;
      _sections.clear();
      _sectionErrors.clear();
      _loadingSections.clear();
      _expanded = null;
      _selectedTeacher.clear();
      _resetTeacherSearchState();
      _loadingOffers = true;
      _fromCache = false;
    });
    unawaited(_writeScopesCache());
    unawaited(_loadScopeViewAfterSwitch(scope, index, seq));
  }

  Future<void> _loadScopeViewAfterSwitch(
    CourseScope scope,
    int index,
    int seq,
  ) async {
    final cached = _keyword.isEmpty
        ? await CourseSelectPageCache.readScopeView(scope)
        : null;
    if (!mounted || seq != _offersSeq || _scopeIndex != index) return;
    var hasView = false;
    if (cached != null) {
      setState(() {
        _offers = cached.offers;
        _rawOffers = cached.offers;
        _hasMore = cached.hasMore;
        _sections.clear();
        _sectionErrors.clear();
        _expanded = null;
        if (cached.expanded != null && cached.sections != null) {
          _expanded = cached.expanded;
          _sections[cached.expanded!] = [...cached.sections!];
        }
        _loadingOffers = false;
        _fromCache = true;
        _hasCachedData = true;
      });
      hasView = true;
    }
    if (hasView && !AppState.I.autoRefreshTools) return;
    await _loadOffers(reset: true, force: hasView, preserveVisible: hasView);
    if (!mounted || _scopeIndex != index) return;
    if (hasView && _offersErr == null) {
      await _refreshExpandedSection();
    }
    if (mounted &&
        _scopeIndex == index &&
        _offersErr == null &&
        _selectedComplete &&
        _selectedErr == null) {
      setState(() => _fromCache = false);
    }
  }

  /// 按当前输入框内容搜索。
  void _searchNow() {
    _keyword = _search.text.trim();
    _loadOffers(reset: true);
  }

  /// 清除搜索框并回到未过滤的课程列表。
  void _clearSearch() {
    _search.clear();
    setState(() {});
    _searchNow();
  }

  /// 教务关键词搜索没有任何结果时，用户点按后在本轮全部课程里按教师查找。
  ///
  /// 最多扫描 [_teacherScanLimit] 门课程，每 4 个课程组并发读取教学班；新搜索、
  /// 切轮次或清除搜索会使这次扫描的序号过期，结果自动丢弃。
  Future<void> _findTeacherInAllCourses() async {
    final scope = _scope;
    final keyword = _keyword;
    if (scope == null || keyword.isEmpty || _loadingOffers) return;
    final seq = ++_offersSeq;
    setState(() {
      _loadingOffers = true;
      _offersErr = null;
      _offers = [];
      _hasMore = false;
      _sections.clear();
      _sectionErrors.clear();
      _expanded = null;
      _selectedTeacher.clear();
      _resetTeacherSearchState();
    });
    try {
      final fetched = <CourseOffer>[];
      var start = 0;
      var mayHaveMore = false;
      while (fetched.length < _teacherScanLimit) {
        final page = await ApiClient.I.courseOffers(
          scope,
          start: start,
          pageSize: 50,
        );
        if (!mounted || seq != _offersSeq) return;
        fetched.addAll(page);
        start += page.length;
        mayHaveMore = page.length >= 50;
        if (!mayHaveMore) break;
      }
      final limited = mayHaveMore && fetched.length >= _teacherScanLimit;
      final offers = fetched.length > _teacherScanLimit
          ? fetched.sublist(0, _teacherScanLimit)
          : fetched;
      setState(() {
        _rawOffers = offers;
        _teacherScanActive = true;
        _teacherScanTotal = offers.length;
        _teacherScanDone = 0;
        _teacherScanFailed = 0;
        _teacherScanLimited = limited;
      });
      var index = 0;
      var done = 0;
      var failed = 0;
      Future<void> worker() async {
        while (true) {
          if (!mounted || seq != _offersSeq) return;
          final i = index++;
          if (i >= offers.length) return;
          final offer = offers[i];
          await _loadSections(offer, seq: seq);
          if (!mounted || seq != _offersSeq) return;
          if (!_sections.containsKey(_keyOf(offer))) failed++;
          done++;
          setState(() {
            _teacherScanDone = done;
            _teacherScanFailed = failed;
          });
        }
      }

      await Future.wait([for (var i = 0; i < 4; i++) worker()]);
      if (!mounted || seq != _offersSeq) return;
      final matches = matchingTeacherNames(
        _teacherNamesInOffers(offers),
        keyword,
      );
      final filtered = _filterOffersByTeachers(offers, matches, failed: failed);
      setState(() {
        _teacherQuery = matches.isEmpty ? '' : keyword;
        _teacherLockNames = matches;
        _teacherScanActive = false;
        _teacherScanFailed = failed;
        _teacherScanLimited = limited;
        _teacherFallbackAvailable = false;
        _hasMore = false;
        _offers = filtered.offers;
        if (matches.isNotEmpty) {
          _selectedTeacher.addAll(filtered.locks);
        }
        _offersErr = matches.isEmpty && failed > 0
            ? crs('search.teacherScanFailed', [failed])
            : null;
      });
    } catch (e) {
      if (!mounted || seq != _offersSeq) return;
      setState(() {
        _teacherScanActive = false;
        _offersErr = _errorText(e);
      });
    } finally {
      if (mounted && seq == _offersSeq) {
        setState(() => _loadingOffers = false);
      }
    }
  }

  /// 读取全部轮次的已选课程；任一轮失败都标记不完整。
  Future<void> _loadSelectionState({bool force = false}) async {
    if (!mounted) return;
    final seq = ++_selectionSeq;
    setState(() => _selectedLoading = true);
    final snap = await loadSelectionSnapshot(_scopes, force: force);
    if (!mounted || seq != _selectionSeq) return;
    final keepExisting = !snap.complete && _selected.isNotEmpty;
    setState(() {
      if (!keepExisting) _selected = [...snap.entries];
      _selectedComplete = snap.complete;
      _selectedErr = snap.error;
      if (snap.complete) {
        _selectedFromCache = false;
      }
      _selectedLoading = false;
    });
    if (snap.complete) {
      unawaited(CourseSelectPageCache.writeSelected(snap.coursesByScope));
    }
  }

  String _conflictSummary(List<CourseConflict> cs, CoursePlanEntry self) =>
      courseConflictSummary(cs, self);

  List<CourseConflict> _conflictsOf(CoursePlanEntry entry) {
    return conflictsForCourseEntry(entry, [
      ..._selected,
      ..._targets.map((t) => t.entry),
    ]);
  }

  /// 弹出子教学班选择层；取消返回 null。读取失败在选择层内展示并可重试。
  Future<List<CourseSubClassChoice>?> _chooseSubClasses(
    CourseOffer offer,
    CourseSection section, {
    List<CourseSubClassChoice> current = const [],
  }) {
    return showCourseSubClassPicker(
      context,
      offer: offer,
      section: section,
      current: current,
    );
  }

  /// 从教学班行加入计划：有子教学班时先让用户选完各类别再交给 [_addTarget]。
  Future<void> _addSectionToPlan(
    CourseOffer offer,
    CourseSection section,
  ) async {
    if (_runActive || _starting) return;
    final scope = _scope;
    if (scope == null) return;
    var target = CourseGrabTarget(
      scope: scope,
      offer: offer,
      section: section,
      entry: targetPlanEntry(scope, offer, section),
    );
    if (section.hasSubClasses) {
      final picked = await _chooseSubClasses(offer, section);
      if (picked == null || !mounted) return;
      target = target.withSubClasses(picked);
    }
    await _addTarget(target);
  }

  /// 待抢计划里更换某个目标的子教学班；取消返回 null。
  Future<CourseGrabTarget?> _editTargetSubClasses(
    CourseGrabTarget target,
  ) async {
    if (!target.section.hasSubClasses) return target;
    final picked = await _chooseSubClasses(
      target.offer,
      target.section,
      current: target.subClasses,
    );
    if (picked == null) return null;
    final updated = target.withSubClasses(picked);
    if (!mounted) return updated;
    setState(() {
      final i = _targets.indexWhere((t) => t.entry.key == target.entry.key);
      if (i >= 0) _targets[i] = updated;
    });
    return updated;
  }

  /// 加入待抢计划：先挡掉已选、重复、同课多班和确定冲突。
  Future<void> _addTarget(CourseGrabTarget target) async {
    if (_runActive || _starting) return;
    if (target.needsSubClassChoice) {
      _toast(crs('subclass.missing'));
      return;
    }
    if (_selectedLoading) {
      _toast(crs('selected.loading'));
      return;
    }
    if (!_selectedComplete) {
      _toast(crs('plan.selectionIncomplete', [_selectedErr ?? '']));
      return;
    }
    final e = target.entry;
    final selected = matchSelectedCourse(_selected, e);
    if (selected != null) {
      _toast(_selectedConflictMessage(selected, e));
      return;
    }
    if (_targets.any((t) => sameCoursePlanSection(t.entry, e))) {
      _toast(crs('plan.duplicate', [e.name]));
      return;
    }
    if (_targets.any((t) => sameCoursePlanCourse(t.entry, e))) {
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
    final cap = PluginRegistry.I.capability<TimetableCapability>(
      PluginIds.timetable,
    );
    if (cap == null) {
      _toast(crs('preview.unavailable'));
      return;
    }
    final fresh = !_selectedLoading && _selectedComplete && !_selectedFromCache;
    if (fresh) {
      final data = buildTimetablePreview(_planEntries);
      unawaited(CourseSelectPageCache.writePreview(data));
      if (!mounted) return;
      await cap.openPreview(context, data, refresh: _refreshPreviewData);
      return;
    }
    final cached = await CourseSelectPageCache.readPreview();
    if (!mounted) return;
    if (cached != null) {
      await cap.openPreview(
        context,
        cached,
        refresh: _refreshPreviewData,
        fromCache: true,
      );
      return;
    }
    if (_selectedComplete) {
      final data = buildTimetablePreview(_planEntries);
      unawaited(CourseSelectPageCache.writePreview(data));
      if (!mounted) return;
      await cap.openPreview(
        context,
        data,
        refresh: _refreshPreviewData,
        fromCache: true,
      );
      return;
    }
    if (_selectedLoading) {
      _toast(crs('preview.waitSelection'));
      return;
    }
    _toast(crs('preview.selectionIncomplete', [_selectedErr ?? '']));
  }

  /// 预览页内的刷新回调：强制重拉已选，再重建课表。
  Future<TimetablePreviewData> _refreshPreviewData() async {
    await _loadSelectionState(force: true);
    if (!mounted) {
      throw ApiError(crs('preview.selectionIncomplete', ['']));
    }
    if (!_selectedComplete) {
      throw ApiError(crs('preview.selectionIncomplete', [_selectedErr ?? '']));
    }
    final data = buildTimetablePreview(_planEntries);
    unawaited(CourseSelectPageCache.writePreview(data));
    return data;
  }

  /// 一键批准计划：先校验，再开始执行。
  Future<void> _approvePlan() async {
    if (_runActive || _starting || _selectedLoading) return;
    if (!_selectedComplete) {
      _toast(crs('plan.selectionIncomplete', [_selectedErr ?? '']));
      return;
    }
    if (_targets.isEmpty) {
      _toast(crs('plan.empty'));
      return;
    }
    if (_hasMissingSubClassChoice) {
      _toast(crs('plan.missingSubClass'));
      return;
    }
    final v = _planValidation;
    if (!v.ok) {
      _toast(v.errors.join('\n'));
      return;
    }
    _starting = true;
    setState(() {});
    try {
      await _loadSelectionState(force: true);
      if (!mounted) return;
      if (!_selectedComplete) {
        _toast(crs('plan.selectionIncomplete', [_selectedErr ?? '']));
        return;
      }
      final latest = _planValidation;
      if (!latest.ok) {
        _toast(latest.errors.join('\n'));
        return;
      }
      if (_targets.isEmpty) {
        _toast(crs('plan.empty'));
        return;
      }
      if (_hasMissingSubClassChoice) {
        _toast(crs('plan.missingSubClass'));
        return;
      }
      _startRun(List<CourseGrabTarget>.from(_targets));
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  /// 抢课前确认：说明提交间隔、冲突提醒，以及结果不确定时立刻停手。
  Future<void> _confirmGrab(CourseOffer offer, CourseSection section) async {
    if (_runActive || _starting) return;
    final scope = _scope;
    if (scope == null) return;
    var target = CourseGrabTarget(
      scope: scope,
      offer: offer,
      section: section,
      entry: targetPlanEntry(scope, offer, section),
    );
    if (_selectedLoading) {
      _toast(crs('selected.loading'));
      return;
    }
    if (!_selectedComplete) {
      _toast(crs('plan.selectionIncomplete', [_selectedErr ?? '']));
      return;
    }
    final initial = matchSelectedCourse(_selected, target.entry);
    if (initial != null) {
      _toast(_selectedConflictMessage(initial, target.entry));
      return;
    }
    if (section.hasSubClasses) {
      final picked = await _chooseSubClasses(offer, section);
      if (picked == null || !mounted) return;
      target = target.withSubClasses(picked);
    }
    _starting = true;
    setState(() {});
    try {
      final conflicts = _conflictsOf(target.entry);
      final warning = conflicts.isEmpty
          ? ''
          : '\n\n${crs('plan.conflictWarning', [_conflictSummary(conflicts, target.entry)])}';
      final subLine = target.subClasses.isEmpty
          ? ''
          : '\n${crs('subclass.summary', [target.subClasses.map((c) => c.label).join('、')])}';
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
                subLine +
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
      if (ok != true || !mounted) return;
      await _loadSelectionState(force: true);
      if (!mounted) return;
      if (!_selectedComplete) {
        _toast(crs('plan.selectionIncomplete', [_selectedErr ?? '']));
        return;
      }
      final latest = matchSelectedCourse(_selected, target.entry);
      if (latest != null) {
        _toast(_selectedConflictMessage(latest, target.entry));
        return;
      }
      _startRun([target]);
    } finally {
      if (mounted) setState(() => _starting = false);
    }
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

  /// 重新拉最新教学班与子教学班弹窗：提交令牌每次都会变，旧令牌不能复用。
  Future<({CourseGrabTarget target, List<String> subClassTokens})>
  _refreshTarget(CourseGrabTarget target) async {
    final list = await ApiClient.I.courseSections(target.offer, force: true);
    CourseSection? fresh;
    for (final s in list) {
      if (s.id == target.section.id ||
          (target.section.selectionId.isNotEmpty &&
              s.selectionId == target.section.selectionId)) {
        fresh = s;
        break;
      }
    }
    if (fresh == null) throw ApiError(crs('grab.sectionGone'));
    final next = target.withSection(fresh);
    if (!fresh.hasSubClasses && target.subClasses.isEmpty) {
      return (target: next, subClassTokens: const <String>[]);
    }
    if (!fresh.hasSubClasses) {
      throw ApiError(crs('grab.subClassUnavailable'));
    }
    if (target.subClasses.isEmpty) {
      throw ApiError(crs('plan.missingSubClass'));
    }
    final List<CourseSubClassGroup> groups;
    try {
      groups = await ApiClient.I.subClassGroups(target.offer, fresh);
    } catch (e) {
      throw ApiError(crs('grab.subClassRefreshFailed', [_errorText(e)]));
    }
    final tokens = <String>[];
    final used = <String>{};
    for (final group in groups) {
      CourseSubClassChoice? choice;
      for (final c in target.subClasses) {
        if (c.xsdm == group.xsdm) {
          choice = c;
          break;
        }
      }
      if (choice == null) {
        throw ApiError(crs('grab.subClassUnavailable'));
      }
      CourseSubClassOption? option;
      for (final o in group.options) {
        if (o.jxbId == choice.jxbId) {
          option = o;
          break;
        }
      }
      if (option == null || option.doJxbId.trim().isEmpty) {
        throw ApiError(crs('grab.subClassUnavailable'));
      }
      tokens.add(option.doJxbId.trim());
      used.add('${group.xsdm}|${choice.jxbId}');
    }
    if (tokens.length != target.subClasses.length ||
        target.subClasses.any((c) => !used.contains('${c.xsdm}|${c.jxbId}'))) {
      throw ApiError(crs('grab.subClassUnavailable'));
    }
    return (target: next, subClassTokens: tokens);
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
    var subClassTokens = const <String>[];
    // 每次提交尝试前都重新拉最新教学班：do_jxb_id 是随列表刷新的提交令牌，
    // 满员重试时不能拿上一次查询缓存的旧令牌。
    // 刷新期间也占住执行槽：周期定时器不能再进一轮，避免并发刷新/重复提交。
    _runPreparing = true;
    setState(() => _runText = crs('grab.preparingTarget', [target.entry.name]));
    try {
      if (_runAttempt == 0) {
        await _loadSelectionState(force: true);
        if (!mounted || !_runActive) return;
        if (_stopRequested) {
          _finishRun(message: crs('grab.stopped'));
          return;
        }
        if (!_selectedComplete) {
          _finishRun(
            message: crs('grab.selectionIncomplete', [_selectedErr ?? '']),
          );
          return;
        }
        if (matchSelectedCourse(_selected, target.entry) != null) {
          _targets.removeWhere(
            (t) => matchSelectedCourse(_selected, t.entry) != null,
          );
          if (_queueIndex + 1 >= _queue.length) {
            _finishRun(
              message: crs('plan.alreadySelected', [target.entry.name]),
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
          return;
        }
      }
      final fresh = await _refreshTarget(target);
      if (!mounted || !_runActive) return;
      if (_stopRequested) {
        _finishRun(message: crs('grab.stopped'));
        return;
      }
      target = fresh.target;
      subClassTokens = fresh.subClassTokens;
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
        result = await ApiClient.I.selectCourse(
          target.offer,
          target.section,
          subClassTokens: subClassTokens,
        );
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
        await _loadSelectionState(force: true);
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
        case CourseSelectStatus.rejected:
          _finishRun(
            message: result.message.isEmpty
                ? crs('grab.rejected')
                : crs('grab.schoolRejected', [result.message]),
          );
          // 学校拒绝（如「有子教学班未选，请刷新页面重新选择」）后刷新已选和
          // 当前课程教学班，让页面回到可重新选择的状态；写请求仍只提交一次。
          await Future.wait([
            _loadSelectionState(force: true),
            _loadSections(target.offer, force: true),
          ]);
        case CourseSelectStatus.networkRetryable:
        case CourseSelectStatus.unknown:
          _finishRun(
            message: crs('grab.uncertain', [
              result.message.isEmpty ? '' : '\n${result.message}',
            ]),
          );
          await _loadSelectionState(force: true);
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
          sameCoursePlanCourse(t.entry, target.entry) ||
          matchSelectedCourse(_selected, t.entry) != null,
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
    _starting = false;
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

/// 关键词搜索的课程/教师解析结果。
class _ResolvedOffers {
  const _ResolvedOffers({
    required this.offers,
    required this.teacherMode,
    required this.teachers,
    required this.locks,
    required this.failed,
    required this.hardError,
  });

  final List<CourseOffer> offers;
  final bool teacherMode;
  final List<String> teachers;
  final Map<String, String> locks;
  final int failed;
  final bool hardError;
}
