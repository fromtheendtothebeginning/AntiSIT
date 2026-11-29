import 'package:campus_core/campus_core.dart';

import 'webview_capability_impl.dart';
import 'webview_text.dart';

/// WebView 内核：以网页（HTML/JS）为前端的热插拔插件的运行基座。
/// 只实现内核（可嵌入网页视图 + 整页打开），没有底栏页、工具卡片与设置条目。
/// 默认开启：关掉会把依赖它的「拓展」一起停掉，用户可在插件管理里改。
class WebViewPlugin extends FeaturePlugin {
  const WebViewPlugin();

  static const pluginId = 'webview';

  @override
  String get id => pluginId;
  @override
  String get name => 'WebView 内核'; // 插件清单里的稳定名，不做 i18n
  @override
  String get description => wv('plugin.description');
  @override
  bool get defaultEnabled => true;

  /// 读随包走的文案表（读不到就退回 key，界面不会白屏）。
  @override
  Future<void> init() async {
    await PluginI18n.load(kWebViewTextId);
  }
}

/// 插件包入口：tool/gen_plugins.dart 按包名登记；能力 key 为 PluginIds.webview，
/// 热插拔插件按「WebViewCapability 接口 + 该 id」取用，停用时查不到能力；EXCLUDE_WEBVIEW 为真时整包被摇掉。
const PluginBundle pluginBundle = PluginBundle(
  features: [WebViewPlugin()],
  capabilities: {PluginIds.webview: WebViewCapabilityImpl()},
);
