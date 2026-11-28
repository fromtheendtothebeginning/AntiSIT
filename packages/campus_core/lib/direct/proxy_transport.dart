import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import 'proxy_config.dart';
import 'socks5.dart';
import 'tunnel.dart';

/// 给 [io] 挂上校园网出口代理，返回可直接交给 http 包的客户端。
///
/// - HTTP(S) 代理：用 Dart 自带的 findProxy（https 由它自己打 CONNECT）；
/// - SOCKS5：Dart 只认 HTTP 代理，换成 connectionFactory 自己协商、https 自己加 TLS，
///   findProxy 置 DIRECT 避免再叠一层。[acceptBadCert] 决定自签证书是否放行。
http.Client campusClient(
  HttpClient io,
  CampusProxyConfig? proxy, {
  bool acceptBadCert = false,
}) {
  if (proxy != null) {
    if (proxy.isSocks) {
      io
        ..findProxy = ((_) => 'DIRECT')
        ..connectionFactory = (uri, host, port) {
          final targetHost = host ?? uri.host;
          final targetPort = port ?? uri.port;
          final future = () async {
            if (!uri.isScheme('https')) {
              return connectViaSocks5Socket(proxy, targetHost, targetPort);
            }
            final socket = await connectViaSocks5(
              proxy,
              targetHost,
              targetPort,
            );
            return await SecureSocket.secure(
              socket,
              host: targetHost,
              onBadCertificate: (_) => acceptBadCert,
            ).timeout(const Duration(seconds: 20));
          }();
          return Future.value(ConnectionTask.fromSocket<Socket>(future, () {}));
        };
    } else {
      io.findProxy = (_) => proxy.findProxy;
    }
  }
  return IOClient(io);
}

/// 连到校园内网的某个主机：有代理走代理（HTTP(S) 打 CONNECT / SOCKS5 自己协商），
/// 没有代理直连。给自实现 HTTP/1.1 的调用方（如评教）用。
Future<Socket> connectCampus(
  CampusProxyConfig? proxy,
  String host,
  int port, {
  Duration timeout = const Duration(seconds: 25),
}) async {
  if (proxy == null) return connectDirect(host, port, timeout: timeout);
  if (proxy.isSocks) {
    return connectViaSocks5Socket(proxy, host, port, timeout: timeout);
  }
  return connectViaProxy(proxy.url, host, port, timeout: timeout);
}
