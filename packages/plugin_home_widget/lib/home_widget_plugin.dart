import 'dart:async';

import 'package:campus_core/campus_core.dart';

import 'home_widget_capability_impl.dart';
import 'home_widget_text.dart';

/// 桌面卡片 + 长按图标快捷方式：主屏小组件（今日课程 / 校园卡余额）与 static shortcuts。
/// 本插件只做通道与转发，不占底栏、不弹通知。
class HomeWidgetPlugin extends FeaturePlugin {
  const HomeWidgetPlugin();

  static const pluginId = PluginIds.homeWidget;

  @override
  String get id => pluginId;
  @override
  String get name => '桌面卡片'; // 插件清单里的稳定名，不做 i18n
  @override
  String get description => hw('plugin.description');
  @override
  bool get defaultEnabled => true;
  @override
  int get settingsOrder => 47;

  @override
  Future<void> init() async {
    // 文案表随包走（读不到就退回 key，界面不会白屏）。
    await PluginI18n.load(kHomeWidgetTextId);
    // 点卡片 / 快捷方式进来：把原生动作转给主界面（切到对应底栏页）。
    HomeWidgetCapabilityImpl.channel.setMethodCallHandler((call) async {
      if (call.method != 'launchAction') return null;
      final action = '${call.arguments ?? ''}'.trim();
      if (action.isNotEmpty) AppLaunch.I.post(action);
      return null;
    });
    // 冷启动时动作可能比这里先到：后台取一次，不阻塞插件并发初始化；
    // 原生通道卡住时最多等两秒，超时 / 异常静默放弃，正常使用时仍由上面的回调转发。
    unawaited(_forwardPendingLaunchAction());
  }

  static const launchActionTimeout = Duration(seconds: 2);

  static Future<void> _forwardPendingLaunchAction() async {
    try {
      final pending = await const HomeWidgetCapabilityImpl()
          .takeLaunchAction()
          .timeout(launchActionTimeout);
      final action = pending?.trim() ?? '';
      if (action.isNotEmpty) AppLaunch.I.post(action);
    } catch (_) {
      // 超时 / 通道异常不挡启动；已注册的 launchAction 回调仍可正常转发。
    }
  }
}

/// 插件包入口：tool/gen_plugins.dart 按包名登记；能力挂在 PluginIds.homeWidget 上，
/// 课表保存后同步今日课程、校园码拿到余额后同步余额；EXCLUDE_HOME_WIDGET 为真时整包被摇掉。
const PluginBundle pluginBundle = PluginBundle(
  features: [HomeWidgetPlugin()],
  capabilities: {PluginIds.homeWidget: HomeWidgetCapabilityImpl()},
);
