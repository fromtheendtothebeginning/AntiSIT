import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'score_target_service.dart';
import 'score_text.dart';

/// 三级页面：调整本机二课达标线（只改对比线，不改学校返回的分数）。
/// 修改按入学年级保存在本机、优先于远端配置；留空表示该项不比较。
class ScoreTargetSettingsPage extends StatefulWidget {
  const ScoreTargetSettingsPage({super.key, this.cohort});

  /// 当前年级（入学年）；不传时依次用直连凭据 / 学籍缓存里填的年级。
  final String? cohort;

  @override
  State<ScoreTargetSettingsPage> createState() =>
      _ScoreTargetSettingsPageState();
}

class _ScoreTargetSettingsPageState extends State<ScoreTargetSettingsPage> {
  bool _loading = true;
  String? _err;
  ScoreTargetPolicy _policy = const ScoreTargetPolicy();
  String _cohort = '';
  bool _hasLocal = false;

  TextEditingController _total = TextEditingController();
  final List<TextEditingController> _groups = [];
  final List<TextEditingController> _subs = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _total.dispose();
    for (final c in _groups) {
      c.dispose();
    }
    for (final c in _subs) {
      c.dispose();
    }
    super.dispose();
  }

  void _resetControllers() {
    _total.dispose();
    for (final c in _groups) {
      c.dispose();
    }
    for (final c in _subs) {
      c.dispose();
    }
    _groups.clear();
    _subs.clear();
    _total = TextEditingController();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _err = null;
    });
    try {
      // 默认年级来自上次成绩快照，使用前才等待缓存读取，不把它挂在启动关键路径上。
      await AppState.I.ensureToolCacheLoaded();
      final targets = await ScoreTargets.load();
      final cohort = resolveScoreCohort(widget.cohort);
      final policy = targets.forCohort(cohort);
      _resetControllers();
      _cohort = cohort;
      _policy = policy;
      _hasLocal = targets.localOverrideFor(cohort) != null;
      _total.text = formatScoreTargetInput(policy.total);
      _groups.addAll([
        for (final g in policy.groups)
          TextEditingController(text: formatScoreTargetInput(g.target)),
      ]);
      _subs.addAll([
        for (final s in policy.subs)
          TextEditingController(text: formatScoreTargetInput(s.target)),
      ]);
      if (mounted) setState(() => _loading = false);
    } catch (e) {
      if (mounted) {
        setState(() {
          _err = '$e';
          _loading = false;
        });
      }
    }
  }

  Future<void> _save() async {
    setState(() => _err = null);
    try {
      final policy = ScoreTargetPolicy(
        label: _policy.label,
        total: parseScoreTarget(_total),
        groups: [
          for (var i = 0; i < _policy.groups.length; i++)
            ScoreGroupTarget(
              keywords: _policy.groups[i].keywords,
              target: parseScoreTarget(_groups[i]),
              noExpand: _policy.groups[i].noExpand,
            ),
        ],
        subs: [
          for (var i = 0; i < _policy.subs.length; i++)
            ScoreSubTarget(
              keywords: _policy.subs[i].keywords,
              target: parseScoreTarget(_subs[i]),
            ),
        ],
      );
      await ScoreTargets.saveLocalOverride(
        _cohort.isEmpty ? null : _cohort,
        policy,
      );
      if (!mounted) return;
      setState(() => _hasLocal = true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(sc('targets.saved')),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } on FormatException catch (e) {
      if (mounted) setState(() => _err = e.message);
    } catch (e) {
      if (mounted) setState(() => _err = '$e');
    }
  }

  Future<void> _reset() async {
    await ScoreTargets.saveLocalOverride(
      _cohort.isEmpty ? null : _cohort,
      null,
    );
    await _load();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(sc('targets.resetDone')),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _openConnect() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const ConnectPage()));
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    // 整页监听 AppState：悬浮玻璃顶栏开关改完要连 Scaffold 一起重建
    return ListenableBuilder(
      listenable: AppState.I,
      builder: (context, _) {
        // 顶栏留白要在建 Scaffold 之前算（body 里的 MediaQuery 已被扣掉状态栏）
        final topInset = glassTopInset(context);
        return Scaffold(
          extendBodyBehindAppBar: glassTopBarEnabled,
          appBar: glassAppBar(context, title: Text(sc('targets.title'))),
          body: GlassFadedBody(
            barHeight: topInset,
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : ListView(
                    // 顶部让出悬浮顶栏
                    padding: EdgeInsets.fromLTRB(12, 8 + topInset, 12, 24),
                    children: [
                      AppCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _cohort.isEmpty
                                  ? sc('targets.noCohort')
                                  : sc('targets.cohort', [_cohort]),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _cohort.isEmpty
                                  ? sc('targets.noCohortHint')
                                  : (_hasLocal
                                        ? sc('targets.localInUse')
                                        : sc('targets.remoteInUse')),
                              style: TextStyle(
                                fontSize: 12,
                                color: SemColors.textSecondary,
                                height: 1.6,
                              ),
                            ),
                            if (_cohort.isEmpty)
                              Align(
                                alignment: Alignment.centerLeft,
                                child: TextButton.icon(
                                  onPressed: _openConnect,
                                  icon: const Icon(
                                    Icons.edit_outlined,
                                    size: 16,
                                  ),
                                  label: Text(sc('targets.goConnect')),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      AppCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              sc('targets.totalTitle'),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              sc('targets.totalHint'),
                              style: TextStyle(
                                fontSize: 11.5,
                                color: SemColors.textMuted,
                              ),
                            ),
                            const SizedBox(height: 8),
                            TextField(
                              controller: _total,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: InputDecoration(
                                suffixText: sc('targets.unit'),
                                hintText: sc('targets.totalPlaceholder'),
                                isDense: true,
                                border: const OutlineInputBorder(),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (_policy.groups.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        AppCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                sc('targets.groupTitle'),
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                sc('targets.groupHint'),
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: SemColors.textMuted,
                                ),
                              ),
                              const SizedBox(height: 6),
                              for (var i = 0; i < _policy.groups.length; i++)
                                _targetRow(
                                  label: _policy.groups[i].keywords.join(' / '),
                                  controller: _groups[i],
                                ),
                            ],
                          ),
                        ),
                      ],
                      if (_policy.subs.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        AppCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                sc('targets.subTitle'),
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                sc('targets.subHint'),
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: SemColors.textMuted,
                                ),
                              ),
                              const SizedBox(height: 6),
                              for (var i = 0; i < _policy.subs.length; i++)
                                _targetRow(
                                  label: _policy.subs[i].keywords.join(' / '),
                                  controller: _subs[i],
                                ),
                            ],
                          ),
                        ),
                      ],
                      if (_err != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Text(
                            _err!,
                            style: TextStyle(
                              fontSize: 12,
                              color: SemColors.danger,
                              height: 1.6,
                            ),
                          ),
                        ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: _hasLocal ? _reset : null,
                              child: Text(sc('targets.reset')),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: FilledButton(
                              onPressed: _save,
                              child: Text(sc('targets.save')),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        sc('targets.footnote'),
                        style: TextStyle(
                          fontSize: 11.5,
                          color: SemColors.textMuted,
                          height: 1.6,
                        ),
                      ),
                    ],
                  ),
          ),
        );
      },
    );
  }

  /// 一行「目标名 + 数字输入框」。
  Widget _targetRow({
    required String label,
    required TextEditingController controller,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: SemColors.textSecondary),
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 92,
            child: TextField(
              controller: controller,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              textAlign: TextAlign.end,
              decoration: InputDecoration(
                suffixText: sc('targets.unit'),
                isDense: true,
                border: const OutlineInputBorder(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
