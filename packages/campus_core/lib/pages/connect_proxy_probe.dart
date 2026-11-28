import 'dart:io';

import '../direct/proxy_config.dart';
import '../direct/socks5.dart';

/// 探一次代理是否可用。HTTP(S) 代理只验证代理主机可达（它放不放行校园网要看真正的
/// 数据请求），SOCKS5 则真的让代理去连一次教务域名，能连通才算可用。
Future<String> probeCampusProxy(
  String raw, {
  String target = 'jwxt.sit.edu.cn',
  int port = 443,
}) async {
  final proxy = CampusProxyConfig.parse(raw);
  if (proxy == null) return '没填代理：将按设备当前网络直连';
  if (proxy.isSocks) {
    final tunnel = await connectViaSocks5(
      proxy,
      target,
      port,
    ).timeout(const Duration(seconds: 20));
    tunnel.destroy();
    return 'SOCKS5 代理可用：已经代理连上 $target';
  }
  final socket = await Socket.connect(
    proxy.host,
    proxy.port,
    timeout: const Duration(seconds: 15),
  );
  socket.destroy();
  return '代理可达：${proxy.host}:${proxy.port}';
}
