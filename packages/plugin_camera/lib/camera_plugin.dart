import 'package:campus_core/campus_core.dart';

import 'camera_capability_impl.dart';
import 'camera_text.dart';

/// 摄像头：提供实时取景、补光灯与相册识码，无界面、不占底栏。
/// 默认开启：扫码插件硬依赖它，关掉会连带停用扫码；硬件相关实现只在本包内。
class CameraPlugin extends FeaturePlugin {
  const CameraPlugin();

  static const pluginId = 'camera';

  @override
  String get id => pluginId;
  @override
  String get name => '摄像头'; // 插件清单里的稳定名，不做 i18n
  @override
  String get description => cm('plugin.description');
  @override
  bool get defaultEnabled => true;

  /// 读随包走的文案表（读不到就退回 key，界面不会白屏）。
  @override
  Future<void> init() async {
    await PluginI18n.load(kCameraTextId);
  }
}

/// 插件包入口：tool/gen_plugins.dart 按包名登记；--dart-define=EXCLUDE_CAMERA=true 时整包被摇掉。
const PluginBundle pluginBundle = PluginBundle(
  features: [CameraPlugin()],
  capabilities: {PluginIds.camera: CameraCapabilityImpl()},
);
