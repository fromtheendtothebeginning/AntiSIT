import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';
import '../host_text.dart';
import '../update_check.dart';

import 'config_page.dart';
import 'plugin_manager_page.dart';
import 'about_page.dart';

/// 「我的」设置卡的固定槽位（与插件贡献条目的 settingsOrder 一起排序）：
/// 连接设置 10 / 外观 20（appearance 插件）/ 配置 30 / 插件管理 40 /
/// 更新与迁移 50 / 风险提醒 85（risk 插件）/ 关于AntiSIT 100。
const int _orderConnect = 10;
const int _orderConfig = 30;
const int _orderPluginManager = 40;
const int _orderUpdate = 50;
const int _orderAbout = 100;

/// 设置卡：连接设置、外观、配置、插件管理、更新与迁移、风险提醒、关于AntiSIT。
///
/// 插件条目仍由各插件贡献（外观 / 风险提醒），宿主条目用固定槽位
/// 与它们合并排序；插件停用或删掉时对应条目自然消失，其余顺序不变。
Widget profileSettingsCard(
  BuildContext context, {
  required AppState st,
  required String? version,
  required VoidCallback onOpenConnect,
  required VoidCallback onCheckUpdate,
}) {
  final groups = <(int, List<Widget>)>[
    (_orderConnect, [_connectTile(context, st, onOpenConnect)]),
    (_orderConfig, [_configTile(context)]),
    (_orderPluginManager, [_pluginManagerTile(context)]),
    (
      _orderUpdate,
      [profileUpdateTile(version: version, onCheckUpdate: onCheckUpdate)],
    ),
    (_orderAbout, [_aboutTile(context, version)]),
    ...PluginRegistry.I.settingsTileGroups(context),
  ];
  groups.sort((a, b) => a.$1.compareTo(b.$1));
  return AppCard(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Column(children: [for (final g in groups) ...g.$2]),
  );
}

Widget _connectTile(
  BuildContext context,
  AppState st,
  VoidCallback onOpenConnect,
) => ListTile(
  leading: const Icon(Icons.dns_outlined),
  title: Text(ht('profile.connectSettings')),
  subtitle: Text(
    st.direct
        ? ht('profile.connectDirectSub', [st.school.name])
        : (st.serverUrl.isEmpty
              ? ht('profile.connectServerNoUrl')
              : ht('profile.connectServer', [st.serverUrl])),
    style: const TextStyle(fontSize: 12),
  ),
  trailing: const Icon(Icons.chevron_right),
  onTap: onOpenConnect,
);

Widget _configTile(BuildContext context) => ListTile(
  // 刷新行为与长期偏好（课表设置、AI 设置、二课达标线等）收在「配置」二级页里。
  leading: const Icon(Icons.tune_rounded),
  title: Text(ht('config.title')),
  subtitle: Text(
    ht('profile.settingsConfigDesc'),
    style: const TextStyle(fontSize: 12),
  ),
  trailing: const Icon(Icons.chevron_right),
  onTap: () => Navigator.of(
    context,
  ).push(MaterialPageRoute(builder: (_) => const ConfigPage())),
);

Widget _pluginManagerTile(BuildContext context) => ListTile(
  leading: const Icon(Icons.extension_outlined),
  title: Text(ht('pluginManager.title')),
  subtitle: Text(
    ht('profile.pluginsEnabled', [PluginRegistry.I.enabled.length]),
    style: const TextStyle(fontSize: 12),
  ),
  trailing: const Icon(Icons.chevron_right),
  onTap: () => Navigator.of(
    context,
  ).push(MaterialPageRoute(builder: (_) => const PluginManagerPage())),
);

Widget _aboutTile(BuildContext context, String? version) => ListTile(
  leading: const Icon(Icons.info_outline_rounded),
  title: Text(ht('profile.about')),
  subtitle: version == null
      ? null
      : Text(version, style: const TextStyle(fontSize: 12)),
  trailing: const Icon(Icons.chevron_right),
  onTap: () => Navigator.of(
    context,
  ).push(MaterialPageRoute(builder: (_) => const AboutPage())),
);

/// 「检查更新」条目：平时显示当前版本，查到新版本就地标出来。
Widget profileUpdateTile({
  required String? version,
  required VoidCallback onCheckUpdate,
}) => ListenableBuilder(
  listenable: UpdateChecker.I,
  builder: (context, _) {
    final uc = UpdateChecker.I;
    final info = uc.available;
    return ListTile(
      leading: const Icon(Icons.system_update_alt_outlined),
      title: Text(ht('update.title')),
      subtitle: Text(
        info != null
            ? ht('profile.updateAvailable', [
                info.version,
                channelLabel(uc.channel),
              ])
            : (uc.error != null
                  ? ht('profile.updateCheckFailed', [uc.error])
                  : (version == null
                        ? ht('profile.updateIdle', [channelLabel(uc.channel)])
                        : ht('update.versionChannel', [
                            version,
                            channelLabel(uc.channel),
                          ]))),
        style: TextStyle(
          fontSize: 12,
          color: info != null ? SemColors.accent : null,
        ),
      ),
      trailing: uc.checking
          ? const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.chevron_right),
      onTap: uc.checking ? null : onCheckUpdate,
    );
  },
);
