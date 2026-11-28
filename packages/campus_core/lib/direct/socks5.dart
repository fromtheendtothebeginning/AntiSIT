import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'proxy_config.dart';
import 'tunnel.dart';

/// 经 SOCKS5 代理（RFC 1928 / 1929）连到目标主机，返回**裸 TCP**（TLS 由调用方加）。
///
/// Dart 的 HttpClient 只会打 HTTP 代理的 CONNECT，认不出 SOCKS5，所以 SOCKS5 出口
/// 由这里自己协商；目标域名交给代理远端解析（socks5h 语义），校园内网域名不要求本机可解析。
///
/// 返回时订阅处于 pause 状态：https 交给 [SecureSocket.secure] 接管（它会内部 detach），
/// 明文 http 请改用 [connectViaSocks5Socket]，拿一个可以继续 listen 的包装。
Future<Socket> connectViaSocks5(
  CampusProxyConfig proxy,
  String targetHost,
  int targetPort, {
  Duration timeout = const Duration(seconds: 25),
}) async {
  final reader = await _negotiate(proxy, targetHost, targetPort, timeout);
  return reader.raw;
}

/// 同上，但返回可直接 listen 的 Socket（明文 http 走 connectionFactory 用）。
Future<Socket> connectViaSocks5Socket(
  CampusProxyConfig proxy,
  String targetHost,
  int targetPort, {
  Duration timeout = const Duration(seconds: 25),
}) async {
  final reader = await _negotiate(proxy, targetHost, targetPort, timeout);
  return reader.takeOver();
}

Future<_ProxyReader> _negotiate(
  CampusProxyConfig proxy,
  String targetHost,
  int targetPort,
  Duration timeout,
) async {
  final socket = await connectDirect(proxy.host, proxy.port, timeout: timeout);
  final reader = _ProxyReader(socket, 'SOCKS5 代理 ${proxy.host}:${proxy.port}');
  try {
    socket.add([
      0x05,
      proxy.hasAuth ? 0x02 : 0x01,
      0x00,
      if (proxy.hasAuth) 0x02,
    ]);
    await socket.flush();
    final hello = await reader.read(2).timeout(timeout);
    if (hello[0] != 0x05) throw const TunnelException('目标不是 SOCKS5 代理');
    final method = hello[1];
    if (method == 0xff) throw const TunnelException('SOCKS5 代理不接受当前认证方式');
    if (method == 0x02) {
      final user = utf8.encode(proxy.username);
      final pwd = utf8.encode(proxy.password);
      socket.add([
        0x01,
        user.length > 255 ? 255 : user.length,
        ...user.take(255),
        pwd.length > 255 ? 255 : pwd.length,
        ...pwd.take(255),
      ]);
      await socket.flush();
      final auth = await reader.read(2).timeout(timeout);
      if (auth[1] != 0x00) throw const TunnelException('SOCKS5 代理账号或密码错误');
    } else if (method != 0x00) {
      throw const TunnelException('SOCKS5 代理要求不支持的认证方式');
    }
    final host = utf8.encode(targetHost);
    socket.add([
      0x05,
      0x01, // CONNECT
      0x00,
      0x03, // 域名交给代理解析
      host.length > 255 ? 255 : host.length,
      ...host.take(255),
      (targetPort >> 8) & 0xff,
      targetPort & 0xff,
    ]);
    await socket.flush();
    final reply = await reader.read(4).timeout(timeout);
    if (reply[0] != 0x05) throw const TunnelException('SOCKS5 代理应答不符合协议');
    switch (reply[1]) {
      case 0x00:
        break;
      case 0x03:
        throw TunnelException('SOCKS5 代理：网络不可达（$targetHost）');
      case 0x04:
        throw TunnelException('SOCKS5 代理：主机不可达（$targetHost）');
      case 0x05:
        throw TunnelException('SOCKS5 代理：目标拒绝连接（$targetHost:$targetPort）');
      case 0x06:
        throw const TunnelException('SOCKS5 代理：转发超时');
      case 0x07:
        throw const TunnelException('SOCKS5 代理不支持 CONNECT 命令');
      case 0x08:
        throw TunnelException('SOCKS5 代理无法解析域名：$targetHost');
      default:
        throw TunnelException('SOCKS5 代理拒绝连接（码 ${reply[1]}）');
    }
    // BND.ADDR + BND.PORT：IPv4 4+2、IPv6 16+2、域名 1+n+2
    switch (reply[3]) {
      case 0x01:
        await reader.read(6).timeout(timeout);
        break;
      case 0x04:
        await reader.read(18).timeout(timeout);
        break;
      case 0x03:
        final len = await reader.read(1).timeout(timeout);
        await reader.read(len[0] + 2).timeout(timeout);
        break;
      default:
        throw const TunnelException('SOCKS5 代理应答地址类型不对');
    }
    reader.pause();
    return reader;
  } catch (e) {
    reader.dispose();
    socket.destroy();
    if (e is TunnelException) rethrow;
    if (e is TimeoutException) {
      throw TunnelException('经 SOCKS5 代理 (${proxy.host}:${proxy.port}) 建隧道超时');
    }
    throw TunnelException('经 SOCKS5 代理建隧道失败：$e');
  }
}

/// 在 socket 上按字节读数：代理应答是小段二进制，靠排队拼齐。
class _ProxyReader {
  _ProxyReader(this.raw, this.tag) {
    reading = true;
    _sub = raw.listen(
      (d) {
        _pending.add(d);
        _wake();
      },
      onError: (Object e, StackTrace st) {
        _fail = TunnelException('$tag 连接中断：$e');
        _wake();
      },
      onDone: () {
        _fail ??= const TunnelException('代理提前关闭了连接');
        _wake();
      },
    );
  }

  final Socket raw;
  final String tag;
  late final StreamSubscription<Uint8List> _sub;
  final List<Uint8List> _pending = [];
  Completer<void>? _waiter;
  TunnelException? _fail;

  /// 是否还在「读代理应答」阶段（false = 已交给上层）。
  bool reading = false;

  void _wake() {
    final w = _waiter;
    if (w != null && !w.isCompleted) {
      _waiter = null;
      w.complete();
    }
  }

  Future<Uint8List> read(int count) async {
    final out = BytesBuilder(copy: true);
    while (out.length < count) {
      if (_pending.isEmpty) {
        if (_fail != null) throw _fail!;
        final w = Completer<void>();
        _waiter = w;
        await w.future;
        continue;
      }
      var left = count - out.length;
      while (left > 0 && _pending.isNotEmpty) {
        final chunk = _pending.first;
        final take = chunk.length <= left ? chunk.length : left;
        out.add(chunk.sublist(0, take));
        if (take == chunk.length) {
          _pending.removeAt(0);
        } else {
          _pending[0] = chunk.sublist(take);
        }
        left -= take;
      }
    }
    return out.toBytes();
  }

  /// 握手完成：暂停订阅，交给 TLS 或上层（见 [takeOver]）。
  void pause() => _sub.pause();

  /// 握手完成：把剩余字节与后续数据转给一个可 listen 的 Socket。
  ///
  /// 这里不能 cancel 订阅再重新 listen：Dart 的 Socket 只能 listen 一次。
  /// 做法是把正在用的订阅交给封装 Socket，它一被 listen 就 resume。
  Socket takeOver() {
    final incoming = StreamController<Uint8List>.broadcast();
    for (final chunk in _pending) {
      incoming.add(chunk);
    }
    _pending.clear();
    _sub
      ..onData(incoming.add)
      ..onError((Object e, StackTrace st) => incoming.addError(e, st))
      ..onDone(incoming.close)
      ..resume();
    return _DetachedProxySocket(raw, incoming.stream, _sub);
  }

  void dispose() {
    _sub.cancel().catchError((Object _) {});
  }
}

/// 把「已经握手好的 socket + 后续数据流」包成一个可 listen 的 Socket。
///
/// Dart 没有公开的「分离 Socket」API（SDK 内部用同构的 _DetachedSocket），
/// 这里照它的做法自己实现一份：写操作全部转发，读走注入的流。
class _DetachedProxySocket extends Stream<Uint8List> implements Socket {
  _DetachedProxySocket(this._socket, this._incoming, this._subscription);

  final Socket _socket;
  final Stream<Uint8List> _incoming;

  /// 原 socket 上的订阅：listen 时恢复，pause / cancel 跟着转发。
  final StreamSubscription<Uint8List> _subscription;

  @override
  StreamSubscription<Uint8List> listen(
    void Function(Uint8List event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    _subscription.resume();
    return _incoming.listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }

  @override
  Encoding get encoding => _socket.encoding;

  @override
  set encoding(Encoding value) => _socket.encoding = value;

  @override
  void write(Object? obj) => _socket.write(obj);

  @override
  void writeln([Object? obj = '']) => _socket.writeln(obj);

  @override
  void writeCharCode(int charCode) => _socket.writeCharCode(charCode);

  @override
  void writeAll(Iterable objects, [String separator = '']) =>
      _socket.writeAll(objects, separator);

  @override
  void add(List<int> bytes) => _socket.add(bytes);

  @override
  void addError(Object error, [StackTrace? stackTrace]) =>
      _socket.addError(error, stackTrace);

  @override
  Future addStream(Stream<List<int>> stream) => _socket.addStream(stream);

  @override
  void destroy() => _socket.destroy();

  @override
  Future flush() => _socket.flush();

  @override
  Future close() => _socket.close();

  @override
  Future get done => _socket.done;

  @override
  int get port => _socket.port;

  @override
  InternetAddress get address => _socket.address;

  @override
  InternetAddress get remoteAddress => _socket.remoteAddress;

  @override
  int get remotePort => _socket.remotePort;

  @override
  bool setOption(SocketOption option, bool enabled) =>
      _socket.setOption(option, enabled);

  @override
  Uint8List getRawOption(RawSocketOption option) =>
      _socket.getRawOption(option);

  @override
  void setRawOption(RawSocketOption option) => _socket.setRawOption(option);
}
