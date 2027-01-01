import 'dart:async';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';

import '../api_error.dart';
import '../app_state.dart';
import '../core_text.dart';
import 'activities_util.dart';
import 'course_select.dart';
import 'direct_history.dart';
import 'direct_probe.dart';
import 'epay.dart';
import 'jwxt.dart';
import 'school.dart';
import 'xg.dart';

export 'direct_probe.dart';

/// 验证码输入回调：UI 层注入（返回 null = 用户取消；refresh 用于「换一张」）。
typedef CaptchaPrompt =
    Future<String?> Function(
      Uint8List image,
      String hint,
      Future<Uint8List> Function() refresh, {
      String? error,
    });

/// 直连模式总控：App 用校园凭据直接访问学校系统（教务 / 学工），需设备在校园网或校内 VPN。
///
/// 校付宝（[EpayClient]）那半套是**公网接口**，两种模式共用：服务器模式下校园码 /
/// 电费查询与充值 / 校园卡充值也在这里发起，不经过服务器（只有电费历史还取服务器）。
class CampusDirect {
  static final CampusDirect I = CampusDirect._();
  CampusDirect._();

  /// 验证码输入回调：由 UI 层注入（返回 null = 用户取消）。
  Future<String?> Function(
    Uint8List image,
    String hint,
    Future<Uint8List> Function() refresh, {
    String? error,
  })?
  captchaPrompt;

  JwxtClient? _jwxt;
  XgClient? _xg;
  EpayClient? _epay;
  String _schoolKey = '';
  String _realNameCache = '';

  /// 登录单飞：同一系统的并发调用共享同一个 Future，避免验证码弹窗叠着弹。
  Future<void>? _xgLogin;
  Future<void>? _jwxtLogin;

  /// 学校档案变化时重建三个客户端并清掉缓存。
  void _syncClients() {
    final s = AppState.I.school;
    final key = [
      s.name,
      s.authBase,
      s.jwxtBase,
      s.xgBase,
      s.ecardBase,
      s.dektAesKey,
      s.allowSelfSigned,
    ].join('|');
    if (key == _schoolKey) return;
    _jwxt?.dispose();
    _xg?.dispose();
    _epay?.dispose();
    _jwxt = null;
    _xg = null;
    _epay = null;
    _schoolKey = key;
    _realNameCache = '';
    _xgLogin = null; // 换学校后旧客户端的登录流程作废
    _jwxtLogin = null;
  }

  JwxtClient get _jwxtClient {
    _syncClients();
    return _jwxt ??= JwxtClient(
      AppState.I.school.jwxtBase,
      aesKey: AppState.I.school.dektAesKey,
      authBase: AppState.I.school.authBase,
      allowSelfSigned: AppState.I.school.allowSelfSigned,
    );
  }

  XgClient get _xgClient {
    _syncClients();
    return _xg ??= XgClient(
      authBase: AppState.I.school.authBase,
      xgBase: AppState.I.school.xgBase,
      allowSelfSigned: AppState.I.school.allowSelfSigned,
    );
  }

  EpayClient get _epayClient {
    _syncClients();
    final base = AppState.I.school.ecardBase.trim();
    // 服务器模式也用本机学校档案里的校付宝地址：空地址时别建一个 host 为空的客户端。
    if (base.isEmpty) throw ApiError(coreT('campus.ecard.noBase'));
    return _epay ??= EpayClient(
      base,
      allowSelfSigned: AppState.I.school.allowSelfSigned,
    );
  }

  /// 断开直连会话：登录态与 Cookie 一并清掉，下次查询必须重新登录。
  Future<void> disconnect() async {
    _jwxt?.clearSession();
    _xg?.clearSession();
    _epay?.clearSession();
    _jwxt?.dispose();
    _xg?.dispose();
    _epay?.dispose();
    _jwxt = null;
    _xg = null;
    _epay = null;
    _realNameCache = '';
    _schoolKey = '';
    _xgLogin = null;
    _jwxtLogin = null;
  }

  /// 凭据/学校改动后调用：保留 Cookie，仅要求重新走登录流程。
  void forgetLoginState() {
    _jwxt?.loggedIn = false;
    _xg?.loggedIn = false;
    _epay = null;
    _realNameCache = '';
    _xgLogin = null;
    _jwxtLogin = null;
  }

  CampusCreds get _cred => AppState.I.creds;

  void _requireCreds() {
    if (!_cred.hasLogin) {
      throw ApiError(coreT('campus.direct.noCreds'));
    }
  }

  /// 校付宝凭据（校园码 / 电费 / 校园卡充值）：只要学号 + 支付密码，两种模式同一套。
  /// 服务器模式没有统一身份认证密码，所以不能按 [_requireCreds] 的口径卡。
  void _requireEcardCreds() {
    if (_cred.studentId.trim().isEmpty) {
      throw ApiError(coreT('campus.ecard.noStudentId'));
    }
    if (_cred.payPassword.isEmpty) {
      throw ApiError(coreT('campus.ecard.noPayPassword'));
    }
  }

  Future<String?> _askCaptcha(
    Uint8List image,
    String hint,
    Future<Uint8List> Function() refresh, {
    String? error,
  }) async {
    final prompt = captchaPrompt;
    if (prompt == null) {
      throw ApiError(coreT('campus.direct.captchaNoPrompt', [hint]));
    }
    return prompt(image, hint, refresh, error: error);
  }

  /// 学校文案含「验证码」→ 只是码输错了，换一张重输；否则（密码/账号错）直接抛出。
  static bool _isCaptchaError(String msg) => msg.contains('验证码');

  /// 学工 CAS 登录（持久化 Cookie 仍有效时免验证码）。
  Future<void> _ensureXg() {
    final inflight = _xgLogin;
    if (inflight != null) return inflight; // 并发查询复用同一次登录（只弹一次验证码）
    if (_xg != null && _xg!.loggedIn) return Future.value();
    final f = _loginXg();
    _xgLogin = f;
    return f.whenComplete(() {
      if (identical(_xgLogin, f)) _xgLogin = null;
    });
  }

  Future<void> _loginXg() async {
    _requireCreds();
    if (_xg != null && _xg!.loggedIn) return;
    final client = _xgClient;
    String? lastError;
    for (var attempt = 0; attempt < 3; attempt++) {
      final image = await client.prepareLogin(_cred.studentId, _cred.password);
      if (image == null) return; // 已有会话
      if (image.isEmpty) {
        throw ApiError(coreT('campus.direct.authCaptchaFailed'));
      }
      final text = await _askCaptcha(
        image,
        coreT('api.captchaHintAuth'),
        () async {
          final img = await client.prepareLogin(
            _cred.studentId,
            _cred.password,
          );
          if (img == null || img.isEmpty) {
            throw ApiError(coreT('campus.direct.captchaFailed'));
          }
          return img;
        },
        error: lastError,
      );
      if (text == null || text.trim().isEmpty) {
        throw ApiError(coreT('api.captchaCanceled'));
      }
      try {
        await client.completeLogin(text.trim());
        return;
      } on ApiError catch (e) {
        lastError = e.message;
        if (!_isCaptchaError(lastError)) rethrow;
      }
    }
    throw ApiError(
      coreT('campus.direct.authLoginFailed', [
        lastError ?? coreT('campus.direct.tryLater'),
      ]),
    );
  }

  /// 教务登录（持久化 Cookie 仍有效时免验证码；否则配置了统一认证就经 CAS 换票）。
  Future<void> _ensureJwxt() {
    final inflight = _jwxtLogin;
    if (inflight != null) return inflight;
    if (_jwxt != null && _jwxt!.loggedIn) return Future.value();
    final f = _loginJwxt();
    _jwxtLogin = f;
    return f.whenComplete(() {
      if (identical(_jwxtLogin, f)) _jwxtLogin = null;
    });
  }

  /// 教务会话 Cookie（name → value）：评教助手把这份登录态带进内嵌评教页。
  Future<Map<String, String>> jwxtCookies() async {
    await _ensureJwxt();
    return _jwxtClient.cookies();
  }

  Future<void> _loginJwxt() async {
    _requireCreds();
    if (_jwxt != null && _jwxt!.loggedIn) return;
    final client = _jwxtClient;
    if (await client.checkSession()) return;
    String? lastError;
    for (var attempt = 0; attempt < 3; attempt++) {
      final image = await client.prepareLogin(_cred.studentId, _cred.password);
      if (image.isEmpty) {
        if (client.loggedIn) return; // CAS 自动放行，业务会话已建立
        throw ApiError(coreT('campus.direct.jwxtCaptchaFailed'));
      }
      final hint = client.usingCasLogin
          ? coreT('api.captchaHintAuth')
          : coreT('api.captchaHintJwxt');
      final text = await _askCaptcha(image, hint, () async {
        final img = await client.prepareLogin(_cred.studentId, _cred.password);
        if (img.isEmpty) throw ApiError(coreT('campus.direct.captchaFailed'));
        return img;
      }, error: lastError);
      if (text == null || text.trim().isEmpty) {
        throw ApiError(coreT('api.captchaCanceled'));
      }
      try {
        await client.completeLogin(text.trim());
        return;
      } on ApiError catch (e) {
        lastError = e.message;
        if (_isCaptchaError(lastError)) continue; // 换一张重输
        if (client.usingCasLogin) {
          throw ApiError(coreT('campus.direct.authLoginFailed', [lastError]));
        }
        rethrow;
      }
    }
    throw ApiError(
      coreT(
        client.usingCasLogin
            ? 'campus.direct.authLoginFailed'
            : 'campus.direct.jwxtLoginFailed',
        [lastError ?? coreT('campus.direct.tryLater')],
      ),
    );
  }

  /// 会话可能在两次查询之间失效：一旦认出失效就自动重登一次再试。
  ///
  /// 只认 [ApiError.sessionLost] 标记，**不再按文案匹配「失效」**：学校业务错误里
  /// 也有「二维码已失效」「签到时间已失效」，靠关键词会让写操作（报名 / 签到）
  /// 在业务失败后重登重发一次，凭空多出一条申请记录。
  Future<T> _withReloginT<T>(
    Future<T> Function() run,
    Future<void> Function() login,
  ) async {
    try {
      return await run();
    } on ApiError catch (e) {
      if (!e.sessionLost) rethrow;
      await login();
      return run();
    }
  }

  Future<Map<String, dynamic>> _withRelogin(
    Future<Map<String, dynamic>> Function() run,
    Future<void> Function() login,
  ) => _withReloginT(run, login);

  /// 校付宝登录用的真实姓名：填写值 → 进程内缓存 → 学工快照（服务器模式的分数接口
  /// 带回来的学籍节点）→ 直连模式查学工补全。
  ///
  /// 服务器模式**不查学工**：没有统一身份认证密码，也未必在校园网里，那一步只会
  /// 变成一次注定失败的登录。
  Future<String> _realName() async {
    final filled = _cred.realName.trim();
    if (filled.isNotEmpty) return filled;
    if (_realNameCache.isNotEmpty) return _realNameCache;
    final snapshot = (AppState.I.studentInfo?['xm'] ?? '').toString().trim();
    if (snapshot.isNotEmpty) {
      await _rememberRealName(snapshot);
      return snapshot;
    }
    if (AppState.I.direct && _cred.hasLogin) {
      try {
        final s = await _withRelogin(() async {
          await _ensureXg();
          return _xg!.score(_cred.studentId);
        }, _ensureXg);
        final xm = ((s['student'] as Map?)?['xm'] ?? '').toString().trim();
        if (xm.isNotEmpty) {
          await _rememberRealName(xm);
          return xm;
        }
      } catch (_) {}
    }
    throw ApiError(coreT('campus.direct.needRealName'));
  }

  /// 把查到的姓名写回凭据（校付宝登录用，下次不必再查）。
  Future<void> _rememberRealName(String name) async {
    _realNameCache = name;
    _cred.realName = name;
    await AppState.I.persistDirect();
  }

  Future<Map<String, dynamic>> status() async {
    final cred = _cred;
    return {
      'ok': true,
      'direct': true,
      'school': AppState.I.school.name,
      'configured': cred.hasLogin,
      'student_id_masked': cred.studentId.isEmpty
          ? null
          : maskStudentId(cred.studentId),
      'has_pay_password': cred.hasPay,
      'has_dorm': cred.hasDorm,
      'auto_captcha': false, // 直连模式为手动输入验证码
      'session': {'connected': true, 'status': 'direct', 'error': null},
      'cas_ready': _xg?.loggedIn ?? false,
      'jwxt_ready': _jwxt?.loggedIn ?? false,
    };
  }

  Future<Map<String, dynamic>> score() => _withRelogin(() async {
    await _ensureXg();
    final data = await _xg!.score(_cred.studentId);
    final xm = ((data['student'] as Map?)?['xm'] ?? '').toString().trim();
    if (xm.isNotEmpty && _cred.realName.trim().isEmpty) {
      _cred.realName = xm;
      await AppState.I.persistDirect();
    }
    return {'ok': true, 'data': data};
  }, _ensureXg);

  Future<Map<String, dynamic>> activities() => _withRelogin(() async {
    await _ensureXg();
    return {'ok': true, 'data': await _xg!.activitiesPayload()};
  }, _ensureXg);

  /// 已报名的第二课堂活动（我的报名）。
  Future<Map<String, dynamic>> signedActivities() => _withRelogin(() async {
    await _ensureXg();
    return {'ok': true, 'activities': await _xg!.signedActivities()};
  }, _ensureXg);

  /// 第二课堂加分明细（每次活动参与记录 + 学分）。
  Future<Map<String, dynamic>> creditRecords() => _withRelogin(() async {
    await _ensureXg();
    return {'ok': true, 'records': await _xg!.creditRecords()};
  }, _ensureXg);

  Future<Map<String, dynamic>> activityDetail(String aid) =>
      _withRelogin(() async {
        await _ensureXg();
        final data = await _xg!.fetchActivityDetail(aid);
        final hdms = (data['hdms'] ?? '').toString();
        String s(String k) => (data[k] ?? '').toString().trim();
        // 元信息空值不带，免得把列表项里的值盖掉（与后端同一条纪律）。
        return {
          'ok': true,
          'data': {
            'id': aid,
            if (s('hdmc').isNotEmpty) 'name': s('hdmc'),
            if (s('hdkssj').isNotEmpty) 'start': s('hdkssj'),
            if (s('hdjssj').isNotEmpty) 'end': s('hdjssj'),
            if (s('hdbmkssj').isNotEmpty) 'bm_start': s('hdbmkssj'),
            if (s('hdbmjssj').isNotEmpty) 'bm_end': s('hdbmjssj'),
            if (s('hddd').isNotEmpty) 'place': s('hddd'),
            if (s('zbfmc').isNotEmpty) 'host': s('zbfmc'),
            if (s('xqmc').isNotEmpty) 'campus': s('xqmc'),
            'hdms': hdms,
            // 学校详情接口的 bm = 本人是否已报名（实测 int 1 / str '1' 两态），归一成字符串比较
            'signed': '${data['bm']}' == '1',
            'quota': extractQuota(hdms),
            'signup': extractSignup(hdms),
          },
        };
      }, _ensureXg);

  /// 活动报名（写操作：只提交一次，报名内容由学校表单预填）。
  ///
  /// 只有提交前的「取表单」是只读的，可在会话失效时重登一次；真正 POST 后不重试。
  Future<Map<String, dynamic>> activitySignup(
    String aid, {
    void Function()? beforeSubmit,
  }) async {
    final prepared = await _withReloginT(() async {
      await _ensureXg();
      return _xg!.prepareSignup(aid);
    }, _ensureXg);
    beforeSubmit?.call();
    return {'ok': true, 'data': await _xg!.submitSignup(prepared)};
  }

  /// 扫码签到 / 签退（写操作：只提交一次）；hdId / hdActId 来自签到二维码的路径段。
  ///
  /// 不套 [_withReloginT]：POST 之后即使学校回登录页，也不能重登重发；
  /// 结果按「未确认」交给用户先核实。
  Future<Map<String, dynamic>> activitySignInOrSignOut(
    Object hdId,
    Object hdActId,
  ) async {
    await _ensureXg();
    return {'ok': true, 'data': await _xg!.signInOrSignOut(hdId, hdActId)};
  }

  /// 报名（培训）二维码的扫码签到（写操作：只提交一次）；hdId / pxId 来自二维码的路径段。
  Future<Map<String, dynamic>> activityTrainingSignIn(
    Object hdId,
    Object pxId,
  ) async {
    await _ensureXg();
    return {'ok': true, 'data': await _xg!.trainingSignIn(hdId, pxId)};
  }

  Future<Map<String, dynamic>> grades({String? xnm, String? xqm}) =>
      _withRelogin(() async {
        await _ensureJwxt();
        final data = await _jwxt!.grades(
          _cred.studentId,
          xnm: xnm ?? '',
          xqm: xqm ?? '',
        );
        return {'ok': true, 'data': data};
      }, _ensureJwxt);

  /// 一门课的成绩分项（平时 / 期中 / 期末的比例与得分）。参数取自成绩行。
  Future<Map<String, dynamic>> gradeDetail(Map<String, dynamic> grade) =>
      _withRelogin(() async {
        await _ensureJwxt();
        return {'ok': true, 'data': await _jwxt!.gradeDetail(grade)};
      }, _ensureJwxt);

  Future<Map<String, dynamic>> timetableWeek(String xnm, String xqm, int zs) =>
      _withRelogin(() async {
        await _ensureJwxt();
        final data = await _jwxt!.kbcx(_cred.studentId, xnm, xqm, zs);
        return {'ok': true, 'zs': zs, ...data};
      }, _ensureJwxt);

  Future<Map<String, dynamic>> exams(String xnm, String xqm) =>
      _withRelogin(() async {
        await _ensureJwxt();
        return {'ok': true, 'exams': await _jwxt!.exams(xnm, xqm)};
      }, _ensureJwxt);

  /// 学业情况（学生学业情况查询）：整体统计 + 各类别学分要求 + 类别课程明细。
  Future<Map<String, dynamic>> academicStatus() => _withRelogin(() async {
    await _ensureJwxt();
    return {'ok': true, 'data': await _jwxt!.academicStatus()};
  }, _ensureJwxt);

  Future<List<CourseScope>> courseScopes() => _withReloginT(() async {
    await _ensureJwxt();
    return _jwxt!.courseScopes();
  }, _ensureJwxt);

  Future<List<CourseOffer>> courseOffers(
    CourseScope scope, {
    String keyword = '',
    int start = 0,
    int pageSize = 50,
  }) => _withReloginT(() async {
    await _ensureJwxt();
    return _jwxt!.courseOffers(
      scope,
      keyword: keyword,
      start: start,
      pageSize: pageSize,
    );
  }, _ensureJwxt);

  Future<List<CourseSection>> courseSections(CourseOffer offer) =>
      _withReloginT(() async {
        await _ensureJwxt();
        return _jwxt!.courseSections(offer);
      }, _ensureJwxt);

  /// 班级推荐课表（按行政班，只读）。
  Future<List<ClassRecommendedCourse>> classRecommendedTimetable(
    Map<String, String> params,
  ) => _withReloginT(() async {
    await _ensureJwxt();
    return _jwxt!.classRecommendedTimetable(params);
  }, _ensureJwxt);

  Future<List<CourseSubClassGroup>> subClassGroups(
    CourseOffer offer,
    CourseSection section,
  ) => _withReloginT(() async {
    await _ensureJwxt();
    return _jwxt!.subClassGroups(offer, section);
  }, _ensureJwxt);

  Future<List<SelectedSubClass>> selectedSubClasses(
    CourseScope scope,
    List<SelectedCourse> selected,
  ) => _withReloginT(() async {
    await _ensureJwxt();
    return _jwxt!.selectedSubClasses(scope, selected);
  }, _ensureJwxt);

  /// 提交一次选课；名额满等业务结果用返回值表达，登录失效也只用返回值表达。
  ///
  /// 登录失效不能走 [_withReloginT]：写操作提交一次后绝不自动重登重发。
  Future<CourseSelectResult> selectCourse(
    CourseOffer offer,
    CourseSection section, {
    List<String> subClassTokens = const [],
  }) async {
    await _ensureJwxt();
    return _jwxt!.selectCourse(offer, section, subClassTokens: subClassTokens);
  }

  /// 退课（写操作）：只提交一次，不套登录重试。
  Future<CourseSelectResult> dropCourse(
    CourseScope scope,
    SelectedCourse course, {
    List<String> childTokens = const [],
  }) async {
    await _ensureJwxt();
    return _jwxt!.dropCourse(scope, course, childTokens: childTokens);
  }

  Future<List<SelectedCourse>> selectedCourses(CourseScope scope) =>
      _withReloginT(() async {
        await _ensureJwxt();
        return _jwxt!.selectedCourses(scope);
      }, _ensureJwxt);

  /// 被筛课程（教务专门筛除结果查询，只读）。
  Future<List<SelectedCourse>> screenedOutCourses() => _withReloginT(() async {
    await _ensureJwxt();
    return _jwxt!.screenedOutCourses();
  }, _ensureJwxt);

  /// 校园码（校付宝公网直连，两种模式共用）：码值 + 校园卡余额。
  Future<Map<String, dynamic>> ecard() async {
    _requireEcardCreds();
    final name = await _realName();
    final code = (await _epayClient.qrcode(
      _cred.studentId,
      name,
      _cred.payPassword,
    ))['code'];
    final balance = await _epayClient.cardBalance(
      _cred.studentId,
      name,
      _cred.payPassword,
    );
    return {
      'ok': true,
      'data': {'code': code, 'card_balance': balance, 'refresh': 55},
    };
  }

  /// 校园卡消费／充值流水（只读，校付宝公网直连，两种模式共用）。
  Future<Map<String, dynamic>> ecardBills({
    required int page,
    required int pageSize,
    required String startDate,
    required String endDate,
  }) async {
    _requireEcardCreds();
    final name = await _realName();
    return _epayClient.cardBills(
      _cred.studentId,
      name,
      _cred.payPassword,
      page: page,
      pageSize: pageSize,
      startDate: startDate,
      endDate: endDate,
    );
  }

  /// 校园卡充值下单：拿回自动提交的支付宝 H5 表单，交给 WebView 打开。
  /// 校付宝公网直连，两种模式共用。
  /// ⚠️ 每次调用都会新建一张未付款订单，调用方只提交一次、不自动重试。
  Future<Map<String, dynamic>> ecardRecharge(num amount) async {
    _requireEcardCreds();
    final name = await _realName();
    final order = await _epayClient.alipayCharge(
      _cred.studentId,
      name,
      _cred.payPassword,
      amount.toDouble(),
    );
    return {'ok': true, 'data': order};
  }

  void _requireDorm() {
    if (!_cred.hasDorm) throw ApiError(coreT('campus.direct.noDorm'));
  }

  /// 宿舍电费余额（校付宝公网直连，两种模式共用）。
  ///
  /// [recordHistory] 为 false 时只查不写本机历史：后台每小时巡检不能把历史刷成
  /// 一堆同日记录；前台查询仍按原行为追加。
  Future<Map<String, dynamic>> electricityQuery({
    bool recordHistory = true,
  }) async {
    _requireEcardCreds();
    _requireDorm();
    final name = await _realName();
    final data = await _epayClient.queryElectricity(
      _cred.studentId,
      name,
      _cred.payPassword,
      _cred.dorm,
    );
    if (recordHistory) {
      await appendElectricityHistory(
        balance: (data['balance'] as num?)?.toDouble(),
        remain: (data['remain'] as num?)?.toDouble(),
        dorm: (data['dorm'] ?? _cred.dorm).toString(),
      );
    }
    return {'ok': true, 'data': data};
  }

  /// ⚠️ 扣款：只调用一次，绝不自动重试（校付宝公网直连，两种模式共用）。
  Future<Map<String, dynamic>> electricityRecharge(
    num amount, {
    void Function()? beforeSubmit,
  }) async {
    _requireEcardCreds();
    _requireDorm();
    final name = await _realName();
    beforeSubmit?.call();
    final dorm = _cred.dorm;
    final r = await _epayClient.rechargeElectricity(
      _cred.studentId,
      name,
      _cred.payPassword,
      dorm,
      amount.toDouble(),
      beforeSubmit: beforeSubmit,
    );
    await appendElectricityHistory(
      balance: (r['balance'] as num?)?.toDouble(),
      remain: null,
      dorm: dorm,
      recharge: (r['amount'] as num?)?.toDouble() ?? amount.toDouble(),
    );
    return {
      'ok': true,
      'message': r['message'],
      'data': {
        'balance': r['balance'],
        'card_balance': r['balance'],
        'amount': r['amount'],
      },
    };
  }

  Future<Map<String, dynamic>> electricityHistory({int days = 90}) async {
    final sp = await SharedPreferences.getInstance();
    final records = readElectricityHistory(sp);
    final since = DateTime.now().subtract(Duration(days: days.clamp(1, 365)));
    final out =
        records
            .where((r) => parseHistoryTime(r['time'])?.isAfter(since) ?? false)
            .toList()
          ..sort(
            (a, b) => (parseHistoryTime(a['time']) ?? DateTime(0)).compareTo(
              parseHistoryTime(b['time']) ?? DateTime(0),
            ),
          );
    return {'ok': true, 'records': out};
  }

  /// 逐项探测学校系统可达性（教务 / 学工 / 校付宝），供连接设置页展示。
  Future<List<ProbeResult>> testConnection() => testDirectConnection();
}
