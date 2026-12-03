import 'package:url_launcher/url_launcher.dart';

import 'ext_text.dart';

/// 拓展跳转到外部应用（ctx.app.openExternal / openMiniProgram）。
///
/// 这里只做两件事：把参数拼成合法的 URI、交给系统解析；真正拉起哪个 App
/// 由系统决定。拓展拿不到包名 / 组件名，也不能绕过用户在系统层的选择。
class ExtAppLaunch {
  ExtAppLaunch._();

  /// 测试注入点：替身「打开链接」（不碰平台通道）；返回 false = 系统没有应用能处理。
  static Future<bool> Function(Uri uri)? debugLaunch;

  /// 不允许从拓展页直接打开的 scheme：本机文件 / 应用私有内容 / 内联脚本，
  /// 以及 intent:（能带 extras 启动任意组件，等于绕过“只跳链接”的边界）。
  static const Set<String> _blockedSchemes = {
    'file',
    'content',
    'javascript',
    'data',
    'blob',
    'about',
    'chrome',
    'intent',
    'ws',
    'wss',
    'ftp',
    'ftps',
  };

  static final RegExp _schemePattern = RegExp(r'^[a-z][a-z0-9+.-]{1,31}$');
  static final RegExp _appIdPattern = RegExp(r'^wx[0-9A-Za-z]{16}$');

  /// 打开任意链接 / Deep Link：https、http 或已安装应用的 scheme。
  static Future<Map<String, Object?>> openExternal(Object? args) async {
    if (args is! Map) throw ArgumentError(etx('ext.bridge.openArgs'));
    final raw = '${args['url'] ?? ''}'.trim();
    final uri = _parseExternal(raw);
    final ok = await _launch(uri);
    if (!ok) {
      throw ArgumentError(etx('ext.bridge.openFailed', [uri.scheme]));
    }
    return {'ok': true, 'url': uri.toString()};
  }

  /// 打开微信小程序。
  ///
  /// 两种入参：
  /// - scheme：服务端生成的加密 URL Scheme 或完整明文 Scheme；
  /// - appid + path（+ query / envVersion）：在本地拼明文 URL Scheme。
  ///
  /// 部分 Android 机型不认直接拉起的 weixin://（微信官方文档也建议走 H5 中转），
  /// 所以允许再传 urlLink（https://wxaurl.cn/...）作为兜底：scheme 拉不起来时
  /// 用系统浏览器打开它，由微信的落地页完成跳转。
  static Future<Map<String, Object?>> openMiniProgram(Object? args) async {
    if (args is! Map) throw ArgumentError(etx('ext.bridge.miniProgramArgs'));
    final rawScheme = '${args['scheme'] ?? ''}'.trim();
    final appid = '${args['appid'] ?? ''}'.trim();
    final path = '${args['path'] ?? ''}'.trim();
    final query = '${args['query'] ?? ''}'.trim();
    final envVersion = '${args['envVersion'] ?? ''}'.trim();
    final rawLink = '${args['urlLink'] ?? ''}'.trim();

    final link = _urlLink(rawLink);
    if (rawScheme.isEmpty && (appid.isEmpty || path.isEmpty)) {
      // 只给 URL Link 也放行：它本身就是微信生成的小程序链接，交给浏览器落地页打开。
      if (link != null && await _launch(link)) {
        return {'ok': true, 'mode': 'urlLink', 'url': link.toString()};
      }
      throw ArgumentError(etx('ext.bridge.miniProgramArgs'));
    }
    final scheme = rawScheme.isNotEmpty
        ? _miniProgramScheme(rawScheme)
        : _buildMiniProgramScheme(
            appid: appid,
            path: path,
            query: query,
            envVersion: envVersion,
          );

    var launched = false;
    try {
      launched = await _launch(Uri.parse(scheme));
    } catch (_) {
      launched = false;
    }
    if (launched) {
      return {'ok': true, 'mode': 'scheme', 'scheme': scheme};
    }
    if (link != null) {
      final ok = await _launch(link);
      if (ok) {
        return {'ok': true, 'mode': 'urlLink', 'url': link.toString()};
      }
    }
    throw ArgumentError(etx('ext.bridge.miniProgramFailed'));
  }

  /// 校验并返回一个可交给系统打开的外部 URI。
  static Uri _parseExternal(String raw) {
    if (raw.isEmpty) throw ArgumentError(etx('ext.bridge.openArgs'));
    if (raw.length > 2048) throw ArgumentError(etx('ext.bridge.openTooLong'));
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.scheme.isEmpty) {
      throw ArgumentError(etx('ext.bridge.badUrl'));
    }
    final scheme = uri.scheme.toLowerCase();
    if (_blockedSchemes.contains(scheme)) {
      throw ArgumentError(etx('ext.bridge.blockedScheme', [scheme]));
    }
    if (scheme == 'http' || scheme == 'https') {
      if (uri.host.isEmpty) throw ArgumentError(etx('ext.bridge.badUrl'));
      return uri;
    }
    if (!_schemePattern.hasMatch(scheme)) {
      throw ArgumentError(etx('ext.bridge.badUrl'));
    }
    return uri;
  }

  /// 加密 / 明文 URL Scheme 必须以 weixin://dl/business/ 开头。
  static String _miniProgramScheme(String raw) {
    final uri = Uri.tryParse(raw);
    if (uri == null ||
        uri.scheme.toLowerCase() != 'weixin' ||
        uri.host != 'dl' ||
        !uri.path.startsWith('/business/')) {
      throw ArgumentError(etx('ext.bridge.badMiniProgramScheme'));
    }
    return raw;
  }

  /// 按微信「明文 URL Scheme」格式拼链接：
  /// weixin://dl/business/?appid=…&path=…&query=…&env_version=…
  static String _buildMiniProgramScheme({
    required String appid,
    required String path,
    required String query,
    required String envVersion,
  }) {
    if (!_appIdPattern.hasMatch(appid)) {
      throw ArgumentError(etx('ext.bridge.badAppId'));
    }
    var p = path;
    while (p.startsWith('/')) {
      p = p.substring(1);
    }
    if (p.isEmpty) throw ArgumentError(etx('ext.bridge.badMiniProgramPath'));
    if (query.length > 512) {
      throw ArgumentError(etx('ext.bridge.miniProgramQueryTooLong'));
    }
    var env = envVersion;
    if (env.isNotEmpty &&
        env != 'release' &&
        env != 'trial' &&
        env != 'develop') {
      throw ArgumentError(etx('ext.bridge.badMiniProgramEnv'));
    }
    if (env.isEmpty) env = 'release';
    final parts = <String>[
      'appid=${Uri.encodeComponent(appid)}',
      'path=${Uri.encodeComponent(p)}',
      if (query.isNotEmpty) 'query=${Uri.encodeComponent(query)}',
      'env_version=${Uri.encodeComponent(env)}',
    ];
    return 'weixin://dl/business/?${parts.join('&')}';
  }

  static Uri? _urlLink(String raw) {
    if (raw.isEmpty) return null;
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return null;
    return uri;
  }

  static Future<bool> _launch(Uri uri) async {
    final fake = debugLaunch;
    if (fake != null) return fake(uri);
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }
}
