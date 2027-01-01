import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'api_error.dart';
import 'app_state.dart';
import 'course_select_cache.dart';
import 'core_text.dart';
import 'plugin_config.dart';
import 'demo_data.dart';
import 'direct/campus_direct.dart';
import 'direct/course_select.dart';
import 'ecard_bill.dart';

export 'api_error.dart';

/// 统一 API 客户端，按「连接设置」的数据来源模式分流：
/// - 服务器模式：账号 JWT 鉴权；401 先 refresh 再用记住的密码重登；普通隧道接口在 App
///   内串行（学校侧单 VPN 隧道约束），选课相关请求由服务端并发门约束、不占这条队列；
///   202 = 建隧道中，等 retry_after 秒重试；once=true 绝不重试。
/// - 直连模式：App 直接用校园凭据访问学校系统（CampusDirect），不走服务器。
/// - 与模式无关：校园码 / 电费查询与充值 / 校园卡充值走校付宝公网直连（两种模式同一个
///   实现）；只有电费历史在服务器模式仍取服务器。
class ApiClient {
  static final ApiClient I = ApiClient._();
  ApiClient._();

  /// 仅测试使用：重置跨测试共享的串行队列、HTTP 客户端与快照缓存。
  @visibleForTesting
  void resetForTest() {
    _http.close();
    _http = http.Client();
    _queue = Future.value();
    _recoverInFlight = null;
    _recoverEpoch = null;
    _captchaTail = Future.value();
    _snapshotItems = null;
    _snapshotAt = null;
    _snapshotLoad = null;
    _snapshotToken = null;
    _snapshotEpoch = -1;
    _snapshotUnsupported = false;
    captchaPrompt = null;
    tunnelWarmup.value = 0;
  }

  http.Client _http = http.Client();
  Future<void> _queue = Future.value();
  Future<void> _captchaTail = Future.value();
  Future<bool>? _recoverInFlight; // 并发 401 时共享同一次 refresh/重登，防止登录请求风暴触发 429
  int? _recoverEpoch; // 该次恢复属于哪个 sessionEpoch；会话变了不能复用旧恢复结果

  // ── 服务器每小时轮询快照 ──
  // 服务端 08:00-20:00 每小时查一次，App 先读这份缓存；某类没缓存（或缓存接口 404，
  // 旧版服务器）才回退原来的实时接口。10 分钟内不重复拉快照。
  Map<String, dynamic>? _snapshotItems;
  DateTime? _snapshotAt;
  Future<void>? _snapshotLoad;
  String? _snapshotToken;
  int _snapshotEpoch = -1;
  bool _snapshotUnsupported = false;
  static const Duration _snapshotTtl = Duration(minutes: 10);

  /// 正卡在「202 = 服务器在建校园网隧道」等待里的请求数（>0 = 建隧道中）。
  /// 计数而不是布尔：并发请求可能同时在等，页面据此显示「正在建立校园网隧道…」。
  static final ValueNotifier<int> tunnelWarmup = ValueNotifier<int>(0);

  static void _warmupStart() => tunnelWarmup.value = tunnelWarmup.value + 1;

  static void _warmupEnd() {
    if (tunnelWarmup.value > 0) tunnelWarmup.value = tunnelWarmup.value - 1;
  }

  /// 服务器模式的手动验证码弹窗：开放接口无法自动识码时由 UI 层注入。
  CaptchaPrompt? captchaPrompt;

  /// 单次请求超时（`assets/config.json` 的 `api.requestTimeoutSeconds`）。
  static Duration get requestTimeout => Duration(
    seconds: PluginConfig.intOf(kCoreTextId, 'api.requestTimeoutSeconds', 60),
  );

  /// 建隧道最多等多久（秒）：超过就当失败，别让请求在 202 里无限转圈。
  static int get tunnelWaitMaxSeconds =>
      PluginConfig.intOf(kCoreTextId, 'api.tunnelWaitMaxSeconds', 120);

  /// 直连模式生效条件：演示模式优先（demo 时一切走本地假数据）。
  bool get _useDirect => !AppState.I.demo && AppState.I.direct;

  /// 服务器模式必填服务器地址；未配置直接引导，不发起无意义请求。
  void _requireServer() {
    if (AppState.I.serverUrl.isEmpty) {
      throw ApiError(coreT('api.noServerUrl'));
    }
  }

  Future<T> _serial<T>(Future<T> Function() task) {
    final r = _queue.then((_) => task());
    _queue = r.then((_) {}, onError: (_) {});
    return r;
  }

  Uri _uri(String path, Map<String, String>? query) {
    var u = Uri.parse('${AppState.I.serverUrl}$path');
    if (query != null && query.isNotEmpty) {
      u = u.replace(queryParameters: {...u.queryParameters, ...query});
    }
    return u;
  }

  Future<Map<String, dynamic>> _call(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
    bool tunnel = false,
    bool once = false,
    bool tunnelSerial = true,
    void Function()? beforeSubmit,
  }) async {
    final st = AppState.I;
    if (st.demo) return DemoData.handle(method, path, body: body, query: query);
    _requireServer();

    Future<Map<String, dynamic>> attempt(void Function() onWarm) async {
      var recovered = false; // 每个请求只做一次鉴权恢复，防止 401→refresh→401 死循环
      var waited = 0;
      var captchaRounds = 0;
      while (true) {
        http.Response resp;
        beforeSubmit?.call();
        // 请求实际带着哪个代次的凭据发出去：收到 401 时如果会话已经变了
        //（注销 / 换账号 / 换服务器），不能再拿旧请求触发新会话的恢复。
        final sendEpoch = AppState.I.sessionEpoch;
        try {
          final req = http.Request(method, _uri(path, query));
          final token = st.token;
          if (token != null) req.headers['Authorization'] = 'Bearer $token';
          if (body != null) {
            req.headers['Content-Type'] = 'application/json';
            req.body = jsonEncode(body);
          }
          final streamed = await _http.send(req).timeout(requestTimeout);
          resp = await http.Response.fromStream(
            streamed,
          ).timeout(requestTimeout);
        } on TimeoutException {
          throw ApiError(coreT('api.timeout'), null, true);
        } catch (e) {
          throw ApiError(coreT('api.network'), null, true);
        }

        if (resp.statusCode == 202 && once) {
          // once = 绝不重试的写操作（充值 / 断隧道）：202 只表示「服务器还在建隧道」，
          // 请求根本没被处理。不能落进下面的 2xx 成功分支，否则调用方会拿着
          // {"retry_after":5} 当充值成功提示用户。
          throw ApiError(coreT('api.tunnelPending'), 202, false);
        }

        if (resp.statusCode == 202 && !once) {
          if (waited > tunnelWaitMaxSeconds) {
            throw ApiError(coreT('api.tunnelTimeout'));
          }
          onWarm(); // 建隧道中：界面据此显示「正在建立校园网隧道…」
          var retryAfter = 5;
          try {
            final j = jsonDecode(utf8.decode(resp.bodyBytes));
            if (j is Map && j['retry_after'] is num) {
              retryAfter = (j['retry_after'] as num).toInt();
            }
          } catch (_) {}
          // 服务端回 0 / 负数（或巨值）时不能让循环空转：夹到 1-60 秒。
          retryAfter = retryAfter.clamp(1, 60);
          waited += retryAfter;
          await Future.delayed(Duration(seconds: retryAfter));
          continue;
        }

        if (resp.statusCode == 401 && !once) {
          // 并发 401 共享同一次恢复；恢复后仍 401 说明 token 确实不被接受，直接抛出
          if (!recovered) {
            recovered = true;
            if (st.sessionEpoch == sendEpoch && await _recoverAuth()) continue;
          }
        }

        Map<String, dynamic>? j;
        try {
          final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
          if (decoded is Map<String, dynamic>) j = decoded;
        } catch (_) {}

        if (resp.statusCode < 200 || resp.statusCode >= 300) {
          final detail = j?['detail'];
          String msg;
          if (detail is String && detail.isNotEmpty) {
            msg = detail;
          } else if (detail != null) {
            msg = coreT('api.validation', [jsonEncode(detail)]);
          } else if (resp.statusCode == 401) {
            msg = coreT('api.loginExpired');
          } else {
            msg = coreT('api.requestFailed', [resp.statusCode]);
          }
          throw ApiError(msg, resp.statusCode);
        }
        if (j?['need_captcha'] == true) {
          if (once) throw ApiError(coreT('api.captchaIncomplete'), null, false);
          // 服务器自动识码走不通：弹手动验证码，登录完成后重试原请求
          if (++captchaRounds > 3) {
            throw ApiError(coreT('api.captchaIncomplete'));
          }
          await _solveCaptcha(j!);
          continue;
        }
        return j ?? <String, dynamic>{};
      }
    }

    // 建隧道期间让界面有话可说：这轮结束后（成功 / 报错 / 超时）收掉计数
    var warming = false;
    Future<Map<String, dynamic>> run() async {
      void onWarm() {
        if (warming) return;
        warming = true;
        _warmupStart();
      }

      try {
        return await attempt(onWarm);
      } finally {
        if (warming) _warmupEnd();
      }
    }

    return tunnel && tunnelSerial ? _serial(run) : run();
  }

  /// need_captcha 手动验证码流程：弹输入框 → 提交；验证码类错误换一张再弹，其他错误直接抛。
  /// 验证码类请求本身不走 tunnel；多个并发业务请求同时遇到验证码时，手动输入流程
  /// 也必须全局串行，否则会叠出多个输入框。这里只排队验证码流程，不占隧道队列。
  Future<void> _solveCaptcha(Map<String, dynamic> j) {
    final completer = Completer<void>();
    final previous = _captchaTail;
    _captchaTail = completer.future;
    return () async {
      await previous;
      try {
        await _solveCaptchaNow(j);
      } finally {
        completer.complete();
      }
    }();
  }

  Future<void> _solveCaptchaNow(Map<String, dynamic> j) async {
    final mode = (j['mode'] ?? 'xg').toString();
    // 新服务端的 jwxt 登录实际先完成统一认证再换票；旧服务端不带 captcha_for，仍按原提示。
    final unifiedAuth =
        mode != 'jwxt' || '${j['captcha_for'] ?? ''}' == 'unified_auth';
    final hint = unifiedAuth
        ? coreT('api.captchaHintAuth')
        : coreT('api.captchaHintJwxt');
    var image = base64Decode((j['captcha_base64'] ?? '').toString());
    String? lastError;
    for (var round = 0; round < 3; round++) {
      final prompt = captchaPrompt;
      if (prompt == null) throw ApiError(coreT('api.captchaNoPrompt', [hint]));
      final text = await prompt(image, hint, () async {
        final r = await _call(
          'GET',
          '/api/campus-open/captcha',
          query: {'mode': mode},
          once: true,
        );
        final b64 = (r['captcha_base64'] ?? '').toString();
        return b64.isEmpty ? image : base64Decode(b64); // 期间已登录成功：原样返回，外层重试即可
      }, error: lastError);
      if (text == null || text.trim().isEmpty) {
        throw ApiError(coreT('api.captchaCanceled'));
      }
      try {
        await _call(
          'POST',
          '/api/campus-open/captcha',
          body: {'mode': mode, 'captcha': text.trim()},
          once: true,
        );
        return;
      } on ApiError catch (e) {
        lastError = e.message;
        if (!lastError.contains('验证码')) rethrow; // 密码/账号错直接失败，不反复弹窗
        final r = await _call(
          'GET',
          '/api/campus-open/captcha',
          query: {'mode': mode},
          once: true,
        );
        final b64 = (r['captcha_base64'] ?? '').toString();
        if (b64.isEmpty) rethrow;
        image = base64Decode(b64);
      }
    }
    throw ApiError(coreT('api.captchaFailThrice', [hint]));
  }

  /// 单飞恢复登录态：refresh 成功或用记住的密码重登成功返回 true。
  ///
  /// 并发 401 只在**同一会话代次**内共享同一次恢复；用户注销或换号后，
  /// 新会话必须走自己的恢复，不能拿到旧会话的恢复结果。
  Future<bool> _recoverAuth() {
    final epoch = AppState.I.sessionEpoch;
    if (_recoverInFlight != null && _recoverEpoch == epoch) {
      return _recoverInFlight!;
    }
    late final Future<bool> future;
    future = _recoverAuthImpl(epoch).whenComplete(() {
      if (identical(_recoverInFlight, future)) {
        _recoverInFlight = null;
        _recoverEpoch = null;
      }
    });
    _recoverInFlight = future;
    _recoverEpoch = epoch;
    return future;
  }

  Future<bool> _recoverAuthImpl(int epoch) async {
    final st = AppState.I;
    if (st.sessionEpoch != epoch) return false;
    final newToken = await refresh();
    if (newToken != null) return true;
    if (st.sessionEpoch != epoch) return false;
    // 记住的密码可能还在延后读取：自动重登真正要用时再等它，失败按无凭据处理。
    await st.ensureSavedPassword();
    if (st.sessionEpoch != epoch) return false;
    if (st.hasCreds) {
      // 捕获发起时的账号密码：异步登录期间用户换号 / 清凭据，结果作废。
      final username = st.username!;
      final password = st.password!;
      try {
        final r = await login(username, password);
        final t = r['access_token'];
        if (t is String && t.isNotEmpty) {
          return await st.saveLogin(
            token: t,
            username: username,
            password: password,
            expectedEpoch: epoch,
          );
        }
      } catch (_) {}
    }
    return false;
  }

  /// 服务器模式：服务器账号登录换 JWT。失败抛 ApiError（401 账号密码错误 / 429 限流）。
  Future<Map<String, dynamic>> login(String username, String password) async {
    final st = AppState.I;
    if (st.demo) {
      await Future.delayed(const Duration(milliseconds: 500));
      return {'ok': true, 'access_token': 'demo-token'};
    }
    if (st.direct) {
      throw ApiError(coreT('api.directModeNoLogin'));
    }
    _requireServer();
    final epoch = st.sessionEpoch;
    final server = st.serverUrl;
    http.Response resp;
    try {
      resp = await _http
          .post(
            Uri.parse('$server/api/login'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'username': username, 'password': password}),
          )
          .timeout(const Duration(seconds: 60));
    } on TimeoutException {
      throw ApiError(coreT('api.loginTimeout'));
    } catch (e) {
      throw ApiError(coreT('api.network'));
    }
    Map<String, dynamic>? j;
    try {
      final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
      if (decoded is Map<String, dynamic>) j = decoded;
    } catch (_) {}
    if (resp.statusCode != 200 || j == null) {
      final detail = j?['detail'];
      throw ApiError(
        detail is String && detail.isNotEmpty
            ? detail
            : coreT('api.loginFailed', [resp.statusCode]),
        resp.statusCode,
      );
    }
    if (st.sessionEpoch != epoch ||
        st.serverUrl != server ||
        st.direct ||
        st.demo) {
      // 登录请求在途时用户注销 / 换了服务器或账号：这个 token 已经不属于当前会话。
      throw ApiError(coreT('api.loginExpired'));
    }
    return j;
  }

  /// 滑动续期：用当前 token 换新 token；失败返回 null（不影响调用方）。
  Future<String?> refresh() async {
    final st = AppState.I;
    if (st.demo || st.direct) return null;
    final epoch = st.sessionEpoch;
    final server = st.serverUrl;
    final token = st.token;
    if (token == null) return null;
    try {
      final resp = await _http
          .post(
            Uri.parse('$server/api/refresh'),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 30));
      if (resp.statusCode != 200) return null;
      final j = jsonDecode(utf8.decode(resp.bodyBytes));
      final t = j is Map ? j['access_token'] : null;
      if (t is String && t.isNotEmpty) {
        if (st.sessionEpoch != epoch ||
            st.serverUrl != server ||
            st.token != token) {
          return null; // 期间已注销 / 换账号 / 换服务器：续期结果作废
        }
        final saved = await st.saveLogin(
          token: t,
          username: st.username ?? '',
          password: st.password,
          expectedEpoch: epoch,
        );
        return saved ? t : null;
      }
    } catch (_) {}
    return null;
  }

  Future<Map<String, dynamic>> status() => _useDirect
      ? CampusDirect.I.status()
      : _call('GET', '/api/campus-open/status');

  /// 断开 VPN 会话（释放隧道，下次数据调用自动重连）；直连模式则清学校系统会话。
  Future<void> disconnect() async {
    if (_useDirect) {
      await CampusDirect.I.disconnect();
      return;
    }
    try {
      await _call('POST', '/api/campus-open/disconnect', once: true);
    } catch (_) {}
  }

  /// 服务端轮询快照里取一类数据；没有缓存 / 旧服务器 / 已过期返回 null。
  Future<Map<String, dynamic>?> _cached(String kind) async {
    if (_useDirect || AppState.I.demo || _snapshotUnsupported) return null;
    if (_snapshotEpoch != AppState.I.sessionEpoch) {
      invalidateSnapshot();
      _snapshotEpoch = AppState.I.sessionEpoch;
    }
    final token = AppState.I.token;
    if (token == null || token.isEmpty) return null;
    if (_snapshotToken != token) {
      _snapshotItems = null;
      _snapshotAt = null;
      _snapshotToken = token;
    }
    final fresh =
        _snapshotAt != null &&
        DateTime.now().difference(_snapshotAt!) < _snapshotTtl;
    if (!fresh) {
      _snapshotLoad ??= _loadSnapshot();
      try {
        await _snapshotLoad;
      } catch (_) {
        // 快照拿不到就回退实时接口；不要因为缓存失败挡住数据页
      }
      _snapshotLoad = null;
    }
    final item = _snapshotItems?[kind];
    if (item is Map) {
      // 快照太旧（服务端轮询停了）就别再拿它当“最新数据”，回退实时接口
      final stamp = item['fetched_at'];
      if (stamp is String) {
        final at = DateTime.tryParse(stamp);
        if (at != null &&
            DateTime.now().difference(at) > const Duration(hours: 24)) {
          return null;
        }
      }
      final payload = item['payload'];
      if (payload is Map<String, dynamic>) return payload;
      if (payload is Map) return Map<String, dynamic>.from(payload);
    }
    return null;
  }

  Future<void> _loadSnapshot() async {
    try {
      final r = await _call('GET', '/api/campus-open/snapshot');
      final items = r['items'];
      _snapshotItems = items is Map
          ? Map<String, dynamic>.from(items)
          : <String, dynamic>{};
      _snapshotAt = DateTime.now();
    } on ApiError catch (e) {
      // 失败也记个时间：10 分钟内别再每个页面都打一次快照接口
      _snapshotAt = DateTime.now();
      // 老服务器没有这条接口：本进程内不再尝试
      if (e.code == 404) _snapshotUnsupported = true;
      rethrow;
    }
  }

  /// 写操作（报名 / 签到 / 充值）或切换账号后清掉内存快照。
  void invalidateSnapshot() {
    _snapshotItems = null;
    _snapshotAt = null;
    _snapshotToken = null;
  }

  Future<Map<String, dynamic>> score() async {
    if (_useDirect) return CampusDirect.I.score();
    final cached = await _cached('score');
    if (cached != null) return cached;
    return _call('GET', '/api/campus-open/score', tunnel: true);
  }

  /// 内嵌教务网页（评教助手）需要的会话材料。
  ///
  /// 直连模式用 App 本地已登录的教务 Cookie；服务器模式用服务器代连时的教务 Cookie，
  /// 且 WebView 必须经 [serverWebProxy] 的代理出去，否则外网打不开教务页。
  Future<JwxtWebSession> jwxtWebSession() async {
    if (_useDirect) {
      return JwxtWebSession(cookies: await CampusDirect.I.jwxtCookies());
    }
    if (AppState.I.demo) return const JwxtWebSession();
    final r = await _call('GET', '/api/campus-open/jwxt/web', tunnel: true);
    return JwxtWebSession.fromServer(r['data']);
  }

  /// 服务器模式的校园隧道网页代理（`http://host:port`）；直连 / 演示 / 隧道没连上返回空串。
  Future<String> serverWebProxy() async {
    if (_useDirect || AppState.I.demo) return '';
    return campusProxyFromStatus(await status());
  }

  /// xnm/xqm 均不传时返回全部学期成绩 + terms 列表。
  ///
  /// [force] = 用户主动刷新：跳过服务端快照直接查实时接口。旧版快照里的
  /// 成绩行没有课程展示字段时也回退实时，避免升级后一直显示旧缓存。
  Future<Map<String, dynamic>> grades({
    String? xnm,
    String? xqm,
    bool force = false,
  }) async {
    if (_useDirect) return CampusDirect.I.grades(xnm: xnm, xqm: xqm);
    final allTerms =
        (xnm == null || xnm.isEmpty) && (xqm == null || xqm.isEmpty);
    if (allTerms && !force) {
      final cached = await _cached('grades');
      if (cached != null && _gradesHaveDisplayFields(cached)) return cached;
    }
    return _call(
      'GET',
      '/api/campus-open/grades',
      query: {
        if (xnm != null && xnm.isNotEmpty) 'xnm': xnm,
        if (xqm != null && xqm.isNotEmpty) 'xqm': xqm,
      },
      tunnel: true,
    );
  }

  /// 成绩行是否已带课程详情展示字段：旧快照 / 旧缓存没有这些键。
  static bool _gradesHaveDisplayFields(Map<String, dynamic> payload) {
    final data = payload['data'];
    final rows = data is Map ? data['grades'] : null;
    if (rows is! List) return false;
    if (rows.isEmpty) return true;
    return rows.every(
      (row) =>
          row is Map &&
          (row.containsKey('jsxm') ||
              row.containsKey('kch') ||
              row.containsKey('jxbmc') ||
              row.containsKey('kkbmmc')),
    );
  }

  /// 一门课的成绩分项（平时 / 期中 / 期末各自的权重与得分）。
  ///
  /// 直连模式走正方成绩详情页（列表页只有总评）；服务器模式走同名开放接口。
  /// 分项属于「锦上添花」：拿不到不该挡住看总评，所以失败交给页面降级显示。
  ///
  /// **服务器 404 单独标出来**：那是「后端版本还没跟上这条接口」，
  /// 与「学校没公开分项」「网络坏了」是三种不同的空状态，页面要分别说清楚。
  Future<Map<String, dynamic>> gradeDetail(Map<String, dynamic> grade) =>
      _useDirect
      ? CampusDirect.I.gradeDetail(grade)
      : _call(
          'GET',
          '/api/campus-open/grades/detail',
          query: {
            'jxb_id': '${grade['jxb_id'] ?? ''}',
            'xh_id': '${grade['xh_id'] ?? ''}',
            'xnm': '${grade['xnm'] ?? ''}',
            'xqm': '${grade['xqm'] ?? ''}',
            'kcmc': '${grade['kcmc'] ?? ''}',
          },
          tunnel: true,
        );

  Future<Map<String, dynamic>> activities() async {
    if (_useDirect) return CampusDirect.I.activities();
    final cached = await _cached('activities');
    if (cached != null) return cached;
    return _call('GET', '/api/campus-open/activities', tunnel: true);
  }

  /// 已报名的第二课堂活动（我的报名）。
  Future<Map<String, dynamic>> signedActivities() async {
    if (_useDirect) return CampusDirect.I.signedActivities();
    final cached = await _cached('signed');
    if (cached != null) return cached;
    return _call('GET', '/api/campus-open/activities/signed', tunnel: true);
  }

  /// 第二课堂加分明细（每次活动参与记录 + 学分）。
  Future<Map<String, dynamic>> creditRecords() async {
    if (_useDirect) return CampusDirect.I.creditRecords();
    final cached = await _cached('credits');
    if (cached != null) return cached;
    return _call('GET', '/api/campus-open/score/credits', tunnel: true);
  }

  Future<Map<String, dynamic>> activityDetail(String aid) => _useDirect
      ? CampusDirect.I.activityDetail(aid)
      : _call('GET', '/api/campus-open/activities/$aid', tunnel: true);

  /// 活动报名（写操作）：超时 / 网络错误后**绝不自动重发**，先引导用户到学工系统确认。
  /// 隧道排队后再检查确认是否仍有效。登录或验证码未就绪时不自动重发。
  Future<Map<String, dynamic>> activitySignup(
    String aid, {
    void Function()? beforeSubmit,
  }) async {
    if (_useDirect) {
      return CampusDirect.I.activitySignup(aid, beforeSubmit: beforeSubmit);
    }
    final r = await _call(
      'POST',
      '/api/campus-open/activities/$aid/signup',
      beforeSubmit: beforeSubmit,
      once: true,
      body: const {},
      tunnel: true,
    );
    invalidateSnapshot();
    return r;
  }

  /// 扫码签到 / 签退（学校按场次判定方向，返回判定原文）。写操作：只提交一次、绝不重试。
  Future<Map<String, dynamic>> activitySignInOrSignOut(
    String hdId,
    String hdActId,
  ) async {
    if (_useDirect) {
      return CampusDirect.I.activitySignInOrSignOut(hdId, hdActId);
    }
    final r = await _call(
      'POST',
      '/api/campus-open/activities/sign',
      body: {'hdId': hdId, 'hdActId': hdActId},
      tunnel: true,
    );
    invalidateSnapshot();
    return r;
  }

  /// 报名（培训）二维码的扫码签到。写操作：只提交一次、绝不重试。
  Future<Map<String, dynamic>> activityTrainingSignIn(
    String hdId,
    String pxId,
  ) async {
    if (_useDirect) return CampusDirect.I.activityTrainingSignIn(hdId, pxId);
    final r = await _call(
      'POST',
      '/api/campus-open/activities/train-sign',
      body: {'hdId': hdId, 'pxId': pxId},
      tunnel: true,
    );
    invalidateSnapshot();
    return r;
  }

  Future<Map<String, dynamic>> timetableWeek(
    String xnm,
    String xqm,
    int zs,
  ) async {
    if (_useDirect) return CampusDirect.I.timetableWeek(xnm, xqm, zs);
    final cached = await _cached('timetable');
    if (cached != null &&
        '${cached['xnm']}' == xnm &&
        '${cached['xqm']}' == xqm) {
      final weeks = cached['weeks'];
      if (weeks is Map) {
        final week = weeks['$zs'];
        if (week is Map<String, dynamic>) return week;
        if (week is Map) return Map<String, dynamic>.from(week);
      }
    }
    return _call(
      'POST',
      '/api/campus-open/timetable/week',
      body: {'xnm': xnm, 'xqm': xqm, 'zs': zs},
      tunnel: true,
    );
  }

  Future<Map<String, dynamic>> exams(String xnm, String xqm) async {
    if (_useDirect) return CampusDirect.I.exams(xnm, xqm);
    final cached = await _cached('exams');
    if (cached != null &&
        '${cached['xnm']}' == xnm &&
        '${cached['xqm']}' == xqm) {
      return cached;
    }
    return _call(
      'POST',
      '/api/campus-open/timetable/exams',
      body: {'xnm': xnm, 'xqm': xqm},
      tunnel: true,
    );
  }

  /// 学业情况（N105515）：整体统计 + 培养方案类别学分要求与类别课程明细。
  Future<Map<String, dynamic>> academicStatus() async {
    if (_useDirect) return CampusDirect.I.academicStatus();
    final cached = await _cached('academic');
    if (cached != null) return cached;
    return _call('GET', '/api/campus-open/academic', tunnel: true);
  }

  // ── 抢课（正方 9.0 选课）：直连本机访问教务，服务器模式走校园开放接口 ──
  // 服务器模式使用「连接设置」里填写的学号和统一身份认证密码登录教务；
  // 凭据随请求发到服务器，只用于本次会话，不落库。

  Map<String, dynamic> _courseCredsBody() {
    final c = AppState.I.creds;
    final sid = c.studentId.trim();
    if (sid.isEmpty || c.password.isEmpty) {
      throw ApiError(coreT('api.courseSelectNoCreds'));
    }
    return {'student_id': sid, 'password': c.password};
  }

  Future<Map<String, dynamic>> _serverCourseCall(
    String path, {
    Map<String, String>? params,
    bool once = false,
  }) {
    return _call(
      'POST',
      path,
      body: {..._courseCredsBody(), if (params != null) 'params': params},
      tunnel: true,
      tunnelSerial: false,
      once: once,
    );
  }

  Future<List<CourseScope>> _serverCourseScopes() async {
    final r = await _serverCourseCall(
      '/api/campus-open/course-select/scopes/index',
    );
    final indexStatus = r['status'] is num ? (r['status'] as num).toInt() : 200;
    if (indexStatus < 200 || indexStatus >= 300) {
      throw ApiError(
        coreT('campus.jwxt.courseIndexFailed', [indexStatus]),
        indexStatus,
      );
    }
    return loadZfCourseScopes(
      indexHtml: (r['html'] ?? '').toString(),
      loadDisplay: (cat, params) async {
        final dr = await _serverCourseCall(
          '/api/campus-open/course-select/scopes/display',
          params: params,
        );
        final status = dr['status'] is num
            ? (dr['status'] as num).toInt()
            : 200;
        if (status < 200 || status >= 300) {
          throw ApiError(
            coreT('campus.jwxt.scopeLoadFailed', [
              cat.name.isEmpty ? cat.category : cat.name,
              status,
            ]),
          );
        }
        return parseZfHiddenFields((dr['html'] ?? '').toString());
      },
    );
  }

  /// 服务器模式的抢课凭据校验必须在查缓存之前，缺密码不能命中旧缓存。
  void _validateServerCourseCreds() {
    if (!_useDirect) _courseCredsBody();
  }

  String _courseCacheNamespace() {
    final st = AppState.I;
    final cred = courseSelectFingerprint(
      '${st.creds.studentId}\u0000${st.creds.password}',
    );
    if (_useDirect) {
      return 'direct|${st.school.name}|${st.school.jwxtBase}|$cred';
    }
    return 'server|${st.serverUrl}|${st.username ?? ''}|$cred';
  }

  /// 抢课页面与预览课表持久缓存复用的账号命名空间摘要来源。
  String get courseSelectCacheNamespace => _courseCacheNamespace();

  Future<T> _courseRead<T>({
    required bool force,
    required T? Function(CourseSelectCache cache, String namespace) read,
    required void Function(CourseSelectCache cache, String namespace, T value)
    write,
    required Future<T> Function() fetch,
  }) async {
    final cache = CourseSelectCache.I;
    final ns = _courseCacheNamespace();
    if (!force) {
      final hit = read(cache, ns);
      if (hit != null) return hit;
    }
    try {
      final value = await fetch();
      write(cache, ns, value);
      return value;
    } on ApiError catch (e) {
      if (e.sessionLost) cache.clear();
      rethrow;
    }
  }

  /// 清空抢课读缓存（写操作 / 会话失效 / 退出登录 / 测试隔离）。
  void invalidateCourseCache() => CourseSelectCache.I.clear();

  Future<List<CourseScope>> courseScopes({bool force = false}) async {
    if (AppState.I.demo) return DemoData.courseScopes();
    _validateServerCourseCreds();
    return _courseRead<List<CourseScope>>(
      force: force,
      read: (cache, ns) => cache.readScopes(ns),
      write: (cache, ns, value) => cache.writeScopes(ns, value),
      fetch: () async {
        if (_useDirect) return CampusDirect.I.courseScopes();
        return _serverCourseScopes();
      },
    );
  }

  Future<List<CourseOffer>> courseOffers(
    CourseScope scope, {
    String keyword = '',
    int start = 0,
    int pageSize = 50,
    bool force = false,
  }) async {
    if (AppState.I.demo) {
      return DemoData.courseOffers(
        scope,
        keyword: keyword,
        start: start,
        pageSize: pageSize,
      );
    }
    _validateServerCourseCreds();
    final key =
        '${scope.id}|${courseSelectParamsFingerprint(scope.params)}|'
        '${jsonEncode([keyword, start, pageSize])}';
    return _courseRead<List<CourseOffer>>(
      force: force,
      read: (cache, ns) => cache.readOffers(ns, key),
      write: (cache, ns, value) => cache.writeOffers(ns, key, value),
      fetch: () async {
        if (_useDirect) {
          return CampusDirect.I.courseOffers(
            scope,
            keyword: keyword,
            start: start,
            pageSize: pageSize,
          );
        }
        final r = await _serverCourseCall(
          '/api/campus-open/course-select/offers',
          params: buildZfCourseListParams(scope.params, keyword: keyword),
        );
        final all = parseZfCourseOffers(
          r['data'],
          scopeId: scope.id,
          scopeParams: scope.params,
        );
        final from = start < 0 ? 0 : start;
        if (from >= all.length) return const <CourseOffer>[];
        if (pageSize <= 0 || from + pageSize >= all.length) {
          return all.sublist(from);
        }
        return all.sublist(from, from + pageSize);
      },
    );
  }

  Future<List<CourseSection>> courseSections(
    CourseOffer offer, {
    bool force = false,
  }) async {
    if (AppState.I.demo) return DemoData.courseSections(offer);
    _validateServerCourseCreds();
    final params = buildZfSectionParams(offer);
    final key =
        '${offer.scopeId}|${offer.id}|${courseSelectParamsFingerprint(params)}';
    return _courseRead<List<CourseSection>>(
      force: force,
      read: (cache, ns) => cache.readSections(ns, key),
      write: (cache, ns, value) => cache.writeSections(ns, key, value),
      fetch: () async {
        if (_useDirect) return CampusDirect.I.courseSections(offer);
        final r = await _serverCourseCall(
          '/api/campus-open/course-select/sections',
          params: params,
        );
        return parseZfCourseSections(r['data'], offer);
      },
    );
  }

  /// 班级推荐课表（教务「推荐课表打印」，不是已选个人课表；只读、不进缓存）。
  ///
  /// 班级/年级/专业标识来自选课轮次携带的学生控制参数；直连与服务器模式
  /// 共用同一份请求参数。
  Future<List<ClassRecommendedCourse>> classRecommendedTimetable(
    CourseScope scope, {
    String xnm = '',
    String xqm = '',
  }) async {
    if (AppState.I.demo) return DemoData.classRecommendedTimetable(scope);
    _validateServerCourseCreds();
    final params = buildZfClassRecommendedTimetableParams(
      scope,
      xnm: xnm,
      xqm: xqm,
    );
    if (params.isEmpty) {
      throw ApiError(coreT('campus.jwxt.classTimetableMissingClass'));
    }
    if (_useDirect) {
      return CampusDirect.I.classRecommendedTimetable(params);
    }
    final r = await _serverCourseCall(
      '/api/campus-open/course-select/class-timetable',
      params: params,
    );
    return parseClassRecommendedTimetable(r['data']);
  }

  /// 父子教学班的选择弹窗 + 选项列表（只读，不进缓存）。
  Future<List<CourseSubClassGroup>> subClassGroups(
    CourseOffer offer,
    CourseSection section,
  ) async {
    if (AppState.I.demo) return DemoData.subClassGroups(offer, section);
    _validateServerCourseCreds();
    final dialogParams = buildZfSubClassParams(offer, section);
    if (_useDirect) return CampusDirect.I.subClassGroups(offer, section);
    final dialog = await _serverCourseCall(
      '/api/campus-open/course-select/sub-classes',
      params: dialogParams,
    );
    final body = '${dialog['body'] ?? ''}';
    if (isZfLoginPage(body)) {
      throw ApiError(coreT('campus.jwxt.notLoggedIn'), 401, false, true);
    }
    final display = await _serverCourseCall(
      '/api/campus-open/course-select/sub-class-display',
      params: buildZfSubClassDisplayParams(offer, section),
    );
    return parseZfSubClassGroups(display['data']);
  }

  /// 已选课程里的子教学班（只读，不进缓存；退课前必须现取）。
  Future<List<SelectedSubClass>> selectedSubClasses(
    CourseScope scope,
    List<SelectedCourse> selected,
  ) async {
    if (AppState.I.demo) {
      return DemoData.selectedSubClasses(scope, selected);
    }
    _validateServerCourseCreds();
    final params = buildZfSelectedSubClassParams(scope, selected);
    if (params.isEmpty) return const [];
    if (_useDirect) {
      return CampusDirect.I.selectedSubClasses(scope, selected);
    }
    final r = await _serverCourseCall(
      '/api/campus-open/course-select/selected-sub-classes',
      params: params,
    );
    return parseZfSelectedSubClasses(r['data']);
  }

  Future<CourseSelectResult> selectCourse(
    CourseOffer offer,
    CourseSection section, {
    List<String> subClassTokens = const [],
  }) async {
    if (AppState.I.demo) return DemoData.selectCourse(offer, section);
    try {
      if (_useDirect) {
        return await CampusDirect.I.selectCourse(
          offer,
          section,
          subClassTokens: subClassTokens,
        );
      }
      final r = await _serverCourseCall(
        '/api/campus-open/course-select/select',
        params: buildZfSelectParams(
          offer,
          section,
          subClassTokens: subClassTokens,
        ),
        once: true,
      );
      final body = '${r['body'] ?? ''}';
      final status = r['status'] is num ? (r['status'] as num).toInt() : 200;
      return parseZfSelectResponse(body, status);
    } finally {
      invalidateCourseCache();
    }
  }

  /// 退课（写操作）：只提交一次，绝不自动重试；提交后清掉抢课读缓存。
  Future<CourseSelectResult> dropCourse(
    CourseScope scope,
    SelectedCourse course,
  ) async {
    if (AppState.I.demo) return DemoData.dropCourse(scope, course);
    var childTokens = const <String>[];
    if (course.hasSubClasses) {
      final List<SelectedSubClass> rows;
      try {
        rows = await selectedSubClasses(scope, [course]);
      } catch (e) {
        // 这是退课前的读请求，失败说明写请求尚未发出；标记确定未提交，
        // 避免上层按「结果不确定」提示用户去核对退课。
        if (e is ApiError) {
          throw ApiError(e.message, e.code, false, e.sessionLost);
        }
        throw ApiError('$e', null, false);
      }
      childTokens = [
        for (final row in rows)
          if (row.parentJxbId == course.sectionJxbId &&
              row.doJxbId.trim().isNotEmpty)
            row.doJxbId.trim(),
      ];
      if (childTokens.isEmpty) {
        throw ApiError(coreT('campus.courseSelect.subClassDropRequired'));
      }
    }
    try {
      if (_useDirect) {
        return await CampusDirect.I.dropCourse(
          scope,
          course,
          childTokens: childTokens,
        );
      }
      final r = await _serverCourseCall(
        '/api/campus-open/course-select/drop',
        params: buildZfDropParams(scope, course, childTokens: childTokens),
        once: true,
      );
      final body = '${r['body'] ?? ''}';
      final status = r['status'] is num ? (r['status'] as num).toInt() : 200;
      return parseZfDropResponse(body, status);
    } finally {
      invalidateCourseCache();
    }
  }

  Future<List<SelectedCourse>> selectedCourses(
    CourseScope scope, {
    bool force = false,
  }) async {
    if (AppState.I.demo) return DemoData.selectedCourses(scope);
    _validateServerCourseCreds();
    final key = '${scope.id}|${courseSelectParamsFingerprint(scope.params)}';
    return _courseRead<List<SelectedCourse>>(
      force: force,
      read: (cache, ns) => cache.readSelected(ns, key),
      write: (cache, ns, value) => cache.writeSelected(ns, key, value),
      fetch: () async {
        if (_useDirect) return CampusDirect.I.selectedCourses(scope);
        final r = await _serverCourseCall(
          '/api/campus-open/course-select/selected',
          params: buildZfSelectedParams(scope.params),
        );
        return parseZfSelectedCourses(r['data']);
      },
    );
  }

  /// 被筛课程（只读，专用筛除结果查询；每次现取，不进 15 秒已选缓存）。
  Future<List<SelectedCourse>> screenedOutCourses() async {
    if (AppState.I.demo) return DemoData.screenedOutCourses();
    _validateServerCourseCreds();
    if (_useDirect) return CampusDirect.I.screenedOutCourses();
    final r = await _serverCourseCall(
      '/api/campus-open/course-select/screened-out',
      params: buildZfScreenedOutParams(),
    );
    return parseZfScreenedOutCourses(r['data']);
  }

  // ── 校付宝（校园码 / 电费 / 校园卡充值）──
  // 校付宝是**公网接口**，两种模式都本机直连（[CampusDirect]，不需要校园网，不经过服务器）：
  // 服务器模式只保留「电费历史」这条真正需要长年记录的数据走服务器。
  // 演示模式仍走假数据，别让它去打真实校付宝。

  Future<Map<String, dynamic>> ecard() {
    if (AppState.I.demo) return _call('GET', '/api/campus-open/ecard');
    return CampusDirect.I.ecard();
  }

  /// 校园卡账单（只读）：查询指定自然月的消费／充值流水，默认每页 20 条。
  /// 两种模式都走校付宝公网直连，不经过服务器；演示模式使用随包合成数据。
  Future<EcardBillPage> ecardBills({
    required DateTime month,
    int page = 1,
    int pageSize = 20,
  }) async {
    if (page < 1) throw ArgumentError.value(page, 'page', 'must be at least 1');
    if (pageSize < 1) {
      throw ArgumentError.value(pageSize, 'pageSize', 'must be at least 1');
    }
    final y = month.year;
    final m = month.month;
    final mm = m.toString().padLeft(2, '0');
    final startDate = '$y${mm}01';
    final lastDay = DateTime(y, m + 1, 0).day.toString().padLeft(2, '0');
    final endDate = '$y$mm$lastDay';
    final raw = AppState.I.demo
        ? DemoData.ecardBills(month, page: page, pageSize: pageSize)
        : await CampusDirect.I.ecardBills(
            page: page,
            pageSize: pageSize,
            startDate: startDate,
            endDate: endDate,
          );
    try {
      return parseEcardBillPage(raw, page: page, pageSize: pageSize);
    } on FormatException {
      throw ApiError(coreT('campus.ecard.billsMalformed'));
    }
  }

  /// 校园卡充值下单（自动提交的支付宝 H5 表单），两种模式都本机直连。
  /// ⚠️ 每次调用都会新建一张未付款订单，调用方只提交一次、不自动重试。
  Future<Map<String, dynamic>> ecardRecharge(num amount) {
    if (AppState.I.demo) {
      throw ApiError(coreT('campus.ecard.rechargeUnsupported'));
    }
    return CampusDirect.I.ecardRecharge(amount);
  }

  Future<Map<String, dynamic>> electricityQuery({bool recordHistory = true}) {
    if (AppState.I.demo) {
      return _call('POST', '/api/campus-open/electricity/query');
    }
    return CampusDirect.I.electricityQuery(recordHistory: recordHistory);
  }

  /// 电费历史：服务器模式取站内记录（服务端每晚 22:00 自动采集），直连模式取本机记录
  /// （均升序，recharge>0 = 当天有充值）。
  Future<Map<String, dynamic>> electricityHistory({int days = 90}) => _useDirect
      ? CampusDirect.I.electricityHistory(days: days)
      : _call(
          'GET',
          '/api/campus-open/electricity/history',
          query: {'days': '$days'},
        );

  /// ⚠️ 扣款接口：单次调用绝不重试；超时后请先查余额确认。
  Future<Map<String, dynamic>> electricityRecharge(
    num amount, {
    void Function()? beforeSubmit,
  }) {
    if (AppState.I.demo) {
      return _call(
        'POST',
        '/api/campus-open/electricity/recharge',
        body: {'amount': amount},
        once: true,
      );
    }
    return CampusDirect.I.electricityRecharge(
      amount,
      beforeSubmit: beforeSubmit,
    );
  }

  /// 课程表云端存储（站内接口，与网站共用同一份数据）；直连模式静默降级为本地。
  Future<Map<String, dynamic>> timetableCloudGet() async {
    if (_useDirect) return {'ok': true, 'data': null};
    return _call('GET', '/api/timetable');
  }

  Future<void> timetableCloudPut(Map<String, dynamic> data) async {
    if (_useDirect) return;
    await _call('PUT', '/api/timetable', body: {'data': data});
  }
}

/// 内嵌教务网页的会话材料（见 [ApiClient.jwxtWebSession]）。
class JwxtWebSession {
  const JwxtWebSession({this.cookies = const {}, this.base = ''});

  /// 教务系统 Cookie（name → value）。
  final Map<String, String> cookies;

  /// 服务器返回的教务域名；空 = 用 App 学校档案里的地址。
  final String base;

  /// 解析服务器 `/api/campus-open/jwxt/web` 的 data；结构不对时返回空会话。
  factory JwxtWebSession.fromServer(Object? data) {
    final map = data is Map ? data : const {};
    final cookies = <String, String>{};
    final raw = map['cookies'];
    if (raw is Map) {
      raw.forEach((k, v) {
        if (v != null) cookies['$k'] = '$v';
      });
    }
    return JwxtWebSession(
      cookies: cookies,
      base: '${map['jwxt_base'] ?? ''}'.trim(),
    );
  }
}

/// 从 `/api/campus-open/status` 的响应里取校园隧道网页代理（`http://host:port`）。
/// 隧道没连上、缺端口、host 为空或是回环地址时返回空串（回环只对服务器自己有意义）。
String campusProxyFromStatus(Object? status) {
  final map = status is Map ? status : const {};
  final session = map['session'];
  if (session is! Map || session['connected'] != true) return '';
  final host = '${session['host'] ?? ''}'
      .trim()
      .replaceFirst(RegExp(r'^https?://'), '')
      .replaceAll(RegExp(r'/+$'), '');
  final port = session['http_port'];
  final loopback = host == 'localhost' || host.startsWith('127.');
  if (host.isEmpty || loopback || port is! num || port <= 0) return '';
  return 'http://$host:${port.toInt()}';
}
