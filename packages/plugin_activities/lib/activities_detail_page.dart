import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:campus_core/campus_core.dart';

import 'activities_text.dart';

import 'activities_state.dart';

/// 活动详情页：展示学校元信息与报名方式，并提交在线报名。
class ActivityDetailPage extends StatefulWidget {
  const ActivityDetailPage({super.key, required this.id, this.activity});

  final String id;

  /// 列表项数据：详情接口只返回 id/hdms/quota/signup，其余元信息从这里取。
  final Map<String, dynamic>? activity;

  @override
  State<ActivityDetailPage> createState() => _ActivityDetailPageState();
}

class _ActivityDetailPageState extends State<ActivityDetailPage> {
  bool _loading = true;
  String? _err;
  Map<String, dynamic>? _data;
  bool _signingUp = false;

  /// 报名成功后的工作流实例 ID（学校侧审批记录，可凭它追溯进度）。
  String? _signedInstanceId;

  /// 报名被学校明确拒绝后记住原因（名额满 / 条件不符），按钮直接显示对应状态。
  SignupBlock? _blocked;

  /// 已报名：本次会话报过、学校详情 signed、或列表项 signed 三者之一。
  bool get _signed =>
      _signedInstanceId != null ||
      _data?['signed'] == true ||
      widget.activity?['signed'] == true;

  /// 不可报名状态：本次提交被拒的原因优先，其次看学校数据里的人数 / 状态原文。
  SignupBlock? get _blockState {
    if (_blocked != null) return _blocked;
    final a = _data;
    if (a == null) return null;
    if (isIneligibleSignup(a)) return SignupBlock.ineligible;
    if (isFullSignup(a)) return SignupBlock.full;
    return null;
  }

  @override
  void initState() {
    super.initState();
    _data = widget.activity == null
        ? null
        : Map<String, dynamic>.from(widget.activity!);
    _load();
  }

  /// 拉详情并与列表项数据合并（详情覆盖同名键）。
  Future<void> _load() async {
    final hasBase = _data != null && _data!.isNotEmpty;
    setState(() {
      _loading = !hasBase;
      _err = null;
    });
    try {
      final r = await ApiClient.I.activityDetail(widget.id);
      _data = {...?_data, ...?r['data'] as Map<String, dynamic>?};
    } catch (e) {
      if (_data == null || _data!.isEmpty) {
        _err = e is ApiError ? e.message : e.toString();
        if (mounted) showErr(context, e, title: act('detail.loadFailed'));
      } else if (mounted) {
        showErr(context, e, title: act('detail.refreshFailed'));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _copy(String label, String value) {
    Clipboard.setData(ClipboardData(text: value));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(act('detail.copied', [label, value])),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// 报名信息由学校系统预填，点一下确认直接提交。
  Future<void> _confirmSignup() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text(act('detail.confirmSignup')),
        content: Text(
          act('detail.confirmBody', [_data?['name'] ?? '']),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: Text(act('detail.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: Text(act('detail.confirmSignup')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final iid = await _submitSignup();
    if (iid != null) _showSignupResult(iid);
  }

  /// 提交报名：成功返回申请编号（学校没给时为空串），失败返回 null。
  /// 写操作防重：提交中按钮禁用；超时 / 网络错误结果不确定时必须人工确认后再重试。
  Future<String?> _submitSignup() async {
    setState(() => _signingUp = true);
    try {
      final r = await ApiClient.I.activitySignup(widget.id);
      final iid = (((r['data'] as Map?)?['instance_id'] ?? '').toString());
      if (mounted) setState(() => _signedInstanceId = iid);
      return iid;
    } on ApiError catch (e) {
      if (!mounted) return null;
      final block = signupBlockOfError(e.message);
      if (block != null) {
        setState(() => _blocked = block);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.message),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return null;
      }
      // 口径：只有「确定没被执行」才说失败，连接重置 / 502 / 504 一律按结果未确认，
      // 否则用户会当成失败立即重提，而学校可能已经生成了一条申请。
      final uncertain = writeOutcomeUncertain(e);
      if (uncertain) {
        showDialog(
          context: context,
          builder: (dialogCtx) => AlertDialog(
            title: Text(act('detail.uncertain')),
            content: Text(
              '${e.message}\n\n${act('detail.uncertainHint')}',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogCtx).pop(),
                child: Text(act('detail.ok')),
              ),
            ],
          ),
        );
      } else {
        showErr(context, e, title: act('detail.signupFailed'));
      }
      return null;
    } finally {
      if (mounted) setState(() => _signingUp = false);
    }
  }

  void _showSignupResult(String iid) {
    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text(act('detail.signupSubmitted')),
        content: Text(
          iid.isEmpty
              ? act('detail.submitDesc')
              : act('detail.submitDescWithId', [iid]),
        ),
        actions: [
          if (iid.isNotEmpty)
            TextButton(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: iid));
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(act('detail.codeCopied')),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              },
              child: Text(act('detail.copyCode')),
            ),
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: Text(act('detail.ok')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final signup = (_data?['signup'] as Map<String, dynamic>?) ?? {};
    final a = _data;
    final state = a == null ? null : activityStateOf(a);
    return ListenableBuilder(
      listenable: AppState.I,
      builder: (context, _) {
        final topInset = glassTopInset(context);
        return Scaffold(
          extendBodyBehindAppBar: glassTopBarEnabled,
          appBar: glassAppBar(context, title: Text(act('detail.title'))),
          bottomNavigationBar: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
              child: _signupButton(state),
            ),
          ),
          body: GlassFadedBody(
            barHeight: topInset,
            child: PageStateView(
              loading: _loading,
              error: _err,
              onRetry: _load,
              child: ListView(
                padding: EdgeInsets.fromLTRB(12, 8 + topInset, 12, 24),
                children: [
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (a != null)
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              Capsule(
                                activityStateText(activityStateOf(a)),
                                color: activityStateColor(activityStateOf(a)),
                              ),
                              if (_signed)
                                Capsule(act('card.signedUp'), color: SemColors.success),
                              if (a['backfill'] as bool? ?? false)
                                Capsule(act('card.later'), color: SemColors.info),
                              if ('${a['dlmc'] ?? ''}'.trim().isNotEmpty)
                                Capsule(
                                  '${a['dlmc']}',
                                  color: SemColors.accent,
                                ),
                              if ('${a['lbmc'] ?? ''}'.trim().isNotEmpty)
                                Capsule(
                                  '${a['lbmc']}',
                                  color: SemColors.accent,
                                ),
                            ],
                          ),
                        if (a != null) const SizedBox(height: 10),
                        Text(
                          '${a?['name'] ?? ''}',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: SemColors.textPrimary,
                          ),
                        ),
                        const Divider(height: 24),
                        _kv(
                          act('detail.when'),
                          '${a?['start'] ?? '-'} ~ ${a?['end'] ?? '-'}',
                        ),
                        _kv(
                          act('detail.signupWhen'),
                          '${a?['bm_start'] ?? '-'} ~ ${a?['bm_end'] ?? '-'}',
                        ),
                        _kv(act('detail.quota'), '${a?['quota'] ?? '-'}'),
                        _kv(act('detail.campus'), '${a?['campus'] ?? '-'}'),
                        _kv(act('detail.host'), '${a?['host'] ?? '-'}'),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (signup.isNotEmpty)
                    AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            act('detail.how'),
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 8),
                          for (final qq
                              in ((signup['qq'] as List?) ?? const []))
                            _contact(act('detail.qq'), '$qq'),
                          for (final ph
                              in ((signup['phone'] as List?) ?? const []))
                            _contact(act('detail.phone'), '$ph'),
                          for (final tips
                              in ((signup['tips'] as List?) ?? const []))
                            _bullet('$tips'),
                          for (final line
                              in ((signup['contact_lines'] as List?) ??
                                  const []))
                            _bullet('$line'),
                        ],
                      ),
                    ),
                  const SizedBox(height: 10),
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          act('detail.about'),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 8),
                        SelectableText(
                          '${_data?['hdms'] ?? act('detail.noAbout')}',
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.7,
                            color: SemColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _kv(String k, String v) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 68,
          child: Text(
            k,
            style: TextStyle(fontSize: 13, color: SemColors.textMuted),
          ),
        ),
        Expanded(child: Text(v, style: const TextStyle(fontSize: 13))),
      ],
    ),
  );

  /// 底部报名按钮：只在报名窗口内可点；已报名 / 人满 / 条件不符 / 加载中禁用。
  Widget _signupButton(ActivityState? state) {
    if (_signed) {
      return FilledButton.icon(
        onPressed: null,
        icon: const Icon(Icons.check_circle_rounded, size: 18),
        label: Text(act('card.signedUp')),
      );
    }
    final block = state == ActivityState.signing ? _blockState : null;
    if (block != null) {
      return FilledButton.icon(
        onPressed: null,
        icon: Icon(
          block == SignupBlock.full
              ? Icons.group_off_rounded
              : Icons.block_rounded,
          size: 18,
        ),
        label: Text(
                    block == SignupBlock.full
                        ? act('detail.fullNoSignup')
                        : act('detail.notEligible'),
                  ),
      );
    }
    final enabled = state == ActivityState.signing && !_loading && !_signingUp;
    return FilledButton.icon(
      onPressed: enabled ? _confirmSignup : null,
      icon: _signingUp
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.how_to_reg_rounded, size: 18),
      label: Text(
        _signingUp
            ? act('detail.submitting')
            : switch (state) {
                ActivityState.signing => act('detail.online'),
                ActivityState.upcoming => act('detail.notOpen'),
                ActivityState.ended => act('detail.closed'),
                null => act('detail.online'),
              },
      ),
    );
  }

  Widget _bullet(String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.only(top: 7),
          child: Icon(Icons.circle, size: 4, color: SemColors.textMuted),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: TextStyle(fontSize: 12, color: SemColors.textSecondary),
          ),
        ),
      ],
    ),
  );

  Widget _contact(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Text(label, style: TextStyle(fontSize: 12, color: SemColors.textMuted)),
        Expanded(child: Text(value, style: const TextStyle(fontSize: 13))),
        IconButton(
          visualDensity: VisualDensity.compact,
          onPressed: () => _copy(label, value),
          icon: Icon(Icons.copy_rounded, size: 16, color: SemColors.textMuted),
        ),
      ],
    ),
  );
}
