import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:campus_core/campus_core.dart';

import 'feedback_text.dart';

const String _repo = 'https://github.com/fromtheendtothebeginning/AntiSIT';

/// 提交反馈：Issue / PR / Fork 三种方式都跳 GitHub，打不开时复制链接兜底。
class FeedbackPage extends StatelessWidget {
  const FeedbackPage({super.key});

  /// 打开链接；打不开（无浏览器 / 网络受限）时复制到剪贴板兜底。
  Future<void> _open(String url, BuildContext context) async {
    if (AppState.siteDemo) {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(fb('page.title')),
          content: SelectableText(url),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(
                MaterialLocalizations.of(dialogContext).closeButtonLabel,
              ),
            ),
          ],
        ),
      );
      return;
    }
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

  @override
  Widget build(BuildContext context) {
    // 整页监听 AppState：悬浮玻璃顶栏开关改完要连 Scaffold 一起重建。
    return ListenableBuilder(
      listenable: AppState.I,
      builder: (context, _) {
        // 先算顶栏留白：body 里的 MediaQuery 已扣掉状态栏。
        final topInset = glassTopInset(context);
        return Scaffold(
          extendBodyBehindAppBar: glassTopBarEnabled,
          appBar: glassAppBar(context, title: Text(fb('page.title'))),
          body: GlassFadedBody(
            barHeight: topInset,
            child: ListView(
              padding: EdgeInsets.fromLTRB(12, 8 + topInset, 12, 24),
              children: [
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _head(Icons.favorite_outline, fb('page.head')),
                      const SizedBox(height: 6),
                      Text(
                        fb('page.intro'),
                        style: TextStyle(
                          fontSize: 12.5,
                          color: SemColors.textSecondary,
                          height: 1.7,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                _way(
                  context,
                  icon: Icons.bug_report_outlined,
                  title: fb('way.issueTitle'),
                  desc: fb('way.issueDesc'),
                  url: '$_repo/issues/new',
                ),
                const SizedBox(height: 10),
                _way(
                  context,
                  icon: Icons.merge_type_outlined,
                  title: fb('way.prTitle'),
                  desc: fb('way.prDesc'),
                  url: '$_repo/compare',
                ),
                const SizedBox(height: 10),
                _way(
                  context,
                  icon: Icons.account_tree_outlined,
                  title: fb('way.forkTitle'),
                  desc: fb('way.forkDesc'),
                  url: '$_repo/fork',
                ),
                const SizedBox(height: 14),
                Center(
                  child: InkWell(
                    onTap: () => _open(_repo, context),
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.link,
                            size: 14,
                            color: SemColors.textMuted,
                          ),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              fb('page.repo'),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 11,
                                color: SemColors.textMuted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _head(IconData icon, String title) => Row(
    children: [
      Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          color: SemColors.accentSoft,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Icon(icon, size: 17, color: SemColors.accent),
      ),
      const SizedBox(width: 8),
      Text(
        title,
        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
      ),
    ],
  );

  /// 一行「图标 + 标题 + 说明」的跳转卡片。
  Widget _way(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String desc,
    required String url,
  }) {
    return AppCard(
      onTap: () => _open(url, context),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: SemColors.accentSoft,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, size: 20, color: SemColors.accent),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                    const Spacer(),
                    Icon(
                      Icons.open_in_new,
                      size: 15,
                      color: SemColors.textMuted,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  desc,
                  style: TextStyle(
                    fontSize: 12,
                    color: SemColors.textSecondary,
                    height: 1.7,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
