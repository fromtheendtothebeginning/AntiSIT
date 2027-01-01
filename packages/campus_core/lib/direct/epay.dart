import 'dart:convert';

import '../api_error.dart';
import '../core_text.dart';
import 'http_session.dart';
import 'sm4.dart';

/// 寝室字符串 → 楼号/房间号。接口 buildid = 楼号 + 1（24 号楼 → 25）。
/// 支持「24号楼1016」「24-1016」「奉贤校区 24 号楼 1016」等。
({int building, int room, int buildid, int roomid}) parseDorm(String dormStr) {
  final m = RegExp(
    r'(\d+)\s*号?\s*楼?\s*[-]?\s*(\d+)',
  ).firstMatch(dormStr.trim());
  if (m == null) {
    throw ApiError(coreT('campus.dorm.bad', [dormStr]));
  }
  final building = int.parse(m.group(1)!);
  final room = int.parse(m.group(2)!);
  return (building: building, room: room, buildid: building + 1, roomid: room);
}

/// 表单回填用：「24号楼1016」→ 楼号「24」、寝室号「1016」。
/// 解析不了时整串放进寝室号，让用户自己改，不丢输入。
({String building, String room}) splitDorm(String dormStr) {
  final s = dormStr.trim();
  final m = RegExp(r'(\d+)\s*号?\s*楼?\s*[-]?\s*(\d+)').firstMatch(s);
  if (m == null) return (building: '', room: s);
  return (building: m.group(1)!, room: m.group(2)!);
}

/// 楼号 + 寝室号 → 存储/接口用的「24号楼1016」；任一为空视为未填写。
String composeDorm(String building, String room) {
  final b = building.trim(), r = room.trim();
  if (b.isEmpty || r.isEmpty) return '';
  return '$b号楼$r';
}

/// 校付宝（epeortal / openservice）客户端：校园码、电费查询/充值、校园卡余额（公网可达，支付密码 SM4 加密）。
class EpayClient {
  EpayClient(String base, {bool allowSelfSigned = false})
    : base = base.replaceAll(RegExp(r'/+$'), '') {
    _http = HttpSession(
      trustHosts: [Uri.parse(this.base).host],
      persistKey: 'direct_cookies_epay',
      allowSelfSigned: allowSelfSigned,
    );
  }

  final String base;
  static const int _elcsysid = 2;
  static const String _areaid = '99';

  late final HttpSession _http;
  String? _token;

  Uri _u(String path) => Uri.parse('$base/openservice$path');

  /// 可达性探测（连接设置页「测试连接」）：校付宝公网可达，无需校园网。
  Future<String?> probe() async {
    final r = await _http.get('$base/epeortal/pages/h5/elecCharge');
    if (r.status >= 400) {
      throw ApiError(coreT('campus.ecard.badStatus', [r.status]));
    }
    return coreT('campus.ecard.reachable');
  }

  Map<String, String> get _headers => {
    'Referer': '$base/epeortal/pages/h5/elecCharge',
    'Origin': base,
    'sw-Authorization': 'Bearer ${_token ?? ''}',
  };

  void dispose() => _http.dispose();

  /// 丢弃会话：令牌与 Cookie（含持久化的）一起清，下次调用重新登录。
  void clearSession() {
    _token = null;
    _http.clearCookies();
  }

  /// 登录换 accessToken：custname 必须是真实姓名（用学号会被拒）。
  Future<void> _login(
    String studentId,
    String realName,
    String payPassword,
  ) async {
    if (studentId.isEmpty) throw ApiError(coreT('campus.ecard.noStudentId'));
    if (realName.isEmpty) throw ApiError(coreT('campus.ecard.noRealName'));
    if (payPassword.isEmpty) {
      throw ApiError(coreT('campus.ecard.noPayPassword'));
    }
    final resp = await _http.postJson(_u('/epeortalAuth/login').toString(), {
      'custname': realName,
      'pwd': sm4Encrypt(payPassword),
      'stuempno': studentId,
    });
    final obj = resp.json;
    if (obj is! Map) {
      throw ApiError(coreT('campus.ecard.abnormal', [resp.status]));
    }
    if ('${obj['retcode']}' != '0') {
      final msg = (obj['retmsg'] ?? '').toString();
      throw ApiError(msg.isEmpty ? coreT('campus.ecard.loginFailed') : msg);
    }
    final token = ((obj['data'] as Map?)?['token'] ?? '').toString();
    if (token.isEmpty) throw ApiError(coreT('campus.ecard.noToken'));
    _token = token;
    await _awaitTokenValid();
  }

  /// 校付宝的 JWT 是 0 容差校验（nbf 还没到就 500「JWT must not be accepted before …」），
  /// 而它的 nbf 按服务端时间给，本机时钟慢几秒就会被拒。等到生效再发第一个请求。
  Future<void> _awaitTokenValid() async {
    final nbf = _jwtNbf(_token);
    if (nbf == null) return;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final wait = nbf - now;
    // 差太远就别干等：正常偏差在几秒内，超过 15 秒说明是设备时钟本身有问题。
    if (wait <= 0 || wait > 15) return;
    await Future<void>.delayed(Duration(milliseconds: wait * 1000 + 500));
  }

  /// 解析 JWT 的 nbf（秒）；解析不了返回 null。
  static int? _jwtNbf(String? token) {
    if (token == null) return null;
    final parts = token.split('.');
    if (parts.length < 2) return null;
    try {
      final payload = utf8.decode(
        base64Url.decode(base64Url.normalize(parts[1])),
      );
      final obj = jsonDecode(payload);
      final nbf = obj is Map ? obj['nbf'] : null;
      return nbf is num ? nbf.toInt() : null;
    } catch (_) {
      return null;
    }
  }

  /// 带 token 的 openservice 调用；403（令牌过期）重登续期后重试一次。
  ///
  /// [retryOn403] 对**扣款类**调用必须传 false：403 若来自业务侧（而非网关鉴权），
  /// 自动重发就是重复扣款。宁可抛错让用户手动确认。
  Future<Map<String, dynamic>> _osPost(
    String path,
    Map<String, dynamic> body,
    String studentId,
    String realName,
    String payPassword, {
    bool retryOn403 = true,
    void Function()? beforeSubmit,
  }) async {
    if (_token == null) await _login(studentId, realName, payPassword);
    beforeSubmit?.call();
    var resp = await _http.postJson(
      _u(path).toString(),
      body,
      redirect: retryOn403,
      headers: _headers,
    );
    if (resp.status == 403 && retryOn403) {
      _token = null;
      await _login(studentId, realName, payPassword);
      resp = await _http.postJson(_u(path).toString(), body, headers: _headers);
    }
    final obj = resp.json;
    if (!retryOn403 &&
        (resp.status >= 300 || obj is! Map || obj['retcode'] == null)) {
      throw ApiError(
        coreT('campus.ecard.abnormal', [resp.status]),
        resp.status,
      );
    }
    if (obj is! Map) {
      throw ApiError(coreT('campus.ecard.abnormal', [resp.status]));
    }
    if ('${obj['retcode']}' != '0') {
      final msg = (obj['retmsg'] ?? '').toString();
      throw ApiError(msg.isEmpty ? coreT('campus.ecard.callFailed') : msg);
    }
    return ((obj['data'] as Map?) ?? const {}).cast<String, dynamic>();
  }

  /// 校园卡充值：向校内一卡通下单，拿回一段**自动提交的支付宝 H5 表单**。
  ///
  /// 上游接口 `POST /openservice/miniprogram/alipaycharge`，body `{amount: 分, paymethod: 'h5'}`，
  /// 返回 `data.data` 是提交到 openapi.alipay.com 的 form（带 `document.forms[0].submit()`）。
  /// ⚠️ 每次调用都会新建一张**未付款**订单（5 分钟未付自动失效，不扣钱）；
  /// 失败**不要自动重试**，重试只会多出几张废单。
  Future<Map<String, dynamic>> alipayCharge(
    String studentId,
    String realName,
    String payPassword,
    double amountYuan,
  ) async {
    final fen = (amountYuan * 100).round();
    if (fen <= 0) throw ApiError(coreT('campus.ecard.amountPositive'));
    final data = await _osPost(
      '/miniprogram/alipaycharge',
      {'amount': fen, 'paymethod': 'h5'},
      studentId,
      realName,
      payPassword,
      retryOn403: false,
    );
    final html = (data['data'] ?? '').toString();
    if (html.isEmpty) throw ApiError(coreT('campus.ecard.noPayForm'));
    return {
      'refno': (data['refno'] ?? '').toString(),
      'html': html,
      'amount': fen / 100,
    };
  }

  /// 校园卡收支流水（只读）：官方门户账单页使用的 getbilldata。
  ///
  /// [startDate] / [endDate] 为本地自然月首尾 YYYYMMDD（含首尾），[page] 从 1 起。
  /// 返回上游业务数据（list / totlist / totalPage），由 [parseEcardBillPage] 规范化。
  Future<Map<String, dynamic>> cardBills(
    String studentId,
    String realName,
    String payPassword, {
    required int page,
    required int pageSize,
    required String startDate,
    required String endDate,
  }) async {
    final result = await _osPost(
      '/miniprogram/getbilldata',
      {
        'pageno': page,
        'pagesize': pageSize,
        'startdate': startDate,
        'enddate': endDate,
      },
      studentId,
      realName,
      payPassword,
    );
    // 线上实测：该接口在外层成功信封里再包了一层 {retcode, retmsg, data}；
    // 直接对接的旧桩或网关若已脱一层，也接受直接带 list 的 data。
    if (result['data'] is Map && result.containsKey('retcode')) {
      final retcode = '${result['retcode']}';
      if (retcode != '0') {
        final msg = (result['retmsg'] ?? '').toString();
        throw ApiError(msg.isEmpty ? coreT('campus.ecard.callFailed') : msg);
      }
      return (result['data'] as Map).cast<String, dynamic>();
    }
    return result;
  }

  /// 校园卡（一卡通钱包）余额；失败返回 null（余额不是主数据）。
  Future<double?> cardBalance(
    String studentId,
    String realName,
    String payPassword,
  ) async {
    try {
      final data = await _osPost(
        '/miniprogram/wxlayout',
        {},
        studentId,
        realName,
        payPassword,
      );
      final layout = (data['layout'] as Map?) ?? const {};
      final parts = ((layout['balancePart'] as Map?)?['content']) as List?;
      if (parts == null || parts.isEmpty) return null;
      final n = (parts.first as Map?)?['number'];
      if (n == null) return null;
      final v = double.tryParse(n.toString());
      return v == null ? null : double.parse(v.toStringAsFixed(2));
    } catch (_) {
      return null;
    }
  }

  /// 宿舍电费余额 + 校园卡余额。restElecDegree 实为电费余额（元）。
  Future<Map<String, dynamic>> queryElectricity(
    String studentId,
    String realName,
    String payPassword,
    String dormStr,
  ) async {
    final dorm = parseDorm(dormStr);
    final data = await _osPost(
      '/miniprogram/queryroominfo',
      {
        'elcsysid': _elcsysid,
        'areaid': _areaid,
        'buildid': '${dorm.buildid}',
        'roomid': '${dorm.roomid}',
      },
      studentId,
      realName,
      payPassword,
    );
    final raw = data['restElecDegree'];
    final balance = raw == null ? null : double.tryParse(raw.toString());
    return {
      'balance': balance == null
          ? null
          : double.parse(balance.toStringAsFixed(2)),
      'card_balance': await cardBalance(studentId, realName, payPassword),
      'remain': null, // 接口不返回度数
      'dorm': (data['roomName'] ?? '${dorm.building}号楼${dorm.room}').toString(),
    };
  }

  /// 缴纳电费：buyelectrityinit 创建订单 → balancepay 余额支付。amount 单位元。
  /// ⚠️ 扣款链路：调用方绝不自动重试。
  Future<Map<String, dynamic>> rechargeElectricity(
    String studentId,
    String realName,
    String payPassword,
    String dormStr,
    double amount, {
    void Function()? beforeSubmit,
  }) async {
    final dorm = parseDorm(dormStr);
    final amountFen = (amount * 100).round();
    if (amountFen <= 0) throw ApiError(coreT('campus.ecard.amountPositive'));
    final room = {
      'elcsysid': _elcsysid,
      'areaid': _areaid,
      'roomid': '${dorm.roomid}',
      'buildid': '${dorm.buildid}',
      'roomname': '${dorm.building}号楼${dorm.room}',
    };
    final init = await _osPost(
      '/miniprogram/buyelectrityinit',
      {...room, 'amount': amountFen},
      studentId,
      realName,
      payPassword,
      retryOn403: false,
      beforeSubmit: beforeSubmit,
    );
    final billno = (init['billno'] ?? '').toString();
    if (billno.isEmpty) throw ApiError(coreT('campus.ecard.noBillNo'));
    // 扣款这一步不允许 403 自动重发（重发 = 重复扣款）。
    final data = await _osPost(
      '/miniprogram/balancepay',
      {...room, 'amount': amountFen, 'billno': billno, 'pwd': ''},
      studentId,
      realName,
      payPassword,
      beforeSubmit: beforeSubmit,
      retryOn403: false,
    );
    final bal = data['balance'];
    // 钱已经扣了：余额字段解析失败（空串 / 带千分位逗号 / 文案）不能抛异常，
    // 否则调用方收到的是「充值失败」，用户会再充一次。
    final balFen = double.tryParse(
      bal == null ? '' : '$bal'.replaceAll(',', '').trim(),
    );
    return {
      'ok': true,
      'message': (data['retmsg'] ?? coreT('campus.ecard.recharged')).toString(),
      'balance': balFen == null
          ? null
          : double.parse((balFen / 100).toStringAsFixed(2)),
      'billno': billno,
      'amount': amountFen / 100,
    };
  }

  /// 校园码（离线消费码）码值——二维码由 App 渲染。
  Future<Map<String, dynamic>> qrcode(
    String studentId,
    String realName,
    String payPassword,
  ) async {
    final data = await _osPost(
      '/miniprogram/offline',
      {},
      studentId,
      realName,
      payPassword,
    );
    final code = (data['qrcode'] ?? '').toString();
    if (code.isEmpty) throw ApiError(coreT('campus.ecard.noCode'));
    return {'code': code};
  }
}
