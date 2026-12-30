import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';
import 'credit_math.dart';
import 'score_page.dart';
import 'score_target_settings_page.dart';
import 'score_text.dart';

/// 二课分数：达标分数与明细；顺手把学籍信息缓存给达标线默认年级等场景用。
class ScorePlugin extends FeaturePlugin {
  const ScorePlugin();

  static const pluginId = 'score';

  @override
  Map<CampusQuery, CampusQueryHandler> get campusQueries => const {
    CampusQuery.score: CampusToolReads.score,
    CampusQuery.credits: CampusToolReads.credits,
  };

  @override
  String get id => pluginId;
  @override
  String get name => '二课分数'; // 插件清单里的稳定名，不做 i18n
  @override
  String get description => sc('plugin.description');
  @override
  List<String> get dependencies => const [PluginIds.network, PluginIds.tools];

  @override
  Future<void> init() async {
    await PluginI18n.load(kScoreTextId);
  }

  @override
  List<PluginTool> tools(PluginRegistry registry) => [
    PluginTool(
      icon: Icons.military_tech_outlined,
      color: Colors.green,
      title: sc('tool.title'),
      subtitle: _subtitle,
      open: () => const ScorePage(),
    ),
  ];

  @override
  int get settingsOrder => 48;

  /// 达标线属于长期偏好，入口收在「我的 → 配置」页里（二课页里也留了快捷按钮）。
  @override
  List<Widget> configTiles(BuildContext context, PluginRegistry registry) => [
    ListTile(
      leading: const Icon(Icons.military_tech_outlined),
      title: Text(sc('targets.title')),
      subtitle: Text(sc('config.tileSubtitle')),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const ScoreTargetSettingsPage()),
      ),
    ),
  ];

  static String _subtitle() {
    final s = ToolCache.score;
    if (s == null) return sc('tool.subtitleFallback');
    return sc('tool.subtitleScore', [formatCredit(s.credit), s.total]);
  }

  /// 预取分数：同时写 AppState（达标线默认年级读这份）与工具页缓存（二级页先显示缓存）。
  @override
  Future<void> prefetch() async {
    final data = await CampusToolData.score();
    ToolCache.score = ToolCache.scoreOf(data);
    AppState.I.studentInfo = ToolCache.score?.student;
    await ToolPageCache.write('score', {'data': data});
  }
}

/// 插件包入口：清单生成器（tool/gen_plugins.dart）按包名登记这个常量。
/// 保持 const：EXCLUDE 开关为真时整条连同包内代码一起被 AOT 摇树丢掉。
const PluginBundle pluginBundle = PluginBundle(features: [ScorePlugin()]);
