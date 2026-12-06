import 'package:campus_core/campus_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'fluid_cloud_text.dart';

/// 流体云能力实现：走原生通道 `antisit/fluid_cloud`（见 `android/.../FluidCloud.kt`）。
/// 原生侧识别品牌、发常驻进度通知（Android 16+ 声明 promoted ongoing）、用 AlarmManager 排期，App 被杀也按时生效。
class FluidCloudCapabilityImpl implements FluidCloudCapability {
  const FluidCloudCapabilityImpl();

  static const _channel = MethodChannel('antisit/fluid_cloud');

  /// 把当前主题色（玻璃卡合成后的实底色 + 文字/强调色）带给原生，通知内容视图按此绘制。
  static Map<String, Object> _theme() {
    final cardSolid = Color.alphaBlend(SemColors.card, SemColors.bg);
    return {
      'isDark': SemColors.isDark,
      'card': cardSolid.toARGB32(),
      'border': SemColors.border.toARGB32(),
      'accent': SemColors.accent.toARGB32(),
      'textPrimary': SemColors.textPrimary.toARGB32(),
      'textSecondary': SemColors.textSecondary.toARGB32(),
      'textMuted': SemColors.textMuted.toARGB32(),
    };
  }

  static bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// 非 Android / 通道不可用时的兜底：文案按 key 取，所以不能是 const。
  static FluidCloudInfo get _fallback => FluidCloudInfo(
    vendor: 'other',
    label: fc('system.label'),
    apiLevel: 0,
    notificationsEnabled: false,
    exactAlarm: false,
    promotedSupported: false,
  );

  @override
  Future<FluidCloudInfo> info() async {
    if (!_isAndroid) return _fallback;
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>('info');
      return raw == null ? _fallback : FluidCloudInfo.fromJson(raw);
    } on PlatformException catch (e) {
      debugPrint('[流体云] 读取系统信息失败：$e');
      return _fallback;
    }
  }

  @override
  Future<bool> show(FluidCloudWindow window) async {
    if (!_isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('show', {
            ...window.toJson(),
            'theme': _theme(),
          }) ??
          false;
    } on PlatformException catch (e) {
      debugPrint('[流体云] 展示失败：$e');
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<void> dismiss() async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod('dismiss');
    } on PlatformException catch (e) {
      debugPrint('[流体云] 收起失败：$e');
    }
  }

  @override
  Future<int> schedule(List<FluidCloudWindow> windows) async {
    if (!_isAndroid) return 0;
    try {
      final n = await _channel.invokeMethod<int>('schedule', {
        'windows': [for (final w in windows) w.toJson()],
        'theme': _theme(),
      });
      return n ?? 0;
    } on PlatformException catch (e) {
      debugPrint('[流体云] 排期失败：$e');
      return 0;
    }
  }

  @override
  Future<void> clear() async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod('clear');
    } on PlatformException catch (e) {
      debugPrint('[流体云] 清空排期失败：$e');
    }
  }

  @override
  Future<bool> requestPermission() async {
    if (!_isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('requestPermission') ?? false;
    } on PlatformException catch (e) {
      debugPrint('[流体云] 申请通知权限失败：$e');
      return false;
    }
  }
}
