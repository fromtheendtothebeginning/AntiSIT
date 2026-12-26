import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';

/// 选课 AI 的 Markdown 渲染：回复正文、思考过程与方案摘要共用一套紧凑样式。
///
/// 流式输出期间（[streaming]）只画同字号的普通文本，不解析半截 Markdown；
/// 一轮结束后才构建一次 MarkdownBody，并按「文本 + 样式 + 色板」缓存该 Widget。
/// 父级为打字机每 60ms 重建时，只要这几项没变就直接复用同一实例，不再重复解析。
class CourseAiMarkdown extends StatefulWidget {
  const CourseAiMarkdown(
    this.data, {
    super.key,
    this.color,
    this.fontSize = 13.5,
    this.streaming = false,
  });

  final String data;
  final Color? color;
  final double fontSize;

  /// 正在流式接收：用轻量纯文本，避免每个片段重建整个 Markdown AST。
  final bool streaming;

  @override
  State<CourseAiMarkdown> createState() => _CourseAiMarkdownState();
}

class _CourseAiMarkdownState extends State<CourseAiMarkdown> {
  Widget? _markdown;
  Widget? _plain;
  String? _markdownKey;
  String? _plainKey;

  @override
  void initState() {
    super.initState();
    // 主题色板切换时清掉缓存；签名也带颜色，父级重建同样能识别失效。
    SemColors.palette.addListener(_onPalette);
  }

  @override
  void dispose() {
    SemColors.palette.removeListener(_onPalette);
    super.dispose();
  }

  void _onPalette() {
    if (!mounted) return;
    setState(() {
      _markdown = null;
      _plain = null;
      _markdownKey = null;
      _plainKey = null;
    });
  }

  String _styleKey(Color primary) {
    final c = SemColors.p;
    return [
      widget.fontSize,
      primary.toARGB32(),
      c.card.toARGB32(),
      c.cardElevated.toARGB32(),
      c.accent.toARGB32(),
      c.textSecondary.toARGB32(),
      c.textPrimary.toARGB32(),
      c.border.toARGB32(),
      c.borderStrong.toARGB32(),
    ].join('|');
  }

  @override
  Widget build(BuildContext context) {
    final primary = widget.color ?? SemColors.textPrimary;
    final body = TextStyle(
      fontSize: widget.fontSize,
      height: 1.5,
      color: primary,
    );
    if (widget.streaming) {
      final key = '${_styleKey(primary)}|${widget.data}';
      if (_plain == null || _plainKey != key) {
        _plain = Text(_streamingText(widget.data), style: body);
        _plainKey = key;
      }
      return _plain!;
    }
    final key = '${_styleKey(primary)}|${widget.data}';
    if (_markdown == null || _markdownKey != key) {
      _markdown = _buildMarkdown(body, primary);
      _markdownKey = key;
    }
    return _markdown!;
  }

  static bool _blockLine(String line) {
    final t = line.trimLeft();
    if (t.isEmpty) return true;
    if (t.startsWith('#') ||
        t.startsWith('>') ||
        t.startsWith('|') ||
        t.startsWith('```') ||
        t.startsWith('- ') ||
        t.startsWith('* ') ||
        t.startsWith('+ ') ||
        RegExp(r'^\d+[.)]\s').hasMatch(t)) {
      return true;
    }
    return false;
  }

  /// 流式纯文本尽量贴近终稿 Markdown 的软换行：普通单换行折成空格（与段落渲染一致），
  /// 空行与列表 / 标题 / 代码等块级行仍保留换行，避免完成解析时高度骤变挤动滚动位置。
  static String _streamingText(String data) {
    if (!data.contains('\n')) return data;
    final lines = data.split('\n');
    final out = StringBuffer(lines.first);
    for (var i = 1; i < lines.length; i++) {
      final prev = lines[i - 1];
      final next = lines[i];
      final keepBreak = _blockLine(prev) || _blockLine(next);
      out.write(keepBreak ? '\n' : ' ');
      out.write(next);
    }
    return out.toString();
  }

  Widget _buildMarkdown(TextStyle body, Color primary) {
    final strong = body.copyWith(fontWeight: FontWeight.w700);
    final heading = body.copyWith(fontWeight: FontWeight.w700, height: 1.3);
    final code = body.copyWith(
      fontFamily: 'monospace',
      fontFamilyFallback: const ['Courier New', 'monospace'],
      fontSize: widget.fontSize - 1,
      height: 1.4,
      backgroundColor: SemColors.card.withValues(alpha: 0.5),
    );
    final style = MarkdownStyleSheet(
      p: body,
      pPadding: EdgeInsets.zero,
      strong: strong,
      em: body.copyWith(fontStyle: FontStyle.italic),
      del: body.copyWith(decoration: TextDecoration.lineThrough),
      a: body.copyWith(
        color: SemColors.accent,
        decoration: TextDecoration.underline,
      ),
      code: code,
      h1: heading.copyWith(fontSize: widget.fontSize + 5),
      h2: heading.copyWith(fontSize: widget.fontSize + 4),
      h3: heading.copyWith(fontSize: widget.fontSize + 2),
      h4: heading.copyWith(fontSize: widget.fontSize + 1),
      h5: heading,
      h6: heading,
      h1Padding: EdgeInsets.zero,
      h2Padding: EdgeInsets.zero,
      h3Padding: EdgeInsets.zero,
      h4Padding: EdgeInsets.zero,
      h5Padding: EdgeInsets.zero,
      h6Padding: EdgeInsets.zero,
      blockSpacing: 6,
      listIndent: 18,
      listBullet: body,
      listBulletPadding: const EdgeInsets.only(right: 4),
      blockquote: body.copyWith(color: SemColors.textSecondary),
      blockquotePadding: const EdgeInsets.fromLTRB(10, 2, 4, 2),
      blockquoteDecoration: BoxDecoration(
        border: Border(left: BorderSide(color: SemColors.border, width: 2)),
      ),
      codeblockPadding: const EdgeInsets.all(8),
      codeblockDecoration: BoxDecoration(
        color: SemColors.card.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: SemColors.border),
      ),
      horizontalRuleDecoration: BoxDecoration(
        border: Border(top: BorderSide(color: SemColors.border)),
      ),
      checkbox: body.copyWith(color: SemColors.accent),
      img: body,
      tableHead: strong,
      tableBody: body,
      tableHeadAlign: TextAlign.left,
      tablePadding: const EdgeInsets.only(top: 4, bottom: 4),
      tableBorder: TableBorder.all(color: SemColors.border, width: 0.7),
      tableColumnWidth: const FlexColumnWidth(),
      tableCellsPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
    );
    return MarkdownBody(
      data: widget.data,
      styleSheet: style,
      shrinkWrap: true,
      selectable: true,
    );
  }
}
