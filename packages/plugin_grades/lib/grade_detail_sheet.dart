import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'grades_page.dart';
import 'grades_text.dart';

/// 一门课的成绩详情：平时 / 期中 / 期末各自的比例与得分（+ 总评）。
///
/// 数据从哪来：正方**成绩详情页**（`cjcx_cxCjxqGjh.html`）的 `#subtab` 表，
/// 见 docs/jwxt-grade-detail-api.md。成绩列表只有总评，分项必须另开一次请求，
/// 所以这页是按点击现拉的，不在成绩单页把所有课的分项一次性都拉下来
/// （一个学期几十门就是几十次请求，学校那边也会限流）。
class GradeDetailSheet extends StatefulWidget {
  const GradeDetailSheet({super.key, required this.grade});

  /// 成绩单上的一行（[parseJwxtGradeRows] 的产物，已带 jxb_id / xh_id / xnm / xqm）。
  final Map<String, dynamic> grade;

  @override
  State<GradeDetailSheet> createState() => _GradeDetailSheetState();
}

class _GradeDetailSheetState extends State<GradeDetailSheet> {
  bool _loading = true;
  String? _err;
  List<Map<String, dynamic>> _items = const [];

  /// 列表页没给内部编号：分项无从查起，属于「学校没公开」而不是「加载失败」。
  bool _noIds = false;
  String _total = '';
  bool? _forcedFinal;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _err = null;
    });
    // 没有内部编号就不发请求：正方详情页必须带 jxb_id / xh_id，
    // 缺了根本查不了。演示模式虽然能造出假分项，但那会让人误以为
    // 「这门课真的有分项」——宁可如实说只能看总评。
    final hasIds = '${widget.grade['jxb_id'] ?? ''}'.trim().isNotEmpty;
    if (!hasIds) {
      setState(() {
        _items = const [];
        _noIds = true;
        _total = '${widget.grade['cj'] ?? ''}';
        _loading = false;
      });
      return;
    }
    try {
      final r = await ApiClient.I.gradeDetail(widget.grade);
      final data = (r['data'] as Map?)?.cast<String, dynamic>() ?? const {};
      if (!mounted) return;
      setState(() {
        _items = ((data['items'] as List?) ?? const [])
            .cast<Map<String, dynamic>>();
        _total = '${data['total'] ?? widget.grade['cj'] ?? ''}';
        _forcedFinal = data['forcedFinal'] as bool?;
        _noIds = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _err = e is ApiError ? e.message : e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.grade;
    final tags = gradeTags(g);
    return SafeArea(
      child: Padding(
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
            const SizedBox(height: 12),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Center(child: CircularProgressIndicator()),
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
                    ? gr('detail.noIds', [_total])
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
