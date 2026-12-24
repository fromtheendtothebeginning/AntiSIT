part of 'jwxt.dart';

/// 正方 9.0 选课（zzxk）接口：轮次、课程、教学班、提交与已选课程。
extension JwxtCourseApi on JwxtClient {
  String get _courseReferer =>
      '$_jwglxt$zfCourseIndexPath?doType=details&gnmkdm=$zfCourseGnmkdm&layout=default';

  Map<String, String> get _courseHeaders => {
    'Referer': _courseReferer,
    'X-Requested-With': 'XMLHttpRequest',
    'Origin': base,
  };

  String get _courseIndexUrl =>
      '$_jwglxt$zfCourseIndexPath?doType=details&gnmkdm=$zfCourseGnmkdm&layout=default';

  String get _courseDetailsUrl =>
      '$_jwglxt$zfCourseIndexPath?doType=details'
      '&_t=${DateTime.now().millisecondsSinceEpoch}&gnmkdm=$zfCourseGnmkdm';

  bool _courseAuthExpired(HttpResult r) => r.status == 401 || r.status == 403;

  Never _courseReadFailed(int status) {
    throw ApiError(coreT('campus.jwxt.courseHttpFailed', [status]), status);
  }

  /// 选课轮次：先 GET 页面壳，再 POST 详情取 queryCourse 类别与选课隐藏域；
  /// 随后逐类别请求展示页补齐字段。返回空表示当前没有开放选课。
  Future<List<CourseScope>> courseScopes() async {
    if (!loggedIn) throw ApiError(coreT('campus.jwxt.notLoggedIn'));
    final page = await _http.get(
      _courseIndexUrl,
      headers: {'Referer': '$_jwglxt/xtgl/index_initMenu.html'},
      redirect: false,
    );
    if (_deadSession(page) || _courseAuthExpired(page)) _sessionLost();
    if (isZfLoginPage(page.text)) _sessionLost();
    if (page.status < 200 || page.status >= 300) {
      throw ApiError(coreT('campus.jwxt.courseIndexFailed', [page.status]));
    }
    final details = await _http.postForm(
      _courseDetailsUrl,
      {'offDetails': '1', 'gnmkdm': zfCourseGnmkdm, 'czdmKey': '00'},
      headers: _courseHeaders,
      redirect: false,
    );
    if (_deadSession(details) || _courseAuthExpired(details)) _sessionLost();
    if (isZfLoginPage(details.text)) _sessionLost();
    if (details.status < 200 || details.status >= 300) {
      throw ApiError(coreT('campus.jwxt.courseIndexFailed', [details.status]));
    }

    return loadZfCourseScopes(
      indexHtml: details.text,
      loadDisplay: (cat, params) async {
        final display = await _http.postForm(
          '$_jwglxt$zfCourseDisplayPath?gnmkdm=$zfCourseGnmkdm',
          params,
          headers: _courseHeaders,
          redirect: false,
        );
        if (_deadSession(display) || _courseAuthExpired(display)) {
          _sessionLost();
        }
        if (isZfLoginPage(display.text)) _sessionLost();
        if (display.status < 200 || display.status >= 300) {
          throw ApiError(
            coreT('campus.jwxt.scopeLoadFailed', [
              cat.name.isEmpty ? cat.category : cat.name,
              display.status,
            ]),
          );
        }
        return parseZfHiddenFields(display.text);
      },
    );
  }

  /// 某轮次下的可选课程。[start]/[pageSize] 是客户端逻辑分页的偏移与条数。
  ///
  /// 正方列表接口按页码区间返回且每页条数不固定，这里一次取全后再切片；
  /// 不能把 [start] 当作上游 kspage，否则中途短页会让调用方永久漏掉后续课程。
  Future<List<CourseOffer>> courseOffers(
    CourseScope scope, {
    String keyword = '',
    int start = 0,
    int pageSize = 50,
  }) async {
    if (!loggedIn) throw ApiError(coreT('campus.jwxt.notLoggedIn'));
    final body = buildZfCourseListParams(
      scope.params,
      keyword: keyword,
      start: start,
      pageSize: pageSize,
    );
    final resp = await _http.postForm(
      '$_jwglxt$zfCourseListPath?gnmkdm=$zfCourseGnmkdm',
      body,
      headers: _courseHeaders,
      redirect: false,
    );
    if (_deadSession(resp) || _courseAuthExpired(resp)) _sessionLost();
    if (isZfLoginPage(resp.text)) _sessionLost();
    if (resp.status < 200 || resp.status >= 300) {
      _courseReadFailed(resp.status);
    }
    final j = _parse(resp);
    if (j == null) {
      throw ApiError(
        coreT('campus.jwxt.offerParseFailed', [loginPageSnippet(resp.text)]),
      );
    }
    final all = parseZfCourseOffers(
      j,
      scopeId: scope.id,
      scopeParams: scope.params,
    );
    final from = start < 0 ? 0 : start;
    if (from >= all.length) return const [];
    if (pageSize <= 0 || from + pageSize >= all.length) {
      return all.sublist(from);
    }
    return all.sublist(from, from + pageSize);
  }

  /// 某门课的教学班。
  Future<List<CourseSection>> courseSections(CourseOffer offer) async {
    if (!loggedIn) throw ApiError(coreT('campus.jwxt.notLoggedIn'));
    final body = buildZfSectionParams(offer);
    final resp = await _http.postForm(
      '$_jwglxt$zfCourseSectionsPath?gnmkdm=$zfCourseGnmkdm',
      body,
      headers: _courseHeaders,
      redirect: false,
    );
    if (_deadSession(resp) || _courseAuthExpired(resp)) _sessionLost();
    if (isZfLoginPage(resp.text)) _sessionLost();
    if (resp.status < 200 || resp.status >= 300) {
      _courseReadFailed(resp.status);
    }
    final j = _parse(resp);
    if (j == null) {
      throw ApiError(
        coreT('campus.jwxt.sectionParseFailed', [loginPageSnippet(resp.text)]),
      );
    }
    return parseZfCourseSections(j, offer);
  }

  /// 班级推荐课表（教务「推荐课表打印」，按行政班；不是个人已选课表）。
  ///
  /// 参数来自 [buildZfClassRecommendedTimetableParams]；实网返回 JSON，
  /// 其中 `kbList` 每行是一门推荐课的一个上课安排。
  Future<List<ClassRecommendedCourse>> classRecommendedTimetable(
    Map<String, String> params,
  ) async {
    if (!loggedIn) throw ApiError(coreT('campus.jwxt.notLoggedIn'));
    if ((params['bh_id'] ?? '').trim().isEmpty) {
      throw ApiError(coreT('campus.jwxt.classTimetableMissingClass'));
    }
    final path =
        '$zfClassRecommendedTimetablePath?gnmkdm=$zfClassRecommendedTimetableGnmkdm';
    final resp = await _http.postForm(
      '$_jwglxt$path',
      params,
      headers: {
        'Referer': '$base/jwglxt$path',
        'X-Requested-With': 'XMLHttpRequest',
        'Origin': base,
      },
      redirect: false,
    );
    if (_deadSession(resp) || _courseAuthExpired(resp)) _sessionLost();
    if (isZfLoginPage(resp.text)) _sessionLost();
    if (resp.status < 200 || resp.status >= 300) {
      _courseReadFailed(resp.status);
    }
    final j = _parse(resp);
    if (j == null) {
      throw ApiError(coreT('campus.jwxt.classTimetableParseFailed'));
    }
    return parseClassRecommendedTimetable(j);
  }

  /// 父子教学班的选择弹窗 + 选项列表（两次只读请求）。
  ///
  /// 弹窗 HTML 只返回隐藏域与容器，真正的可选子班来自紧随其后的
  /// `zzxkyzb_xkZyDisplayZzxkYzbZjxb.html` JSON。
  Future<List<CourseSubClassGroup>> subClassGroups(
    CourseOffer offer,
    CourseSection section,
  ) async {
    if (!loggedIn) throw ApiError(coreT('campus.jwxt.notLoggedIn'));
    final resp = await _http.postForm(
      '$_jwglxt$zfSubClassDialogPath'
      '?time=${DateTime.now().millisecondsSinceEpoch}&gnmkdm=$zfCourseGnmkdm',
      buildZfSubClassParams(offer, section),
      headers: _courseHeaders,
      redirect: false,
    );
    if (_deadSession(resp) || _courseAuthExpired(resp)) _sessionLost();
    if (isZfLoginPage(resp.text)) _sessionLost();
    if (resp.status < 200 || resp.status >= 300) {
      throw ApiError(
        coreT('campus.jwxt.subClassDialogFailed', [resp.status]),
        resp.status,
      );
    }
    final display = await _http.postForm(
      '$_jwglxt$zfSubClassDisplayPath?gnmkdm=$zfCourseGnmkdm',
      buildZfSubClassDisplayParams(offer, section),
      headers: _courseHeaders,
      redirect: false,
    );
    if (_deadSession(display) || _courseAuthExpired(display)) _sessionLost();
    if (isZfLoginPage(display.text)) _sessionLost();
    if (display.status < 200 || display.status >= 300) {
      throw ApiError(
        coreT('campus.jwxt.subClassDialogFailed', [display.status]),
        display.status,
      );
    }
    final j = _parse(display);
    if (j == null) {
      throw ApiError(coreT('campus.courseSelect.subClassPageUnreadable'));
    }
    return parseZfSubClassGroups(j);
  }

  /// 已选课程里父子教学班的子班行（读请求）。
  Future<List<SelectedSubClass>> selectedSubClasses(
    CourseScope scope,
    List<SelectedCourse> selected,
  ) async {
    final body = buildZfSelectedSubClassParams(scope, selected);
    if (body.isEmpty) return const [];
    if (!loggedIn) throw ApiError(coreT('campus.jwxt.notLoggedIn'));
    final resp = await _http.postForm(
      '$_jwglxt$zfSelectedSubClassesPath?gnmkdm=$zfCourseGnmkdm',
      body,
      headers: _courseHeaders,
      redirect: false,
    );
    if (_deadSession(resp) || _courseAuthExpired(resp)) _sessionLost();
    if (isZfLoginPage(resp.text)) _sessionLost();
    if (resp.status < 200 || resp.status >= 300) {
      _courseReadFailed(resp.status);
    }
    final j = _parse(resp);
    if (j == null) {
      throw ApiError(
        coreT('campus.jwxt.selectedSubClassesParseFailed', [
          loginPageSnippet(resp.text),
        ]),
      );
    }
    return parseZfSelectedSubClasses(j);
  }

  /// 提交一次选课（写操作）；名额满等业务结果通过 [CourseSelectResult] 返回。
  ///
  /// 只 POST 一次：登录页/会话失效只清掉本地登录态并返回 sessionExpired，不再抛
  /// sessionLost 让上层自动重登后重发。
  Future<CourseSelectResult> selectCourse(
    CourseOffer offer,
    CourseSection section, {
    List<String> subClassTokens = const [],
  }) async {
    if (!loggedIn) throw ApiError(coreT('campus.jwxt.notLoggedIn'));
    final resp = await _http.postForm(
      '$_jwglxt$zfSelectCoursePath?gnmkdm=$zfCourseGnmkdm',
      buildZfSelectParams(offer, section, subClassTokens: subClassTokens),
      headers: _courseHeaders,
      redirect: false,
    );
    if (_deadSession(resp) || isZfLoginPage(resp.text)) {
      loggedIn = false;
      _http.clearCookies();
      return const CourseSelectResult(CourseSelectStatus.sessionExpired);
    }
    final result = parseZfSelectResponse(resp.text, resp.status);
    if (result.status == CourseSelectStatus.sessionExpired) {
      loggedIn = false;
      _http.clearCookies();
    }
    return result;
  }

  /// 退课（写操作）：成功返回纯文本 `1`。
  ///
  /// 只 POST 一次；会话失效只清本地登录态并返回 sessionExpired，不自动重登重发。
  Future<CourseSelectResult> dropCourse(
    CourseScope scope,
    SelectedCourse course, {
    List<String> childTokens = const [],
  }) async {
    if (!loggedIn) throw ApiError(coreT('campus.jwxt.notLoggedIn'));
    final body = buildZfDropParams(scope, course, childTokens: childTokens);
    final resp = await _http.postForm(
      '$_jwglxt$zfDropCoursePath?gnmkdm=$zfCourseGnmkdm',
      body,
      headers: _courseHeaders,
      redirect: false,
    );
    if (_deadSession(resp) || isZfLoginPage(resp.text)) {
      loggedIn = false;
      _http.clearCookies();
      return const CourseSelectResult(CourseSelectStatus.sessionExpired);
    }
    final result = parseZfDropResponse(resp.text, resp.status);
    if (result.status == CourseSelectStatus.sessionExpired) {
      loggedIn = false;
      _http.clearCookies();
    }
    return result;
  }

  /// 已选课程（用于确认抢课结果）。
  Future<List<SelectedCourse>> selectedCourses(CourseScope scope) async {
    if (!loggedIn) throw ApiError(coreT('campus.jwxt.notLoggedIn'));
    final resp = await _http.postForm(
      '$_jwglxt$zfSelectedCoursesPath?gnmkdm=$zfCourseGnmkdm',
      buildZfSelectedParams(scope.params),
      headers: _courseHeaders,
      redirect: false,
    );
    if (_deadSession(resp) || _courseAuthExpired(resp)) _sessionLost();
    if (isZfLoginPage(resp.text)) _sessionLost();
    if (resp.status < 200 || resp.status >= 300) {
      _courseReadFailed(resp.status);
    }
    final j = _parse(resp);
    if (j == null) {
      throw ApiError(
        coreT('campus.jwxt.selectedParseFailed', [loginPageSnippet(resp.text)]),
      );
    }
    return parseZfSelectedCourses(j);
  }

  /// 被筛课程：只走教务专门「筛除结果查询」页面，不用已选列表做差集。
  Future<List<SelectedCourse>> screenedOutCourses() async {
    if (!loggedIn) throw ApiError(coreT('campus.jwxt.notLoggedIn'));
    final ms = DateTime.now().millisecondsSinceEpoch;
    final pageUrl = '$_jwglxt$zfScreenedOutPath?gnmkdm=$zfScreenedOutGnmkdm';
    final resp = await _http.postForm(
      '$_jwglxt$zfScreenedOutPath?doType=query&gnmkdm=$zfScreenedOutGnmkdm&_=$ms',
      buildZfScreenedOutParams(nowMs: ms),
      headers: {
        'Referer': pageUrl,
        'X-Requested-With': 'XMLHttpRequest',
        'Origin': base,
      },
      redirect: false,
    );
    if (_deadSession(resp) || _courseAuthExpired(resp)) _sessionLost();
    if (isZfLoginPage(resp.text)) _sessionLost();
    if (resp.status < 200 || resp.status >= 300) {
      throw ApiError(
        coreT('campus.jwxt.screenedOutHttpFailed', [resp.status]),
        resp.status,
      );
    }
    final j = _parse(resp);
    if (j == null) {
      throw ApiError(
        coreT('campus.jwxt.screenedOutParseFailed', [
          loginPageSnippet(resp.text),
        ]),
      );
    }
    return parseZfScreenedOutCourses(j);
  }
}
