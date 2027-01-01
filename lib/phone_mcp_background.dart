import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Android 前台保活与通知权限的薄封装（通道 `antisit/phone_mcp_background`）。
///
/// 只负责让系统在 App 切到后台后继续保留进程，并在用户从通知停止时回调；
/// MCP 服务本身仍由 [PhoneMcp] 在 Dart 侧运行。
class PhoneMcpBackground {
  PhoneMcpBackground._();

  static const MethodChannel _channel = MethodChannel(
    'antisit/phone_mcp_background',
  );
  static VoidCallback? _onStopRequested;

  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static void attach(VoidCallback onStopRequested) {
    _onStopRequested = onStopRequested;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'stopRequested') {
        _onStopRequested?.call();
        return true;
      }
      return null;
    });
  }

  static void detach(VoidCallback onStopRequested) {
    if (_onStopRequested != onStopRequested) return;
    _onStopRequested = null;
    _channel.setMethodCallHandler(null);
  }

  /// Android 13+ 申请通知权限；低版本或已授权返回 true。
  static Future<bool> ensureNotificationPermission() async {
    final granted = await _channel.invokeMethod<bool>(
      'ensureNotificationPermission',
    );
    return granted ?? false;
  }

  /// 启动常驻通知的前台服务。失败时抛出 PlatformException，由页面关闭已启动的服务。
  static Future<void> start({required DateTime expiresAt}) async {
    await _channel.invokeMethod<bool>('start', {
      'expiresAtMs': expiresAt.millisecondsSinceEpoch,
    });
  }

  /// 停止前台服务。清理路径不向上抛错，避免影响本地服务关闭。
  static Future<void> stop() async {
    try {
      await _channel.invokeMethod<bool>('stop');
    } catch (_) {}
  }
}
