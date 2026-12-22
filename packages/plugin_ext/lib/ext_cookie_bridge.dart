/// 通用登录页读取 Cookie 的通道（Android `CookieManager`）。
///
/// 只给 `ctx.login.open` 用：拓展声明要哪些域，登录完成后原样拿回这些域的 Cookie。
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'ext_text.dart';

class ExtCookieBridge {
  static const MethodChannel _channel = MethodChannel('antisit/cookies');

  static bool get supported => defaultTargetPlatform == TargetPlatform.android;

  static Future<Map<String, String>> read(List<String> urls) async {
    if (!supported) {
      throw UnsupportedError(etx('ext.consent.api.androidOnly'));
    }
    final raw = await _channel.invokeMethod<Map<Object?, Object?>>('get', {
      'urls': urls,
    });
    final out = <String, String>{};
    if (raw != null) {
      raw.forEach((key, value) {
        if (key == null) return;
        out['$key'] = value == null ? '' : '$value';
      });
    }
    return out;
  }

  static Future<void> clear() async {
    if (!supported) return;
    await _channel.invokeMethod<Object?>('clear');
  }

  /// 只清这些域的 Cookie 与按 origin 的 WebStorage（`login.clear` 用）。
  ///
  /// `ok=false` 表示还有该域读得到的 Cookie；`needsFullClear=true` 表示按域没清干净，
  /// 需要宿主明确询问用户后才能清空整个 WebView 数据；`scoped=false` 只在真的做了
  /// 全局清理（用户确认后的 removeAll，或旧版原生兜底）时为 false。
  static Future<({bool ok, bool scoped, bool needsFullClear})> remove(
    List<String> urls,
  ) async {
    if (!supported) {
      throw UnsupportedError(etx('ext.consent.api.androidOnly'));
    }
    final raw = await _channel.invokeMethod<Map<Object?, Object?>>('remove', {
      'urls': urls,
    });
    return (
      ok: raw?['ok'] == true,
      scoped: raw?['scoped'] != false,
      needsFullClear: raw?['needsFullClear'] == true,
    );
  }

  /// 仅在宿主弹窗获得用户确认后调用：清空本机所有 WebView 的 Cookie 与 WebStorage。
  static Future<({bool ok, bool scoped})> removeAll([
    List<String> urls = const [],
  ]) async {
    if (!supported) {
      throw UnsupportedError(etx('ext.consent.api.androidOnly'));
    }
    final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
      'removeAll',
      {'urls': urls},
    );
    return (ok: raw?['ok'] == true, scoped: raw?['scoped'] != false);
  }

  /// 把各域的 `a=1; b=2` 按 [order] 从宽到窄合并；同名后写覆盖先写。
  static String mergeHeaders(Map<String, String> byUrl, List<String> order) {
    final merged = <String, String>{};
    for (final url in order) {
      final raw = byUrl[url] ?? '';
      for (final part in raw.split(';')) {
        final index = part.indexOf('=');
        if (index <= 0) continue;
        final name = part.substring(0, index).trim();
        final value = part.substring(index + 1).trim();
        if (name.isEmpty) continue;
        merged[name] = value;
      }
    }
    return merged.entries
        .map((entry) => '${entry.key}=${entry.value}')
        .join('; ');
  }

  /// 一个主机名可能要删的域，从最长到最短（至少保留两级）。
  ///
  /// 学习通的登录态多是**父域 Cookie**（`Domain=.chaoxing.com`），只删 host-only
  /// 删不掉，所以按父域逐个下发；原生侧 `CookieBridge.removeCookies` 用同一套候选。
  static List<String> domainCandidates(String host) {
    final parts = host
        .trim()
        .toLowerCase()
        .split('.')
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.length < 2) return [parts.join('.')];
    return [
      for (var i = 0; i <= parts.length - 2; i++) parts.sublist(i).join('.'),
    ];
  }
}
