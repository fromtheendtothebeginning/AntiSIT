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
  int _offersSeq = 0;
  List<CourseOffer> _rawOffers = [];
  String _teacherQuery = '';
  List<String> _teacherLockNames = [];
  Map<String, String> _teacherLocksByGroup = {};
  bool _teacherFallbackAvailable = false;
  bool _teacherScanActive = false;
  int _teacherScanTotal = 0;
  int _teacherScanDone = 0;
  int _teacherScanFailed = 0;
  bool _teacherScanLimited = false;

  List<CourseOffer> _generalCatalogOffers = const [];
  bool _generalCatalogLoading = false;
  bool _generalCatalogLoaded = false;
  bool _generalCatalogComplete = false;
  String? _generalCatalogErr;
  String _generalCatalogScopeKey = '';
  String _generalTypeFilter = '';
  int _generalCatalogSeq = 0;
  Future<void>? _generalCatalogFuture;
  final ValueNotifier<int> _generalCatalogRevision = ValueNotifier<int>(0);

  List<ClassRecommendedCourse> _classTimetable = const [];
  bool _onlyClassTimetable = false;
  bool _classTimetableLoaded = false;
  bool _classTimetableLoading = false;
  String? _classTimetableErr;
  String _classTimetableKey = '';
  int _classTimetableSeq = 0;
  Future<void>? _classTimetableFuture;

  List<SelectedCourse> _screenedHistory = const [];
  bool _onlyPreviouslyScreened = false;
  bool _screenedHistoryLoaded = false;
  bool _screenedHistoryLoading = false;
  String? _screenedHistoryErr;
  int _screenedHistorySeq = 0;
  Future<void>? _screenedHistoryFuture;

  final Map<String, List<CourseSection>> _sections = {};
  final Set<String> _loadingSections = {};
  final Map<String, String> _sectionErrors = {};
  final Map<String, ({int token, int epoch, int? seq})> _sectionRequests = {};
  int _sectionRequestToken = 0;
  int _sectionEpoch = 0;
  bool _hideConflicting = false;
  int _conflictScanSeq = 0;
  bool _conflictScanActive = false;
  int _conflictScanTotal = 0;
  int _conflictScanDone = 0;
  int _conflictScanFailed = 0;
  String? _expanded;
  final Map<String, String> _selectedTeacher = {};
  Future<void> _scopeCacheWrite = Future<void>.value();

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

  static const int _teacherScanLimit = 200;
  static const int _offersPageSize = 50;

  bool get _isGeneralScope {
    final scope = _scope;
    return scope != null && isGeneralScope(scope);
  }

  List<String> get _generalTypeChoices {
    final scope = _scope;
    if (scope == null || !isGeneralScope(scope)) return const [];
    return generalTypeOptions(
      _generalCatalogOffers,
      scopeName: scope.name,
      generalScope: true,
    );
  }

  /// 当前列表实际展示的课程：关键词结果已合并类型命中，类型筛选再精确过滤。
  List<CourseOffer> get _displayOffers {
    final scope = _scope;
    final selected = _generalTypeFilter;
    if (scope == null || !isGeneralScope(scope) || selected.isEmpty) {
      return _offers;
    }
    final source = _keyword.isEmpty ? _generalCatalogOffers : _offers;
    return [
      for (final offer in source)
        if (courseMatchesGeneralType(
          offer,
          selected,
          scopeName: scope.name,
          generalScope: true,
        ))
          offer,
    ];
  }

  List<CoursePlanEntry> get _planEntries => [
    ..._selected,
    ..._targets.map((t) => t.entry),
    ..._backgroundEntries,
  ];

  CoursePlanValidation get _planValidation => validateCoursePlan(_planEntries);

  bool get _hasMissingSubClassChoice =>
      _targets.any((t) => t.needsSubClassChoice);

  CourseGrabManager get _grab => CourseGrabManager.instance;

  List<CoursePlanEntry> get _backgroundEntries => _grab.activeEntries;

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
      _screenedHistoryLoading ||
      _loadingSections.isNotEmpty;

  bool get _refreshFailed =>
      _scopesErr != null ||
      _offersErr != null ||
      (_onlyPreviouslyScreened &&
          _screenedHistoryErr != null &&
          !_screenedHistoryLoading) ||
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
    _resetGeneralCatalogState();
    _resetClassTimetableState();
    _resetConflictScanState();
    setState(() {
      _scopes = scopes;
      _scopeIndex = index;
      _resetTeacherSearchState();
      _offers = view?.offers ?? const [];
      _rawOffers = view?.offers ?? const [];
      _sections.clear();
      _sectionErrors.clear();
      _loadingSections.clear();
      _sectionRequests.clear();
      _sectionEpoch++;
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
    _startGeneralCatalogForScope(activeScope);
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
      if (!preserve) {
        _resetGeneralCatalogState();
        _resetClassTimetableState();
        _resetConflictScanState();
      }
      setState(() {
        _scopes = scopes;
        _scopeIndex = newIndex;
        _loadingScopes = false;
        if (!preserve) {
          _offers = [];
          _offersErr = null;
          _sections.clear();
          _sectionErrors.clear();
          _loadingSections.clear();
          _sectionRequests.clear();
          _sectionEpoch++;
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
        if (_onlyClassTimetable) _ensureClassTimetable(force: force),
        if (_onlyPreviouslyScreened) _ensureScreenedHistory(force: force),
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
  /// 串行写轮次视图：列表先落一份「未展开」的缓存，用户马上点开课程又会写
  /// 「已展开」的一份，并发落盘可能让前一份后完成、把展开状态覆盖回去。
  Future<void> _writeScopeCache() {
    final previous = _scopeCacheWrite;
    final next = () async {
      try {
        await previous;
      } catch (_) {
        // 上一次写失败不该挡住这次重试。
      }
      await _persistScopeCache();
    }();
    _scopeCacheWrite = next;
    return next;
  }

  Future<void> _persistScopeCache() async {
    final scope = _scope;
    if (scope == null || _keyword.isNotEmpty) return;
    final expanded = _expanded;
    final sections = expanded == null ? null : _sections[expanded];
    await CourseSelectPageCache.writeScopeView(
      scope,
      CachedScopeView(
        offers: List.unmodifiable(_rawOffers),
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
    _teacherLocksByGroup = {};
    _teacherFallbackAvailable = false;
    _teacherScanActive = false;
    _teacherScanTotal = 0;
    _teacherScanDone = 0;
    _teacherScanFailed = 0;
    _teacherScanLimited = false;
  }

  void _resetGeneralCatalogState() {
    _generalCatalogSeq++;
    _generalCatalogFuture = null;
    _generalCatalogScopeKey = '';
    _generalCatalogOffers = const [];
    _generalCatalogLoading = false;
    _generalCatalogLoaded = false;
    _generalCatalogComplete = false;
    _generalCatalogErr = null;
    _generalTypeFilter = '';
    _generalCatalogRevision.value++;
  }

  void _startGeneralCatalogForScope(CourseScope? scope, {bool force = false}) {
    if (scope == null || !isGeneralScope(scope)) return;
    unawaited(_ensureGeneralCatalog(scope, force: force));
  }

  /// 清空当前作用域的行政班推荐课表；在途请求由 seq 作废。
  void _resetClassTimetableState() {
    _classTimetableSeq++;
    _classTimetableFuture = null;
    _classTimetable = const [];
    _classTimetableLoaded = false;
    _classTimetableLoading = false;
    _classTimetableErr = null;
    _classTimetableKey = '';
  }

  /// 按需读取当前轮次所属行政班的推荐课表；只读，不写入页面缓存。
  Future<void> _ensureClassTimetable({bool force = false}) {
    final scope = _scope;
    if (scope == null || !_canSelect) return Future<void>.value();
    final key = courseScopeCacheKey(scope);
    final sameScope = _classTimetableKey == key;
    if (!force && sameScope && _classTimetableLoading) {
      return _classTimetableFuture ?? Future<void>.value();
    }
    if (!force && sameScope && _classTimetableLoaded) {
      return Future<void>.value();
    }
    late final Future<void> future;
    future = _loadClassTimetable(scope, key).whenComplete(() {
      if (identical(_classTimetableFuture, future)) {
        _classTimetableFuture = null;
      }
    });
    _classTimetableFuture = future;
    return future;
  }

  Future<void> _loadClassTimetable(CourseScope scope, String key) async {
    final seq = ++_classTimetableSeq;
    final sameScope = _classTimetableKey == key;
    final kept = sameScope ? _classTimetable : const <ClassRecommendedCourse>[];
    setState(() {
      _classTimetableKey = key;
      _classTimetable = kept;
      _classTimetableLoading = true;
      _classTimetableErr = null;
      if (!sameScope) _classTimetableLoaded = false;
    });
    try {
      final rows = await ApiClient.I.classRecommendedTimetable(scope);
      if (!mounted ||
          seq != _classTimetableSeq ||
          _scope == null ||
          courseScopeCacheKey(_scope!) != key) {
        return;
      }
      setState(() {
        _classTimetable = rows;
        _classTimetableLoaded = true;
        _classTimetableLoading = false;
        _classTimetableErr = null;
      });
    } catch (e) {
      if (!mounted ||
          seq != _classTimetableSeq ||
          _scope == null ||
          courseScopeCacheKey(_scope!) != key) {
        return;
      }
      setState(() {
        _classTimetableLoaded = false;
        _classTimetableLoading = false;
        _classTimetableErr = _errorText(e);
      });
    }
  }

  /// 当前作用域的推荐课表是否已成功就绪且未在刷新。
  bool get _classTimetableReady {
    final scope = _scope;
    return scope != null &&
        _classTimetableLoaded &&
        !_classTimetableLoading &&
        _classTimetableErr == null &&
        _classTimetableKey == courseScopeCacheKey(scope);
  }

  void _setOnlyClassTimetable(bool value) {
    setState(() => _onlyClassTimetable = value);
    if (value) unawaited(_ensureClassTimetable());
  }

  /// 按需读取教务正式筛除历史；只读且只保存在本页内存，关闭筛选不请求。
  Future<void> _ensureScreenedHistory({bool force = false}) {
    if (!_canSelect) return Future<void>.value();
    if (!force && _screenedHistoryLoading) {
      return _screenedHistoryFuture ?? Future<void>.value();
    }
    if (!force && _screenedHistoryLoaded && _screenedHistoryErr == null) {
      return Future<void>.value();
    }
    late final Future<void> future;
    future = _loadScreenedHistory().whenComplete(() {
      if (identical(_screenedHistoryFuture, future)) {
        _screenedHistoryFuture = null;
      }
    });
    _screenedHistoryFuture = future;
    return future;
  }

  Future<void> _loadScreenedHistory() async {
    final seq = ++_screenedHistorySeq;
    setState(() {
      _screenedHistoryLoading = true;
      _screenedHistoryLoaded = false;
      _screenedHistoryErr = null;
    });
    try {
      final rows = await ApiClient.I.screenedOutCourses();
      if (!mounted || seq != _screenedHistorySeq) return;
      setState(() {
        _screenedHistory = List.unmodifiable(rows);
        _screenedHistoryLoaded = true;
        _screenedHistoryLoading = false;
        _screenedHistoryErr = null;
      });
    } catch (e) {
      if (!mounted || seq != _screenedHistorySeq) return;
      setState(() {
        _screenedHistoryLoaded = false;
        _screenedHistoryLoading = false;
        _screenedHistoryErr = _errorText(e);
      });
    }
  }

  /// 只有筛除历史和完整的新鲜已选状态都就绪才应用筛选，避免把等待/失败当空结果。
  bool get _screenedFilterReady =>
      _screenedHistoryLoaded &&
      !_screenedHistoryLoading &&
      _screenedHistoryErr == null &&
      _selectedComplete &&
      !_selectedLoading &&
      _selectedErr == null &&
      !_selectedFromCache;

  void _setOnlyPreviouslyScreened(bool value) {
    setState(() => _onlyPreviouslyScreened = value);
    if (!value) return;
    unawaited(_ensureScreenedHistory());
    if (!_selectedLoading &&
        (_selectedFromCache || !_selectedComplete || _selectedErr != null)) {
      unawaited(_loadSelectionState(force: true));
    }
  }

  Future<void> _ensureGeneralCatalog(CourseScope scope, {bool force = false}) {
    if (!isGeneralScope(scope)) return Future<void>.value();
    final key = courseScopeCacheKey(scope);
    final sameScope = _generalCatalogScopeKey == key;
    if (!force && sameScope && _generalCatalogLoading) {
      return _generalCatalogFuture ?? Future<void>.value();
    }
    if (!force && sameScope && _generalCatalogLoaded) {
      return Future<void>.value();
    }
    late final Future<void> future;
    future = _loadGeneralCatalog(scope, key, force: force).whenComplete(() {
      if (identical(_generalCatalogFuture, future)) {
        _generalCatalogFuture = null;
      }
    });
    _generalCatalogFuture = future;
    return future;
  }

  Future<void> _loadGeneralCatalog(
    CourseScope scope,
    String key, {
    bool force = false,
  }) async {
    final seq = ++_generalCatalogSeq;
    final sameScope = _generalCatalogScopeKey == key;
    final kept = sameScope ? _generalCatalogOffers : const <CourseOffer>[];
    setState(() {
      _generalCatalogScopeKey = key;
      _generalCatalogOffers = kept;
      _generalCatalogLoading = true;
      _generalCatalogLoaded = sameScope && _generalCatalogLoaded;
      _generalCatalogComplete = false;
      _generalCatalogErr = null;
      if (!sameScope) _generalTypeFilter = '';
    });
    _generalCatalogRevision.value++;
    if (!isGeneralScope(scope)) return;
    try {
      final fetched = await _fetchAllCourseOffers(
        scope,
        force: force,
        isCurrent: () =>
            mounted &&
            seq == _generalCatalogSeq &&
            _generalCatalogScopeKey == key,
      );
      if (fetched == null) return;
      final offers = fetched;
      final choices = generalTypeOptions(
        offers,
        scopeName: scope.name,
        generalScope: true,
      );
      final wanted = _generalTypeFilter.trim().toLowerCase();
      String? canonical;
      if (wanted.isNotEmpty) {
        for (final choice in choices) {
          if (choice.trim().toLowerCase() == wanted) {
            canonical = choice;
            break;
          }
        }
      }
      setState(() {
        _generalCatalogOffers = offers;
        _generalCatalogLoading = false;
        _generalCatalogLoaded = true;
        _generalCatalogComplete = true;
        _generalCatalogErr = null;
        if (_generalTypeFilter.isNotEmpty) {
          _generalTypeFilter = canonical ?? '';
        }
      });
    } catch (e) {
      if (!mounted ||
          seq != _generalCatalogSeq ||
          _generalCatalogScopeKey != key) {
        return;
      }
      setState(() {
        _generalCatalogLoading = false;
        _generalCatalogLoaded = true;
        _generalCatalogComplete = false;
        _generalCatalogErr = _errorText(e);
      });
    } finally {
      if (mounted && seq == _generalCatalogSeq) {
        _generalCatalogRevision.value++;
      }
    }
  }

  void _selectGeneralType(String value) {
    if (!_isGeneralScope) return;
    final choices = _generalTypeChoices;
    final wanted = value.trim().toLowerCase();
    var canonical = '';
    if (wanted.isNotEmpty) {
      for (final choice in choices) {
        if (choice.trim().toLowerCase() == wanted) {
          canonical = choice;
          break;
        }
      }
    }
    if (canonical == _generalTypeFilter) return;
    setState(() => _generalTypeFilter = canonical);
  }

  Future<void> _retryGeneralCatalog() async {
    final scope = _scope;
    if (scope == null || !isGeneralScope(scope)) return;
    final key = courseScopeCacheKey(scope);
    await _ensureGeneralCatalog(scope, force: true);
    if (!mounted || _scope == null || courseScopeCacheKey(_scope!) != key) {
      return;
    }
    if (_keyword.trim().isNotEmpty && _generalCatalogComplete) {
      await _loadOffers(reset: true);
    }
  }

  /// 顺序翻页取完当前轮次/关键词下的全部课程；不使用递归。
  ///
  /// 任一页失败直接抛出，调用方不会拿到半截结果；[isCurrent] 返回 false 时
  /// 中止并返回 null（已被新一轮请求取代或页面已销毁）。
  Future<List<CourseOffer>?> _fetchAllCourseOffers(
    CourseScope scope, {
    String keyword = '',
    bool force = false,
    required bool Function() isCurrent,
  }) async {
    final all = <CourseOffer>[];
    final seen = <String>{};
    var start = 0;
    while (true) {
      final page = await ApiClient.I.courseOffers(
        scope,
        keyword: keyword,
        start: start,
        pageSize: _offersPageSize,
        force: force,
      );
      if (!isCurrent()) return null;
      if (page.isEmpty) break;
      final added = <String>{};
      for (final offer in page) {
        final key = _keyOf(offer);
        if (seen.add(key)) added.add(key);
      }
      // 满页却没有任何新课程：服务端可能忽略了分页参数，不能无限翻页。
      if (page.length >= _offersPageSize && added.isEmpty) {
        throw ApiError(crs('page.offersLoadIncomplete'));
      }
      all.addAll(page);
      start += page.length;
      if (page.length < _offersPageSize) break;
    }
    return all;
  }

  /// 加载课程（一次取全所有分页后才应用搜索与筛选）。
  ///
  /// 关键词命中教师时，学校返回的课程行往往不含教师，需要按教学班把教师
  /// 匹配出来并锁定；普通课程名搜索不会预加载教学班。
  Future<void> _loadOffers({
    bool reset = false,
    bool force = false,
    bool preserveVisible = false,
  }) async {
    final scope = _scope;
    if (scope == null) return;
    if (!reset && _loadingOffers) return;
    final seq = ++_offersSeq;
    final keyword = _keyword;
    if (isGeneralScope(scope)) {
      _startGeneralCatalogForScope(scope, force: force);
    }
    final keepVisible = reset && preserveVisible && keyword.isEmpty;
    if (reset && !keepVisible) _resetConflictScanState();
    setState(() {
      _loadingOffers = true;
      _offersErr = null;
      if (reset && !keepVisible) {
        _offers = [];
        _sections.clear();
        _sectionErrors.clear();
        _loadingSections.clear();
        _sectionRequests.clear();
        _sectionEpoch++;
        _expanded = null;
        _selectedTeacher.clear();
        _resetTeacherSearchState();
      }
    });
    try {
      final raw = await _fetchAllCourseOffers(
        scope,
        keyword: keyword,
        force: force,
        isCurrent: () => mounted && seq == _offersSeq,
      );
      if (raw == null) return;
      final upstream = await _resolveKeywordOffers(raw, keyword, seq);
      if (!mounted || seq != _offersSeq || upstream == null) return;
      var resolved = upstream;
      final generalSearch = isGeneralScope(scope) && keyword.trim().isNotEmpty;
      if (generalSearch) {
        await _ensureGeneralCatalog(scope);
        if (!mounted ||
            seq != _offersSeq ||
            _scope == null ||
            courseScopeCacheKey(_scope!) != courseScopeCacheKey(scope)) {
          return;
        }
        final key = courseScopeCacheKey(scope);
        final typeMatches = _generalCatalogScopeKey == key
            ? [
                for (final offer in _generalCatalogOffers)
                  if (courseMatchesGeneralTypeQuery(
                    offer,
                    keyword,
                    scopeName: scope.name,
                    generalScope: true,
                  ))
                    offer,
              ]
            : const <CourseOffer>[];
        final merged = <CourseOffer>[];
        final seen = <String>{};
        void add(CourseOffer offer) {
          if (seen.add(_keyOf(offer))) merged.add(offer);
        }

        if (!upstream.hardError) {
          for (final offer in upstream.offers) {
            add(offer);
          }
        }
        for (final offer in typeMatches) {
          add(offer);
        }
        resolved = _ResolvedOffers(
          offers: merged,
          teacherMode: upstream.teacherMode,
          teachers: upstream.teachers,
          locks: upstream.locks,
          failed: upstream.failed,
          hardError: upstream.hardError,
        );
      }
      final keepHardErrorMatches =
          generalSearch && resolved.hardError && resolved.offers.isNotEmpty;
      final appliedOffers = resolved.hardError && !keepHardErrorMatches
          ? const <CourseOffer>[]
          : resolved.offers;
      setState(() {
        _rawOffers = raw;
        _offers = appliedOffers;
        _teacherQuery = resolved.teacherMode ? keyword : '';
        _teacherLockNames = resolved.teacherMode ? resolved.teachers : const [];
        _teacherLocksByGroup = resolved.locks;
        if (reset) {
          _selectedTeacher.clear();
          final expanded = _expanded;
          if (expanded != null &&
              !appliedOffers.any(
                (offer) => courseGroupKey(offer) == expanded,
              )) {
            _sections.remove(expanded);
            _sectionErrors.remove(expanded);
            _loadingSections.remove(expanded);
            _sectionRequests.remove(expanded);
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
        _teacherFallbackAvailable =
            reset && keyword.isNotEmpty && raw.isEmpty && appliedOffers.isEmpty;
        if (resolved.hardError) {
          _offersErr = crs('search.teacherCheckFailed', [resolved.failed]);
        }
      });
      if (keyword.isEmpty && !resolved.teacherMode) {
        unawaited(_writeScopeCache());
      }
      if (_hideConflicting) unawaited(_ensureConflictScan(force: force));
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
  /// 同一课程的在途请求默认去重；展开指定的 force 刷新也复用当前请求。
  /// 新搜索/轮次或重新读取会递增请求令牌，旧响应不能覆盖新缓存。
  Future<void> _loadSections(
    CourseOffer offer, {
    bool force = false,
    int? seq,
  }) async {
    final key = _keyOf(offer);
    if (!force && _sections.containsKey(key)) return;
    final active = _sectionRequests[key];
    if (active != null &&
        active.epoch == _sectionEpoch &&
        _loadingSections.contains(key) &&
        (active.seq == null || active.seq == _offersSeq)) {
      return;
    }
    final request = (
      token: ++_sectionRequestToken,
      epoch: _sectionEpoch,
      seq: seq,
    );
    _sectionRequests[key] = request;
    setState(() {
      _loadingSections.add(key);
      _sectionErrors.remove(key);
    });
    try {
      final list = await ApiClient.I.courseSections(offer, force: force);
      if (!mounted) return;
      final current = _sectionRequests[key];
      if (current == null ||
          current.token != request.token ||
          current.epoch != _sectionEpoch) {
        return;
      }
      if (seq != null && seq != _offersSeq) return;
      setState(() => _sections[key] = list);
      // 背景预加载先发起、用户随后点开同一门课时，读取仍归属后台序号；
      // 只要此刻正好展开的是它，就要把已展开的视图补落盘。
      if (_expanded == key) {
        unawaited(_writeScopeCache());
      }
    } catch (e) {
      if (!mounted) return;
      final current = _sectionRequests[key];
      if (current == null ||
          current.token != request.token ||
          current.epoch != _sectionEpoch) {
        return;
      }
      if (seq != null && seq != _offersSeq) return;
      setState(() => _sectionErrors[key] = _errorText(e));
    } finally {
      if (_sectionRequests[key]?.token == request.token) {
        _sectionRequests.remove(key);
        if (mounted) setState(() => _loadingSections.remove(key));
      }
    }
  }

  /// 清空冲突批量扫描进度；在途读取通过序号失效，结果不能再影响界面。
  void _resetConflictScanState() {
    _conflictScanSeq++;
    _conflictScanActive = false;
    _conflictScanTotal = 0;
    _conflictScanDone = 0;
    _conflictScanFailed = 0;
  }

  /// 开启「屏蔽冲突」后读取当前结果各课程组缺少的教学班，用于判断整门课是否全冲突。
  Future<void> _ensureConflictScan({bool force = false}) async {
    if (!_hideConflicting) return;
    if (_conflictScanActive && !force) return;
    final unique = <String, CourseOffer>{};
    for (final offer in _rawOffers) {
      unique.putIfAbsent(_keyOf(offer), () => offer);
    }
    final offers = unique.values.toList(growable: false);
    final pending = [
      for (final offer in offers)
        if (force || !_sections.containsKey(_keyOf(offer))) offer,
    ];
    final token = ++_conflictScanSeq;
    if (pending.isEmpty) {
      if (mounted) {
        setState(() {
          _conflictScanActive = false;
          _conflictScanTotal = offers.length;
          _conflictScanDone = offers.length;
          _conflictScanFailed = 0;
        });
      }
      return;
    }
    final epoch = _sectionEpoch;
    final seq = _offersSeq;
    var done = offers.length - pending.length;
    var failed = 0;
    bool current() =>
        mounted &&
        token == _conflictScanSeq &&
        epoch == _sectionEpoch &&
        seq == _offersSeq;

    setState(() {
      _conflictScanActive = true;
      _conflictScanTotal = offers.length;
      _conflictScanDone = done;
      _conflictScanFailed = 0;
    });
    var index = 0;
    Future<void> worker() async {
      while (true) {
        if (!current()) return;
        final i = index++;
        if (i >= pending.length) return;
        final offer = pending[i];
        await _loadSections(offer, force: force);
        if (!current()) return;
        if (!_sections.containsKey(_keyOf(offer))) failed++;
        done++;
        setState(() {
          _conflictScanDone = done;
          _conflictScanFailed = failed;
        });
      }
    }

    await Future.wait([for (var i = 0; i < 4; i++) worker()]);
    if (!current()) return;
    setState(() {
      _conflictScanActive = false;
      _conflictScanDone = done;
      _conflictScanFailed = failed;
    });
  }

  void _setHideConflicting(bool value) {
    if (_hideConflicting == value) return;
    setState(() => _hideConflicting = value);
    if (value) unawaited(_ensureConflictScan());
  }

  /// 课程组全部教学班是否都与已选/待抢计划冲突；未读取或空列表不能判为隐藏。
  bool _courseGroupAllConflicted(
    CourseOfferGroup group,
    List<CoursePlanEntry> planEntries,
  ) {
    final scope = _scope;
    if (scope == null) return false;
    final sections = _sections[group.key];
    if (sections == null || sections.isEmpty) return false;
    final offer = group.offers.first;
    return allSectionsConflict(scope, offer, sections, planEntries);
  }

  /// 课程在教学班缓存里的键（轮次 + 课程 id）。
  String _keyOf(CourseOffer offer) => courseGroupKey(offer);

  /// 切换选课轮次：清空列表与教学班缓存后重新拉。
  void _switchScope(int index) {
    if (index == _scopeIndex) return;
    final scope = _scopes[index];
    final seq = ++_offersSeq;
    _resetGeneralCatalogState();
    _resetClassTimetableState();
    _resetConflictScanState();
    setState(() {
      _scopeIndex = index;
      _offers = [];
      _offersErr = null;
      _sections.clear();
      _sectionErrors.clear();
      _loadingSections.clear();
      _sectionRequests.clear();
      _sectionEpoch++;
      _expanded = null;
      _selectedTeacher.clear();
      _resetTeacherSearchState();
      _loadingOffers = true;
      _fromCache = false;
    });
    unawaited(_writeScopesCache());
    _startGeneralCatalogForScope(scope);
    if (_onlyClassTimetable) unawaited(_ensureClassTimetable());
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
      _resetConflictScanState();
      setState(() {
        _offers = cached.offers;
        _rawOffers = cached.offers;
        _sections.clear();
        _sectionErrors.clear();
        _loadingSections.clear();
        _sectionRequests.clear();
        _sectionEpoch++;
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
      if (_hideConflicting) unawaited(_ensureConflictScan());
    }
    if (hasView && !AppState.I.autoRefreshTools) {
      return;
    }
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
    _resetConflictScanState();
    setState(() {
      _loadingOffers = true;
      _offersErr = null;
      _offers = [];
      _sections.clear();
      _sectionErrors.clear();
      _loadingSections.clear();
      _sectionRequests.clear();
      _sectionEpoch++;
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
        _teacherLocksByGroup = filtered.locks;
        _teacherScanActive = false;
        _teacherScanFailed = failed;
        _teacherScanLimited = limited;
        _teacherFallbackAvailable = false;
        _offers = filtered.offers;
        if (matches.isNotEmpty) {
          _selectedTeacher.addAll(filtered.locks);
        }
        _offersErr = matches.isEmpty && failed > 0
            ? crs('search.teacherScanFailed', [failed])
            : null;
      });
      if (_hideConflicting) unawaited(_ensureConflictScan());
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
    return conflictsForCourseEntry(entry, _planEntries);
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

  /// 从计划打开只读课表预览（已选 + 待抢）。
  /// 非选课时没有轮次与计划可预览，改为尝试读取推算下学期已发布的教务课表。
  Future<void> _openPreview() async {
    final cap = PluginRegistry.I.capability<TimetableCapability>(
      PluginIds.timetable,
    );
    if (cap == null) {
      _toast(crs('preview.unavailable'));
      return;
    }
    if (!_loadingScopes && _scopes.isEmpty && _planEntries.isEmpty) {
      try {
        final next = await loadNextSemesterPreview();
        if (!mounted) return;
        if (next != null) {
          await cap.openPreview(
            context,
            next,
            refresh: _refreshNextSemesterPreview,
          );
          return;
        }
        _toast(crs('preview.nextSemesterUnavailable'));
        return;
      } catch (e) {
        if (!mounted) return;
        _toast(crs('preview.nextSemesterFailed', [_errorText(e)]));
        return;
      }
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

  /// 下学期已发布课表的预览刷新：重新查询，不再一次发布后才失败成旧数据。
  Future<TimetablePreviewData> _refreshNextSemesterPreview() async {
    final data = await loadNextSemesterPreview();
    if (data == null) {
      throw ApiError(crs('preview.nextSemesterUnavailable'));
    }
    return data;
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

  /// 一键批准计划：用页面当前已选/计划做一次快速校验后入队，不在点击线程里
  /// 先等一轮网络。加入后台后管理器会在真正提交前再向教务核对一次最新已选。
  Future<void> _approvePlan() async {
    if (_selectedLoading) return;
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
    final latest = _planValidation;
    if (!latest.ok) {
      _toast(latest.errors.join('\n'));
      return;
    }
    final pending = List<CourseGrabTarget>.from(_targets);
    final accepted = <CourseGrabTarget>[];
    for (final target in pending) {
      if (_grab.enqueue(target, _scopes) != null) accepted.add(target);
    }
    if (accepted.isEmpty) {
      _toast(crs('plan.running'));
      return;
    }
    setState(() {
      _targets.removeWhere(
        (t) => accepted.any((a) => a.entry.key == t.entry.key),
      );
    });
    _toast(crs('grab.enqueuedMany', [accepted.length]));
  }

  /// 抢课前确认：仍保留一次写操作确认与子教学班选择，但确认后直接交给后台，
  /// 不在这里等已选刷新、不占页面全局锁，也不插入任何列表项。
  Future<void> _confirmGrab(CourseOffer offer, CourseSection section) async {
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
    if (_grab.hasActiveCourse(target.entry)) {
      _toast(
        _grab.hasActiveSection(target.entry)
            ? crs('plan.duplicate', [offer.name])
            : crs('plan.oneSectionOnly', [offer.name]),
      );
      return;
    }
    if (_grab.conflictsWithActive(target.entry)) {
      _toast(crs('grab.backgroundConflictBlocked', [offer.name]));
      return;
    }
    if (section.hasSubClasses) {
      final picked = await _chooseSubClasses(offer, section);
      if (picked == null || !mounted) return;
      target = target.withSubClasses(picked);
    }
    if (!mounted) return;
    final conflicts = _conflictsOf(target.entry);
    final warning = conflicts.isEmpty
        ? ''
        : '\n\n${crs('plan.conflictWarning', [_conflictSummary(conflicts, target.entry)])}';
    final subLine = target.subClasses.isEmpty
        ? ''
        : '\n${crs('subclass.summary', [target.subClasses.map((c) => c.label).join('、')])}';
    final ok = await showCourseConfirmDialog(
      context,
      title: crs('grab.confirmTitle'),
      content: Text(
        crs('grab.confirmBody', [
              offer.name,
              courseSectionLabel(section, offer: offer),
            ]) +
            subLine +
            warning,
        style: const TextStyle(fontSize: 13.5, height: 1.6),
      ),
      confirmLabel: crs('grab.start'),
    );
    if (!ok || !mounted) return;
    final job = _grab.enqueue(target, _scopes);
    _toast(
      job == null
          ? crs('plan.duplicate', [offer.name])
          : crs('grab.enqueued', [offer.name]),
    );
  }

  /// 加入待抢计划：挡掉已选、重复、同课多班、冲突和已在后台或已选的目标。
  Future<void> _addTarget(CourseGrabTarget target) async {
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
    if (_grab.hasActiveCourse(e)) {
      _toast(
        _grab.hasActiveSection(e)
            ? crs('plan.duplicate', [e.name])
            : crs('plan.oneSectionOnly', [e.name]),
      );
      return;
    }
    if (_grab.conflictsWithActive(e)) {
      _toast(crs('grab.backgroundConflictBlocked', [e.name]));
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
    setState(() => _targets.removeWhere((t) => t.entry.key == key));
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
