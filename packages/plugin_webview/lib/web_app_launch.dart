import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'webview_policy.dart';

/// 把网页里的应用 scheme（支付宝 / 微信 / 云闪付 / tel / mailto …）交给系统。
///
/// WebView 自己不认非 http(s) 方案，只会 `ERR_UNKNOWN_URL_SCHEME`。Android 走原生
/// `antisit/app_launch`（ACTION_VIEW + CATEGORY_BROWSABLE + 已知包名；`intent://` 用
/// `Intent.parseUri`），拿不到通道时（测试、桌面、其它平台）退回 url_launcher，
/// `intent://` 则先还原成 scheme URL 再打开。
class WebAppLaunch {
  WebAppLaunch._();

  static const MethodChannel _channel = MethodChannel('antisit/app_launch');

  /// 测试注入点：替身「打开链接」，不碰平台通道。
  static Future<bool> Function(String url)? debugLaunch;

  /// [url] 原样交给系统：http(s) 走浏览器，应用 scheme 走对应的 App，`intent://` 由原生解析。
  static Future<bool> open(String url) async {
    final raw = url.trim();
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.scheme.isEmpty) return false;
    final scheme = uri.scheme.toLowerCase();
    if (scheme == 'http' || scheme == 'https') return _launchExternal(uri);

    final fake = debugLaunch;
    if (fake != null) return fake(raw);

    try {
      // 原生说打不开就是真打不开（没装 App / intent 解析失败）：
      // 再让 url_launcher 试一次只会多弹一次系统解析。
      return await _channel.invokeMethod<bool>('open', {'url': raw}) == true;
    } on MissingPluginException {
      // 没有原生桥（测试 / 桌面 / iOS）：走下面的 url_launcher 兜底。
    } on PlatformException {
      // 通道出错也按「没有原生桥」处理。
    }

    final target = scheme == 'intent' ? schemeUrlFromIntent(raw) : raw;
    if (target == null) return false;
    final parsed = Uri.tryParse(target);
    if (parsed == null) return false;
    return _launchExternal(parsed);
  }

  static Future<bool> _launchExternal(Uri uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }
}
