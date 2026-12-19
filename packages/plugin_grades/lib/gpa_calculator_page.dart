import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'gpa_math.dart';
import 'grades_text.dart';

/// 绩点计算器（独立插件）：勾选部分课程，按「类别 tag / 学期」批量选，实时给出加权绩点。
///
/// 数据自己拉：先拿本机缓存的「全部学期」成绩顶上，再按「工具页自动刷新」设置后台刷新。
/// **不再接收成绩页当前筛选出来的那一批**——在成绩页切到某个学期后打开，原来只算那一个学期。
class GpaCalculatorPage extends StatefulWidget {
  const GpaCalculatorPage({super.key, this.grades});

  /// 候选课程；null = 页面自己拉「全部学期」成绩（独立插件打开时就走这条）。
  /// 传进来只给测试 / 预览用：让纯界面逻辑不必依赖网络与缓存。
  final List<Map<String, dynamic>>? grades;

  @override
  State<GpaCalculatorPage> createState() => _GpaCalculatorPageState();
}

class _GpaCalculatorPageState extends State<GpaCalculatorPage> {
  /// 「全部学期」的缓存键：与成绩单页不带筛选时同一个键，两边互相顶上。
  static const String _cacheKey = 'grades:v2:all:all';

  bool _loading = false;
  bool _refreshFailed = false;
  String? _err;

  /// 当前展示的是本机缓存 / 本次刷新失败（顶部刷新条用）。
  bool _fromCache = false;

  final List<Map<String, dynamic>> _grades = [];

  /// 选中的课（按 [courseKeyOf] 记，跨学期同名课不会串）。
  final Set<String> _selected = {};

  /// 是否已经有过数据：第一次全选，之后刷新保留用户的勾选。
  bool _seeded = false;

  @override
  void initState() {
    super.initState();
    final seed = widget.grades;
    if (seed != null) {
      _applyGrades(seed);
      return;
    }
    _loading = true;
    _restore();
  }

  /// 读缓存立即展示，再按设置决定要不要后台拉新。
  Future<void> _restore() async {
    final cached = await ToolPageCache.read(_cacheKey);
    final data = (cached?['data'] as Map?)?.cast<String, dynamic>();
    if (!mounted) return;
    if (data != null) {
      setState(() {
        _applyGrades(_gradesOf(data));
        _loading = false;
        _fromCache = true;
      });
    }
    if (!AppState.I.autoRefreshTools && data != null) return;
    await _load();
  }

  List<Map<String, dynamic>> _gradesOf(Map<String, dynamic> data) =>
      ((data['grades'] as List?) ?? const []).cast<Map<String, dynamic>>();

  Future<void> _load() async {
    if (_loading && _grades.isNotEmpty) return;
    setState(() {
      _loading = true;
      _refreshFailed = false;
      if (_grades.isEmpty) _err = null;
    });
    try {
      // 不带 xnm / xqm = 全部学期；直连与服务端都会按页取全，不再只有当前筛选的学期。
      final r = await ApiClient.I.grades();
      final data = (r['data'] as Map?)?.cast<String, dynamic>() ?? {};
      if (!mounted) return;
      setState(() {
        _applyGrades(_gradesOf(data));
        _fromCache = false;
      });
      await ToolPageCache.write(_cacheKey, {'data': data});
    } catch (e) {
      if (!mounted) return;
      if (_grades.isEmpty) {
        setState(() => _err = e is ApiError ? e.message : e.toString());
      } else {
        setState(() => _refreshFailed = true);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 换一批成绩：第一次进来默认全选，之后刷新保留已勾的、新出现的课补勾。
  void _applyGrades(List<Map<String, dynamic>> list) {
    final keys = [for (final g in list) courseKeyOf(g)];
    if (!_seeded) {
      _selected
        ..clear()
        ..addAll(keys);
      _seeded = true;
    } else {
      final known = {for (final g in _grades) courseKeyOf(g)};
      for (final k in keys) {
        if (!known.contains(k)) _selected.add(k);
      }
      _selected.retainWhere(keys.contains);
    }
    _grades
      ..clear()
      ..addAll(list);
    _err = null;
  }

  List<Map<String, dynamic>> get _chosen =>
      _grades.where((g) => _selected.contains(courseKeyOf(g))).toList();

  void _selectAll() {
    setState(() {
      _selected
        ..clear()
        ..addAll(_grades.map(courseKeyOf));
    });
  }

  void _selectAllExceptGeneral() {
    setState(() {
      _selected
        ..clear()
        ..addAll(_grades.where((g) => !isGeneralCourse(g)).map(courseKeyOf));
    });
  }

  void _clearAll() => setState(_selected.clear);

  /// 按某个类别 tag 批量加 / 减：已全选就去掉这一类，否则补上这一类。
  void _toggleTag(String tag) {
    final keys = _grades
        .where((g) => courseTagOf(g) == tag)
        .map(courseKeyOf)
        .toList();
    if (keys.isEmpty) return;
    final allIn = keys.every(_selected.contains);
    setState(() {
      if (allIn) {
        _selected.removeAll(keys);
      } else {
        _selected.addAll(keys);
      }
    });
  }

  /// 按学期批量加 / 减（同一套「已全选就去掉」逻辑）。
  void _toggleTerm(String term) {
    final keys = _grades
        .where((g) => termLabelOf(g) == term)
        .map(courseKeyOf)
        .toList();
    if (keys.isEmpty) return;
    final allIn = keys.every(_selected.contains);
    setState(() {
      if (allIn) {
        _selected.removeAll(keys);
      } else {
        _selected.addAll(keys);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final topInset = glassTopInset(context);
    final tags = courseTagOptions(_grades);
    final terms = termOptions(_grades);
    final result = computeWeightedGpa(_chosen);
    return ListenableBuilder(
      listenable: AppState.I,
      builder: (context, _) => Scaffold(
        extendBodyBehindAppBar: glassTopBarEnabled,
        appBar: glassAppBar(context, title: Text(gr('calc.title'))),
        body: GlassFadedBody(
          barHeight: topInset,
          child: PageStateView(
            loading: _loading && _grades.isEmpty,
            error: _err,
            empty: !_loading && _err == null && _grades.isEmpty,
            emptyText: gr('calc.empty'),
            onRetry: _load,
            child: RefreshIndicator(
              edgeOffset: topInset,
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(12, 8 + topInset, 12, 24),
                children: [
                  ToolRefreshBar(
                    refreshing: _loading,
                    fromCache: _fromCache,
                    failed: _refreshFailed,
                    onRefresh: _load,
                  ),
                  // 结果卡：加权绩点 + 学分合计 + 参与门数
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            BigStat(
                              label: gr('calc.weightedGpa'),
                              value: result.gpa == null
                                  ? '—'
                                  : result.gpa!.toStringAsFixed(2),
                              color: SemColors.accent,
                            ),
                            const Spacer(),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  gr('calc.selected', [
                                    result.count,
                                    _fmt(result.credit),
                                  ]),
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: SemColors.textSecondary,
                                  ),
                                ),
                                if (result.skipped > 0) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    gr('calc.skipped', [result.skipped]),
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: SemColors.warning,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          gr('calc.formula'),
                          style: TextStyle(
                            fontSize: 11,
                            color: SemColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  // 批量选择：全选 / 除通识课全选 / 清空
                  AppCard(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _sectionTitle(gr('calc.batch')),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            _action(gr('calc.selectAll'), _selectAll),
                            _action(
                              gr('calc.exceptGeneral'),
                              _selectAllExceptGeneral,
                            ),
                            _action(gr('calc.clear'), _clearAll),
                          ],
                        ),
                        const SizedBox(height: 6),
                      ],
                    ),
                  ),
                  if (tags.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    AppCard(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _sectionTitle(gr('calc.byCategory')),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final t in tags) _toggleChip(t, _toggleTag),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (terms.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    AppCard(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _sectionTitle(gr('calc.byTerm')),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final t in terms)
                                _toggleChip(t, _toggleTerm),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  _sectionTitle(gr('calc.courseList', [_grades.length])),
                  const SizedBox(height: 6),
                  for (final g in _grades) _courseTile(g, result),
                  PageNotes(
                    lines: [
                      gr('calc.noteAllTerms'),
                      gr('calc.noteSelection'),
                      gr('calc.noteSkipped'),
                      gr('calc.noteTags'),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static String _fmt(num v) {
    final r = (v * 1000).round() / 1000;
    return r == r.roundToDouble() ? r.round().toString() : r.toString();
  }

  Widget _sectionTitle(String text) => Text(
    text,
    style: TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: SemColors.textSecondary,
    ),
  );

  Widget _action(String label, VoidCallback onTap) => FilledButton.tonal(
    onPressed: onTap,
    style: FilledButton.styleFrom(
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
    ),
    child: Text(label),
  );

  /// 类别 / 学期胶囊：这一类已全部选中就高亮，表示「再点一下取消这一类」。
  Widget _toggleChip(String label, void Function(String) onTap) {
    final keys = _grades
        .where((g) => label == courseTagOf(g) || label == termLabelOf(g))
        .map(courseKeyOf)
        .toList();
    final allIn = keys.isNotEmpty && keys.every(_selected.contains);
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: () => onTap(label),
      child: Capsule(
        label,
        color: allIn ? SemColors.accent : SemColors.textMuted,
      ),
    );
  }

  Widget _courseTile(Map<String, dynamic> g, GpaResult result) {
    final key = courseKeyOf(g);
    final on = _selected.contains(key);
    final credit = asNum(g['xf']);
    final point = asNum(g['jd']);
    final countable = credit != null && point != null;
    final tag = courseTagOf(g);
    final term = termLabelOf(g);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: AppCard(
        radius: 10,
        padding: const EdgeInsets.fromLTRB(6, 4, 12, 4),
        onTap: () => setState(() {
          if (on) {
            _selected.remove(key);
          } else {
            _selected.add(key);
          }
        }),
        child: Row(
          children: [
            Checkbox(
              value: on,
              onChanged: (_) => setState(() {
                if (on) {
                  _selected.remove(key);
                } else {
                  _selected.add(key);
                }
              }),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${g['kcmc']}',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: countable || !on
                          ? SemColors.textPrimary
                          : SemColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    [
                      if (tag.isNotEmpty) tag,
                      term,
                      if (credit != null) gr('calc.credit', [_fmt(credit)]),
                      if (point != null)
                        gr('calc.point', [point.toStringAsFixed(1)])
                      else
                        gr('calc.noPoint'),
                    ].join(' · '),
                    style: TextStyle(fontSize: 11, color: SemColors.textMuted),
                  ),
                ],
              ),
            ),
            Text(
              '${g['cj'] ?? ''}',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: countable ? SemColors.accent : SemColors.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
