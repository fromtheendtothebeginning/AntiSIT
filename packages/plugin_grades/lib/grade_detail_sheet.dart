import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'grade_detail_cache.dart';
import 'grades_page.dart';
import 'grades_text.dart';

/// 课程信息行：教师 / 课程号 / 班级号 / 开课学院；空字段不生成行。
List<MapEntry<String, String>> _gradeInfoRows(Map<String, dynamic> g) {
  String text(Object? v) => '${v ?? ''}'.trim();
  String teachers(Object? v) => text(v)
      .split(RegExp(r'[;；,，、]'))
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .join('、');
  final code = readableCourseCode([g['kch'], g['kch_id'], g['kcb_id']]);
  return [
    MapEntry(gr('detail.teacher'), teachers(g['jsxm'])),
    MapEntry(gr('detail.courseCode'), code),
    MapEntry(gr('detail.classNo'), text(g['jxbmc'])),
    MapEntry(gr('detail.college'), text(g['kkbmmc'])),
  ].where((e) => e.value.isNotEmpty).toList();
}

/// 一门课的成绩详情：平时 / 期中 / 期末各自的比例与得分（+ 总评）。
///
/// 数据从哪来：正方**成绩详情页**（`cjcx_cxCjxqGjh.html`）的 `#subtab` 表，
/// 见 docs/jwxt-grade-detail-api.md。成绩列表只有总评，分项必须另开一次请求，
/// 所以这页是按点击现拉的，不在成绩单页把所有课的分项一次性都拉下来
/// （一个学期几十门就是几十次请求，学校那边也会限流）。
class GradeDetailSheet extends StatefulWidget {
  const GradeDetailSheet({super.key, required this.grade, this.loadDetail});

  /// 成绩单上的一行（[parseJwxtGradeRows] 的产物，已带 jxb_id / xh_id / xnm / xqm）。
  final Map<String, dynamic> grade;

  /// 取分项数据的方式；null = 走 [ApiClient.gradeDetail]。
  ///
  /// 只有测试会传它：真实 HTTP 在 widget 测试里被框架拦成 400，
  /// 「后端还没部署（404）」这类分支否则没法覆盖。
  @visibleForTesting
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> grade)?
  loadDetail;

  @override
  State<GradeDetailSheet> createState() => _GradeDetailSheetState();
}

class _GradeDetailSheetState extends State<GradeDetailSheet> {
  bool _loading = true;
  String? _err;
  List<Map<String, dynamic>> _items = const [];

  /// 列表页没给内部编号：分项无从查起，属于「学校没公开」而不是「加载失败」。
  bool _noIds = false;

  /// 服务器模式的后端还没有这条详情接口（404）：分项暂时拿不到，总评仍然可看。
  bool _notDeployed = false;

  /// 服务器模式且成绩行缺内部编号：后端版本旧，不是这门课的锅。
  bool _legacyServerRow = false;

  /// 总评：先用成绩单行上的 `cj` 占住，拿到详情页的「总评」行再覆盖。
  late String _total = '${widget.grade['cj'] ?? ''}';

  /// 这次展示的是本机缓存（分项不会每次都去学校问）。
  bool _fromCache = false;
  bool? _forcedFinal;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// [force] = 用户主动要最新数据，跳过缓存直接查学校（下拉 / 点「查询最新」）。
  Future<void> _load({bool force = false}) async {
    setState(() {
      _loading = true;
      _err = null;
      _notDeployed = false;
      _fromCache = false;
    });
    // 没有内部编号就不发请求：正方详情页必须带 jxb_id / xh_id，
    // 缺了根本查不了。演示模式虽然能造出假分项，但那会让人误以为
    // 「这门课真的有分项」——宁可如实说只能看总评。
    final hasIds = '${widget.grade['jxb_id'] ?? ''}'.trim().isNotEmpty;
    if (!hasIds) {
      setState(() {
        _items = const [];
        // 服务器模式下缺编号 = 后端版本旧（列表接口还没带上 jxb_id / xh_id）；
        // 直连模式下缺编号 = 这门课本身查不了分项。两种说法不一样。
        _noIds = true;
        _legacyServerRow = AppState.I.mode == AppMode.server;
        _total = '${widget.grade['cj'] ?? ''}';
        _loading = false;
      });
      return;
    }
    // 先看本机缓存：分项只在成绩变了才变，反复点开不该每次都跑一趟隧道。
    // 失效判据在 key 里（总评变了就换 key），所以「数据改动」会自然绕过缓存。
    // 演示模式不缓存：那是假数据，别混进真成绩的缓存里。
    if (!force && !AppState.I.demo) {
      final hit = await GradeDetailCache.read(widget.grade);
      if (!mounted) return;
      if (hit != null) {
        setState(() {
          _items = (hit['items'] as List).cast<Map<String, dynamic>>();
          _total = '${hit['total'] ?? widget.grade['cj'] ?? ''}';
          _forcedFinal = hit['forcedFinal'] as bool?;
          _fromCache = true;
          _loading = false;
        });
        return;
      }
    }
    try {
      final load = widget.loadDetail;
      final r = load == null
          ? await ApiClient.I.gradeDetail(widget.grade)
          : await load(widget.grade);
      final data = (r['data'] as Map?)?.cast<String, dynamic>() ?? const {};
      if (!mounted) return;
      setState(() {
        _items = ((data['items'] as List?) ?? const [])
            .cast<Map<String, dynamic>>();
        _total = '${data['total'] ?? widget.grade['cj'] ?? ''}';
        _forcedFinal = data['forcedFinal'] as bool?;
        _noIds = false;
      });
      // 只缓存真的拿到分项的结果（空分项不存，见 GradeDetailCache.write）。
      await GradeDetailCache.write(widget.grade, data);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _err = e is ApiError ? e.message : e.toString();
        // 服务器模式且后端还没跟上这条接口时是 404：这不是「学校没给分项」，
        // 也不能只说「加载失败」——要告诉用户总评还在，以及为什么没有分项。
        _notDeployed = e is ApiError && e.code == 404;
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.grade;
    final tags = gradeTags(g);
    final info = _gradeInfoRows(g);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              gr('detail.title'),
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: SemColors.textPrimary,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              '${g['kcmc'] ?? ''}',
              style: TextStyle(fontSize: 13, color: SemColors.textSecondary),
            ),
            if (tags.isNotEmpty) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final tag in tags)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: SemColors.neutralSoft,
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        tag,
                        style: TextStyle(
                          fontSize: 10,
                          color: SemColors.textMuted,
                        ),
                      ),
                    ),
                ],
              ),
            ],
            if (info.isNotEmpty) ...[
              const SizedBox(height: 10),
              for (final row in info) _infoRow(row.key, row.value),
            ],
            const SizedBox(height: 12),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_notDeployed)
              // 后端还没部署这条接口：不是学校没给分项，也不是网络坏了。
              // 说清楚「总评还在、分项暂时看不到」，并留一个重试。
              _hintBox(
                icon: Icons.cloud_off_outlined,
                color: SemColors.warning,
                text: gr('detail.serverNotReady', [_total]),
                action: TextButton(
                  onPressed: _load,
                  child: Text(gr('detail.retry')),
                ),
              )
            else if (_err != null)
              _hintBox(
                icon: Icons.error_outline,
                color: SemColors.danger,
                text: '${gr('detail.loadFailed')}：$_err',
                action: TextButton(
                  onPressed: _load,
                  child: Text(gr('detail.retry')),
                ),
              )
            else if (_items.isEmpty)
              _hintBox(
                icon: Icons.info_outline,
                color: SemColors.textMuted,
                text: _noIds
                    ? (_legacyServerRow
                          ? gr('detail.serverLegacyRow', [_total])
                          : gr('detail.noIds', [_total]))
                    : gr('detail.noItems', [_total]),
              )
            else
              _table(),
            if (_forcedFinal == true) ...[
              const SizedBox(height: 10),
              Text(
                gr('detail.forcedFinal'),
                style: TextStyle(fontSize: 11, color: SemColors.warning),
              ),
            ],
            // 缓存命中：说明这是本机留存的上次结果，并给一个「真要最新」的入口。
            // 下拉刷新成绩单（总评变了）也会让缓存自然失效，所以这里只是备选。
            if (_fromCache && _items.isNotEmpty) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      gr('detail.cachedHint'),
                      style: TextStyle(
                        fontSize: 11,
                        color: SemColors.textMuted,
                        height: 1.4,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => _load(force: true),
                    child: Text(gr('detail.refreshNow')),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// 分项表：分项 / 占比 / 得分 / 贡献。
  Widget _table() => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(
            flex: 4,
            child: _cell(
              gr('detail.itemHeader'),
              bold: true,
              color: SemColors.textMuted,
            ),
          ),
          Expanded(
            flex: 3,
            child: _cell(
              gr('detail.ratioHeader'),
              bold: true,
              color: SemColors.textMuted,
              align: TextAlign.right,
            ),
          ),
          Expanded(
            flex: 3,
            child: _cell(
              gr('detail.scoreHeader'),
              bold: true,
              color: SemColors.textMuted,
              align: TextAlign.right,
            ),
          ),
        ],
      ),
      const SizedBox(height: 6),
      for (final it in _items) ...[
        Row(
          children: [
            Expanded(flex: 4, child: _cell('${it['name'] ?? ''}')),
            Expanded(
              flex: 3,
              child: _cell(
                it['ratio'] is num
                    ? '${(it['ratio'] as num).toStringAsFixed(0)}%'
                    : gr('detail.noRatio'),
                align: TextAlign.right,
                color: SemColors.textSecondary,
              ),
            ),
            Expanded(
              flex: 3,
              child: _cell(
                '${it['score'] ?? ''}',
                align: TextAlign.right,
                color: SemColors.accent,
                bold: true,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
      ],
      Divider(height: 16, color: SemColors.border),
      Row(
        children: [
          Expanded(
            flex: 4,
            child: _cell(
              gr('detail.total'),
              bold: true,
              color: SemColors.textPrimary,
            ),
          ),
          const Spacer(flex: 3),
          Expanded(
            flex: 3,
            child: _cell(
              _total,
              align: TextAlign.right,
              bold: true,
              color: SemColors.accent,
            ),
          ),
        ],
      ),
      const SizedBox(height: 8),
      Text(
        gr('detail.formula'),
        style: TextStyle(fontSize: 11, color: SemColors.textMuted),
      ),
    ],
  );

  Widget _cell(
    String text, {
    bool bold = false,
    Color? color,
    TextAlign align = TextAlign.left,
  }) => Text(
    text,
    textAlign: align,
    style: TextStyle(
      fontSize: 13,
      fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
      color: color ?? SemColors.textPrimary,
    ),
  );

  Widget _infoRow(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 72,
          child: Text(
            label,
            style: TextStyle(fontSize: 12, color: SemColors.textMuted),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: TextStyle(
              fontSize: 13,
              color: SemColors.textPrimary,
              height: 1.35,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _hintBox({
    required IconData icon,
    required Color color,
    required String text,
    Widget? action,
  }) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 12, color: color, height: 1.5),
            ),
          ),
        ],
      ),
      if (action != null) action,
    ],
  );
}

/// 打开成绩详情：底部弹层（点成绩单上任意一门课）。
Future<void> showGradeDetail(
  BuildContext context,
  Map<String, dynamic> grade,
) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (_) => GradeDetailSheet(grade: grade),
);
