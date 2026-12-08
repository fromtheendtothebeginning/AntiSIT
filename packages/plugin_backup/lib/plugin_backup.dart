import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'backup_page.dart';
import 'backup_text.dart';

/// 备份与恢复：把本机课表 / 设置 / 学校档案 / 插件偏好导出为 JSON，换机后导入恢复。
class BackupPlugin extends FeaturePlugin {
  const BackupPlugin();

  static const pluginId = 'backup';

  @override
  String get id => pluginId;
  @override
  String get name => '备份与恢复'; // 插件清单里的稳定名，不做 i18n
  @override
  String get description => bk('plugin.description');
  @override
  int get settingsOrder => 65;

  @override
  Future<void> init() async {
    await Future.wait([
      PluginI18n.load(kBackupTextId),
      PluginConfig.load('plugin_backup'),
    ]);
  }

  /// 换机 / 重装后的迁移工具，入口收在「我的 → 更新与迁移」页里。
  @override
  List<Widget> updateTiles(BuildContext context, PluginRegistry registry) => [
    ListTile(
      leading: const Icon(Icons.backup_outlined),
      title: Text(bk('plugin.tileTitle')),
      subtitle: Text(
        bk('plugin.tileSubtitle'),
        style: const TextStyle(fontSize: 12),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const BackupPage())),
    ),
  ];
}

/// 插件包入口：tool/gen_plugins.dart 按包名登记；--dart-define=EXCLUDE_BACKUP=true 时整包被摇掉。
const PluginBundle pluginBundle = PluginBundle(features: [BackupPlugin()]);
