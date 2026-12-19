import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'gpa_calculator_page.dart';
import 'grade_detail_sheet.dart';
import 'grades_plugin.dart';
import 'grades_text.dart';

/// 成绩查询页：先读本机缓存立即展示，再按设置后台刷新。
class GradesPage extends StatefulWidget {
  const GradesPage({super.key});

  @override
  State<GradesPage> createState() => _GradesPageState();
}

/// 学期码 → 名称（接口返回 1/2 序号，旧版网站学期码 3/12/16 也兼容）。
String _xqName(String? s) => switch (s) {
  '1' || '3' => gr('term.first'),
  '2' || '12' => gr('term.second'),
  '16' => gr('term.short'),
  _ => (s ?? '').trim(),
};

/// 成绩卡标签：课程类别 / 考核方式 / 学年学期；空字段不生成标签，否则会显示字面量 "null"。
List<String> gradeTags(Map<String, dynamic> g) => [
  _tag(g['kclbmc']),
  _tag(g['khfsmc']),
  [
    _tag(g['xnmmc']),
    _xqName(g['xqmmc']?.toString()),
  ].where((s) => s.isNotEmpty).join(' '),
].where((s) => s.isNotEmpty).toList();

String _tag(Object? v) => '${v ?? ''}'.trim();

/// 成绩页本机缓存 key：v2 起带上版本，旧版无课程展示字段的缓存不再读取。
String gradesPageCacheKey(String xnm, String xqm) =>
    'grades:v2:${xnm.isEmpty ? 'all' : xnm}:${xqm.isEmpty ? 'all' : xqm}';

class _GradesPageState extends State<GradesPage> {
  bool _loading = true;
  String? _err;
  List<Map<String, dynamic>> _all = [];
  List<Map<String, dynamic>> _terms = [];
  num _gpa = 0;
  String _xnm = ''; // '' = 全部学期
  String _xqm = '';

  /// 当前展示的是本机缓存 / 本次刷新失败（顶部刷新条用）。
  bool _fromCache = false;
  bool _refreshFailed = false;

  /// 缓存按筛选条件隔离：切学期时先显示该学期上次的结果。
  static String _cacheKey(String xnm, String xqm) =>
      gradesPageCacheKey(xnm, xqm);

  @override
  void initState() {
    super.initState();
    _restore();
  }

  /// 先读本机缓存立即展示，再按「工具页自动刷新」设置决定是否后台拉新。
  Future<void> _restore() async {
    final cached = await ToolPageCache.read(_cacheKey(_xnm, _xqm));
    final data = (cached?['data'] as Map?)?.cast<String, dynamic>();
    if (!mounted) return;
    if (data != null) {
      setState(() {
        _applyData(data);
        _loading = false;
        _fromCache = true;
      });
    }
    if (!AppState.I.autoRefreshTools && data != null) return;
    await _load();
  }

  void _applyData(Map<String, dynamic> data) {
    _all = ((data['grades'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final terms = ((data['terms'] as List?) ?? const [])
        .cast<Map<String, dynamic>>();
    if (terms.isNotEmpty) _terms = terms;
    _gpa = asNum(data['gpa']) ?? 0;
    _err = null;
  }

  Future<void> _load({bool force = false}) async {
    if (_loading && _all.isNotEmpty) return;
    final xnm = _xnm;
    final xqm = _xqm;
    setState(() {
      _loading = true;
      _refreshFailed = false;
      if (_all.isEmpty) _err = null;
    });
    try {
      // 选中学期时带 xnm/xqm 由服务端过滤（与网站一致）；不带则返回全部 + terms 列表。
      final r = await ApiClient.I.grades(
        xnm: xnm.isEmpty ? null : xnm,
        xqm: xqm.isEmpty ? null : xqm,
        force: force,
      );
      if (_xnm != xnm || _xqm != xqm) return; // 期间切了筛选，别把旧结果盖上去。
      final data = r['data'] as Map<String, dynamic>? ?? {};
      _applyData(data);
      _fromCache = false;
      await ToolPageCache.write(_cacheKey(xnm, xqm), {'data': data});
    } catch (e) {
      // 有缓存时保留旧列表、只在顶部提示失败，不弹窗打断。
      if (_all.isEmpty) {
        _err = e is ApiError ? e.message : e.toString();
        if (mounted) showErr(context, e, title: gr('page.loadFailed'));
      } else {
        _refreshFailed = true;
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 下拉刷新 / 刷新条：绕过服务端快照，强制取实时成绩。
  Future<void> _refresh() => _load(force: true);

  Future<void> _pickTerm() async {
    if (!mounted) return;
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(gr('page.allTerms')),
              trailing: _xnm.isEmpty
                  ? Icon(Icons.check, color: SemColors.accent)
                  : null,
              onTap: () => Navigator.pop(ctx, '|'),
            ),
            for (final t in _terms)
              ListTile(
                title: Text(
                  '${t['xnmmc']} · ${_xqName(t['xqmmc']?.toString())}',
                ),
                trailing: (_xnm == '${t['xnm']}' && _xqm == '${t['xqm']}')
                    ? Icon(Icons.check, color: SemColors.accent)
                    : null,
                onTap: () => Navigator.pop(ctx, '${t['xnm']}|${t['xqm']}'),
              ),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    final p = picked.split('|');
    final nxnm = p.isNotEmpty ? p[0] : '';
    final nxqm = p.length > 1 ? p[1] : '';
    if (nxnm == _xnm && nxqm == _xqm) return;
    setState(() {
      _xnm = nxnm;
      _xqm = nxqm;
      _all = [];
      _fromCache = false;
      _loading = true;
      _err = null;
    });
    // 先用该学期上次的缓存顶上，再按设置决定要不要拉新。
    final cached = await ToolPageCache.read(_cacheKey(nxnm, nxqm));
    final data = (cached?['data'] as Map?)?.cast<String, dynamic>();
    if (!mounted) return;
    if (data != null) {
      setState(() {
        _applyData(data);
        _loading = false;
        _fromCache = true;
      });
    }
    if (!AppState.I.autoRefreshTools && data != null) return;
    await _load();
  }

  /// 打开绩点计算器。
  ///
  /// **不再把当前筛选的那一批传过去**：以前在成绩页切到某个学期再打开，
  /// 计算器里只剩这一个学期的课（用户反馈「绩点计算器获取的成绩不完整」）。
  /// 现在它自己拉全部学期，与成绩页的筛选无关。
  void _openGpaCalculator() {
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const GpaCalculatorPage()));
  }

  @override
  Widget build(BuildContext context) {
    final list = _all;
    final filterLabel = _xnm.isEmpty
        ? gr('page.filterHint')
        : () {
            final t = _terms
                .where((t) => '${t['xnm']}' == _xnm && '${t['xqm']}' == _xqm)
                .firstOrNull;
            return t == null
                ? '$_xnm ${_xqName(_xqm)}'
                : '${t['xnmmc']} · ${_xqName(t['xqmmc']?.toString())}';
          }();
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
            title: Text(gr('page.title')),
            actions: [
              // 绩点计算器：按当前列表挑课 / 按类别与学期批量选，算加权绩点。
              // 只在计算器插件启用时出现——它依附于成绩单，停用后这里就不该留一个死入口。
              if (PluginRegistry.I.isEnabled(GpaCalculatorPlugin.pluginId))
                IconButton(
                  tooltip: gr('page.calculator'),
                  onPressed: _all.isEmpty ? null : _openGpaCalculator,
                  icon: const Icon(Icons.calculate_outlined),
                ),
            ],
          ),
          body: GlassFadedBody(
            barHeight: topInset,
            child: PageStateView(
              loading: _loading && _all.isEmpty,
              error: _err,
              empty: !_loading && _err == null && _all.isEmpty,
              emptyText: gr('page.empty'),
              onRetry: _load,
              child: RefreshIndicator(
                // 下拉刷新圈从悬浮顶栏底边开始，不贴着屏幕最上沿。
                edgeOffset: topInset,
                onRefresh: _refresh,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(12, 8 + topInset, 12, 20),
                  children: [
                    ToolRefreshBar(
                      refreshing: _loading,
                      fromCache: _fromCache,
                      failed: _refreshFailed,
                      onRefresh: _refresh,
                    ),
                    AppCard(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          BigStat(
                            label: gr('page.gpa'),
                            value: _gpa.toStringAsFixed(1),
                            color: SemColors.accent,
                          ),
                          const Spacer(),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              GestureDetector(
                                onTap: _pickTerm,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: SemColors.cardElevated,
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: _xnm.isEmpty
                                          ? SemColors.border
                                          : SemColors.accent,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Text(
                                        filterLabel,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: _xnm.isEmpty
                                              ? SemColors.textMuted
                                              : SemColors.accent,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      Icon(
                                        Icons.expand_more,
                                        size: 14,
                                        color: SemColors.textMuted,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                gr('page.count', [_all.length]),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: SemColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 2),
                    for (final g in list)
                      GestureDetector(
                        // 点一门课 → 底部弹层给出平时 / 期中 / 期末的比例与得分
                        // （分项只在正方成绩详情页里，列表页只有总评，所以按点击现拉）。
                        onTap: () => showGradeDetail(context, g),
                        child: Card(
                          elevation: 0,
                          margin: const EdgeInsets.only(bottom: 8),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                            side: BorderSide(color: SemColors.border),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${g['kcmc']}',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w600,
                                          color: SemColors.textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 4,
                                        children: [
                                          for (final tag in gradeTags(g))
                                            _chip(tag),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                      '${g['cj']}',
                                      style: TextStyle(
                                        fontSize: 22,
                                        fontWeight: FontWeight.bold,
                                        color: SemColors.accent,
                                      ),
                                    ),
                                    Text(
                                      gr('page.creditAndPoint', [
                                        '${g['xf']}',
                                        '${g['jd']}',
                                      ]),
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: SemColors.textMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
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

  /// 标签胶囊。
  Widget _chip(String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
      color: SemColors.neutralSoft,
      borderRadius: BorderRadius.circular(5),
    ),
    child: Text(
      text,
      style: TextStyle(fontSize: 10, color: SemColors.textMuted),
    ),
  );
}
