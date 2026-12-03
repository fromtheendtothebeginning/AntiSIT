import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import 'ext_text.dart';
import 'ext_timetable.dart';

/// 情侣课表的设备间直连（P2P）实现：不经过任何服务器。
///
/// 两台手机在同一 Wi-Fi / 热点下时：
/// * 发起方开一个临时 HTTP 服务 + UDP 发现口，把 [ip:port + 配对码] 画进二维码；
/// * 另一方扫码（或手输 6 位码经 UDP 广播找主机）后，直接 POST 自己的课表快照；
/// * 服务端在响应里带回自己的课表快照，双方各存一份，配对完成。
///
/// 之后双方页面都开着时可以互相 POST 更新；关掉页面不影响已经存下的课表。
/// 所有数据只在局域网内传输，App 的服务器完全不参与。
class CoupleP2PService {
  CoupleP2PService({required this.extId});

  final String extId;

  /// 测试用：只返回 127.0.0.1，避免依赖真实网卡。
  static bool debugLoopback = false;

  static const int discoveryPort = 47823;
  static const int maxBytes = 512 * 1024;
  static const int inviteTtlSeconds = 600;
  static const String codeAlphabet = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
  static final RegExp codePattern = RegExp(r'^[23456789A-HJ-NP-Z]{6}$');

  String get _prefsKey => 'plugin.ext.couple.$extId';

  Map<String, dynamic>? _pair;
  _Invite? _invite;
  HttpServer? _server;
  RawDatagramSocket? _udp;
  int _port = 0;
  Timer? _expiry;
  String _myName = '';
  bool _loaded = false;

  Future<void> _ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final sp = await SharedPreferences.getInstance();
      final raw = sp.getString(_prefsKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final pair = decoded['pair'];
        if (pair is Map) _pair = Map<String, dynamic>.from(pair);
        final name = decoded['myName'];
        if (name is String) _myName = name;
      }
    } catch (_) {}
  }

  Future<void> _save() async {
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(
        _prefsKey,
        jsonEncode({'pair': _pair, 'myName': _myName}),
      );
    } catch (_) {}
  }

  Future<Map<String, Object?>> status() async {
    await _ensureLoaded();
    _expireInviteIfNeeded();
    final pair = _pair;
    if (pair != null) {
      return {
        'paired': true,
        'partner': {
          'nickname': _text(pair['peerName']).isEmpty
              ? 'TA'
              : _text(pair['peerName']),
        },
        'pairedAt': _isoFromMs(pair['pairedAt']),
        'invite': null,
        'partner_timetable': {
          'updated_at': _isoFromMs(pair['partnerUpdatedAt']),
          'data': pair['partner'],
        },
        'transport': 'lan',
        'hosting': false,
      };
    }
    return {
      'paired': false,
      'partner': null,
      'pairedAt': null,
      'invite': _inviteJson(),
      'partner_timetable': null,
      'transport': 'lan',
      'hosting': _invite != null,
    };
  }

  Future<Map<String, Object?>> invite({String name = ''}) async {
    await _ensureLoaded();
    if (_pair != null) return status();
    if (name.trim().isNotEmpty) {
      _myName = name.trim();
      await _save();
    }
    _expireInviteIfNeeded();
    if (_invite != null) return _inviteJson()!;

    final port = await _ensureServer();
    final candidates = await _candidates();
    if (candidates.isEmpty) {
      throw StateError(etx('ext.bridge.coupleNoLan'));
    }
    final code = _genCode();
    final expiresAt = DateTime.now().add(
      const Duration(seconds: inviteTtlSeconds),
    );
    _invite = _Invite(code: code, expiresAt: expiresAt, candidates: candidates);
    _startUdp();
    _expiry?.cancel();
    _expiry = Timer(const Duration(seconds: inviteTtlSeconds), () {
      _invite = null;
      _stopUdp();
    });
    // 端口只用于确认服务已起来；真正的连接信息在 candidates 里。
    assert(port > 0);
    return _inviteJson()!;
  }

  Future<Map<String, Object?>> join(Object? arg) async {
    await _ensureLoaded();
    final parsed = _parseJoin(arg);
    if (parsed == null) {
      throw ArgumentError(etx('ext.bridge.coupleCodeBad'));
    }
    final code = parsed.$1;
    var hosts = parsed.$2;
    if (_pair != null) return status();

    final myPort = await _ensureServer();
    final myCandidates = await _candidates();
    final myHost = myCandidates.isEmpty
        ? ''
        : myCandidates.first.split(':').first;
    if (hosts.isEmpty) hosts = await _discover(code);
    if (hosts.isEmpty) {
      throw StateError(etx('ext.bridge.coupleNotFound'));
    }

    final snapshot = Map<String, dynamic>.from(
      await ExtTimetable.snapshot(null),
    );
    for (final hp in hosts) {
      final split = _splitHostPort(hp);
      if (split == null) continue;
      try {
        final reply = await _postJson(
          split.$1,
          split.$2,
          '/pair',
          headers: {'x-couple-code': code},
          body: {
            'code': code,
            'name': _myName,
            'data': snapshot,
            'reply': {'host': myHost, 'port': myPort},
          },
        );
        final replyMap = reply is Map
            ? Map<String, dynamic>.from(reply)
            : const <String, dynamic>{};
        _pair = {
          'pairedAt': DateTime.now().millisecondsSinceEpoch,
          'peerName': _text(replyMap['name']),
          'peerHost': split.$1,
          'peerPort': split.$2,
          'peerCode': code,
          'partner': replyMap['data'],
          'partnerUpdatedAt': DateTime.now().millisecondsSinceEpoch,
        };
        _invite = null;
        _expiry?.cancel();
        _stopUdp();
        await _save();
        return status();
      } catch (_) {
        // 换下一个候选地址再试
      }
    }
    throw StateError(etx('ext.bridge.coupleConnectFailed'));
  }

  Future<Map<String, Object?>> sync(Object? args) async {
    await _ensureLoaded();
    final map = args is Map ? args : const {};
    final name = _text(map['name']).trim();
    if (name.isNotEmpty) {
      _myName = name;
      await _save();
    }
    final pair = _pair;
    if (pair == null) {
      return {'ok': true, 'pushed': false, 'updated_at': _isoNow()};
    }
    final data = map['data'] is Map
        ? Map<String, dynamic>.from(map['data'] as Map)
        : Map<String, dynamic>.from(await ExtTimetable.snapshot(null));
    final host = _text(pair['peerHost']);
    final port = (pair['peerPort'] as num?)?.toInt() ?? 0;
    if (host.isEmpty || port <= 0) {
      return {'ok': true, 'pushed': false, 'updated_at': _isoNow()};
    }
    try {
      await _postJson(
        host,
        port,
        '/sync',
        headers: {'x-couple-code': _text(pair['peerCode'])},
        body: {'code': _text(pair['peerCode']), 'name': _myName, 'data': data},
        timeout: const Duration(seconds: 2),
      );
      return {'ok': true, 'pushed': true, 'updated_at': _isoNow()};
    } catch (_) {
      // 对方页面可能已经关了：本地数据仍然可用，不要把「同步失败」当成配对失败。
      return {'ok': true, 'pushed': false, 'updated_at': _isoNow()};
    }
  }

  Future<Map<String, Object?>> leave() async {
    await _ensureLoaded();
    final pair = _pair;
    if (pair != null) {
      final host = _text(pair['peerHost']);
      final port = (pair['peerPort'] as num?)?.toInt() ?? 0;
      if (host.isNotEmpty && port > 0) {
        try {
          await _postJson(
            host,
            port,
            '/leave',
            headers: {'x-couple-code': _text(pair['peerCode'])},
            body: {'code': _text(pair['peerCode'])},
            timeout: const Duration(seconds: 2),
          );
        } catch (_) {}
      }
    }
    _pair = null;
    _invite = null;
    _expiry?.cancel();
    _stopUdp();
    await _save();
    return {'ok': true};
  }

  void dispose() {
    _expiry?.cancel();
    _stopUdp();
    _server?.close(force: true);
    _server = null;
    _port = 0;
  }

  // ── 服务端 ──────────────────────────────────────────────

  Future<int> _ensureServer() async {
    final server = _server;
    if (server != null) return _port;
    final bound = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    _server = bound;
    _port = bound.port;
    bound.listen(_handleRequest, onError: (_) {});
    return _port;
  }

  Future<void> _handleRequest(HttpRequest request) async {
    final response = request.response;
    try {
      final path = request.uri.path;
      if (request.method != 'POST' ||
          !const {'/pair', '/sync', '/leave'}.contains(path)) {
        response.statusCode = HttpStatus.notFound;
        return;
      }
      final body = await _readBody(request);
      if (body == null) {
        response.statusCode = HttpStatus.requestEntityTooLarge;
        return;
      }
      final map = body is Map ? Map<String, dynamic>.from(body) : const {};
      final code = _text(request.headers.value('x-couple-code')).trim();
      if (path == '/pair') {
        final invite = _invite;
        if (invite == null || invite.code != code) {
          response.statusCode = HttpStatus.forbidden;
          return;
        }
        final data = map['data'];
        if (data is! Map) {
          response.statusCode = HttpStatus.badRequest;
          return;
        }
        final reply = map['reply'];
        final host = reply is Map ? _text(reply['host']) : '';
        final port = reply is Map ? (reply['port'] as num?)?.toInt() ?? 0 : 0;
        _pair = {
          'pairedAt': DateTime.now().millisecondsSinceEpoch,
          'peerName': _text(map['name']),
          'peerHost': host,
          'peerPort': port,
          'peerCode': code,
          'partner': data,
          'partnerUpdatedAt': DateTime.now().millisecondsSinceEpoch,
        };
        _invite = null;
        _expiry?.cancel();
        _stopUdp();
        await _save();
        final candidates = await _candidates();
        await _json(response, {
          'ok': true,
          'code': code,
          'name': _myName,
          'data': await ExtTimetable.snapshot(null),
          'host': candidates.isEmpty ? '' : candidates.first.split(':').first,
          'port': _port,
        });
        return;
      }

      final pair = _pair;
      if (pair == null || _text(pair['peerCode']) != code) {
        response.statusCode = HttpStatus.forbidden;
        return;
      }
      if (path == '/leave') {
        _pair = null;
        await _save();
        await _json(response, {'ok': true});
        return;
      }
      // /sync
      final data = map['data'];
      if (data is! Map) {
        response.statusCode = HttpStatus.badRequest;
        return;
      }
      pair['partner'] = data;
      pair['partnerUpdatedAt'] = DateTime.now().millisecondsSinceEpoch;
      final name = _text(map['name']);
      if (name.isNotEmpty) pair['peerName'] = name;
      await _save();
      await _json(response, {'ok': true});
    } catch (_) {
      try {
        response.statusCode = HttpStatus.internalServerError;
      } catch (_) {}
    } finally {
      await response.close();
    }
  }

  Future<Object?> _readBody(HttpRequest request) async {
    final chunks = <int>[];
    var total = 0;
    await for (final chunk in request) {
      total += chunk.length;
      if (total > maxBytes) return null;
      chunks.addAll(chunk);
    }
    if (chunks.isEmpty) return null;
    try {
      return jsonDecode(utf8.decode(chunks));
    } catch (_) {
      return null;
    }
  }

  Future<void> _json(HttpResponse response, Object value) async {
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(value));
  }

  // ── 客户端 ──────────────────────────────────────────────

  Future<Object?> _postJson(
    String host,
    int port,
    String path, {
    required Map<String, String> headers,
    required Object body,
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final request = await client
          .postUrl(Uri.parse('http://$host:$port$path'))
          .timeout(timeout);
      headers.forEach(request.headers.set);
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(body));
      final response = await request.close().timeout(timeout);
      final text = await response
          .transform(utf8.decoder)
          .join()
          .timeout(timeout);
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('HTTP ${response.statusCode}');
      }
      return jsonDecode(text);
    } finally {
      client.close(force: true);
    }
  }

  // ── UDP 发现 ────────────────────────────────────────────

  void _startUdp() {
    if (_udp != null) return;
    RawDatagramSocket.bind(
          InternetAddress.anyIPv4,
          discoveryPort,
          reuseAddress: true,
        )
        .then((socket) {
          _udp = socket;
          socket.broadcastEnabled = true;
          socket.listen((event) {
            if (event != RawSocketEvent.read) return;
            final datagram = socket.receive();
            if (datagram == null) return;
            final invite = _invite;
            if (invite == null) return;
            try {
              final decoded = jsonDecode(utf8.decode(datagram.data));
              if (decoded is! Map || decoded['type'] != 'discover') return;
              if (_text(decoded['code']) != invite.code) return;
              final reply = jsonEncode({
                'type': 'host',
                'code': invite.code,
                'hosts': invite.candidates,
                'name': _myName,
              });
              socket.send(utf8.encode(reply), datagram.address, datagram.port);
            } catch (_) {}
          });
        })
        .catchError((_) {});
  }

  void _stopUdp() {
    _udp?.close();
    _udp = null;
  }

  Future<List<String>> _discover(String code) async {
    RawDatagramSocket? socket;
    StreamSubscription<RawSocketEvent>? sub;
    final completer = Completer<List<String>>();
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;
      final payload = utf8.encode(
        jsonEncode({'type': 'discover', 'code': code}),
      );
      final targets = <InternetAddress>{
        InternetAddress('255.255.255.255'),
        ...await _broadcastAddresses(),
      };
      sub = socket.listen((event) {
        if (event != RawSocketEvent.read || completer.isCompleted) return;
        final datagram = socket?.receive();
        if (datagram == null) return;
        try {
          final decoded = jsonDecode(utf8.decode(datagram.data));
          if (decoded is! Map ||
              decoded['type'] != 'host' ||
              _text(decoded['code']) != code) {
            return;
          }
          final hosts = decoded['hosts'];
          if (hosts is List && hosts.isNotEmpty) {
            completer.complete([
              for (final h in hosts)
                if ('$h'.trim().isNotEmpty) '$h',
            ]);
          }
        } catch (_) {}
      });
      for (final target in targets) {
        try {
          socket.send(payload, target, discoveryPort);
        } catch (_) {}
      }
      return await completer.future.timeout(const Duration(seconds: 3));
    } catch (_) {
      return const [];
    } finally {
      await sub?.cancel();
      socket?.close();
    }
  }

  Future<List<InternetAddress>> _broadcastAddresses() async {
    final out = <InternetAddress>[];
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final iface in interfaces) {
        for (final address in iface.addresses) {
          final parts = address.address.split('.');
          if (parts.length != 4) continue;
          final last = int.tryParse(parts[3]);
          if (last == null) continue;
          out.add(InternetAddress('${parts[0]}.${parts[1]}.${parts[2]}.255'));
        }
      }
    } catch (_) {}
    return out;
  }

  // ── 工具 ────────────────────────────────────────────────

  Future<List<String>> _candidates() async {
    final out = <String>[];
    if (debugLoopback) {
      if (_port > 0) out.add('127.0.0.1:$_port');
      return out;
    }
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      final scored = <(int, String)>[];
      for (final iface in interfaces) {
        final name = iface.name.toLowerCase();
        final preferred =
            name.contains('wlan') ||
            name.contains('wifi') ||
            name.contains('wlp') ||
            name.contains('ap');
        for (final address in iface.addresses) {
          if (address.isLoopback || address.isLinkLocal) continue;
          if (!_isPrivateV4(address.address)) continue;
          scored.add((preferred ? 0 : 1, '${address.address}:$_port'));
        }
      }
      scored.sort((a, b) => a.$1.compareTo(b.$1));
      for (final item in scored) {
        final value = item.$2;
        if (!out.contains(value)) out.add(value);
      }
    } catch (_) {}
    return out;
  }

  Map<String, Object?>? _inviteJson() {
    final invite = _invite;
    if (invite == null) return null;
    final left = invite.expiresAt.difference(DateTime.now()).inSeconds;
    if (left <= 0) return null;
    final hosts = invite.candidates.join(',');
    final deepLink =
        'antisit-couple://pair?code=${invite.code}&hosts=${Uri.encodeComponent(hosts)}';
    return {
      'code': invite.code,
      'expires_at': invite.expiresAt.toUtc().toIso8601String(),
      'expires_in': left,
      'deep_link': deepLink,
      'hosts': invite.candidates,
      'transport': 'lan',
    };
  }

  void _expireInviteIfNeeded() {
    final invite = _invite;
    if (invite == null) return;
    if (invite.expiresAt.isAfter(DateTime.now())) return;
    _invite = null;
    _stopUdp();
  }

  String _genCode() {
    final random = Random.secure();
    return List.generate(
      6,
      (_) => codeAlphabet[random.nextInt(codeAlphabet.length)],
    ).join();
  }

  (String, List<String>)? _parseJoin(Object? arg) {
    final raw = _text(
      arg is Map ? (arg['code'] ?? arg['payload']) : arg,
    ).trim();
    if (raw.isEmpty) return null;
    if (raw.startsWith('antisit-couple://') || raw.contains('code=')) {
      final uri = Uri.tryParse(raw);
      if (uri != null) {
        var code = _text(uri.queryParameters['code']).toUpperCase();
        code = code.replaceAll(RegExp(r'[\s\-]'), '');
        if (!codePattern.hasMatch(code)) return null;
        final hostsRaw = _text(uri.queryParameters['hosts']);
        final hosts = hostsRaw
            .split(',')
            .map((h) => h.trim())
            .where((h) => _splitHostPort(h) != null)
            .toList();
        return (code, hosts);
      }
    }
    final code = raw.toUpperCase().replaceAll(RegExp(r'[\s\-]'), '');
    if (!codePattern.hasMatch(code)) return null;
    return (code, const <String>[]);
  }

  (String, int)? _splitHostPort(String raw) {
    final text = raw.trim();
    final idx = text.lastIndexOf(':');
    if (idx <= 0) return null;
    final host = text.substring(0, idx).trim();
    final port = int.tryParse(text.substring(idx + 1));
    if (host.isEmpty || port == null || port <= 0 || port > 65535) return null;
    return (host, port);
  }

  bool _isPrivateV4(String raw) {
    final parts = raw.split('.');
    if (parts.length != 4) return false;
    final a = int.tryParse(parts[0]);
    final b = int.tryParse(parts[1]);
    if (a == null || b == null) return false;
    if (a == 10) return true;
    if (a == 172 && b >= 16 && b <= 31) return true;
    if (a == 192 && b == 168) return true;
    return false;
  }

  static String _text(Object? value) => value == null ? '' : '$value';

  static String _isoNow() => DateTime.now().toUtc().toIso8601String();

  static String? _isoFromMs(Object? value) {
    if (value is num && value > 0) {
      return DateTime.fromMillisecondsSinceEpoch(
        value.toInt(),
        isUtc: true,
      ).toIso8601String();
    }
    return null;
  }
}

class _Invite {
  const _Invite({
    required this.code,
    required this.expiresAt,
    required this.candidates,
  });

  final String code;
  final DateTime expiresAt;
  final List<String> candidates;
}
