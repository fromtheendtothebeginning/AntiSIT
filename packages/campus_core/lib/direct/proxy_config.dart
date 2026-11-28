/// 校园网出口配置：直连（空）、HTTP(S) 代理或 SOCKS5 代理。
///
/// 用户可在「连接设置 → 代理服务器」里填任意一种；服务器隧道建好后下发的
/// socks / http 端口也按同一套配置使用。
enum CampusProxyKind { http, socks5 }

class CampusProxyConfig {
  const CampusProxyConfig({
    required this.kind,
    required this.host,
    required this.port,
    this.username = '',
    this.password = '',
  });

  final CampusProxyKind kind;
  final String host;
  final int port;
  final String username;
  final String password;

  bool get isSocks => kind == CampusProxyKind.socks5;
  bool get hasAuth => username.isNotEmpty;

  /// 回显用：`socks5://user:pass@host:port` / `http://host:port`。
  String get url {
    final scheme = isSocks ? 'socks5' : 'http';
    final auth = Uri.encodeComponent(username);
    final pwd = password.isEmpty ? '' : ':${Uri.encodeComponent(password)}';
    final at = hasAuth ? '$auth$pwd@' : '';
    return '$scheme://$at$host:$port';
  }

  /// 标签：设置页副标题用。
  String get label => isSocks ? 'SOCKS5 代理' : 'HTTP(S) 代理';

  /// WebView 只能挂 HTTP(S) 代理（Android ProxyConfig 不支持 SOCKS）。
  String get webViewProxy => isSocks ? '' : 'http://$host:$port';

  /// Dart HttpClient 的 findProxy 串。
  String get findProxy => 'PROXY $host:$port';

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'host': host,
    'port': port,
    'username': username,
    'password': password,
  };

  static CampusProxyConfig? fromJson(Object? j) {
    if (j is! Map) return null;
    final host = '${j['host'] ?? ''}'.trim();
    final port = j['port'];
    if (host.isEmpty || port is! num || port <= 0 || port > 65535) return null;
    return CampusProxyConfig(
      kind: j['kind'] == 'socks5'
          ? CampusProxyKind.socks5
          : CampusProxyKind.http,
      host: host,
      port: port.toInt(),
      username: '${j['username'] ?? ''}',
      password: '${j['password'] ?? ''}',
    );
  }

  /// 解析用户输入：`host:port` / `http://host:port` / `https://host:port` /
  /// `socks5://host:port` / `socks://user:pass@host:port`（未写 scheme 按 HTTP 代理）。
  /// 空串返回 null（表示不使用代理）；格式不对抛 [FormatException]。
  static CampusProxyConfig? parse(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return null;
    final scheme = RegExp(
      r'^([a-z0-9]+)://',
      caseSensitive: false,
    ).firstMatch(s);
    var rest = scheme == null ? s : s.substring(scheme.end);
    final proto = (scheme?.group(1) ?? 'http').toLowerCase();
    if (!const [
      'http',
      'https',
      'socks',
      'socks5',
      'socks5h',
    ].contains(proto)) {
      throw FormatException('代理协议只支持 http(s) 或 socks5');
    }
    rest = rest.split('/').first;
    var user = '';
    var pass = '';
    final at = rest.lastIndexOf('@');
    if (at > 0) {
      final info = rest.substring(0, at);
      rest = rest.substring(at + 1);
      final colon = info.indexOf(':');
      user = Uri.decodeComponent(colon < 0 ? info : info.substring(0, colon));
      pass = colon < 0 ? '' : Uri.decodeComponent(info.substring(colon + 1));
    }
    final colon = rest.lastIndexOf(':');
    if (colon <= 0) throw const FormatException('代理地址要带端口，如 host:1080');
    final host = rest.substring(0, colon).trim();
    final port = int.tryParse(rest.substring(colon + 1).trim()) ?? 0;
    if (host.isEmpty) throw const FormatException('代理地址缺少主机名');
    if (port <= 0 || port > 65535) throw const FormatException('代理端口不正确');
    return CampusProxyConfig(
      kind: proto.startsWith('socks')
          ? CampusProxyKind.socks5
          : CampusProxyKind.http,
      host: host,
      port: port,
      username: user,
      password: pass,
    );
  }
}
