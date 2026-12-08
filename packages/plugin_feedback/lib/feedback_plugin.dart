import 'package:flutter/material.dart';

import 'feedback_page.dart';
import 'feedback_text.dart';
import 'package:campus_core/campus_core.dart';

/// 提交反馈：Issue / PR / Fork 三种方式的 GitHub 入口（无依赖，删掉不影响任何功能）。
class FeedbackPlugin extends FeaturePlugin {
  const FeedbackPlugin();

  static const pluginId = 'feedback';

  @override
  String get id => pluginId;
  @override
  String get name => '提交反馈'; // 插件清单里的稳定名，不做 i18n
  @override
  String get description => fb('plugin.description');
  @override
  int get settingsOrder => 90; // 「我的」设置卡最后一项（风险提醒之后）。

  /// 读随包走的文案表（读不到就退回 key，界面不会白屏）。
  @override
  Future<void> init() async {
    await PluginI18n.load(kFeedbackTextId);
  }

  @override
  List<Widget> settingsTiles(BuildContext context, PluginRegistry registry) => [
    ListTile(
      leading: const Icon(Icons.feedback_outlined),
      title: Text(fb('plugin.name')),
      subtitle: Text(
        fb('plugin.tileSubtitle'),
        style: const TextStyle(fontSize: 12),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const FeedbackPage())),
    ),
  ];
}

/// 插件包入口：tool/gen_plugins.dart 按包名登记；--dart-define=EXCLUDE_FEEDBACK=true 时整包被摇掉。
const PluginBundle pluginBundle = PluginBundle(features: [FeedbackPlugin()]);
