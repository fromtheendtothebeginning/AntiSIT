import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:campus_core/campus_core.dart';

import '../app_beian.dart';
import '../host_text.dart';
import '../update_check.dart';
import 'gpl_license_page.dart';
import 'update_center_page.dart';

/// 「我的 → 关于AntiSIT」二级页：应用信息、更新与迁移、备案号、开源协议与
/// 插件贡献的条目（提交 Issue / PR / Fork 由 feedback 插件通过
/// [FeaturePlugin.aboutTiles] 提供）。
class AboutPage extends StatefulWidget {
  const AboutPage({super.key, this.beian});

  /// 备案号；不传则取编译期参数 [kIcpBeian]，空串表示不显示备案号条目。
  final String? beian;

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  String? _version;

  @override
  void initState() {
    super.initState();
    _loadVersion();
  }

  Future<void> _loadVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (mounted) {
        setState(
          () => _version =
              'v${info.version}${info.buildNumber.isEmpty ? '' : ' (${info.buildNumber})'}',
        );
      }
    } catch (_) {
      // 取不到就不显示，不影响页面
    }
  }

  /// 用外部浏览器打开链接；没浏览器或启动失败时复制到剪贴板兜底。
  Future<void> _openLink(String url, String copiedMessage) async {
    var launched = false;
    try {
      launched = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      launched = false;
    }
    if (launched) return;
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(copiedMessage),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// 打开工信部备案查询页；失败则复制链接兜底。
  Future<void> _openBeian() =>
      _openLink(kIcpBeianUrl, ht('about.copyBeianLink'));

  Future<void> _openGitee() =>
      _openLink(giteeRepoUrl, ht('about.copyGiteeLink'));

  Future<void> _showExits() async {
    const channel = MethodChannel('antisit/system');
    List<dynamic>? records;
    try {
      records = await channel.invokeListMethod<dynamic>('recentProcessExits');
    } on PlatformException {
      // 部分系统不允许读取历史记录。
    } on MissingPluginException {
      // 较旧的宿主没有这个接口。
    }
    if (!mounted) return;
    final report = records == null
        ? ht('about.exitsUnavailable')
        : records.isEmpty
        ? ht('about.exitsEmpty')
        : records.whereType<Map>().map(_formatExit).join('\n\n');
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(ht('about.exitHistory')),
        content: SelectableText(report, style: const TextStyle(fontSize: 14)),
        actions: [
          if (records?.isNotEmpty == true)
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: report));
                if (context.mounted) Navigator.pop(context);
              },
              child: Text(ht('about.exitCopy')),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(MaterialLocalizations.of(context).closeButtonLabel),
          ),
        ],
      ),
    );
  }

  // Android ApplicationExitInfo。只展示约定的数值字段，保留原始代码供排查。
  String _formatExit(Map record) {
    final time = DateTime.fromMillisecondsSinceEpoch(record['time'] as int);
    final reason = record['reason'] as int;
    final label = switch (reason) {
      1 => 'exitSelf',
      2 => 'exitSignal',
      3 => 'exitMemory',
      4 => 'exitCrash',
      5 => 'exitNative',
      6 => 'exitAnr',
      10 || 11 => 'exitUser',
      16 => 'exitUpdate',
      _ => 'exitOther',
    };
    return '${time.toString().split('.').first}  ${ht('about.$label')}\n'
        'reason=$reason  status=${record['status']}  '
        'importance=${record['importance']}  PSS=${record['pss']} KiB';
  }

  /// 「更新与迁移」条目：平时显示当前版本，查到新版本就地标出来。
  Widget _updateTile() => ListenableBuilder(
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
                    : (_version == null
                          ? ht('profile.updateIdle', [channelLabel(uc.channel)])
                          : ht('update.versionChannel', [
                              _version!,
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
        onTap: uc.checking
            ? null
            : () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const UpdateCenterPage()),
              ),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final beian = (widget.beian ?? kIcpBeian).trim();
    final topInset = glassTopInset(context);
    final pluginTiles = PluginRegistry.I.aboutTiles(context);
    return Scaffold(
      extendBodyBehindAppBar: glassTopBarEnabled,
      appBar: glassAppBar(context, title: Text(ht('about.title'))),
      body: GlassFadedBody(
        barHeight: topInset,
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            12,
            4 + topInset,
            12,
            24 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            AppCard(
              child: Row(
                children: [
                  Image.asset('assets/sit-mark.png', width: 56, height: 56),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'AntiSIT',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: SemColors.textPrimary,
                          ),
                        ),
                        if (_version != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            _version!,
                            style: TextStyle(
                              fontSize: 12,
                              color: SemColors.textMuted,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            AppCard(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  _updateTile(),
                  if (!kIsWeb &&
                      defaultTargetPlatform == TargetPlatform.android)
                    ListTile(
                      leading: const Icon(Icons.history),
                      title: Text(ht('about.exitHistory')),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _showExits,
                    ),
                  if (beian.isNotEmpty)
                    ListTile(
                      leading: const Icon(Icons.verified_outlined),
                      title: Text(ht('about.icp')),
                      subtitle: Text(
                        beian,
                        style: const TextStyle(fontSize: 12),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _openBeian,
                    ),
                  ListTile(
                    leading: const Icon(Icons.description_outlined),
                    title: Text(ht('about.license')),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const GplLicensePage()),
                    ),
                  ),
                  ListTile(
                    key: const ValueKey('about-gitee'),
                    leading: const Icon(Icons.public),
                    title: Text(ht('about.gitee')),
                    subtitle: Text(
                      '${Uri.parse(giteeRepoUrl).host}${Uri.parse(giteeRepoUrl).path}',
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: const Icon(Icons.open_in_new, size: 16),
                    onTap: _openGitee,
                  ),
                  ...pluginTiles,
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
