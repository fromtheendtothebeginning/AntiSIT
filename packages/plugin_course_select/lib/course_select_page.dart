import 'dart:async';
import 'dart:collection';

import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'course_select_text.dart';
import 'course_select_models.dart';
import 'course_select_page_cache.dart';
import 'course_ai_page.dart';
import 'course_plan_page.dart';
import 'course_selected_page.dart';
import 'course_select_widgets.dart';
import 'course_sub_class_picker.dart';
import 'course_grab_manager.dart';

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
  bool _hideConflicting = false;
  final Set<String> _seenGrabFinished = {};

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
    _grab.addListener(_onGrabChanged);
    _seenGrabFinished.addAll(_grab.finishedJobs.map((j) => j.id));
    _bootstrap();
  }

  @override
  void dispose() {
    _grab.removeListener(_onGrabChanged);
    _search.dispose();
    super.dispose();
  }

  /// 任务由管理器独立推进；页面只更新浮层、在终态时提示一次，并在成功后
  /// 合并刷新已选，不把每个重试都变成一次整页重建之外的额外网络等待。
  void _onGrabChanged() {
    if (!mounted) return;
    final fresh = [
      for (final job in _grab.finishedJobs)
        if (_seenGrabFinished.add(job.id)) job,
    ];
    setState(() {});
    for (final job in fresh) {
      if (job.status == CourseGrabJobStatus.stopped) continue;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(job.message),
            behavior: SnackBarBehavior.floating,
            backgroundColor: job.status == CourseGrabJobStatus.succeeded
                ? SemColors.success
                : null,
            duration: Duration(
              seconds: job.status == CourseGrabJobStatus.succeeded ? 3 : 5,
            ),
          ),
        );
    }
    if (fresh.any((j) => j.status == CourseGrabJobStatus.succeeded)) {
      unawaited(_loadSelectionState(force: true));
    }
  }

  /// 打开当前轮次的已选课程二级页；退课后回到本页强制刷新已选与冲突。
  Future<void> _openSelected() async {
    final scope = _scope;
    if (scope == null) return;
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => CourseSelectedPage(scope: scope)),
    );
    if (!mounted || changed != true) return;
    await _loadSelectionState(force: true);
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
    await _loadSelectionState(force: true);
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
    await _approvePlan();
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
            onPressed: _selectedLoading
                ? null
                : () => _loadSelectionState(force: true),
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
      onTap: _openPlan,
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

  /// 打开待抢计划二级页；批准返回后再启动抢课，主页面负责展示进度。
  Future<void> _openPlan() async {
    final approved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => CoursePlanPage(
          initialTargets: List<CourseGrabTarget>.from(_targets),
          selected: List<CoursePlanEntry>.from(_selected),
          selectedLoading: _selectedLoading,
          selectedComplete: _selectedComplete,
          selectedErr: _selectedErr,
          onRemove: _removeTarget,
          onPreview: _openPreview,
          onEditSubClasses: _editTargetSubClasses,
        ),
      ),
    );
    if (!mounted || approved != true) return;
    await _approvePlan();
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
                onPressed: _scope == null ? null : _openSelected,
                icon: const Icon(Icons.playlist_add_check_rounded),
              ),
              IconButton(
                tooltip: crs('page.aiTooltip'),
                onPressed: _openAi,
                icon: const Icon(Icons.auto_awesome_outlined),
              ),
              IconButton(
                tooltip: crs('page.previewTooltip'),
                onPressed: _openPreview,
                icon: const Icon(Icons.calendar_view_week_outlined),
              ),
              IconButton(
                tooltip: crs('page.planTooltip'),
                onPressed: _openPlan,
                icon: Badge(
                  isLabelVisible: _targets.isNotEmpty,
                  label: Text('${_targets.length}'),
                  child: const Icon(Icons.checklist_rounded),
                ),
              ),
            ],
          ),
          body: Stack(
            fit: StackFit.expand,
            children: [
              GlassFadedBody(
                barHeight: topInset,
                child: !_canSelect
                    // 服务器模式还没配置地址 / 凭据时整块提示：用 Padding 顶出悬浮顶栏。
                    ? Padding(
                        padding: EdgeInsets.only(top: topInset),
                        child: _modeGate(),
                      )
                    : PageStateView(
                        loading: _loadingScopes && !_hasVisibleData,
                        error: _scopesErr != null && !_hasVisibleData
                            ? _connectHint(_scopesErr!)
                            : null,
                        empty:
                            !_loadingScopes &&
                            _scopesErr == null &&
                            _scopes.isEmpty &&
                            !_hasVisibleData,
                        emptyText: crs('page.emptyScopes'),
                        onRetry: () => _loadScopes(force: true),
                        child: RefreshIndicator(
                          // 下拉刷新圈从悬浮顶栏底边开始，不贴着屏幕最上沿。
                          edgeOffset: topInset,
                          onRefresh: _refreshAll,
                          child: ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: EdgeInsets.fromLTRB(
                              12,
                              8 + topInset,
                              12,
                              24,
                            ),
                            children: [
                              ToolRefreshBar(
                                refreshing: _refreshing,
                                fromCache: _fromCache,
                                failed: _refreshFailed,
                                onRefresh: _refreshAll,
                              ),
                              if (_hasVisibleData && _scopesErr != null)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 8,
                                  ),
                                  child: Text(
                                    _connectHint(_scopesErr!),
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: SemColors.danger,
                                    ),
                                  ),
                                ),
                              if (_scopes.length > 1) _scopeChips(),
                              _searchBar(),
                              _conflictFilter(),
                              if (_teacherQuery.isNotEmpty)
                                _teacherLockBanner(),
                              if (_teacherFallbackAvailable)
                                _teacherFallbackButton(),
                              if (_selectedLoading) _selectedLoadingHint(),
                              if (_selectedErr != null && !_selectedLoading)
                                _selectionWarning(),
                              if (_targets.isNotEmpty) _planSummary(),
                              if (_loadingOffers && _offers.isNotEmpty)
                                const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 4),
                                  child: LinearProgressIndicator(minHeight: 2),
                                ),
                              if (_loadingOffers && _offers.isEmpty)
                                _searchProgress(),
                              if (!_loadingOffers) _teacherScanWarnings(),
                              if (_offersErr != null)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 8,
                                  ),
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
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 28,
                                  ),
                                  child: Center(
                                    child: Text(
                                      _keyword.isEmpty
                                          ? crs('page.emptyOffers')
                                          : crs('page.noMatch'),
                                      style: TextStyle(
                                        color: SemColors.textMuted,
                                      ),
                                    ),
                                  ),
                                ),
                              for (final group in groupCourseOffers(_offers))
                                _offerCard(group),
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
              if (_grab.jobs.isNotEmpty)
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 0,
                  child: SafeArea(top: false, child: _grabDock()),
                ),
            ],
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
                      onPressed: _clearSearch,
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

  /// 屏蔽与已选/待抢课程时间冲突的教学班选项。
  Widget _conflictFilter() => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Align(
      alignment: Alignment.centerLeft,
      child: FilterChip(
        label: Text(crs('page.hideConflicts')),
        selected: _hideConflicting,
        onSelected: (value) => setState(() => _hideConflicting = value),
        avatar: Icon(
          _hideConflicting
              ? Icons.visibility_off_rounded
              : Icons.visibility_rounded,
          size: 16,
        ),
        labelStyle: const TextStyle(fontSize: 12),
        visualDensity: VisualDensity.compact,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    ),
  );

  /// 教师搜索已锁定时显示在搜索框下方的说明。
  Widget _teacherLockBanner() => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      children: [
        Icon(Icons.lock_outline_rounded, size: 16, color: SemColors.accent),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            crs('search.teacherLocked', [_teacherLockNames.join('、')]),
            style: TextStyle(fontSize: 12.5, color: SemColors.textSecondary),
          ),
        ),
      ],
    ),
  );

  /// 关键词搜索零结果时，提供一次明确点击的教师兜底搜索。
  Widget _teacherFallbackButton() => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Center(
      child: TextButton.icon(
        onPressed: _loadingOffers ? null : _findTeacherInAllCourses,
        icon: const Icon(Icons.person_search_rounded, size: 18),
        label: Text(crs('search.teacherFallback')),
      ),
    ),
  );

  /// 已选快照读取中的提示；此时所有抢课/计划按钮保持禁用。
  Widget _selectedLoadingHint() => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      crs('selected.loading'),
      style: TextStyle(fontSize: 12, color: SemColors.textMuted),
    ),
  );

  /// 搜索/教师兜底扫描的进度。
  Widget _searchProgress() {
    final scanning = _teacherScanActive && _teacherScanTotal > 0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        children: [
          const LinearProgressIndicator(minHeight: 2),
          const SizedBox(height: 6),
          Text(
            scanning
                ? crs('search.teacherScanning', [
                    _teacherScanDone,
                    _teacherScanTotal,
                  ])
                : crs('search.searching'),
            style: TextStyle(fontSize: 12, color: SemColors.textMuted),
          ),
        ],
      ),
    );
  }

  /// 教学班读取失败或兜底扫描触及上限时的提示。
  Widget _teacherScanWarnings() {
    final parts = <String>[
      if (_teacherScanFailed > 0 && _offersErr == null)
        crs('search.teacherScanFailed', [_teacherScanFailed]),
      if (_teacherScanLimited) crs('search.teacherScanLimit', [200]),
    ];
    if (parts.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Text(
        parts.join('\n'),
        style: TextStyle(
          fontSize: 12,
          color: _teacherScanFailed > 0
              ? SemColors.danger
              : SemColors.textMuted,
        ),
      ),
    );
  }

  /// 独立的底部任务浮层：不属于列表子项，出现/消失/重试都不会推动课程列表。
  Widget _grabDock() {
    final active = _grab.activeJobs.length;
    final finished = _grab.finishedJobs;
    final ok = finished.where((j) => j.isSuccess).length;
    final failed = finished.length - ok;
    final summary = active > 0
        ? crs('grab.dockActive', [active])
        : crs('grab.dockFinished', [ok, failed]);
    return AppCard(
      padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
      child: Row(
        children: [
          if (active > 0)
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else
            Icon(
              Icons.check_circle_outline_rounded,
              size: 18,
              color: SemColors.success,
            ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              summary,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: SemColors.textPrimary,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          TextButton(
            onPressed: _openGrabTasks,
            child: Text(crs('grab.viewTasks')),
          ),
          if (active > 0)
            IconButton(
              tooltip: crs('grab.stopAll'),
              onPressed: _grab.stopAll,
              icon: const Icon(Icons.stop_circle_outlined, size: 20),
            )
          else
            IconButton(
              tooltip: crs('grab.clearFinished'),
              onPressed: _grab.clearFinished,
              icon: const Icon(Icons.close_rounded, size: 18),
            ),
        ],
      ),
    );
  }

  String _grabStatusText(CourseGrabJob job) => switch (job.status) {
    CourseGrabJobStatus.succeeded => crs('grab.statusSucceeded'),
    CourseGrabJobStatus.failed => crs('grab.statusFailed'),
    CourseGrabJobStatus.uncertain => crs('grab.statusUncertain'),
    CourseGrabJobStatus.stopped => crs('grab.statusStopped'),
    CourseGrabJobStatus.waiting => crs('grab.statusWaiting'),
    _ => crs('grab.statusWorking'),
  };

  Future<void> _openGrabTasks() {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => ListenableBuilder(
        listenable: _grab,
        builder: (ctx, _) {
          final jobs = _grab.jobs.reversed.toList();
          return SafeArea(
            top: false,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(ctx).height * 0.72,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            crs('grab.tasksTitle'),
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (_grab.activeJobs.isNotEmpty)
                          TextButton(
                            onPressed: _grab.stopAll,
                            child: Text(crs('grab.stopAll')),
                          ),
                      ],
                    ),
                  ),
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                      itemCount: jobs.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (_, i) {
                        final job = jobs[i];
                        return AppCard(
                          padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${job.target.entry.name}${job.sectionSuffix}',
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w600,
                                        color: SemColors.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      job.message,
                                      style: TextStyle(
                                        fontSize: 12,
                                        height: 1.45,
                                        color: SemColors.textSecondary,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      crs('grab.attempts', [
                                        job.attempt,
                                        job.maxAttempts,
                                      ]),
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: SemColors.textMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              if (job.isActive)
                                TextButton(
                                  onPressed: () => _grab.stopJob(job),
                                  child: Text(crs('page.stop')),
                                )
                              else
                                Padding(
                                  padding: const EdgeInsets.only(
                                    top: 6,
                                    right: 4,
                                  ),
                                  child: Text(
                                    _grabStatusText(job),
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: job.isSuccess
                                          ? SemColors.success
                                          : job.status ==
                                                CourseGrabJobStatus.stopped
                                          ? SemColors.textMuted
                                          : SemColors.danger,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                  if (_grab.activeJobs.isEmpty && _grab.finishedJobs.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      child: TextButton(
                        onPressed: _grab.clearFinished,
                        child: Text(crs('grab.clearFinished')),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// 当前课程组选中的教师；未选或已失效时回退第一个选项。
  CourseTeacherOption _selectedTeacherOf(CourseOfferGroup group) {
    final name = _selectedTeacher[group.key];
    for (final option in group.teachers) {
      if (option.name == name) return option;
    }
    return group.teachers.first;
  }

  /// 课程卡片：点开加载教学班并展开；多位教师时先在卡片内选择教师。
  Widget _offerCard(CourseOfferGroup group) {
    final key = group.key;
    final expanded = _expanded == key;
    final sections = _sections[key];
    final loading = _loadingSections.contains(key);
    final sectionErr = _sectionErrors[key];
    final selected = _selectedTeacherOf(group);
    final offer = selected.offer;
    final scope = _scope;
    final typeLabel = courseTypeLabel(
      offer,
      scopeName: scope?.name ?? '',
      nature: sections == null ? '' : courseNatureFromSections(sections),
    );
    final sectionTeachers = teacherNamesOfGroup(group, sections);
    final visibleTeachers = _teacherQuery.isEmpty
        ? sectionTeachers
        : [
            for (final name in sectionTeachers)
              if (_teacherLockNames.any(
                (lock) =>
                    lock.trim().toLowerCase() == name.trim().toLowerCase(),
              ))
                name,
          ];
    final requestedTeacher = _selectedTeacher[key] ?? '';
    final activeTeacher = visibleTeachers.contains(requestedTeacher)
        ? requestedTeacher
        : (_teacherQuery.isNotEmpty && visibleTeachers.isNotEmpty
              ? visibleTeachers.first
              : '');
    final rows = <Widget>[
      if (visibleTeachers.length > 1)
        CourseTeacherPicker(
          teachers: visibleTeachers,
          selected: activeTeacher,
          allowAll: _teacherQuery.isEmpty,
          onSelected: (name) {
            setState(() => _selectedTeacher[key] = name);
          },
        )
      else if (visibleTeachers.isNotEmpty)
        _row(crs('offer.teacher', [visibleTeachers.first])),
      if (offer.time.isNotEmpty) _row(crs('offer.time', [offer.time])),
      if (offer.location.isNotEmpty)
        _row(crs('offer.location', [offer.location])),
      if (offer.credit.isNotEmpty) _row(crs('offer.credit', [offer.credit])),
    ];
    final visibleSections = sections == null || sections.isEmpty
        ? const <CourseSection>[]
        : sectionsForTeacher(sections, activeTeacher, strict: true);
    final ordered = scope == null
        ? (sections: visibleSections, hiddenCount: 0)
        : orderSectionsByConflict(scope, offer, visibleSections, [
            ..._selected,
            ..._targets.map((t) => t.entry),
          ], hideConflicting: _hideConflicting);
    return AppCard(
      padding: const EdgeInsets.all(14),
      onTap: () {
        final next = expanded ? null : key;
        setState(() {
          _expanded = next;
          if (next != null) _sectionErrors.remove(key);
        });
        if (next == null) {
          unawaited(_writeScopeCache());
        } else {
          if (_sections.containsKey(key)) unawaited(_writeScopeCache());
          _loadSections(offer);
        }
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  group.name,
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
          if (typeLabel.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Capsule(typeLabel, color: SemColors.textMuted),
            ),
          if (!expanded) ...[
            const SizedBox(height: 8),
            _sectionPreview(
              loading: loading,
              error: sectionErr,
              sections: ordered.sections,
              hiddenCount: ordered.hiddenCount,
            ),
          ],
          if (expanded) ...[
            const SizedBox(height: 10),
            if (rows.isNotEmpty) ...[
              for (final row in rows) row,
              const SizedBox(height: 6),
            ],
            if (loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 10),
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              ),
            if (sectionErr != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  sectionErr,
                  style: TextStyle(fontSize: 12, color: SemColors.danger),
                ),
              ),
            if (ordered.sections.isNotEmpty)
              for (final section in ordered.sections)
                _sectionRow(offer, section),
            if (!loading &&
                sectionErr == null &&
                ordered.sections.isEmpty &&
                ordered.hiddenCount == 0)
              Text(
                crs('offer.noSections'),
                style: TextStyle(fontSize: 12, color: SemColors.textMuted),
              ),
            if (_hideConflicting && ordered.hiddenCount > 0)
              Text(
                crs('offer.hiddenConflicts', [ordered.hiddenCount]),
                style: TextStyle(fontSize: 12, color: SemColors.textMuted),
              ),
          ],
        ],
      ),
    );
  }

  /// 收起态的紧凑教学班预览：只列名称，详情和操作仍留给展开后的完整行。
  Widget _sectionPreview({
    required bool loading,
    required String? error,
    required List<CourseSection> sections,
    required int hiddenCount,
  }) {
    Widget line(String text, {Color? color}) => Align(
      alignment: Alignment.centerLeft,
      child: Text(
        text,
        style: TextStyle(fontSize: 11.5, color: color ?? SemColors.textMuted),
      ),
    );
    if (loading) return line(crs('offer.sectionsLoading'));
    if (error != null) {
      return line(crs('offer.sectionLoadFailed'), color: SemColors.danger);
    }
    if (sections.isEmpty) {
      return line(
        hiddenCount > 0
            ? crs('offer.hiddenConflicts', [hiddenCount])
            : crs('offer.noSections'),
      );
    }
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        for (final section in sections)
          Capsule(
            section.name.isEmpty ? crs('offer.sectionFallback') : section.name,
            color: SemColors.accent,
          ),
      ],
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
    final inBackground = target != null && _grab.hasActiveCourse(target.entry);
    final blockedByBackground =
        target != null &&
        (inBackground || _grab.conflictsWithActive(target.entry));
    final selectedMatch = target == null
        ? null
        : matchSelectedCourse(_selected, target.entry);
    final selectedPending = _selectedLoading || !_selectedComplete;
    final selectedLabel = selectedMatch != null
        ? crs('offer.selectedDisabled')
        : (selectedPending ? crs('offer.selectedPending') : null);
    final blockedBySelection = selectedPending || selectedMatch != null;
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
                    if (section.hasSubClasses) ...[
                      const SizedBox(width: 6),
                      Text(
                        crs('offer.subClassBadge'),
                        style: TextStyle(
                          fontSize: 10.5,
                          color: SemColors.accent,
                        ),
                      ),
                    ],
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
              tooltip:
                  selectedLabel ??
                  (inBackground
                      ? crs('grab.inBackground')
                      : inPlan
                      ? crs('offer.inPlan')
                      : crs('offer.addToPlan')),
              onPressed: inPlan || blockedBySelection || blockedByBackground
                  ? null
                  : () => _addSectionToPlan(offer, section),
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
          Tooltip(
            message:
                selectedLabel ??
                (blockedByBackground
                    ? crs('grab.inBackground')
                    : crs('offer.grabButton')),
            child: FilledButton.tonal(
              onPressed: blockedBySelection || blockedByBackground
                  ? null
                  : () => _confirmGrab(offer, section),
              style: FilledButton.styleFrom(
                disabledBackgroundColor: SemColors.neutralSoft,
                disabledForegroundColor: SemColors.textMuted,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                minimumSize: const Size(0, 34),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                crs('offer.grabButton'),
                style: const TextStyle(fontSize: 12.5),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 名额胶囊：始终显示已选人数/容量；已满标红。
  Widget _capacityCapsule(int? capacity, int? selected) {
    if (capacity == null && selected == null) return const SizedBox.shrink();
    final full =
        capacity != null &&
        selected != null &&
        capacity > 0 &&
        selected >= capacity;
    final String text;
    if (capacity != null && selected != null) {
      text = full
          ? crs('capacity.fullCount', [selected, capacity])
          : crs('capacity.count', [selected, capacity]);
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
