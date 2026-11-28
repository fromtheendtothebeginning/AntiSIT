import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';

/// 最小 SOCKS5 代理（RFC 1928 / 1929）：接受 CONNECT 后把流量原样转发到目标服务。
/// 用来验证 App 自实现的 SOCKS5 出口（Dart 的 HttpClient 认不出 SOCKS5）。
class _FakeSocks5 {
  _FakeSocks5(this.server, {this.requireAuth = false});

  final ServerSocket server;
  final bool requireAuth;
  final List<String> log = <String>[];

  static Future<_FakeSocks5> start({bool requireAuth = false}) async {
    final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final fake = _FakeSocks5(s, requireAuth: requireAuth);
    s.listen(fake._serve);
    return fake;
  }

  Future<void> _serve(Socket client) async {
    final reader = _ByteReader(client);
    try {
      final hello = await reader.read(2);
      if (hello[0] != 0x05) return;
      final methods = await reader.read(hello[1]);
      if (requireAuth) {
        if (!methods.contains(0x02)) {
          client.add([0x05, 0xff]);
          return;
        }
        client.add([0x05, 0x02]);
        final auth = await reader.read(2);
        final user = utf8.decode(await reader.read(auth[1]));
        final plen = (await reader.read(1))[0];
        final pass = utf8.decode(await reader.read(plen));
        log.add('auth $user:$pass');
        if (user != 'me' || pass != 'secret') {
          client.add([0x01, 0x01]);
          return;
        }
        client.add([0x01, 0x00]);
      } else {
        client.add([0x05, 0x00]);
      }
      final req = await reader.read(4);
      final atyp = req[3];
      String host;
      if (atyp == 0x01) {
        host = (await reader.read(4)).join('.');
      } else if (atyp == 0x03) {
        final n = (await reader.read(1))[0];
        host = utf8.decode(await reader.read(n));
      } else {
        host = (await reader.read(16)).join(':');
      }
      final pb = await reader.read(2);
      final port = (pb[0] << 8) | pb[1];
      log.add('connect $host:$port');
      try {
        final target = await Socket.connect(
          host,
          port,
          timeout: const Duration(seconds: 5),
        );
        client.add([0x05, 0x00, 0x00, 0x01, 0, 0, 0, 0, 0, 0]);
        target.listen(
          client.add,
          onDone: () => client.destroy(),
          onError: (_) => client.destroy(),
        );
        // client 的读取订阅在 _ByteReader 里已经占用，这里把后续字节转给目标
        reader.onData = target.add;
        reader.onDone = target.destroy;
        reader.release();
      } catch (e) {
        log.add('fail $host:$port $e');
        client.add([0x05, 0x05, 0x00, 0x01, 0, 0, 0, 0, 0, 0]);
      }
    } catch (_) {
      client.destroy();
    }
  }

  Future<void> close() => server.close();
}

/// 按字节读 socket：把到达的数据排队，凑够就返回。
class _ByteReader {
  _ByteReader(Socket socket) {
    socket.listen(
      (d) {
        final cb = onData;
        if (cb != null) {
          cb(d);
          return;
        }
        _buf.addAll(d);
        _wake();
      },
      onDone: () {
        _done = true;
        _wake();
      },
      onError: (_) {
        _done = true;
        _wake();
      },
    );
  }

  final List<int> _buf = [];
  Completer<void>? _waiter;
  bool _done = false;

  /// 握手结束后，后续字节转给目标服务。
  void Function(Uint8List chunk)? onData;
  void Function()? onDone;

  /// 结束「读应答」阶段，之后到达的字节直接交给 [onData]。
  void release() {
    if (_buf.isNotEmpty) onData?.call(Uint8List.fromList(List.of(_buf)));
    _buf.clear();
  }

  void _wake() {
    final w = _waiter;
    if (w != null && !w.isCompleted) {
      _waiter = null;
      w.complete();
    }
  }

  Future<Uint8List> read(int n) async {
    while (_buf.length < n) {
      if (_done) throw StateError('连接提前关闭');
      final w = Completer<void>();
      _waiter = w;
      await w.future;
    }
    final out = Uint8List.fromList(_buf.sublist(0, n));
    _buf.removeRange(0, n);
    return out;
  }
}

/// 目标服务：收到一行就回一行（验证代理把流量原样转发）。
Future<(ServerSocket, int)> startEcho() async {
  final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  s.listen((c) {
    c.listen((d) => c.add(d), onDone: c.destroy);
  });
  return (s, s.port);
}

void main() {
  late _FakeSocks5 fake;
  late ServerSocket echo;
  late int echoPort;
  late CampusProxyConfig proxy;

  setUp(() async {
    HttpOverrides.global = null;
    fake = await _FakeSocks5.start();
    final e = await startEcho();
    echo = e.$1;
    echoPort = e.$2;
    proxy = CampusProxyConfig(
      kind: CampusProxyKind.socks5,
      host: '127.0.0.1',
      port: fake.server.port,
    );
  });

  tearDown(() async {
    await fake.close();
    await echo.close();
  });

  test('SOCKS5 出口：协商到目标主机，数据原样往返', () async {
    final socket = await connectViaSocks5Socket(proxy, '127.0.0.1', echoPort);
    socket.add(utf8.encode('ping'));
    await socket.flush();
    final got = Completer<String>();
    socket.listen((d) {
      if (!got.isCompleted) got.complete(utf8.decode(d));
    });
    expect(
      await got.future.timeout(const Duration(seconds: 5)),
      'ping',
      reason: 'SOCKS5 代理日志：${fake.log}',
    );
    socket.destroy();
    expect(fake.log, contains('connect 127.0.0.1:$echoPort'));
  });

  test('带账号密码：先做用户名密码认证再 CONNECT', () async {
    await fake.close();
    fake = await _FakeSocks5.start(requireAuth: true);
    final auth = CampusProxyConfig(
      kind: CampusProxyKind.socks5,
      host: '127.0.0.1',
      port: fake.server.port,
      username: 'me',
      password: 'secret',
    );
    final socket = await connectViaSocks5Socket(auth, '127.0.0.1', echoPort);
    socket.destroy();
    expect(fake.log.first, 'auth me:secret');
  });

  test('代理拒绝连接：抛 TunnelException 而不是挂着', () async {
    // 指向一个没人监听的本机端口：CONNECT 会被回「拒绝」
    final dead = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final deadPort = dead.port;
    await dead.close();
    await expectLater(
      connectViaSocks5(proxy, '127.0.0.1', deadPort),
      throwsA(isA<TunnelException>()),
    );
  });
}
