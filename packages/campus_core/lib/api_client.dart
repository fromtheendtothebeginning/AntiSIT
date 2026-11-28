import 'package:flutter/foundation.dart';

import 'api_error.dart';
import 'app_state.dart';
import 'demo_data.dart';
import 'direct/campus_direct.dart';
import 'direct/course_select.dart';

export 'api_error.dart';

/// 校园数据门面：所有数据都由本机用校园凭据直连学校系统（[CampusDirect]）。
///
/// 「连接设置」里的代理服务器只是「怎么连到校园内网」的出口选择，不改变数据流向：
/// App 取到数据后不再经任何服务器中转。
class ApiClient {
  static final ApiClient I = ApiClient._();
  ApiClient._();

  /// 首次查询正卡在「登录学校系统」里的请求数（>0 = 界面显示在等什么）。
  static final ValueNotifier<int> campusWarmup = ValueNotifier<int>(0);

  static void warmupStart() => campusWarmup.value = campusWarmup.value + 1;

  static void warmupEnd() {
    if (campusWarmup.value > 0) campusWarmup.value = campusWarmup.value - 1;
  }

  bool get _demo => AppState.I.demo;

  /// 状态：已配置的凭据、支付密码 / 寝室是否齐全、出口代理类型等。
  Future<Map<String, dynamic>> status() => _demo
      ? DemoData.handle('GET', '/api/campus-open/status')
      : CampusDirect.I.status();

  /// 断开校园会话：释放学校系统登录态与 Cookie，下次查询重新登录。
  Future<void> disconnect() async {
    if (_demo) return;
    await CampusDirect.I.disconnect();
  }

  Future<Map<String, dynamic>> score() => _demo
      ? DemoData.handle('GET', '/api/campus-open/score')
      : CampusDirect.I.score();

  /// 内嵌教务网页（评教助手）需要的会话材料：本机已登录的教务 Cookie。
  Future<JwxtWebSession> jwxtWebSession() async {
    if (_demo) return const JwxtWebSession();
    return JwxtWebSession(cookies: await CampusDirect.I.jwxtCookies());
  }

  /// 内嵌网页能用的校园网代理（`http://host:port`）；没配代理 / SOCKS5 / 演示时为空串。
  /// WebView 只认 HTTP(S) 代理，SOCKS5 只能给本机请求用。
  String webProxy() {
    if (_demo) return '';
    final p = AppState.I.proxy;
    if (p == null || p.isSocks) return '';
    return p.webViewProxy;
  }

  /// xnm/xqm 均不传时返回全部学期成绩 + terms 列表。
  Future<Map<String, dynamic>> grades({String? xnm, String? xqm}) => _demo
      ? DemoData.handle(
          'GET',
          '/api/campus-open/grades',
          query: {
            if (xnm != null && xnm.isNotEmpty) 'xnm': xnm,
            if (xqm != null && xqm.isNotEmpty) 'xqm': xqm,
          },
        )
      : CampusDirect.I.grades(xnm: xnm, xqm: xqm);

  Future<Map<String, dynamic>> activities() => _demo
      ? DemoData.handle('GET', '/api/campus-open/activities')
      : CampusDirect.I.activities();

  /// 已报名的第二课堂活动（我的报名）。
  Future<Map<String, dynamic>> signedActivities() => _demo
      ? DemoData.handle('GET', '/api/campus-open/activities/signed')
      : CampusDirect.I.signedActivities();

  /// 第二课堂加分明细（每次活动参与记录 + 学分）。
  Future<Map<String, dynamic>> creditRecords() => _demo
      ? DemoData.handle('GET', '/api/campus-open/score/credits')
      : CampusDirect.I.creditRecords();

  Future<Map<String, dynamic>> activityDetail(String aid) => _demo
      ? DemoData.handle('GET', '/api/campus-open/activities/$aid')
      : CampusDirect.I.activityDetail(aid);

  /// 活动报名：写操作，只提交一次、绝不自动重发。
  Future<Map<String, dynamic>> activitySignup(String aid) => _demo
      ? DemoData.handle('POST', '/api/campus-open/activities/$aid/signup')
      : CampusDirect.I.activitySignup(aid);

  /// 扫码签到 / 签退（学校按场次判定方向，返回判定原文）。写操作：只提交一次。
  Future<Map<String, dynamic>> activitySignInOrSignOut(
    String hdId,
    String hdActId,
  ) => _demo
      ? DemoData.handle('POST', '/api/campus-open/activities/sign')
      : CampusDirect.I.activitySignInOrSignOut(hdId, hdActId);

  /// 报名（培训）二维码的扫码签到。写操作：只提交一次。
  Future<Map<String, dynamic>> activityTrainingSignIn(
    String hdId,
    String pxId,
  ) => _demo
      ? DemoData.handle('POST', '/api/campus-open/activities/train-sign')
      : CampusDirect.I.activityTrainingSignIn(hdId, pxId);

  Future<Map<String, dynamic>> timetableWeek(String xnm, String xqm, int zs) =>
      _demo
      ? DemoData.handle('POST', '/api/campus-open/timetable/week')
      : CampusDirect.I.timetableWeek(xnm, xqm, zs);

  Future<Map<String, dynamic>> exams(String xnm, String xqm) => _demo
      ? DemoData.handle('POST', '/api/campus-open/timetable/exams')
      : CampusDirect.I.exams(xnm, xqm);

  /// 学业情况（N105515）：整体统计 + 培养方案类别学分要求与类别课程明细。
  Future<Map<String, dynamic>> academicStatus() => _demo
      ? DemoData.handle('GET', '/api/campus-open/academic')
      : CampusDirect.I.academicStatus();

  // ── 抢课（正方 9.0 选课）──

  Future<List<CourseScope>> courseScopes() async {
    _requireCreds();
    return _demo ? DemoData.courseScopes() : CampusDirect.I.courseScopes();
  }

  Future<List<CourseOffer>> courseOffers(
    CourseScope scope, {
    String keyword = '',
    int start = 0,
    int pageSize = 50,
  }) async {
    _requireCreds();
    if (_demo) {
      return DemoData.courseOffers(
        scope,
        keyword: keyword,
        start: start,
        pageSize: pageSize,
      );
    }
    return CampusDirect.I.courseOffers(
      scope,
      keyword: keyword,
      start: start,
      pageSize: pageSize,
    );
  }

  Future<List<CourseSection>> courseSections(CourseOffer offer) async {
    _requireCreds();
    return _demo
        ? DemoData.courseSections(offer)
        : CampusDirect.I.courseSections(offer);
  }

  Future<CourseSelectResult> selectCourse(
    CourseOffer offer,
    CourseSection section,
  ) async {
    _requireCreds();
    return _demo
        ? DemoData.selectCourse(offer, section)
        : CampusDirect.I.selectCourse(offer, section);
  }

  Future<List<SelectedCourse>> selectedCourses(CourseScope scope) async {
    _requireCreds();
    return _demo
        ? DemoData.selectedCourses(scope)
        : CampusDirect.I.selectedCourses(scope);
  }

  Future<Map<String, dynamic>> ecard() => _demo
      ? DemoData.handle('GET', '/api/campus-open/ecard')
      : CampusDirect.I.ecard();

  Future<Map<String, dynamic>> electricityQuery() => _demo
      ? DemoData.handle('POST', '/api/campus-open/electricity/query')
      : CampusDirect.I.electricityQuery();

  /// 电费历史取本机记录（升序，recharge>0 = 当天有充值）。
  Future<Map<String, dynamic>> electricityHistory({int days = 90}) => _demo
      ? DemoData.handle('GET', '/api/campus-open/electricity/history')
      : CampusDirect.I.electricityHistory(days: days);

  /// ⚠️ 扣款接口：单次调用绝不重试；超时后请先查余额确认。
  Future<Map<String, dynamic>> electricityRecharge(num amount) => _demo
      ? DemoData.handle(
          'POST',
          '/api/campus-open/electricity/recharge',
          body: {'amount': amount},
        )
      : CampusDirect.I.electricityRecharge(amount);

  /// 抢课要先有自己的学号密码（没有就无法登录教务）。
  void _requireCreds() {
    if (!AppState.I.creds.hasLogin) {
      throw ApiError('抢课需要先在「连接设置」填写学号与统一身份认证密码');
    }
  }
}

/// 内嵌教务网页的会话材料（见 [ApiClient.jwxtWebSession]）。
class JwxtWebSession {
  const JwxtWebSession({this.cookies = const {}, this.base = ''});

  /// 教务系统 Cookie（name → value）。
  final Map<String, String> cookies;

  /// 教务域名；空 = 用 App 学校档案里的地址。
  final String base;
}
