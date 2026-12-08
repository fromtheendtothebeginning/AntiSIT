import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import '../host_text.dart';
import '../update_check.dart';
import '../update_download.dart';
import '../widgets/update_dialog.dart';

/// 更新与迁移二级页：本机版本、双渠道最新版本、渠道切换与弹窗开关，
/// 以及插件贡献的迁移条目（备份与恢复）和更新安装包清理。
class UpdateCenterPage extends StatefulWidget {
  const UpdateCenterPage({super.key, this.autoPrompt = true});

  /// 进页面查到新版本时是否自动弹引导弹窗（官网截图等场景传 false）。
  final bool autoPrompt;

  @override
  State<UpdateCenterPage> createState() => _UpdateCenterPageState();
}

class _UpdateCenterPageState extends State<UpdateCenterPage> {
  /// 应用内更新下载留下的安装包占了多大（null = 还在算）。
  int? _apkBytes;

  @override
  void initState() {
    super.initState();
    _autoCheck();
    _loadApkBytes();
  }

  /// 查一次各渠道的最新版本。
  Future<void> _refresh() async {
    await UpdateChecker.I.load();
    await UpdateChecker.I.check();
  }

  /// 查到新版本就弹引导（弹窗提醒关掉、或用户点过「稍后」时不弹）。
  Future<void> _promptIfAny() async {
    if (!mounted) return;
    final info = UpdateChecker.I.available;
    if (info != null && UpdateChecker.I.shouldPrompt) {
      await showUpdateDialog(context, info);
    }
  }

  /// 进页面自动查一次：用户点「更新与迁移」进来就是为了看有没有新版。
  Future<void> _autoCheck() async {
    await _refresh();
    if (widget.autoPrompt) await _promptIfAny();
  }

  Future<void> _manualCheck() async {
    await _refresh();
    if (!mounted) return;
    final uc = UpdateChecker.I;
    if (uc.error != null) {
      showErr(
        context,
        ht('update.checkFailedBody', [uc.error]),
        title: ht('update.checkFailedTitle'),
      );
      return;
    }
    if (uc.available != null) {
      await _promptIfAny();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ht('update.alreadyLatest', [channelLabel(uc.channel)])),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  /// 更新到某个渠道的某个版本：版本比本机新就直接走引导弹窗（含应用内下载）。
  Future<void> _updateTo(UpdateInfo info) => showUpdateDialog(context, info);

  /// 切到另一个渠道；切过去之后如果那条渠道也有新版本，就把引导弹窗一起弹出来。
  Future<void> _switchTo(UpdateChannel c) async {
    await UpdateChecker.I.setChannel(c);
    await _promptIfAny();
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
        ? ht('update.apkPurgeCancelled')
        : (freed <= 0
              ? ht('update.apkPurgeNothing')
              : ht('update.apkPurged', [formatBytes(freed)]));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) {
    final topInset = glassTopInset(context);
    return ListenableBuilder(
      // 注册表也要听：备份与恢复等迁移条目会随插件启停出现 / 消失。
      listenable: Listenable.merge([UpdateChecker.I, PluginRegistry.I]),
      builder: (context, _) {
        final uc = UpdateChecker.I;
        final migrationTiles = PluginRegistry.I.updateTiles(context);
        return Scaffold(
          extendBodyBehindAppBar: glassTopBarEnabled,
          appBar: glassAppBar(
            context,
            title: Text(ht('update.title')),
            actions: [
              if (uc.checking)
                const Padding(
                  padding: EdgeInsets.only(right: 16),
                  child: Center(
                    child: SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                )
              else
                IconButton(
                  onPressed: _manualCheck,
                  icon: const Icon(Icons.refresh_rounded),
                  tooltip: ht('update.checkNow'),
                ),
            ],
          ),
          body: GlassFadedBody(
            barHeight: topInset,
            child: ListView(
              padding: EdgeInsets.fromLTRB(12, 4 + topInset, 12, 24),
              children: [
                _currentCard(context, uc),
                const SizedBox(height: 10),
                _channelCard(context, uc),
                const SizedBox(height: 10),
                AppCard(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: SwitchListTile(
                    secondary: const Icon(Icons.notifications_active_outlined),
                    title: Text(ht('update.promptSwitch')),
                    subtitle: Text(
                      ht('update.promptSwitchDesc'),
                      style: const TextStyle(fontSize: 12),
                    ),
                    value: uc.promptEnabled,
                    onChanged: (v) => UpdateChecker.I.setPromptEnabled(v),
                  ),
                ),
                if (migrationTiles.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  AppCard(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(children: migrationTiles),
                  ),
                ],
                const SizedBox(height: 10),
                _apkCard(),
                const SizedBox(height: 10),
                PageNotes(
                  lines: [
                    ht('update.noteChannels'),
                    ht('update.noteReinstall'),
                    ht('update.noteVerify'),
                    ht('update.noteApk'),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// 应用内更新留下的安装包：这里能看到占用并一键清掉（原来在「配置」页）。
  Widget _apkCard() => AppCard(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: ListTile(
      leading: const Icon(Icons.cleaning_services_outlined),
      title: Text(ht('update.apkTitle')),
      subtitle: Text(
        _apkBytes == null
            ? ht('update.apkCounting')
            : (_apkBytes! <= 0
                  ? ht('update.apkNone')
                  : ht('update.apkUsage', [formatBytes(_apkBytes!)])),
        style: const TextStyle(fontSize: 12),
      ),
      trailing: TextButton(
        onPressed: (_apkBytes ?? 0) <= 0 ? null : _purgeApks,
        child: Text(ht('update.apkClean')),
      ),
    ),
  );

  Widget _currentCard(BuildContext context, UpdateChecker uc) {
    final version = uc.current.isEmpty ? '—' : 'v${uc.current}';
    final error = uc.error;
    return AppCard(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.phone_android_rounded),
            title: Text(ht('update.currentVersion')),
            subtitle: Text(
              error != null
                  ? ht('update.checkFailedBody', [error])
                  : (uc.lastCheck == null
                        ? ht('update.checking')
                        : ht('update.versionChannel', [
                            version,
                            channelLabel(uc.channel),
                          ])),
              style: TextStyle(
                fontSize: 12,
                color: error != null ? SemColors.danger : null,
              ),
            ),
            trailing: Text(
              version,
              style: TextStyle(fontSize: 13, color: SemColors.textMuted),
            ),
          ),
          if (uc.lastCheck != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  ht('update.lastCheck', [_hm(uc.lastCheck!)]),
                  style: TextStyle(fontSize: 11, color: SemColors.textMuted),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _channelCard(BuildContext context, UpdateChecker uc) {
    return AppCard(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        children: [
          for (final c in UpdateChannel.values)
            _channelRow(
              context,
              uc,
              c,
              divider: c != UpdateChannel.values.last,
            ),
        ],
      ),
    );
  }

  Widget _channelRow(
    BuildContext context,
    UpdateChecker uc,
    UpdateChannel c, {
    bool divider = false,
  }) {
    final selected = uc.channel == c;
    final latest = uc.latestFor(c);
    final update = uc.availableFor(c);
    final waiting = uc.checking && latest == null;
    // 内测版借用了稳定版那一份时，两点一线：别把同一个版本说成「两条渠道各有新版」。
    final shared = c == UpdateChannel.dev && uc.devSharesStable;
    final status = update != null
        ? (shared
              ? ht('update.hasUpdateShared', [update.version])
              : ht('update.hasUpdate', [update.version]))
        : (latest != null
              ? (shared
                    ? ht('update.sameAsStable')
                    : (c == UpdateChannel.dev && uc.stableLatest != null
                          ? ht('update.latest', [latest.version])
                          : ht('update.upToDate')))
              : (waiting
                    ? ht('update.checkingShort')
                    : (uc.error == null
                          ? ht('update.noVersionInfo')
                          : ht('update.checkFailedShort'))));
    return Column(
      children: [
        ListTile(
          leading: Icon(
            c == UpdateChannel.stable
                ? Icons.verified_outlined
                : Icons.science_outlined,
            color: selected ? SemColors.accent : null,
          ),
          title: Row(
            children: [
              Text(channelLabel(c)),
              if (c == UpdateChannel.dev) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: SemColors.accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    'BETA',
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      color: SemColors.accent,
                    ),
                  ),
                ),
              ],
            ],
          ),
          subtitle: Text(
            status,
            style: TextStyle(
              fontSize: 12,
              color: update != null ? SemColors.accent : null,
            ),
          ),
          trailing: update != null
              ? TextButton(
                  onPressed: () => _updateTo(update),
                  child: Text(ht('update.update')),
                )
              : (selected
                    ? Icon(
                        Icons.check_circle,
                        size: 18,
                        color: SemColors.accent,
                      )
                    : TextButton(
                        onPressed: () => _switchTo(c),
                        child: Text(ht('update.switch')),
                      )),
          // 点整行也能切渠道：切过去之后自动提示那条渠道的新版本
          onTap: selected ? null : () => _switchTo(c),
        ),
        if (divider) const Divider(height: 1, indent: 56, endIndent: 16),
      ],
    );
  }

  String _hm(DateTime t) {
    final now = DateTime.now();
    final diff = now.difference(t);
    if (diff.inMinutes < 1) return ht('update.justNow');
    if (diff.inHours < 1) return ht('update.minutesAgo', [diff.inMinutes]);
    return '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  }
}
