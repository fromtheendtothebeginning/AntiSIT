import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../host_text.dart';
import '../update_check.dart';
import '../update_download.dart';

/// 引导更新弹窗：说清「当前 → 最新」并列出变更清单；有安装包直链时支持应用内下载
/// （进度条 + sha256 校验，见 [UpdateDownloader]），失败可重试或退回浏览器下载。
Future<void> showUpdateDialog(BuildContext context, UpdateInfo info) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(ht('update.dialogTitle', [info.version])),
      content: ListenableBuilder(
        listenable: UpdateDownloader.I,
        builder: (ctx, _) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              ht('update.currentToLatest', [
                UpdateChecker.I.current,
                info.version,
              ]),
              style: TextStyle(fontSize: 12, color: SemColors.textMuted),
            ),
            const SizedBox(height: 6),
            Text(
              ht(
                AppState.siteDemo
                    ? 'update.siteDemoHint'
                    : 'update.installHint',
              ),
              style: TextStyle(
                fontSize: 11.5,
                color: SemColors.textMuted,
                height: 1.5,
              ),
            ),
            if (info.notes.isNotEmpty) ...[
              const SizedBox(height: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 240),
                child: SingleChildScrollView(
                  child: Text(
                    info.notes,
                    style: const TextStyle(fontSize: 12.5, height: 1.7),
                  ),
                ),
              ),
            ],
            ..._downloadArea(ctx, info),
            if (!AppState.siteDemo) const SizedBox(height: 12),
            if (!AppState.siteDemo)
              Align(
                alignment: Alignment.centerRight,
                child: GestureDetector(
                  onTap: () => openExternalUrl(ctx, info.pageUrl),
                  child: Text(
                    ht('update.viewRelease'),
                    style: TextStyle(fontSize: 12, color: SemColors.accent),
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            // 下载到一半走人：掐掉连接、删掉半截文件（已下完的不动，回来还能装）
            if (UpdateDownloader.I.busy) UpdateDownloader.I.cancel();
            UpdateChecker.I.skip(); // 记下这个版本，之后不再自动弹
            Navigator.pop(ctx);
          },
          child: Text(ht('update.later')),
        ),
        if (!AppState.siteDemo) _mainAction(ctx, info),
      ],
    ),
  );
}

/// 弹窗里的下载区：进度条 / 校验中 / 失败原因与兜底入口。
List<Widget> _downloadArea(BuildContext ctx, UpdateInfo info) {
  final d = UpdateDownloader.I;
  if (!info.canSelfInstall) return const [];
  switch (d.status) {
    case 'downloading':
      return [
        const SizedBox(height: 12),
        LinearProgressIndicator(
          value: d.total > 0 ? d.received / d.total : null,
        ),
        const SizedBox(height: 4),
        Text(
          _progressText(d),
          style: TextStyle(fontSize: 11.5, color: SemColors.textMuted),
        ),
      ];
    case 'verifying':
      return [
        const SizedBox(height: 12),
        Row(
          children: [
            const SizedBox(
              width: 12,
              height: 12,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 8),
            Text(
              ht('update.verifyingPackage'),
              style: TextStyle(fontSize: 12, color: SemColors.textMuted),
            ),
          ],
        ),
      ];
    case 'ready':
      // 安装包就绪：主按钮是「安装」，这里常驻一条浏览器下载的直接出路。
      return [
        if (d.installNote != null) ...[
          const SizedBox(height: 8),
          Text(
            d.installNote!,
            style: TextStyle(fontSize: 12, color: SemColors.accent),
          ),
        ],
        if (info.apkUrl != null) const SizedBox(height: 12),
        if (info.apkUrl != null)
          GestureDetector(
            onTap: () => openExternalUrl(ctx, info.apkUrl!),
            child: Text(
              ht('update.browserFallback'),
              style: TextStyle(fontSize: 12, color: SemColors.accent),
            ),
          ),
      ];
    default:
      return [
        if (d.error != null) ...[
          const SizedBox(height: 8),
          Text(
            d.error!,
            style: TextStyle(fontSize: 12, color: SemColors.danger),
          ),
          const SizedBox(height: 2),
          GestureDetector(
            onTap: () => openExternalUrl(ctx, info.apkUrl!),
            child: Text(
              ht('update.browserOpenLink'),
              style: TextStyle(fontSize: 12, color: SemColors.accent),
            ),
          ),
        ],
        if (d.installNote != null) ...[
          const SizedBox(height: 8),
          // 提示本身可点：拉不起安装器时一键改用浏览器下载（失败重试走「重试」按钮）
          if (info.apkUrl != null)
            GestureDetector(
              onTap: () => openExternalUrl(ctx, info.apkUrl!),
              child: Text(
                d.installNote!,
                style: TextStyle(
                  fontSize: 12,
                  color: SemColors.accent,
                  decoration: TextDecoration.underline,
                ),
              ),
            )
          else
            Text(
              d.installNote!,
              style: TextStyle(fontSize: 12, color: SemColors.accent),
            ),
        ],
      ];
  }
}

String _progressText(UpdateDownloader d) {
  String mb(int bytes) => '${(bytes / 1048576).toStringAsFixed(1)} MB';
  return d.total > 0
      ? '${mb(d.received)} / ${mb(d.total)}'
      : ht('update.downloaded', [mb(d.received)]);
}

/// 主按钮跟着下载状态走：去下载 → 下载中（不可点）→ 安装 / 重试。
Widget _mainAction(BuildContext ctx, UpdateInfo info) {
  // 没挂安装包直链、或发布页漏挂 sha256：只能去发布页（绝不无哈希自动安装）
  if (!info.canSelfInstall) {
    return FilledButton.icon(
      onPressed: () => openExternalUrl(ctx, info.pageUrl),
      icon: const Icon(Icons.download_rounded, size: 18),
      label: Text(ht('update.downloadBtn')),
    );
  }
  return ListenableBuilder(
    listenable: UpdateDownloader.I,
    builder: (ctx, _) {
      final d = UpdateDownloader.I;
      switch (d.status) {
        case 'downloading' || 'verifying':
          return FilledButton.icon(
            onPressed: null,
            icon: const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            label: Text(
              d.status == 'downloading'
                  ? ht('update.downloadingBtn')
                  : ht('update.verifyingBtn'),
            ),
          );
        case 'ready':
          return FilledButton.icon(
            onPressed: () => d.install(),
            icon: const Icon(Icons.install_mobile_rounded, size: 18),
            label: Text(ht('update.installBtn')),
          );
        case 'error':
          // 安装失败但安装包还在：只重试安装，不必重新下载
          final retryInstall = d.readyPath != null;
          return FilledButton.icon(
            onPressed: () => retryInstall ? d.install() : d.start(info),
            icon: Icon(
              retryInstall
                  ? Icons.install_mobile_rounded
                  : Icons.refresh_rounded,
              size: 18,
            ),
            label: Text(
              retryInstall
                  ? ht('update.retryInstallBtn')
                  : ht('update.retryBtn'),
            ),
          );
        default:
          return FilledButton.icon(
            onPressed: () => d.start(info),
            icon: const Icon(Icons.download_rounded, size: 18),
            label: Text(ht('update.downloadBtn')),
          );
      }
    },
  );
}

/// 打开外部链接；失败（没有浏览器 / 平台不支持）则复制链接并提示。
Future<void> openExternalUrl(BuildContext context, String url) async {
  try {
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } catch (_) {
    await Clipboard.setData(ClipboardData(text: url));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(ht('update.copiedLink')),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}
