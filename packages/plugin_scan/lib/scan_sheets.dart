import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:campus_core/campus_core.dart';

import 'scan_text.dart';

/// 取景框：圆角白框，中间透出相机画面。
class ScanWindow extends StatelessWidget {
  const ScanWindow({super.key});

  @override
  Widget build(BuildContext context) => Container(
    width: 232,
    height: 232,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: Colors.white70, width: 2),
    ),
  );
}

/// 扫码页底部的大按钮：实心（主操作）/ 描边（次操作）两态。
class ScanBigActionButton extends StatelessWidget {
  const ScanBigActionButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.filled = false,
    this.busy = false,
  });

  final IconData? icon;
  final String label;
  final VoidCallback? onPressed;
  final bool filled;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final bg = filled ? Colors.white : Colors.black.withValues(alpha: 0.55);
    final fg = filled ? Colors.black87 : Colors.white;
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onPressed,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: Colors.white38),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (busy)
              const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.black54,
                ),
              )
            else if (icon != null)
              Icon(icon, size: 22, color: fg),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 多码选择面板：一张图片识出多个二维码时让用户挑一个。
class ScanCodePickerSheet extends StatelessWidget {
  const ScanCodePickerSheet({super.key, required this.codes});

  final List<String> codes;

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              scn('picker.title', [codes.length]),
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: onSurface,
              ),
            ),
            const SizedBox(height: 4),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final c in codes)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.qr_code_2_rounded, size: 20),
                      title: Text(
                        c,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13.5, color: onSurface),
                      ),
                      onTap: () => Navigator.pop(context, c),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 二课签到面板：签到 / 签退方向由学校接口判定（报名码单向签到），
/// 按钮把学校的判定原文摆给用户看。
class ScanSignSheet extends StatefulWidget {
  const ScanSignSheet({
    super.key,
    required this.hdId,
    required this.hdActId,
    required this.raw,
    required this.submit,
    this.train = false,
  });

  final String hdId;
  final String hdActId;

  /// 原始二维码内容（复制 / 出问题时用户自己能核对）。
  final String raw;

  /// 报名（培训）码：另一个接口、单向签到，没有「签退」语义。
  final bool train;

  /// 提交签到，成功返回学校提示原文；失败抛 ApiError（学校原文）。
  final Future<String> Function() submit;

  @override
  State<ScanSignSheet> createState() => _ScanSignSheetState();
}

class _ScanSignSheetState extends State<ScanSignSheet> {
  bool _busy = false;
  String? _ok;
  String? _err;

  Future<void> _go() async {
    if (_busy || _ok != null) return;
    setState(() {
      _busy = true;
      _err = null;
    });
    try {
      final msg = await widget.submit();
      if (mounted) setState(() => _ok = msg.isEmpty ? scn('sign.done') : msg);
    } catch (e) {
      if (mounted) {
        setState(() => _err = e is ApiError ? e.message : scn('sign.failed'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.train ? scn('sign.titleTrain') : scn('sign.title'),
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: onSurface,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _ok != null
                  ? '$_ok'
                  : (_err ??
                        (widget.train
                            ? scn('sign.leadTrain')
                            : scn('sign.lead'))),
              style: TextStyle(
                fontSize: 14,
                height: 1.6,
                color: _err != null ? SemColors.danger : onSurface,
              ),
            ),
            if (_ok == null) ...[
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _busy ? null : _go,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                icon: _busy
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.how_to_reg_outlined, size: 20),
                label: Text(
                  _busy
                      ? scn('sign.submitting')
                      : (widget.train
                            ? scn('sign.submitTrain')
                            : scn('sign.submit')),
                  style: const TextStyle(fontSize: 15),
                ),
              ),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                TextButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: widget.raw));
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(scn('common.copiedCode')),
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  },
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  label: Text(scn('common.copyCode')),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(scn('common.continueScan')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 二课活动详情码面板：引导用户进 App 自己的活动详情页查看与报名。
class ScanDetailSheet extends StatelessWidget {
  const ScanDetailSheet({super.key, required this.raw, required this.onOpen});

  final String raw;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              scn('detail.title'),
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: onSurface,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              scn('detail.lead'),
              style: TextStyle(fontSize: 14, height: 1.6, color: onSurface),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: onOpen,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
              icon: const Icon(Icons.event_note_outlined, size: 20),
              label: Text(
                scn('detail.open'),
                style: const TextStyle(fontSize: 15),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                TextButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: raw));
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(scn('common.copiedCode')),
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  },
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  label: Text(scn('common.copyCode')),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(scn('common.continueScan')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 拓展模式的结果面板：网址 →「添加链接」，安装码 →「下载拓展」，
/// 第三方源 →「添加第三方源」；点下去把 [ScanOutcome] 带回调用方。
class ScanExtensionSheet extends StatelessWidget {
  const ScanExtensionSheet({super.key, required this.outcome});

  final ScanOutcome outcome;

  @override
  Widget build(BuildContext context) {
    final bundle = outcome is ScanBundleOutcome
        ? outcome as ScanBundleOutcome
        : null;
    final link = outcome is ScanLinkOutcome ? outcome as ScanLinkOutcome : null;
    final source = outcome is ScanSourceOutcome
        ? outcome as ScanSourceOutcome
        : null;
    final title = source != null
        ? scn('extension.sourceTitle')
        : (bundle != null
              ? scn('extension.bundleTitle')
              : scn('extension.linkTitle'));
    final label = source != null
        ? scn('extension.sourceAction')
        : (bundle != null
              ? scn('extension.bundleAction')
              : scn('extension.linkAction'));
    final icon = source != null
        ? Icons.hub_outlined
        : (bundle != null ? Icons.download_rounded : Icons.add_link_rounded);
    final bg = source != null || bundle != null
        ? SemColors.accent
        : SemColors.success;
    final fg = source != null || bundle != null
        ? (SemColors.isDark ? SemColors.bg : Colors.white)
        : (SemColors.isDark ? Colors.black : Colors.white);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 10),
            if (source != null) ...[
              if (source.name != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    source.name!,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                ),
              SelectableText(
                source.repo,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.5,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
              if (source.fingerprint != null) ...[
                const SizedBox(height: 4),
                Text(
                  scn('extension.fingerprint', [source.fingerprint]),
                  style: TextStyle(fontSize: 11.5, color: SemColors.textMuted),
                ),
              ],
            ] else if (bundle != null) ...[
              if (bundle.name != null || bundle.id != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    [bundle.name, bundle.id].whereType<String>().join(' · '),
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                ),
              SelectableText(
                bundle.url,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.5,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'sha256：${bundle.sha256.substring(0, 16)}…',
                style: TextStyle(fontSize: 11.5, color: SemColors.textMuted),
              ),
            ] else
              SelectableText(
                link?.url ?? outcome.raw,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.5,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: bg,
                  foregroundColor: fg,
                  minimumSize: const Size.fromHeight(46),
                ),
                onPressed: () => Navigator.pop(context, outcome),
                icon: Icon(icon, size: 19),
                label: Text(label),
              ),
            ),
            Row(
              children: [
                TextButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: outcome.raw));
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(scn('common.copied')),
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  },
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  label: Text(scn('common.copy')),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(scn('common.continueScan')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 通用扫码结果面板：内容可选可复制，网址可打开。
class ScanResultSheet extends StatelessWidget {
  const ScanResultSheet({super.key, required this.code, required this.onOpen});

  final String code;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final uri = Uri.tryParse(code);
    final isUrl =
        uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              scn('result.title'),
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 10),
            SelectableText(
              code,
              style: TextStyle(
                fontSize: 14,
                height: 1.5,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                TextButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: code));
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(scn('common.copied')),
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  },
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  label: Text(scn('common.copy')),
                ),
                if (isUrl)
                  TextButton.icon(
                    onPressed: onOpen,
                    icon: const Icon(Icons.open_in_new_rounded, size: 18),
                    label: Text(scn('result.open')),
                  ),
                const Spacer(),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(scn('common.continueScan')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
