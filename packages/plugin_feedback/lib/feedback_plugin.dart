import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'feedback_text.dart';
import 'package:campus_core/campus_core.dart';

const String _repo = 'https://github.com/fromtheendtothebeginning/AntiSIT';

/// 打开 GitHub 链接；打不开（无浏览器 / 网络受限）时复制到剪贴板兜底。
Future<void> _open(BuildContext context, String url) async {
  try {
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } catch (_) {
    await Clipboard.setData(ClipboardData(text: url));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(fb('page.copied', [url])),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }
}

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
  int get settingsOrder => 90; // 「我的 → 关于AntiSIT」里的条目顺序。

  /// 读随包走的文案表（读不到就退回 key，界面不会白屏）。
  @override
  Future<void> init() async {
    await PluginI18n.load(kFeedbackTextId);
  }

  @override
  List<Widget> aboutTiles(BuildContext context, PluginRegistry registry) => [
    ListTile(
      leading: const Icon(Icons.bug_report_outlined),
      title: Text(fb('way.issueTitle')),
      subtitle: Text(
        fb('way.issueDescShort'),
        style: const TextStyle(fontSize: 12),
      ),
      trailing: const Icon(Icons.open_in_new, size: 16),
      onTap: () => _open(context, '$_repo/issues/new'),
    ),
    ListTile(
      leading: const Icon(Icons.merge_type_outlined),
      title: Text(fb('way.prTitle')),
      subtitle: Text(
        fb('way.prDescShort'),
        style: const TextStyle(fontSize: 12),
      ),
      trailing: const Icon(Icons.open_in_new, size: 16),
      onTap: () => _open(context, '$_repo/compare'),
    ),
    ListTile(
      leading: const Icon(Icons.account_tree_outlined),
      title: Text(fb('way.forkTitle')),
      subtitle: Text(
        fb('way.forkDescShort'),
        style: const TextStyle(fontSize: 12),
      ),
      trailing: const Icon(Icons.open_in_new, size: 16),
      onTap: () => _open(context, '$_repo/fork'),
    ),
  ];
}

/// 插件包入口：tool/gen_plugins.dart 按包名登记；--dart-define=EXCLUDE_FEEDBACK=true 时整包被摇掉。
const PluginBundle pluginBundle = PluginBundle(features: [FeedbackPlugin()]);
