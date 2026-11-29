import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import '../host_text.dart';
import '../update_download.dart';

/// 「配置」页：刷新行为与需要长期调整的偏好（插件贡献的条目也挂在这里）。
class ConfigPage extends StatefulWidget {
  const ConfigPage({super.key});

  @override
  State<ConfigPage> createState() => _ConfigPageState();
}

class _ConfigPageState extends State<ConfigPage> {
  static const _intervals = <int>[5, 10, 15, 20, 30];

  /// 应用内更新下载留下的安装包占了多大（null = 还在算）。
  int? _apkBytes;

  @override
  void initState() {
    super.initState();
    _loadApkBytes();
  }

  Future<void> _loadApkBytes() async {
    final bytes = await UpdateDownloader.cachedBytes();
    if (mounted) setState(() => _apkBytes = bytes);
  }

  /// 「清理更新安装包」：装完的安装包没有用处，攒几次就占掉几个 G。
  Future<void> _purgeApks() async {
    final wasBusy = UpdateDownloader.I.busy;
    final freed = await UpdateDownloader.I.purgeCache();
    await _loadApkBytes();
    if (!mounted) return;
    final text = wasBusy
        ? ht('config.purgeCancelled')
        : (freed <= 0
              ? ht('config.purgeNothing')
              : ht('config.purged', [formatBytes(freed)]));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
    );
  }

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
                      // 二课达标线等长期偏好由各插件贡献（停用插件则自动消失）
                      ...PluginRegistry.I.configTiles(context),
                      // 应用内更新留下的安装包：这里能看到占用并一键清掉。
                      ListTile(
                        leading: const Icon(Icons.cleaning_services_outlined),
                        title: Text(ht('config.updateApk')),
                        subtitle: Text(
                          _apkBytes == null
                              ? ht('config.counting')
                              : (_apkBytes! <= 0
                                    ? ht('config.noApk')
                                    : ht('config.apkUsage', [
                                        formatBytes(_apkBytes!),
                                      ])),
                          style: const TextStyle(fontSize: 12),
                        ),
                        trailing: TextButton(
                          onPressed: (_apkBytes ?? 0) <= 0 ? null : _purgeApks,
                          child: Text(ht('config.clean')),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                PageNotes(
                  lines: [
                    ht('config.noteCache'),
                    ht('config.noteRefresh'),
                    ht('config.noteApk'),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
