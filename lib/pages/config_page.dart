import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import '../host_text.dart';
import 'phone_mcp_page.dart';

/// 「配置」页：刷新行为与需要长期调整的偏好（插件贡献的条目也挂在这里）。
class ConfigPage extends StatefulWidget {
  const ConfigPage({super.key});

  @override
  State<ConfigPage> createState() => _ConfigPageState();
}

class _ConfigPageState extends State<ConfigPage> {
  static const _intervals = <int>[5, 10, 15, 20, 30];

  /// 选校园码刷新间隔的底部弹层。
  Future<void> _pickInterval(BuildContext context) async {
    final picked = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  ht('config.intervalSheetTitle'),
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
              ),
            ),
            for (final s in _intervals)
              ListTile(
                title: Text(ht('config.intervalEvery', [s])),
                subtitle: s == 10
                    ? Text(
                        ht('config.intervalRecommended'),
                        style: const TextStyle(fontSize: 11.5),
                      )
                    : null,
                trailing: AppState.I.ecardRefreshSeconds == s
                    ? Icon(Icons.check, color: SemColors.accent)
                    : null,
                onTap: () => Navigator.pop(ctx, s),
              ),
          ],
        ),
      ),
    );
    if (picked != null) await AppState.I.setEcardRefreshSeconds(picked);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([AppState.I, PluginRegistry.I]),
      builder: (context, _) {
        final st = AppState.I;
        // 顶栏留白要在建 Scaffold 之前算（body 里的 MediaQuery 已扣掉状态栏）
        final topInset = glassTopInset(context);
        return Scaffold(
          extendBodyBehindAppBar: glassTopBarEnabled,
          appBar: glassAppBar(context, title: Text(ht('config.title'))),
          body: GlassFadedBody(
            barHeight: topInset,
            child: ListView(
              padding: EdgeInsets.fromLTRB(12, 4 + topInset, 12, 24),
              children: [
                AppCard(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    children: [
                      SwitchListTile(
                        secondary: const Icon(Icons.autorenew_rounded),
                        title: Text(ht('config.autoRefresh')),
                        subtitle: Text(
                          ht('config.autoRefreshDesc'),
                          style: const TextStyle(fontSize: 12),
                        ),
                        value: st.autoRefreshTools,
                        onChanged: (v) => AppState.I.setAutoRefreshTools(v),
                      ),
                      ListTile(
                        leading: const Icon(Icons.qr_code_2_rounded),
                        title: Text(ht('config.ecardInterval')),
                        subtitle: Text(
                          ht('config.ecardIntervalDesc', [
                            st.ecardRefreshSeconds,
                          ]),
                          style: const TextStyle(fontSize: 12),
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _pickInterval(context),
                      ),
                      ListTile(
                        leading: TipAnchor(
                          id: 'host.mcp',
                          message: ht('tips.mcpHint'),
                          child: const Icon(Icons.devices_outlined),
                        ),
                        title: Text(ht('phoneMcp.title')),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const PhoneMcpPage(),
                          ),
                        ),
                      ),
                      // 课表设置 / AI 设置 / 二课达标线等长期偏好由各插件贡献（停用插件则自动消失）
                      ...PluginRegistry.I.configTiles(context),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                PageNotes(
                  lines: [ht('config.noteCache'), ht('config.noteRefresh')],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
