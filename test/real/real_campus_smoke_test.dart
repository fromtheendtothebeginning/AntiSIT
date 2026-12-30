// 真实校园环境只读冒烟：默认跳过，只有显式开启且本地有测试账号配置时才跑。
//
// 用法：
//   REAL_VERIFY=1 flutter test test/real/real_campus_smoke_test.dart
//
// 配置：docs/private/e2e.json（模板见 docs/real-verify.example.json，仅本地、已被 gitignore）。
// 代理：优先用 e2e.json 的 proxy，否则从 docs/private/campus-network.md 解析 SOCKS5。
// 验证码：每次弹码把图写到 docs/private/real-verify/captcha.png 或 .jpg，等待同目录 captcha.txt
// （把识别结果写进去，测试会轮询读取）。结果写到 docs/private/real-verify/latest.json。
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Proxy {
  _Proxy(this.host, this.port, [this.user, this.password]);
  final String host;
  final int port;
  final String? user;
  final String? password;
}

class _SocketReader {
  _SocketReader(Stream<List<int>> s) : _it = StreamIterator<List<int>>(s);
  final StreamIterator<List<int>> _it;
  final List<int> _buf = [];

  Future<List<int>> take(int n) async {
    while (_buf.length < n) {
      if (!await _it.moveNext()) {
        throw StateError('proxy closed the connection');
      }
      _buf.addAll(_it.current);
    }
    final out = _buf.sublist(0, n);
    _buf.removeRange(0, n);
    return out;
  }
}

/// 测试工具专用传输：SOCKS5 + 不带 SNI 的 TLS。
///
/// 教务的 Tengine 会 reset 带 SNI / 浏览器指纹之外的 TLS 握手（见 tunnel.dart 注释）；
/// 普通 HttpClient 走代理必然失败，所以这里复用 [startNoSniTls] 并手动校验证书域名。
class _CampusHttpOverrides extends HttpOverrides {
  _CampusHttpOverrides(this.proxy);
  final _Proxy? proxy;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context);
    client.connectionTimeout = const Duration(seconds: 20);
    client.connectionFactory = (uri, proxyHost, proxyPort) async {
      final raw = await _dial(uri.host, uri.port);
      if (uri.scheme != 'https') {
        return ConnectionTask.fromSocket(Future<Socket>.value(raw), () {});
      }
      final tls = await startNoSniTls(raw);
      final cert = tls.peerCertificate;
      if (cert == null || !verifyHost(cert, uri.host)) {
        tls.destroy();
        throw HandshakeException('certificate host mismatch: ${uri.host}');
      }
      return ConnectionTask.fromSocket(Future<Socket>.value(tls), () {});
    };
    return client;
  }

  Future<Socket> _dial(String host, int port) async {
    final p = proxy;
    if (p == null) {
      return Socket.connect(host, port, timeout: const Duration(seconds: 20));
    }
    final s = await Socket.connect(
      p.host,
      p.port,
      timeout: const Duration(seconds: 20),
    );
    try {
      final reader = _SocketReader(s);
      final methods = p.user == null ? <int>[0x00] : <int>[0x00, 0x02];
      s.add(<int>[0x05, methods.length, ...methods]);
      final chosen = await reader.take(2);
      if (chosen[0] != 0x05) throw StateError('not a SOCKS5 proxy');
      if (chosen[1] == 0x02) {
        final u = utf8.encode(p.user!);
        final pw = utf8.encode(p.password ?? '');
        s.add(<int>[0x01, u.length, ...u, pw.length, ...pw]);
        final auth = await reader.take(2);
        if (auth[1] != 0x00) throw StateError('SOCKS5 auth failed');
      } else if (chosen[1] != 0x00) {
        throw StateError('SOCKS5 method not supported: ${chosen[1]}');
      }
      final h = utf8.encode(host);
      if (h.length > 255) throw StateError('host too long');
      s.add(<int>[
        0x05,
        0x01,
        0x00,
        0x03,
        h.length,
        ...h,
        port >> 8,
        port & 0xff,
      ]);
      final head = await reader.take(4);
      if (head[0] != 0x05 || head[1] != 0x00) {
        throw StateError('SOCKS5 connect failed: ${head[1]}');
      }
      if (head[3] == 0x01) {
        await reader.take(4 + 2);
      } else if (head[3] == 0x03) {
        final l = await reader.take(1);
        await reader.take(l[0] + 2);
      } else if (head[3] == 0x04) {
        await reader.take(16 + 2);
      } else {
        throw StateError('SOCKS5 bad address type: ${head[3]}');
      }
      return s;
    } catch (_) {
      s.destroy();
      rethrow;
    }
  }
}

_Proxy? _resolveProxy(Map<String, dynamic> cfg) {
  var raw = (cfg['proxy'] ?? '').toString().trim();
  String? user;
  String? pass;
  if (raw.isEmpty) {
    final doc = File('docs/private/campus-network.md');
    if (doc.existsSync()) {
      final text = doc.readAsStringSync();
      final m = RegExp(
        r'([A-Za-z0-9.-]+\.[A-Za-z]{2,}):(\d{2,5})',
      ).firstMatch(text);
      if (m != null) {
        raw = '${m.group(1)}:${m.group(2)}';
      }
    }
  }
  if (raw.isEmpty) return null;
  raw = raw.replaceFirst(RegExp(r'^socks5?://', caseSensitive: false), '');
  raw = raw.split('/').first;
  final at = raw.lastIndexOf('@');
  if (at > 0) {
    final ui = raw.substring(0, at);
    raw = raw.substring(at + 1);
    final c = ui.indexOf(':');
    if (c > 0) {
      user = ui.substring(0, c);
      pass = ui.substring(c + 1);
    } else {
      user = ui;
    }
  }
  final colon = raw.lastIndexOf(':');
  if (colon <= 0) return null;
  final port = int.tryParse(raw.substring(colon + 1));
  if (port == null) return null;
  return _Proxy(raw.substring(0, colon), port, user, pass);
}

Map<String, dynamic> _readConfig() {
  final f = File('docs/private/e2e.json');
  final cfg = <String, dynamic>{};
  if (f.existsSync()) {
    final j = jsonDecode(f.readAsStringSync());
    if (j is! Map) throw StateError('docs/private/e2e.json 必须是 JSON 对象');
    cfg.addAll(j.cast<String, dynamic>());
  }
  // 账号密码一开始就写在 docs/private/campus-network.md 里（本地私有）；
  // e2e.json 只用于覆盖或留空。
  final sid = (cfg['studentId'] ?? '').toString().trim();
  final pw = (cfg['password'] ?? '').toString();
  if (sid.isEmpty || pw.isEmpty) {
    final doc = File('docs/private/campus-network.md');
    if (doc.existsSync()) {
      final text = doc.readAsStringSync();
      if (sid.isEmpty) {
        final m = RegExp(r'账号\s*([^\s,，;；]+)').firstMatch(text);
        if (m != null) cfg['studentId'] = m.group(1);
      }
      if (pw.isEmpty) {
        final m = RegExp(r'密码\s*([^\s,，;；]+?)(?:连接|$|\s)').firstMatch(text);
        if (m != null) cfg['password'] = m.group(1);
      }
    }
  }
  return cfg;
}

String _briefError(Object e) {
  var s = e.toString().replaceAll(RegExp(r'\d{4,}'), '***');
  s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (s.length > 180) s = '${s.substring(0, 180)}…';
  return s;
}

String _shape(Object? v) {
  if (v is Map) return 'map keys=${v.length}';
  if (v is List) return 'list len=${v.length}';
  return v.runtimeType.toString();
}

void main() {
  final enabled = Platform.environment['REAL_VERIFY'] == '1';

  test(
    '真实校园只读冒烟（真实账号 + 真实网络）',
    () async {
      final cfg = _readConfig();
      final sid = (cfg['studentId'] ?? '').toString().trim();
      final pw = (cfg['password'] ?? '').toString();
      if (sid.isEmpty || pw.isEmpty) {
        throw StateError('docs/private/e2e.json 缺少 studentId 或 password');
      }
      final proxy = _resolveProxy(cfg);
      HttpOverrides.global = _CampusHttpOverrides(proxy);
      SharedPreferences.setMockInitialValues(<String, Object>{});
      AppState.I.mode = AppMode.direct;
      AppState.I.school = SchoolProfile.sit();
      final realName = (cfg['realName'] ?? '').toString().trim();
      AppState.I.creds = CampusCreds()
        ..studentId = sid
        ..password = pw
        ..payPassword = (cfg['payPassword'] ?? '').toString()
        // 给个占位名，避免只读查询顺手把查到的真实姓名写回本机凭据。
        ..realName = realName.isEmpty ? 'real-verify' : realName;
      addTearDown(() async {
        await CampusDirect.I.disconnect();
        HttpOverrides.global = null;
      });

      final outDir = Directory('docs/private/real-verify')
        ..createSync(recursive: true);
      final captchaPng = File('${outDir.path}/captcha.png');
      final captchaJpg = File('${outDir.path}/captcha.jpg');
      final captchaTxt = File('${outDir.path}/captcha.txt');

      CampusDirect.I.captchaPrompt = (image, hint, refresh, {error}) async {
        // 教务验证码可能是 JPEG（存成 .png 时看图工具/read_image 不认）。
        final isJpeg =
            image.length >= 2 && image[0] == 0xff && image[1] == 0xd8;
        final captchaFile = isJpeg ? captchaJpg : captchaPng;
        final stale = isJpeg ? captchaPng : captchaJpg;
        if (stale.existsSync()) stale.deleteSync();
        await captchaFile.writeAsBytes(image, flush: true);
        if (captchaTxt.existsSync()) captchaTxt.deleteSync();
        final envCode = Platform.environment['REAL_CAPTCHA'];
        if (envCode != null && envCode.trim().isNotEmpty) {
          stdout.writeln('[real-verify] 使用 REAL_CAPTCHA 验证码（$hint）');
          return envCode.trim();
        }
        stdout.writeln(
          '[real-verify] 验证码图片已写入 ${captchaFile.path}（$hint）'
          '；请在 240 秒内把识别结果写入 ${captchaTxt.path}',
        );
        final sw = Stopwatch()..start();
        while (sw.elapsed < const Duration(seconds: 240)) {
          await Future<void>.delayed(const Duration(seconds: 1));
          if (!captchaTxt.existsSync()) continue;
          final code = captchaTxt.readAsStringSync().trim();
          captchaTxt.deleteSync();
          if (code.isNotEmpty) {
            stdout.writeln('[real-verify] 收到验证码（$hint）');
            return code;
          }
        }
        return null;
      };

      // 只在本进程临时取出真实姓名供校付宝登录，不写日志/证据/持久化。
      var resolvedName = '';
      final checks = <(String, Future<Object?> Function())>[
        ('status', () => CampusDirect.I.status()),
        (
          'score',
          () async {
            final value = await CampusDirect.I.score();
            final data = value['data'] is Map
                ? (value['data'] as Map).cast<String, dynamic>()
                : value;
            resolvedName = ((data['student'] as Map?)?['xm'] ?? '')
                .toString()
                .trim();
            return value;
          },
        ),
        ('activities', () => CampusDirect.I.activities()),
        ('signedActivities', () => CampusDirect.I.signedActivities()),
        ('creditRecords', () => CampusDirect.I.creditRecords()),
      ];

      final results = <Map<String, Object?>>[];
      final failed = <String>[];
      Future<void> record(
        String name,
        Future<Object?> Function() run, {
        Map<String, Object?> extra = const {},
      }) async {
        final sw = Stopwatch()..start();
        Map<String, Object?> row;
        try {
          final value = await run().timeout(const Duration(seconds: 90));
          row = {
            'name': name,
            'ok': true,
            'ms': sw.elapsedMilliseconds,
            'shape': _shape(value),
            ...extra,
          };
        } catch (e) {
          row = {
            'name': name,
            'ok': false,
            'ms': sw.elapsedMilliseconds,
            'error': _briefError(e),
            ...extra,
          };
          failed.add(name);
        }
        stdout.writeln(
          '[real-verify] $name: ${row['ok'] == true ? 'ok' : 'FAILED'} ${row['ms']}ms'
          '${row['error'] == null ? '' : ' ${row['error']}'}',
        );
        results.add(row);
      }

      for (final (name, run) in checks) {
        await record(name, run);
      }

      Map<String, dynamic>? gradesResult;
      String latestXnm = '';
      String latestXqm = '';
      final gradesSummary = <String, Object?>{};
      await record('grades', () async {
        final value = await CampusDirect.I.grades();
        // CampusDirect 在外面包了一层 {ok, data}，学期与成绩行在 data 里。
        final payload = value['data'] is Map
            ? (value['data'] as Map).cast<String, dynamic>()
            : value;
        gradesResult = payload;
        var eligible = 0, missingPoints = 0, differsFromOldFormula = 0;
        var sumPoints = 0.0, sumCredit = 0.0;
        final rows = (payload['grades'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => e.cast<String, dynamic>());
        for (final g in rows) {
          final jd = asNum(g['jd'])?.toDouble();
          final xf = asNum(g['xf'])?.toDouble();
          if (jd != null && xf != null && xf > 0) {
            eligible++;
            sumPoints += jd * xf;
            sumCredit += xf;
          } else {
            missingPoints++;
          }
          final cj = asNum(g['cj'])?.toDouble();
          if (cj != null) {
            // 旧版本会按这个公式改写单科绩点；真实数据里不应再被它覆盖。
            final oldFormula = double.parse(
              (cj / 10.0 - 5.0).toStringAsFixed(4),
            );
            if (jd == null || (jd - oldFormula).abs() > 1e-9) {
              differsFromOldFormula++;
            }
          }
        }
        final expected = sumCredit == 0
            ? null
            : double.parse((sumPoints / sumCredit).toStringAsFixed(4));
        final actual = asNum(payload['gpa'])?.toDouble();
        final gpaMatches = expected == null
            ? actual == null
            : actual != null && (actual - expected).abs() <= 0.00005;
        gradesSummary.addAll({
          'rows': rows.length,
          'eligibleForWeightedGpa': eligible,
          'missingSchoolPoints': missingPoints,
          'pointsDifferFromOldFormula': differsFromOldFormula,
          'weightedGpaMatches': gpaMatches,
          'countMatches': payload['count'] == rows.length,
        });
        if (!gpaMatches) {
          throw StateError('成绩单加权绩点与学校下发的单科绩点不一致');
        }
        var bestRank = -1;
        for (final term in (payload['terms'] as List? ?? const [])) {
          if (term is! Map) continue;
          final xnm = '${term['xnm'] ?? ''}'.trim();
          final xqm = '${term['xqm'] ?? ''}'.trim();
          final rank = int.tryParse(xnm) ?? 0;
          final q = int.tryParse(xqm) ?? 0;
          final score = rank * 100 + q;
          if (xnm.isNotEmpty && xqm.isNotEmpty && score > bestRank) {
            bestRank = score;
            latestXnm = xnm;
            latestXqm = xqm;
          }
        }
        return value;
      }, extra: gradesSummary);
      await record('academicStatus', () => CampusDirect.I.academicStatus());
      await record('jwxtWebSession', () async {
        final cookies = await CampusDirect.I.jwxtCookies();
        if (cookies.isEmpty) {
          throw StateError('换票后没有拿到教务会话 Cookie');
        }
        // 只记录数量，Cookie 名称和值属于登录凭据，不进入验收文件。
        return {'cookieCount': cookies.length};
      });

      if (latestXnm.isEmpty) {
        for (final name in ['timetableWeek', 'exams']) {
          results.add({
            'name': name,
            'ok': true,
            'skipped': true,
            'reason': '成绩列表没有返回可用学期，未发请求',
          });
          stdout.writeln('[real-verify] $name: SKIPPED（没有可用学期）');
        }
      } else {
        await record(
          'timetableWeek',
          () => CampusDirect.I.timetableWeek(latestXnm, latestXqm, 1),
          extra: {'xnm': latestXnm, 'xqm': latestXqm, 'week': 1},
        );
        await record(
          'exams',
          () => CampusDirect.I.exams(latestXnm, latestXqm),
          extra: {'xnm': latestXnm, 'xqm': latestXqm},
        );
      }

      Map<String, dynamic>? detailGrade;
      for (final item in (gradesResult?['grades'] as List? ?? const [])) {
        if (item is! Map) continue;
        final jxb = '${item['jxb_id'] ?? ''}'.trim();
        final xh = '${item['xh_id'] ?? ''}'.trim();
        if (jxb.isNotEmpty && xh.isNotEmpty) {
          detailGrade = item.cast<String, dynamic>();
          break;
        }
      }
      if (detailGrade == null) {
        results.add({
          'name': 'gradeDetail',
          'ok': true,
          'skipped': true,
          'reason': '成绩列表没有带分项查询所需 ID 的课程，未发请求',
        });
        stdout.writeln('[real-verify] gradeDetail: SKIPPED（没有可查分项的成绩）');
      } else {
        final grade = detailGrade;
        await record('gradeDetail', () => CampusDirect.I.gradeDetail(grade));
      }

      final payPassword = (cfg['payPassword'] ?? '').toString();
      if (resolvedName.isNotEmpty && payPassword.isNotEmpty) {
        // 登录只在内存里取真实姓名，不覆盖原本防写回的占位凭据。
        AppState.I.creds.realName = resolvedName;
        final billsSummary = <String, Object?>{};
        await record('ecardBills', () async {
          final now = DateTime.now();
          for (final (label, month) in [
            ('current', DateTime(now.year, now.month)),
            ('previous', DateTime(now.year, now.month - 1)),
          ]) {
            final start = DateTime(month.year, month.month);
            final end = DateTime(month.year, month.month + 1, 0);
            String ymd(DateTime d) =>
                '${d.year}${d.month.toString().padLeft(2, '0')}'
                '${d.day.toString().padLeft(2, '0')}';
            final raw = await CampusDirect.I.ecardBills(
              page: 1,
              pageSize: 20,
              startDate: ymd(start),
              endDate: ymd(end),
            );
            if (raw['list'] is! List) {
              throw StateError('$label 账单缺少官方 list 数组');
            }
            final parsed = parseEcardBillPage(raw, page: 1, pageSize: 20);
            final rows = raw['list'] as List;
            if (parsed.entries.length != rows.length) {
              throw StateError('$label 账单规范化条数不一致');
            }
            final first = rows.isEmpty ? null : rows.first;
            if (first != null &&
                (first is! Map ||
                    !first.containsKey('tradetype') ||
                    !first.containsKey('amount') ||
                    !first.containsKey('paytime'))) {
              throw StateError('$label 首条流水缺少官方已知字段');
            }
            billsSummary[label] = {
              'entries': parsed.entries.length,
              'hasTotalPages': raw['totalPage'] != null,
              'hasTotals': raw['totlist'] is List,
              'hasMore': parsed.hasMore,
              'firstHasAmount': first is Map && first['amount'] != null,
              'firstHasTime': first is Map && first['paytime'] != null,
              'firstHasType': first is Map && first['tradetype'] != null,
            };
          }
          return billsSummary;
        }, extra: billsSummary);
        stdout.writeln('[real-verify] ecardBills 结构摘要：$billsSummary');
      } else {
        results.add({
          'name': 'ecardBills',
          'ok': true,
          'skipped': true,
          'reason': '本地未配置支付密码或未取到姓名，未发起账单查询',
        });
        stdout.writeln('[real-verify] ecardBills: SKIPPED（缺少支付凭据）');
      }

      final head = Process.runSync('git', [
        'rev-parse',
        'HEAD',
      ]).stdout.toString().trim();
      final dirty = Process.runSync('git', [
        'status',
        '--porcelain',
        '--',
        'packages/campus_core/lib/direct',
      ]).stdout.toString().trim().isNotEmpty;
      final evidence = <String, Object?>{
        'ok': failed.isEmpty,
        'timestamp': DateTime.now().toUtc().toIso8601String(),
        'testedCommit': head,
        'dirtyDirect': dirty,
        'transport': proxy == null ? 'direct+no-sni' : 'socks5+no-sni',
        'results': results,
      };
      final outFile = File('${outDir.path}/latest.json');
      outFile.writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(evidence),
        flush: true,
      );
      stdout.writeln('[real-verify] 结果已写入 ${outFile.path}');
      expect(failed, isEmpty, reason: '真实校园只读冒烟失败项：${failed.join(', ')}');
    },
    skip: enabled ? false : '设置 REAL_VERIFY=1 且配置 docs/private/e2e.json 后才运行',
    timeout: const Timeout(Duration(minutes: 30)),
  );
}
