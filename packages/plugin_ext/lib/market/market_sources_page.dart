import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'market_entry.dart';
import 'market_source.dart';
import 'market_source_share_sheet.dart';
import 'market_sources.dart';
import '../ext_text.dart';

/// 「插件源」页：官方目录 / 第三方源 / 指纹 / 添加 / 删除 / 刷新 / 扫码添加。
///
/// 重点是**指纹**：目录公钥是源自报的，App 只能保证「加进来之后不被换」，
/// 「第一次这个源是不是作者的」只能靠用户拿指纹和作者公布的那串对照。
class MarketSourcesPage extends StatefulWidget {
  const MarketSourcesPage({super.key});

  @override
  State<MarketSourcesPage> createState() => _MarketSourcesPageState();
}

class _MarketSourcesPageState extends State<MarketSourcesPage> {
  MarketSource get _official => MarketSource.I;
  ExtSourceStore get _sources => ExtSourceStore.I;

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message, style: const TextStyle(fontSize: 13)),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  Future<void> _remove(ExtSource src) async {
    final ok = await confirmRemoveSource(context, src);
    if (ok != true) return;
    await _sources.remove(src.id);
    _say(etx('ext.market.sourcesView.sourceRemoved', [src.label]));
  }

  Future<void> _scanToAdd(ScanCapability scan) async {
    final outcome = await scan.open(context, mode: ScanMode.addExtension);
    if (!mounted) return;
    if (outcome is ScanSourceOutcome) {
      await addScannedSource(context, outcome, onMessage: _say);
    } else if (outcome != null) {
      _say(etx('ext.market.sourcesView.scannedWrong'));
    }
  }

  @override
  Widget build(BuildContext context) {
    // 整页监听 AppState：悬浮顶栏开关改完要连 Scaffold 一起重建。
    return ListenableBuilder(
      listenable: AppState.I,
      builder: (context, _) {
        // 顶栏留白要在建 Scaffold 之前算（body 里的 MediaQuery 已被扣掉状态栏）。
        final topInset = glassTopInset(context);
        return Scaffold(
          extendBodyBehindAppBar: glassTopBarEnabled,
          appBar: glassAppBar(
            context,
            title: Text(etx('ext.market.sourcesView.header')),
          ),
          body: GlassFadedBody(
            barHeight: topInset,
            child: ListenableBuilder(
              // 官方目录 / 第三方源状态变化（刷新、增删）都就地重画。
              listenable: Listenable.merge([_official, _sources]),
              builder: (context, _) => _body(topInset),
            ),
          ),
        );
      },
    );
  }

  Widget _body(double topInset) {
    final official = _official;
    final sources = _sources;
    final scan = PluginRegistry.I.capability<ScanCapability>(PluginIds.scan);
    return ListView(
      // 顶部让出悬浮顶栏
      padding: EdgeInsets.fromLTRB(12, 8 + topInset, 12, 24),
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                etx('ext.market.sourcesView.intro'),
                style: TextStyle(
                  fontSize: 11.5,
                  color: SemColors.textMuted,
                  height: 1.6,
                ),
              ),
              const SizedBox(height: 14),
              _tile(
                title: etx('ext.market.sourcesView.officialTitle'),
                fingerprint: etx('ext.market.sourcesView.builtinKey'),
                subtitle: official.ready
                    ? etx('ext.market.sourcesView.officialMeta', [
                        official.entries.length,
                        official.fromCache
                            ? etx('ext.market.sourcesView.cached')
                            : (official.activeBase.isEmpty
                                  ? etx('ext.market.sourcesView.loaded')
                                  : official.activeBase),
                      ])
                    : (official.error.isEmpty
                          ? etx('ext.market.sourcesView.notFetched')
                          : official.error),
              ),
              for (final src in sources.sources)
                _tile(
                  title: src.label,
                  fingerprint: etx('ext.market.sourcesView.fingerprintMeta', [
                    src.fingerprint,
                  ]),
                  subtitle: sources.errorsBySource.containsKey(src.id)
                      ? sources.errorsBySource[src.id]!
                      : etx('ext.market.sourcesView.sourceMeta', [
                          (sources.entriesBySource[src.id] ?? []).length,
                          src.base,
                        ]),
                  onShare: () => showSourceShareSheet(context, src),
                  onRemove: () => _remove(src),
                ),
            ],
          ),
        ),
        AppCard(
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: FilledButton.tonal(
                      onPressed: () => addSourceFlow(context, onMessage: _say),
                      child: Text(etx('ext.market.sourcesView.addThirdParty')),
                    ),
                  ),
                  if (sources.sources.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: () => sources.refresh(),
                      child: Text(etx('ext.market.sourcesView.refresh')),
                    ),
                  ],
                ],
              ),
              if (scan != null) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => _scanToAdd(scan),
                    icon: const Icon(Icons.qr_code_scanner_outlined, size: 18),
                    label: Text(etx('ext.market.sourcesView.scanToAdd')),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// 输入地址 → 拉取预览 → 指纹确认 → 添加。失败时把原因交给 `onMessage`。
Future<void> addSourceFlow(
  BuildContext context, {
  void Function(String message)? onMessage,
}) async {
  final sources = ExtSourceStore.I;
  final input = await showAddSourceDialog(context);
  if (input == null || input.isEmpty) return;
  if (!context.mounted) return;

  try {
    final preview = await sources.preview(input);
    if (!context.mounted) return;
    final ok = await confirmSourceDialog(
      context,
      preview.draft,
      preview.entries,
    );
    if (ok == true) {
      await sources.add(preview.draft, preview.entries);
      onMessage?.call(
        etx('ext.market.sourcesView.sourceAdded', [preview.draft.label]),
      );
    }
  } catch (err) {
    onMessage?.call('$err'.replaceFirst('Bad state: ', ''));
  }
}

/// 扫到「第三方源安装码」后：拉一次目录 → 核对码里的指纹 → 用户确认 → 添加；
/// 二维码里的 `repo` 可以是 `owner/repo`，也可以是完整 https 目录地址。
Future<bool> addScannedSource(
  BuildContext context,
  ScanSourceOutcome source, {
  void Function(String message)? onMessage,
}) async {
  final sources = ExtSourceStore.I;
  try {
    // 自定义分支：二维码里给了 branch 且 repo 是 owner/repo 时，直接拼成
    // jsDelivr 的完整地址，避免只认 main/master 的默认规则。
    final branch = source.branch ?? '';
    final customBranch =
        branch.isNotEmpty &&
        branch != 'main' &&
        branch != 'master' &&
        !source.repo.contains('://');
    final input = customBranch
        ? 'https://cdn.jsdelivr.net/gh/${source.repo}@$branch/'
        : source.repo;
    final preview = await sources.preview(input);
    final expected = (source.fingerprint ?? '').toUpperCase();
    if (expected.isNotEmpty &&
        preview.draft.fingerprint.toUpperCase() != expected) {
      onMessage?.call(
        etx('ext.market.sourcesView.fingerprintMismatch', [
          expected,
          preview.draft.fingerprint,
        ]),
      );
      return false;
    }
    if (!context.mounted) return false;
    final ok = await confirmSourceDialog(
      context,
      preview.draft,
      preview.entries,
    );
    if (ok == true) {
      await sources.add(preview.draft, preview.entries);
      onMessage?.call(
        etx('ext.market.sourcesView.sourceAdded', [preview.draft.label]),
      );
      return true;
    }
  } catch (err) {
    onMessage?.call('$err'.replaceFirst('Bad state: ', ''));
  }
  return false;
}

Widget _tile({
  required String title,
  required String subtitle,
  required String fingerprint,
  VoidCallback? onShare,
  Future<void> Function()? onRemove,
}) => Padding(
  padding: EdgeInsets.only(bottom: 10),
  child: Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
            ),
            SizedBox(height: 2),
            Text(
              fingerprint,
              style: TextStyle(
                fontSize: 11.5,
                color: SemColors.accent,
                height: 1.4,
              ),
            ),
            SizedBox(height: 2),
            Text(
              subtitle,
              style: TextStyle(
                fontSize: 11,
                color: SemColors.textMuted,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
      if (onShare != null)
        IconButton(
          tooltip: etx('ext.market.sourcesView.shareTooltip'),
          visualDensity: VisualDensity.compact,
          onPressed: onShare,
          icon: Icon(Icons.qr_code_2, size: 18, color: SemColors.textMuted),
        ),
      if (onRemove != null)
        IconButton(
          tooltip: etx('ext.market.sourcesView.removeTooltip'),
          visualDensity: VisualDensity.compact,
          onPressed: () => onRemove(),
          icon: Icon(
            Icons.delete_outline,
            size: 18,
            color: SemColors.textMuted,
          ),
        ),
    ],
  ),
);

/// 输入源地址（`所有者/仓库` 或一个 https 地址）。
Future<String?> showAddSourceDialog(BuildContext context) =>
    showDialog<String>(context: context, builder: (_) => _AddSourceDialog());

class _AddSourceDialog extends StatefulWidget {
  const _AddSourceDialog();

  @override
  State<_AddSourceDialog> createState() => _AddSourceDialogState();
}

class _AddSourceDialogState extends State<_AddSourceDialog> {
  final _input = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _submit() {
    final v = _input.text.trim();
    if (v.isEmpty) {
      setState(() => _error = etx('ext.market.sourcesView.needSource'));
      return;
    }
    Navigator.pop(context, v);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(etx('ext.market.sourcesView.addThirdParty')),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            etx('ext.market.sourcesView.formHint'),
            style: TextStyle(fontSize: 12.5),
          ),
          SizedBox(height: 10),
          TextField(
            controller: _input,
            autofocus: true,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: etx('ext.market.sourcesView.sourceLabel'),
              hintText: etx('ext.market.sourcesView.sourceHint'),
            ),
          ),
          SizedBox(height: 8),
          Text(
            etx('ext.market.sourcesView.fingerprintNote'),
            style: TextStyle(
              fontSize: 11.5,
              color: SemColors.textMuted,
              height: 1.6,
            ),
          ),
          if (_error != null) ...[
            SizedBox(height: 8),
            Text(
              _error!,
              style: TextStyle(
                fontSize: 12,
                color: SemColors.danger,
                height: 1.5,
              ),
            ),
          ],
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(etx('common.cancel')),
      ),
      FilledButton(
        onPressed: _submit,
        child: Text(etx('ext.market.sourcesView.next')),
      ),
    ],
  );
}

/// 移除源之前的确认。
Future<bool?> confirmRemoveSource(BuildContext context, ExtSource src) =>
    showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(etx('ext.market.sourcesView.removeTitle', [src.label])),
        content: Text(
          etx('ext.market.sourcesView.removeDetail'),
          style: TextStyle(fontSize: 13, height: 1.6),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(etx('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(etx('ext.market.sourcesView.remove')),
          ),
        ],
      ),
    );

/// 添加源之前把**指纹**摆出来——这是这套「第三方源」唯一的信任来源。
Future<bool?> confirmSourceDialog(
  BuildContext context,
  ExtSource src,
  List<MarketEntry> entries,
) => showDialog<bool>(
  context: context,
  builder: (ctx) => AlertDialog(
    title: Text(etx('ext.market.sourcesView.addTitle', [src.label])),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            etx('ext.market.sourcesView.fingerprintLabel'),
            style: TextStyle(fontSize: 11.5, color: SemColors.textMuted),
          ),
          const SizedBox(height: 2),
          Text(
            src.fingerprint,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              letterSpacing: 0.6,
              color: SemColors.accent,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            etx('ext.market.sourcesView.addNote'),
            style: TextStyle(
              fontSize: 11.5,
              color: SemColors.textMuted,
              height: 1.6,
            ),
          ),
          const SizedBox(height: 12),
          _kv(etx('ext.market.sourcesView.addressLabel'), src.base),
          _kv(
            etx('ext.market.sourcesView.entriesLabel'),
            etx('ext.market.sourcesView.entriesList', [
              entries.length,
              entries.take(4).map((e) => e.name).join('、'),
              entries.length > 4 ? '…' : '',
            ]),
          ),
          const SizedBox(height: 10),
          Text(
            etx('ext.market.sourcesView.thirdPartyNote'),
            style: TextStyle(
              fontSize: 11.5,
              color: SemColors.danger,
              height: 1.6,
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(ctx, false),
        child: Text(etx('common.cancel')),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(ctx, true),
        child: Text(etx('ext.market.sourcesView.confirmAdd')),
      ),
    ],
  ),
);

Widget _kv(String k, String v) => Padding(
  padding: const EdgeInsets.only(bottom: 4),
  child: Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(
        width: 40,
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
