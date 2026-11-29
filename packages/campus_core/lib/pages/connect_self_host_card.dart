import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core_text.dart';
import '../widgets/common.dart';

const String _antisitRepo =
    'https://github.com/fromtheendtothebeginning/AntiSIT';
const String _anticraftRepo =
    'https://github.com/fromtheendtothebeginning/anticraft';

/// 服务器模式下的自建指引：本项目（含 API 文档）与现成开源服务端（GPL-3.0）。
class ConnectSelfHostCard extends StatelessWidget {
  const ConnectSelfHostCard({super.key});

  /// 打开仓库链接；打不开（无浏览器 / 网络受限）时复制到剪贴板兜底。
  Future<void> _openRepo(BuildContext context, String url) async {
    try {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: url));
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(coreT('connect.selfHost.copied', [url])),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Widget _repoLink(BuildContext context, String label, String url) => InkWell(
    onTap: () => _openRepo(context, url),
    borderRadius: BorderRadius.circular(8),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(Icons.open_in_new, size: 15, color: SemColors.accent),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                color: SemColors.accent,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            coreT('connect.selfHost.title'),
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
          ),
          const SizedBox(height: 8),
          Text(
            coreT('connect.selfHost.intro'),
            style: TextStyle(
              fontSize: 12.5,
              color: SemColors.textSecondary,
              height: 1.7,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            coreT('connect.selfHost.optionA'),
            style: TextStyle(
              fontSize: 12.5,
              color: SemColors.textSecondary,
              height: 1.7,
            ),
          ),
          _repoLink(context, coreT('connect.selfHost.linkA'), _antisitRepo),
          const SizedBox(height: 8),
          Text(
            coreT('connect.selfHost.optionB'),
            style: TextStyle(
              fontSize: 12.5,
              color: SemColors.textSecondary,
              height: 1.7,
            ),
          ),
          _repoLink(context, coreT('connect.selfHost.linkB'), _anticraftRepo),
          const SizedBox(height: 6),
          Text(
            coreT('connect.selfHost.license'),
            style: TextStyle(
              fontSize: 11.5,
              color: SemColors.textMuted,
              height: 1.6,
            ),
          ),
        ],
      ),
    );
  }
}
