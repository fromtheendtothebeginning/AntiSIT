import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:campus_core/campus_core.dart';

import '../workshop/workshop_models.dart';
import '../workshop/workshop_store.dart';
import 'publish_models.dart';
import 'publish_service.dart';
import 'publish_settings.dart';
import 'publish_view.dart';
import '../ext_text.dart';

/// 「发布拓展」页：把工坊草稿推到 GitHub / Gitee，生成市场源与直装二维码。
///
/// Token 与签名私钥只进系统加密存储，页面只负责填表、进度与结果展示。
class PublishPage extends StatefulWidget {
  const PublishPage({
    super.key,
    required this.draft,
    this.workshop,
    this.service,
  });

  final WorkshopDraft draft;
  final WorkshopStore? workshop;
  final PublishService? service;

  @override
  State<PublishPage> createState() => _PublishPageState();
}

class _PublishPageState extends State<PublishPage> {
  final _token = TextEditingController();
  final _repo = TextEditingController();
  final _branch = TextEditingController();

  PublishProvider _provider = PublishProvider.github;
  bool _obscure = true;
  bool _loading = true;
  bool _busy = false;
  String? _step;
  String? _error;
  String? _fingerprint;
  PublishResult? _result;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _token.dispose();
    _repo.dispose();
    _branch.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final config = await PublishSettings.loadConfig();
      final key = await PublishSettings.ensureKey();
      final provider = config?.provider ?? PublishProvider.github;
      final token = await PublishSettings.readToken(provider);
      if (!mounted) return;
      setState(() {
        _provider = provider;
        _repo.text = config?.repoInput ?? '';
        _branch.text = config?.branch ?? '';
        _token.text = token ?? '';
        _fingerprint = publishKeyFingerprint(key.publicKey);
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

  /// 校验并保存设置；失败返回 null（错误显示在页面上）。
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
    final config = await _saveConfig(toast: false);
    if (config == null || !mounted) return;
    setState(() {
      _busy = true;
      _step = etx('ext.publish.page.preparing');
    });
    try {
      final service =
          widget.service ?? PublishService(workshop: widget.workshop);
      final result = await service.publish(
        draft: widget.draft,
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
    final m = widget.draft.manifest;
    // 整页监听 AppState：悬浮玻璃顶栏开关改完要连 Scaffold 一起重建。
    return ListenableBuilder(
      listenable: AppState.I,
      builder: (context, _) {
        // 顶栏留白要在建 Scaffold 之前算（body 里的 MediaQuery 已扣掉状态栏）。
        final topInset = glassTopInset(context);
        return Scaffold(
          extendBodyBehindAppBar: glassTopBarEnabled,
          appBar: glassAppBar(
            context,
            title: Text(etx('ext.publish.page.title')),
            actions: [
              IconButton(
                tooltip: etx('ext.publish.page.saveSettings'),
                onPressed: _busy ? null : () => _saveConfig(),
                icon: Icon(Icons.save_outlined),
              ),
            ],
          ),
          body: GlassFadedBody(
            barHeight: topInset,
            child: _loading
                ? Center(child: CircularProgressIndicator())
                : ListView(
                    padding: EdgeInsets.fromLTRB(16, 12 + topInset, 16, 32),
                    children: [
                      PublishHeaderCard(manifest: m),
                      SizedBox(height: 14),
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
                      SizedBox(height: 14),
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
                      SizedBox(height: 4),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: () => _copy(
                            _provider.tokenUrl,
                            etx('ext.publish.page.tokenUrl'),
                          ),
                          icon: Icon(Icons.open_in_new_rounded, size: 16),
                          label: Text(
                            etx('ext.publish.page.copyTokenUrl', [
                              _provider.label,
                            ]),
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                      ),
                      SizedBox(height: 6),
                      TextField(
                        controller: _repo,
                        enabled: !_busy,
                        autocorrect: false,
                        decoration: InputDecoration(
                          labelText: etx('ext.publish.page.repoLabel'),
                          hintText: 'yourname/antisit-plugins',
                          helperText: etx('ext.publish.page.repoHelper'),
                          helperMaxLines: 2,
                        ),
                      ),
                      SizedBox(height: 12),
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
                        PublishResultCard(result: _result!, onCopy: _copy),
                      ],
                    ],
                  ),
          ),
        );
      },
    );
  }
}
