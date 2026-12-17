import 'dart:async';

import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'course_select_text.dart';
import 'course_select_models.dart';
import 'course_ai_page.dart';

part 'course_select_service.dart';

/// 抢课：正方教务 9.0「学生选课」——选课轮次 → 课程列表（可搜索）→ 展开教学班 → 自动提交抢课。
/// 选课是写操作：直连模式由本机访问教务，服务器模式通过校园开放接口代理、
/// 使用「连接设置」里填写的学号和统一身份认证密码登录教务。
class CourseSelectPage extends StatefulWidget {
  const CourseSelectPage({super.key});

  @override
  State<CourseSelectPage> createState() => _CourseSelectPageState();
}

class _CourseSelectPageState extends State<CourseSelectPage>
    with _CourseSelectService {
  @override
  CourseScope? get _scope => _scopes.isEmpty || _scopeIndex >= _scopes.length
      ? null
      : _scopes[_scopeIndex];

  /// 能拿选课数据：演示 / 直连模式，或已配置服务器并填写学号和统一身份认证密码。
  @override
  bool get _canSelect {
    final st = AppState.I;
    if (st.demo || st.direct) return true;
    return st.serverUrl.isNotEmpty && st.creds.hasLogin;
  }

  @override
  void initState() {
    super.initState();
    _loadScopes();
  }

  @override
  void dispose() {
    _runTimer?.cancel();
    _search.dispose();
    super.dispose();
  }

  /// 查看本轮的已选课程（底部弹层）。
  Future<void> _showSelected() async {
    final scope = _scope;
    if (scope == null) return;
    try {
      final list = await ApiClient.I.selectedCourses(scope);
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (ctx) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(ctx).size.height * 0.7,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    crs('selected.title', [scope.name]),
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: SemColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (list.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Center(
                        child: Text(
                          crs('selected.empty'),
                          style: TextStyle(color: SemColors.textMuted),
                        ),
                      ),
                    )
                  else
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: list.length,
                        separatorBuilder: (_, __) =>
                            Divider(height: 1, color: SemColors.border),
                        itemBuilder: (_, i) {
                          final c = list[i];
                          return ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              c.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: c.teacher.isEmpty
                                ? null
                                : Text(c.teacher),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      showErr(context, e, title: crs('selected.loadFailed'));
    }
  }

  /// 打开 AI 选课助手；它返回的方案在这里按最新已选状态再校验一遍才执行。
  Future<void> _openAi() async {
    final ai = PluginRegistry.I.capability<AiCapability>(PluginIds.ai);
    if (ai == null || !ai.available) {
      _toast(crs('ai.notReady'));
      return;
    }
    final targets = await Navigator.of(context).push<List<CourseGrabTarget>>(
      MaterialPageRoute<List<CourseGrabTarget>>(
        builder: (_) => CourseAiPage(
          scopes: _scopes,
          selected: _selected,
          selectedComplete: _selectedComplete,
          selectedErr: _selectedErr,
          initialScope: _scope,
          currentTargets: _targets,
        ),
      ),
    );
    if (!mounted || targets == null || targets.isEmpty) return;
    if (_runActive) {
      _toast(crs('ai.busy'));
      return;
    }
    await _loadSelectionState();
    if (!mounted) return;
    final v = validateCoursePlan([
      ..._selected,
      ...targets.map((t) => t.entry),
    ]);
    if (!v.ok) {
      _toast(crs('ai.stale', [v.errors.first]));
      return;
    }
    if (!_selectedComplete) {
      _toast(crs('plan.selectionIncomplete', [_selectedErr ?? '']));
      return;
    }
    setState(() {
      _targets
        ..clear()
        ..addAll(targets);
    });
    _approvePlan();
  }

  /// 已选状态没有完整读到时，计划审批会被禁用；这里给出原因与重试。
  Widget _selectionWarning() => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: AppCard(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              crs('selected.incomplete', [
                _selectedErr ?? crs('selected.incompleteUnknown'),
              ]),
              style: TextStyle(fontSize: 12, color: SemColors.danger),
            ),
          ),
          TextButton(
            onPressed: _selectedLoading ? null : _loadSelectionState,
            child: Text(crs('selected.retry')),
          ),
        ],
      ),
    ),
  );

  /// 页面上的待抢计划摘要入口。
  Widget _planSummary() => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      onTap: _runActive ? null : _showPlan,
      child: Row(
        children: [
          Icon(Icons.checklist_rounded, size: 18, color: SemColors.accent),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              crs('plan.banner', [_targets.length]),
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
          Icon(
            Icons.chevron_right_rounded,
            size: 20,
            color: SemColors.textMuted,
          ),
        ],
      ),
    ),
  );

  /// 待抢计划面板：目标、冲突/警告、预览与一键批准。
  Future<void> _showPlan() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final v = _planValidation;
          final blocked = !_canApprovePlan;
          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(ctx).size.height * 0.82,
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      crs('plan.title'),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: SemColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      crs('plan.subtitle', [_selected.length, _targets.length]),
                      style: TextStyle(
                        fontSize: 12,
                        color: SemColors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (_targets.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 20),
                        child: Center(
                          child: Text(
                            crs('plan.empty'),
                            style: TextStyle(color: SemColors.textMuted),
                          ),
                        ),
                      )
                    else
                      Flexible(
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: _targets.length,
                          separatorBuilder: (_, __) =>
                              Divider(height: 1, color: SemColors.border),
                          itemBuilder: (_, i) {
                            final t = _targets[i];
                            final cs = v.conflicts
                                .where(
                                  (c) =>
                                      c.a.key == t.entry.key ||
                                      c.b.key == t.entry.key,
                                )
                                .toList();
                            final line = t.entry.rawTime.isNotEmpty
                                ? t.entry.rawTime
                                : t.entry.meetings
                                      .map(describeCourseMeeting)
                                      .join('；');
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          t.entry.name +
                                              (t.entry.sectionName.isEmpty
                                                  ? ''
                                                  : ' · ${t.entry.sectionName}'),
                                          style: const TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        if (line.isNotEmpty ||
                                            t.entry.teacher.isNotEmpty)
                                          Padding(
                                            padding: const EdgeInsets.only(
                                              top: 2,
                                            ),
                                            child: Text(
                                              [
                                                if (t.entry.teacher.isNotEmpty)
                                                  t.entry.teacher,
                                                if (line.isNotEmpty) line,
                                              ].join(' · '),
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                color: SemColors.textMuted,
                                              ),
                                            ),
                                          ),
                                        if (cs.isNotEmpty)
                                          Padding(
                                            padding: const EdgeInsets.only(
                                              top: 3,
                                            ),
                                            child: Text(
                                              crs('plan.conflictLine', [
                                                _conflictSummary(cs, t.entry),
                                              ]),
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                color: SemColors.danger,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: crs('plan.remove'),
                                    onPressed: _runActive
                                        ? null
                                        : () {
                                            _removeTarget(t.entry.key);
                                            setSheet(() {});
                                          },
                                    icon: const Icon(
                                      Icons.remove_circle_outline,
                                      size: 20,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                    if (v.errors.isNotEmpty ||
                        v.warnings.isNotEmpty ||
                        !_selectedComplete)
                      Padding(
                        padding: const EdgeInsets.only(top: 6, bottom: 4),
                        child: Text(
                          [
                            if (!_selectedComplete)
                              crs('plan.selectionIncomplete', [
                                _selectedErr ?? '',
                              ]),
                            ...v.errors,
                            ...v.warnings,
                          ].join('\n'),
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.5,
                            color: v.errors.isNotEmpty || !_selectedComplete
                                ? SemColors.danger
                                : SemColors.info,
                          ),
                        ),
                      ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        OutlinedButton.icon(
                          onPressed: () {
                            Navigator.of(sheetCtx).pop();
                            _openPreview();
                          },
                          icon: const Icon(
                            Icons.calendar_view_week_outlined,
                            size: 18,
                          ),
                          label: Text(crs('plan.preview')),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton(
                            onPressed: blocked || _runActive
                                ? null
                                : () {
                                    Navigator.of(sheetCtx).pop();
                                    _approvePlan();
                                  },
                            child: Text(crs('plan.approve', [_targets.length])),
                          ),
                        ),
                      ],
                    ),
                    if (blocked && _targets.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          _runActive
                              ? crs('plan.running')
                              : crs('plan.blockedReason'),
                          style: TextStyle(
                            fontSize: 11.5,
                            color: SemColors.textMuted,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // 整页监听 AppState：顶栏样式开关改完要连 Scaffold 一起重建。
    return ListenableBuilder(
      listenable: AppState.I,
      builder: (context, _) {
        // 先算顶栏留白：body 里的 MediaQuery 已扣掉状态栏。
        final topInset = glassTopInset(context);
        return Scaffold(
          extendBodyBehindAppBar: glassTopBarEnabled,
          appBar: glassAppBar(
            context,
            title: Text(crs('page.title')),
            actions: [
              IconButton(
                tooltip: crs('page.selectedTooltip'),
                onPressed: _scope == null ? null : _showSelected,
                icon: const Icon(Icons.playlist_add_check_rounded),
              ),
              IconButton(
                tooltip: crs('page.aiTooltip'),
                onPressed: _runActive ? null : _openAi,
                icon: const Icon(Icons.auto_awesome_outlined),
              ),
              IconButton(
                tooltip: crs('page.previewTooltip'),
                onPressed: _runActive ? null : _openPreview,
                icon: const Icon(Icons.calendar_view_week_outlined),
              ),
              IconButton(
                tooltip: crs('page.planTooltip'),
                onPressed: _runActive ? null : _showPlan,
                icon: Badge(
                  isLabelVisible: _targets.isNotEmpty,
                  label: Text('${_targets.length}'),
                  child: const Icon(Icons.checklist_rounded),
                ),
              ),
            ],
          ),
          body: GlassFadedBody(
            barHeight: topInset,
            child: !_canSelect
                // 服务器模式还没配置地址 / 凭据时整块提示：用 Padding 顶出悬浮顶栏。
                ? Padding(
                    padding: EdgeInsets.only(top: topInset),
                    child: _modeGate(),
                  )
                : PageStateView(
                    loading: _loadingScopes,
                    error: _scopesErr,
                    empty:
                        !_loadingScopes &&
                        _scopesErr == null &&
                        _scopes.isEmpty,
                    emptyText: crs('page.emptyScopes'),
                    onRetry: _loadScopes,
                    child: RefreshIndicator(
                      // 下拉刷新圈从悬浮顶栏底边开始，不贴着屏幕最上沿。
                      edgeOffset: topInset,
                      onRefresh: _refreshAll,
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: EdgeInsets.fromLTRB(12, 8 + topInset, 12, 24),
                        children: [
                          if (_scopes.length > 1) _scopeChips(),
                          _searchBar(),
                          if (_runActive) _grabBanner(),
                          if (_selectedErr != null && !_selectedLoading)
                            _selectionWarning(),
                          if (_targets.isNotEmpty && !_runActive)
                            _planSummary(),
                          if (_loadingOffers && _offers.isNotEmpty)
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 4),
                              child: LinearProgressIndicator(minHeight: 2),
                            ),
                          if (_offersErr != null)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Text(
                                _offersErr!,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: SemColors.danger,
                                ),
                              ),
                            ),
                          if (!_loadingOffers &&
                              _offers.isEmpty &&
                              _offersErr == null)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 28),
                              child: Center(
                                child: Text(
                                  _keyword.isEmpty
                                      ? crs('page.emptyOffers')
                                      : crs('page.noMatch'),
                                  style: TextStyle(color: SemColors.textMuted),
                                ),
                              ),
                            ),
                          for (final offer in _offers) _offerCard(offer),
                          if (_hasMore)
                            Center(
                              child: TextButton(
                                onPressed: _loadingOffers
                                    ? null
                                    : () => _loadOffers(more: true),
                                child: Text(crs('page.loadMore')),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
          ),
        );
      },
    );
  }

  /// 服务器模式未配置服务器或校园凭据时的说明与跳转。
  Widget _modeGate() => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.lock_outline_rounded,
            size: 44,
            color: SemColors.textMuted,
          ),
          const SizedBox(height: 12),
          Text(
            crs('gate.lead'),
            textAlign: TextAlign.center,
            style: TextStyle(color: SemColors.textMuted, height: 1.7),
          ),
          const SizedBox(height: 16),
          FilledButton.tonal(
            onPressed: () async {
              await Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const ConnectPage()));
              // 在连接设置里填好服务器 / 学号密码返回后直接加载轮次，不用再手点重试。
              if (mounted && _canSelect) await _loadScopes();
            },
            child: Text(crs('gate.goConnect')),
          ),
        ],
      ),
    ),
  );

  /// 选课轮次切换条。
  Widget _scopeChips() => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        for (var i = 0; i < _scopes.length; i++)
          ChoiceChip(
            label: Text(_scopes[i].name),
            selected: i == _scopeIndex,
            onSelected: (_) => _switchScope(i),
            labelStyle: const TextStyle(fontSize: 12),
            visualDensity: VisualDensity.compact,
          ),
      ],
    ),
  );

  /// 课程搜索框。
  Widget _searchBar() => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      children: [
        Expanded(
          child: TextField(
            controller: _search,
            textInputAction: TextInputAction.search,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _searchNow(),
            decoration: InputDecoration(
              hintText: crs('search.hint'),
              prefixIcon: const Icon(Icons.search, size: 20),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () {
                        _search.clear();
                        setState(() {});
                      },
                    ),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        FilledButton.tonal(
          onPressed: _loadingOffers ? null : _searchNow,
          child: Text(crs('search.button')),
        ),
      ],
    ),
  );

  /// 抢课进行中的横幅：进度文案 + 停止按钮。
  Widget _grabBanner() {
    final target = _currentRunTarget;
    if (target == null) return const SizedBox.shrink();
    final offer = target.offer;
    final section = target.section;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 2),
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    crs('grab.banner', [
                      offer.name,
                      section.name.isEmpty
                          ? ''
                          : crs('grab.sectionSuffix', [section.name]),
                    ]),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: SemColors.textPrimary,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _runText,
                    style: TextStyle(
                      fontSize: 12,
                      color: SemColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            TextButton(
              onPressed: _stopRequested
                  ? null
                  : () => _stopRun(message: crs('grab.stopped')),
              child: Text(crs('page.stop')),
            ),
          ],
        ),
      ),
    );
  }

  /// 课程卡片：点开加载教学班并展开。
  Widget _offerCard(CourseOffer offer) {
    final key = _keyOf(offer);
    final expanded = _expanded == key;
    final sections = _sections[key];
    final loading = _loadingSections.contains(key);
    final sectionErr = _sectionErrors[key];
    final rows = <Widget>[
      if (offer.teacher.isNotEmpty) _row(crs('offer.teacher', [offer.teacher])),
      if (offer.time.isNotEmpty) _row(crs('offer.time', [offer.time])),
      if (offer.location.isNotEmpty)
        _row(crs('offer.location', [offer.location])),
      if (offer.credit.isNotEmpty) _row(crs('offer.credit', [offer.credit])),
    ];
    return AppCard(
      padding: const EdgeInsets.all(14),
      onTap: () {
        setState(() => _expanded = expanded ? null : key);
        if (!expanded) _loadSections(offer);
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  offer.name,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: SemColors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _capacityCapsule(offer.capacity, offer.selected),
              const SizedBox(width: 4),
              Icon(
                expanded
                    ? Icons.expand_less_rounded
                    : Icons.expand_more_rounded,
                size: 20,
                color: SemColors.textMuted,
              ),
            ],
          ),
          if (rows.isNotEmpty) ...[
            const SizedBox(height: 6),
            for (final row in rows) row,
          ],
          if (expanded) ...[
            const SizedBox(height: 10),
            if (loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 10),
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              )
            else if (sectionErr != null)
              Text(
                sectionErr,
                style: TextStyle(fontSize: 12, color: SemColors.danger),
              )
            else if (sections == null || sections.isEmpty)
              Text(
                crs('offer.noSections'),
                style: TextStyle(fontSize: 12, color: SemColors.textMuted),
              )
            else
              for (final section in sections) _sectionRow(offer, section),
          ],
        ],
      ),
    );
  }

  /// 教学班一行：教师 / 时间 / 地点 + 名额 + 抢课按钮。
  Widget _sectionRow(CourseOffer offer, CourseSection section) {
    final scope = _scope;
    final target = scope == null
        ? null
        : CourseGrabTarget(
            scope: scope,
            offer: offer,
            section: section,
            entry: targetPlanEntry(scope, offer, section),
          );
    final conflicts = target == null
        ? const <CourseConflict>[]
        : _conflictsOf(target.entry);
    final inPlan =
        target != null &&
        _targets.any((t) => t.entry.sectionId == target.entry.sectionId);
    final detail = <String>[
      if (section.teacher.isNotEmpty) section.teacher,
      if (section.time.isNotEmpty) section.time,
      if (section.location.isNotEmpty) section.location,
    ].join(' · ');
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
      decoration: BoxDecoration(
        color: SemColors.neutralSoft,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        section.name.isEmpty
                            ? crs('offer.sectionFallback')
                            : section.name,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: SemColors.textPrimary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 6),
                    _capacityCapsule(section.capacity, section.selected),
                  ],
                ),
                if (detail.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    detail,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: SemColors.textMuted,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                if (conflicts.isNotEmpty && target != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    crs('offer.conflictLine', [
                      _conflictSummary(conflicts, target.entry),
                    ]),
                    style: TextStyle(fontSize: 11.5, color: SemColors.danger),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
          if (target != null)
            IconButton(
              tooltip: inPlan ? crs('offer.inPlan') : crs('offer.addToPlan'),
              onPressed: _runActive || inPlan ? null : () => _addTarget(target),
              icon: Icon(
                inPlan
                    ? Icons.playlist_add_check_rounded
                    : Icons.playlist_add_outlined,
                size: 20,
              ),
              padding: EdgeInsets.zero,
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
            ),
          const SizedBox(width: 4),
          FilledButton.tonal(
            onPressed: _runActive ? null : () => _confirmGrab(offer, section),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              minimumSize: const Size(0, 34),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(
              crs('offer.grabButton'),
              style: const TextStyle(fontSize: 12.5),
            ),
          ),
        ],
      ),
    );
  }

  /// 名额胶囊：已满标红，否则显示余量。
  Widget _capacityCapsule(int? capacity, int? selected) {
    if (capacity == null && selected == null) return const SizedBox.shrink();
    final full =
        capacity != null &&
        selected != null &&
        capacity > 0 &&
        selected >= capacity;
    final String text;
    if (full) {
      text = crs('capacity.full');
    } else if (capacity != null && selected != null) {
      text = crs('capacity.remaining', [capacity - selected]);
    } else if (capacity != null) {
      text = crs('capacity.total', [capacity]);
    } else {
      text = crs('capacity.selected', [selected]);
    }
    return Capsule(text, color: full ? SemColors.danger : SemColors.success);
  }

  /// 课程卡片里的一行元信息。
  Widget _row(String text) => Padding(
    padding: const EdgeInsets.only(top: 2),
    child: Text(
      text,
      style: TextStyle(fontSize: 12, color: SemColors.textMuted),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
  );
}
