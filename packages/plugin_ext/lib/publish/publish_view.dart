import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'package:campus_core/campus_core.dart';

import '../cordis_bundle.dart';
import 'publish_models.dart';
import '../ext_text.dart';

/// 发布页顶部的拓展信息卡：名称 / id / 权限 / 发布说明。
class PublishHeaderCard extends StatelessWidget {
  const PublishHeaderCard({super.key, required this.manifest});

  final CordisManifest manifest;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: SemColors.card,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: SemColors.border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${manifest.name}  v${manifest.version}',
          style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          manifest.id,
          style: TextStyle(fontSize: 12, color: SemColors.textMuted),
        ),
        const SizedBox(height: 8),
        Text(
          manifest.permissions.isEmpty
              ? etx('ext.publish.view.permNone')
              : etx('ext.publish.view.permList', [
                  manifest.permissions.join(' / '),
                ]),
          style: TextStyle(fontSize: 12, color: SemColors.textSecondary),
        ),
        const SizedBox(height: 6),
        Text(
          etx('ext.publish.view.resultNote'),
          style: TextStyle(
            fontSize: 11.5,
            color: SemColors.textMuted,
            height: 1.5,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          etx('ext.publish.view.keyNote'),
          style: TextStyle(
            fontSize: 11.5,
            color: SemColors.textMuted,
            height: 1.5,
          ),
        ),
      ],
    ),
  );
}

/// 本机发布公钥指纹卡：展示并可复制指纹。
class PublishFingerprintCard extends StatelessWidget {
  const PublishFingerprintCard({
    super.key,
    required this.fingerprint,
    required this.onCopy,
  });

  final String? fingerprint;
  final Future<void> Function(String text, String label) onCopy;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
    decoration: BoxDecoration(
      color: SemColors.cardElevated,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                etx('ext.publish.view.fingerprintTitle'),
                style: TextStyle(fontSize: 11.5, color: SemColors.textMuted),
              ),
              const SizedBox(height: 2),
              SelectableText(
                fingerprint ?? etx('ext.publish.view.generating'),
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.6,
                ),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: etx('ext.publish.view.copyFingerprint'),
          onPressed: fingerprint == null
              ? null
              : () => onCopy(fingerprint!, etx('common.fingerprintLabel')),
          icon: const Icon(Icons.copy_rounded, size: 18),
        ),
      ],
    ),
  );
}

/// 发布失败的错误卡。
class PublishErrorCard extends StatelessWidget {
  const PublishErrorCard({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: SemColors.dangerSoft,
      borderRadius: BorderRadius.circular(12),
    ),
    child: SelectableText(
      text,
      style: TextStyle(fontSize: 12.5, height: 1.5, color: SemColors.danger),
    ),
  );
}

/// 发布成功后的结果卡：两张二维码与可复制的源地址 / 安装码。
class PublishResultCard extends StatelessWidget {
  const PublishResultCard({
    super.key,
    required this.result,
    required this.onCopy,
  });

  final PublishResult result;
  final Future<void> Function(String text, String label) onCopy;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: SemColors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: SemColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.check_circle_rounded,
                color: SemColors.success,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  etx('ext.publish.view.published', [
                    result.name,
                    result.version,
                  ]),
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            etx('ext.publish.view.qrNote'),
            style: TextStyle(
              fontSize: 12,
              color: SemColors.textMuted,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            etx('ext.publish.view.installQr'),
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: SemColors.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          Center(
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
              ),
              child: QrImageView(
                data: result.installCode,
                size: 220,
                backgroundColor: Colors.white,
                padding: EdgeInsets.zero,
              ),
            ),
          ),
          const SizedBox(height: 18),
          Text(
            etx('ext.publish.view.sourceQr'),
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: SemColors.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          Center(
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
              ),
              child: QrImageView(
                data: result.sourceCode,
                size: 200,
                backgroundColor: Colors.white,
                padding: EdgeInsets.zero,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            etx('ext.publish.view.sourceQrNote'),
            style: TextStyle(
              fontSize: 11.5,
              color: SemColors.textMuted,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 14),
          _row(etx('ext.publish.view.sourceAddress'), result.sourceInput),
          const SizedBox(height: 6),
          _row(etx('ext.publish.view.branch'), result.branch),
          const SizedBox(height: 6),
          _row(etx('common.fingerprintLabel'), result.fingerprint),
          const SizedBox(height: 12),
          Text(
            etx('ext.publish.view.updateNote'),
            style: TextStyle(
              fontSize: 11.5,
              color: SemColors.textMuted,
              height: 1.55,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                onPressed: () =>
                    onCopy(result.sourceInput, etx('common.sourceAddress')),
                child: Text(etx('ext.publish.view.copySourceAddress')),
              ),
              OutlinedButton(
                onPressed: () => onCopy(
                  result.installCode,
                  etx('ext.publish.view.installCode'),
                ),
                child: Text(etx('ext.publish.view.copyInstallCode')),
              ),
              OutlinedButton(
                onPressed: () => onCopy(
                  result.sourceCode,
                  etx('ext.publish.view.sourceCode'),
                ),
                child: Text(etx('ext.publish.view.copySourceCode')),
              ),
              OutlinedButton(
                onPressed: () =>
                    onCopy(result.shareText, etx('ext.publish.view.shareText')),
                child: Text(etx('ext.publish.view.copyShareText')),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _row(String label, String value) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: TextStyle(fontSize: 11, color: SemColors.textMuted)),
      const SizedBox(height: 2),
      SelectableText(
        value,
        style: const TextStyle(fontSize: 12.5, height: 1.45),
      ),
    ],
  );
}
