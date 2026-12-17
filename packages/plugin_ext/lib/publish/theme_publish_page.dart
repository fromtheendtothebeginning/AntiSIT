import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'package:campus_core/campus_core.dart';

import '../ext_text.dart';
import '../market/theme_install_store.dart';
import 'publish_models.dart';
import 'publish_service.dart';
import 'publish_settings.dart';
import 'publish_view.dart';

/// 「发布主题」页：把本机的一份自定义 JSON 主题发到 GitHub / Gitee 的签名市场源，
/// 与拓展共用同一份目录（`market.json` / `market.json.sig`）和本机发布密钥。
///
/// Token 与签名私钥只进系统加密存储，页面只负责填表、进度与结果展示。
class ThemePublishPage extends StatefulWidget {
  const ThemePublishPage({super.key, this.service});

  final PublishService? service;

  @override
  State<ThemePublishPage> createState() => _ThemePublishPageState();
}

class _ThemePublishPageState extends State<ThemePublishPage> {
  final _token = TextEditingController();
  final _repo = TextEditingController();
  final _branch = TextEditingController();
  final _name = TextEditingController();
  final _id = TextEditingController();
  final _version = TextEditingController();
  final _desc = TextEditingController();
  final _author = TextEditingController();
  final _icon = TextEditingController();

  PublishProvider _provider = PublishProvider.github;
  JsonThemePlugin? _selected;
  bool _obscure = true;
  bool _loading = true;
  bool _busy = false;
  String? _step;
  String? _error;
  String? _fingerprint;
  ThemePublishResult? _result;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [
      _token,
      _repo,
      _branch,
      _name,
      _id,
      _version,
      _desc,
      _author,
      _icon,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      if (!ThemeInstallStore.I.loaded) await ThemeInstallStore.I.load();
      final config = await PublishSettings.loadConfig();
      final key = await PublishSettings.ensureKey();
      final provider = config?.provider ?? PublishProvider.github;
      final token = await PublishSettings.readToken(provider);
      if (!mounted) return;
      final themes = PluginRegistry.I.customThemes;
      setState(() {
        _provider = provider;
        _repo.text = config?.repoInput ?? '';
        _branch.text = config?.branch ?? '';
        _token.text = token ?? '';
        _fingerprint = publishKeyFingerprint(key.publicKey);
        if (themes.isNotEmpty) _applyTheme(themes.first);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = etx('ext.publish.page.settingsFailed', [e]);
      });
    }
  }

  void _applyTheme(JsonThemePlugin t) {
    _selected = t;
    _name.text = t.name;
    _id.text = t.id;
    _desc.text = t.desc;
    _author.text = t.author;
    _version.text = ThemeInstallStore.I.metaOf(t.id)?.version ?? '1.0.0';
  }

  Future<void> _switchProvider(PublishProvider provider) async {
    final token = await PublishSettings.readToken(provider);
    if (!mounted) return;
    setState(() {
      _provider = provider;
      _token.text = token ?? '';
      _error = null;
      _result = null;
    });
  }

  Future<PublishConfig?> _saveConfig({bool toast = true}) async {
    final PublishConfig config;
    try {
      config = PublishConfig.parse(
        provider: _provider,
        input: _repo.text,
        branch: _branch.text,
      );
    } on FormatException catch (e) {
      setState(() => _error = e.message);
      return null;
    }
    if (_token.text.trim().isEmpty) {
      setState(
        () => _error = etx('ext.publish.page.tokenMissing', [_provider.label]),
      );
      return null;
    }
    await PublishSettings.saveConfig(config);
    await PublishSettings.writeToken(_provider, _token.text);
    if (!mounted) return config;
    setState(() => _error = null);
    if (toast) _snack(etx('ext.publish.page.settingsSaved'));
    return config;
  }

  Future<void> _publish() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _error = null;
      _result = null;
    });
    final selected = _selected;
    if (selected == null) {
      setState(() => _error = etx('ext.themePublish.page.noThemes'));
      return;
    }
    final config = await _saveConfig(toast: false);
    if (config == null || !mounted) return;
    setState(() {
      _busy = true;
      _step = etx('ext.publish.page.preparing');
    });
    try {
      final service = widget.service ?? PublishService();
      final result = await service.publishTheme(
        request: ThemePublishRequest(
          theme: selected,
          id: _id.text,
          version: _version.text,
          desc: _desc.text,
          author: _author.text,
          icon: _icon.text,
        ),
        config: config,
        token: _token.text.trim(),
        onStep: (step) {
          if (mounted) setState(() => _step = step);
        },
        confirmCreateRepo: () => _confirmCreate(config),
      );
      if (!mounted) return;
      setState(() {
        _result = result;
        _fingerprint = result.fingerprint;
      });
    } catch (e) {
      if (mounted) setState(() => _error = _friendly(e));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _step = null;
        });
      }
    }
  }

  Future<bool> _confirmCreate(PublishConfig config) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          etx('ext.publish.page.newRepoTitle', [config.owner, config.repo]),
        ),
        content: Text(
          etx('ext.publish.page.newRepoDetail'),
          style: const TextStyle(fontSize: 13, height: 1.6),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(etx('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(etx('ext.publish.page.createAndPublish')),
          ),
        ],
      ),
    );
    return ok == true;
  }

  static String _friendly(Object e) {
    if (e is FormatException) return e.message;
    if (e is StateError) return e.message;
    if (e is TimeoutException) return etx('ext.publish.page.timeout');
    return '$e';
  }

  void _snack(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text, style: TextStyle(fontSize: 13)),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  Future<void> _copy(String text, String label) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) _snack(etx('ext.publish.page.copied', [label]));
  }

  @override
  Widget build(BuildContext context) {
    final themes = PluginRegistry.I.customThemes;
    final selected = themes.contains(_selected) ? _selected : null;
    return ListenableBuilder(
      listenable: AppState.I,
      builder: (context, _) {
        final topInset = glassTopInset(context);
        return Scaffold(
          extendBodyBehindAppBar: glassTopBarEnabled,
          appBar: glassAppBar(
            context,
            title: Text(etx('ext.themePublish.page.title')),
            actions: [
              IconButton(
                tooltip: etx('ext.publish.page.saveSettings'),
                onPressed: _busy ? null : () => _saveConfig(),
                icon: const Icon(Icons.save_outlined),
              ),
            ],
          ),
          body: GlassFadedBody(
            barHeight: topInset,
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : ListView(
                    padding: EdgeInsets.fromLTRB(16, 12 + topInset, 16, 32),
                    children: [
                      _sectionCard(
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              etx('ext.themePublish.page.themeLabel'),
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              etx('ext.themePublish.page.themeHint'),
                              style: TextStyle(
                                fontSize: 11.5,
                                color: SemColors.textMuted,
                                height: 1.5,
                              ),
                            ),
                            const SizedBox(height: 10),
                            if (themes.isEmpty)
                              Text(
                                etx('ext.themePublish.page.noThemes'),
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: SemColors.textSecondary,
                                  height: 1.6,
                                ),
                              )
                            else
                              DropdownButtonFormField<JsonThemePlugin>(
                                key: ValueKey('theme-${selected?.id ?? ''}'),
                                initialValue: selected,
                                isExpanded: true,
                                items: [
                                  for (final t in themes)
                                    DropdownMenuItem(
                                      value: t,
                                      child: Text(
                                        '${t.name}（${t.id}）',
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                ],
                                onChanged: _busy
                                    ? null
                                    : (t) {
                                        if (t == null) return;
                                        setState(() => _applyTheme(t));
                                      },
                                decoration: InputDecoration(
                                  isDense: true,
                                  helperText: etx(
                                    'ext.themePublish.page.themeSourceHint',
                                  ),
                                  helperMaxLines: 2,
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      _field(
                        controller: _name,
                        label: etx('ext.themePublish.page.nameLabel'),
                        hint: etx('ext.themePublish.page.nameHint'),
                      ),
                      const SizedBox(height: 10),
                      _field(
                        controller: _id,
                        label: etx('ext.themePublish.page.idLabel'),
                        hint: etx('ext.themePublish.page.idHint'),
                      ),
                      const SizedBox(height: 10),
                      _field(
                        controller: _version,
                        label: etx('ext.themePublish.page.versionLabel'),
                        hint: etx('ext.themePublish.page.versionHint'),
                      ),
                      const SizedBox(height: 10),
                      _field(
                        controller: _desc,
                        label: etx('ext.themePublish.page.descLabel'),
                        hint: etx('ext.themePublish.page.descHint'),
                      ),
                      const SizedBox(height: 10),
                      _field(
                        controller: _author,
                        label: etx('ext.themePublish.page.authorLabel'),
                        hint: etx('ext.themePublish.page.authorHint'),
                      ),
                      const SizedBox(height: 10),
                      _field(
                        controller: _icon,
                        label: etx('ext.themePublish.page.iconLabel'),
                        hint: etx('ext.themePublish.page.iconHint'),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        '${etx('ext.themePublish.page.categoryLabel')}：${etx('ext.market.view.themeCategory')}',
                        style: TextStyle(
                          fontSize: 12,
                          color: SemColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 18),
                      SegmentedButton<PublishProvider>(
                        segments: [
                          for (final p in PublishProvider.values)
                            ButtonSegment(value: p, label: Text(p.label)),
                        ],
                        selected: {_provider},
                        onSelectionChanged: _busy
                            ? null
                            : (s) => _switchProvider(s.first),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _token,
                        enabled: !_busy,
                        obscureText: _obscure,
                        autocorrect: false,
                        enableSuggestions: false,
                        decoration: InputDecoration(
                          labelText: '${_provider.label} Personal Access Token',
                          hintText: _provider == PublishProvider.github
                              ? 'ghp_… / github_pat_…'
                              : etx('ext.publish.page.giteeTokenUrl'),
                          helperText: etx('ext.publish.page.tokenNote', [
                            _provider == PublishProvider.github
                                ? etx('ext.publish.page.githubPermission')
                                : etx('ext.publish.page.giteePermission'),
                          ]),
                          helperMaxLines: 2,
                          suffixIcon: IconButton(
                            tooltip: _obscure
                                ? etx('ext.publish.page.show')
                                : etx('ext.publish.page.hide'),
                            onPressed: () =>
                                setState(() => _obscure = !_obscure),
                            icon: Icon(
                              _obscure
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _repo,
                        enabled: !_busy,
                        autocorrect: false,
                        decoration: InputDecoration(
                          labelText: etx('ext.publish.page.repoLabel'),
                          hintText: 'yourname/antisit-plugins',
                          helperText: etx('ext.themePublish.page.repoHelper'),
                          helperMaxLines: 2,
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _branch,
                        enabled: !_busy,
                        autocorrect: false,
                        decoration: InputDecoration(
                          labelText: etx('ext.publish.page.branchLabel'),
                          hintText: etx('ext.publish.page.branchHint'),
                        ),
                      ),
                      const SizedBox(height: 14),
                      PublishFingerprintCard(
                        fingerprint: _fingerprint,
                        onCopy: _copy,
                      ),
                      const SizedBox(height: 16),
                      if (_busy) ...[
                        const LinearProgressIndicator(minHeight: 3),
                        const SizedBox(height: 8),
                        Text(
                          _step ?? etx('ext.publish.page.publishing'),
                          style: TextStyle(
                            fontSize: 12.5,
                            color: SemColors.textMuted,
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      FilledButton.icon(
                        onPressed: _busy ? null : _publish,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(52),
                        ),
                        icon: const Icon(Icons.cloud_upload_outlined),
                        label: Text(
                          etx('ext.publish.page.publishTo', [_provider.label]),
                        ),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 14),
                        PublishErrorCard(text: _error!),
                      ],
                      if (_result != null) ...[
                        const SizedBox(height: 18),
                        ThemePublishResultCard(result: _result!, onCopy: _copy),
                      ],
                    ],
                  ),
          ),
        );
      },
    );
  }

  Widget _sectionCard(Widget child) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: SemColors.card,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: SemColors.border),
    ),
    child: child,
  );

  Widget _field({
    required TextEditingController controller,
    required String label,
    required String hint,
  }) => TextField(
    controller: controller,
    enabled: !_busy,
    autocorrect: false,
    decoration: InputDecoration(
      labelText: label,
      hintText: hint,
      helperMaxLines: 2,
    ),
  );
}

/// 主题发布成功后的结果卡：源二维码 + 可复制的源地址 / 分享文案。
class ThemePublishResultCard extends StatelessWidget {
  const ThemePublishResultCard({
    super.key,
    required this.result,
    required this.onCopy,
  });

  final ThemePublishResult result;
  final Future<void> Function(String text, String label) onCopy;

  @override
  Widget build(BuildContext context) => Container(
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
          etx('ext.themePublish.page.resultNote'),
          style: TextStyle(
            fontSize: 12,
            color: SemColors.textMuted,
            height: 1.5,
          ),
        ),
        const SizedBox(height: 14),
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
          etx('ext.themePublish.page.resultUpdateNote'),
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
              onPressed: () =>
                  onCopy(result.sourceCode, etx('ext.publish.view.sourceCode')),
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
