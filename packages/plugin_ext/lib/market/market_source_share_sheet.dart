import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'package:campus_core/campus_core.dart';

import '../ext_text.dart';
import 'market_sources.dart';

/// 第三方源的分享二维码：内容与作者发布页生成的「源安装码」同形。
///
/// 对方在「拓展 → 扫一扫」或「拓展 → 插件市场 → 插件源 → 扫一扫添加源」扫这张码后，App 会先拉一次
/// 目录、核对二维码里的公钥指纹，一致才让他确认添加——所以这张码能安全地带来源地址。
Future<void> showSourceShareSheet(BuildContext context, ExtSource src) async {
  final repo = src.shareRepo;
  // 扫码端只认 https 与 owner/repo（http 托管加不进来，提前说清楚）。
  final shareable =
      repo.startsWith('https://') ||
      RegExp(r'^[\w.-]+/[\w.-]+$').hasMatch(repo);
  var copied = false;
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            20,
            0,
            20,
            20 + MediaQuery.of(ctx).viewInsets.bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  etx('ext.market.sourcesView.shareTitle', [src.label]),
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
              ),
              Text(
                etx('ext.market.sourcesView.shareHint'),
                style: TextStyle(
                  fontSize: 11.5,
                  color: SemColors.textMuted,
                  height: 1.6,
                ),
              ),
              const SizedBox(height: 14),
              Center(
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    // 二维码固定白底：深色主题下也扫得出来。
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: QrImageView(
                    key: const ValueKey('source-share-qr'),
                    data: src.shareCode,
                    size: 220,
                    backgroundColor: Colors.white,
                    padding: EdgeInsets.zero,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _kv(etx('ext.market.sourcesView.sourceLabel'), repo),
              _kv(
                etx('ext.market.sourcesView.fingerprintLabel'),
                src.fingerprint,
              ),
              if (!shareable) ...[
                const SizedBox(height: 4),
                Text(
                  etx('ext.market.sourcesView.shareHttpsOnly'),
                  style: TextStyle(
                    fontSize: 11,
                    color: SemColors.danger,
                    height: 1.5,
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Text(
                etx('ext.market.sourcesView.shareCodeLabel'),
                style: TextStyle(fontSize: 11, color: SemColors.textMuted),
              ),
              const SizedBox(height: 4),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: SemColors.cardElevated,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: SelectableText(
                  src.shareCode,
                  style: const TextStyle(fontSize: 11, height: 1.5),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    // 弹层里不能用 SnackBar（会被弹层自己盖住），就地给一句「已复制」。
                    child: FilledButton.tonalIcon(
                      onPressed: () async {
                        await Clipboard.setData(
                          ClipboardData(text: src.shareCode),
                        );
                        if (ctx.mounted) setS(() => copied = true);
                      },
                      icon: const Icon(Icons.copy_rounded, size: 18),
                      label: Text(etx('ext.market.sourcesView.shareCopy')),
                    ),
                  ),
                ],
              ),
              if (copied) ...[
                const SizedBox(height: 8),
                Text(
                  etx('ext.market.sourcesView.shareCopied'),
                  style: TextStyle(
                    fontSize: 12,
                    color: SemColors.success,
                    height: 1.5,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

Widget _kv(String k, String v) => Padding(
  padding: const EdgeInsets.only(bottom: 4),
  child: Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(
        width: 64,
        child: Text(
          k,
          style: TextStyle(fontSize: 12, color: SemColors.textMuted),
        ),
      ),
      Expanded(
        child: Text(v, style: const TextStyle(fontSize: 12.5, height: 1.5)),
      ),
    ],
  ),
);
