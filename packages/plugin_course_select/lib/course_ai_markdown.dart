import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';

/// 选课 AI 的 Markdown 渲染：回复正文、思考过程与方案摘要共用一套紧凑样式。
class CourseAiMarkdown extends StatelessWidget {
  const CourseAiMarkdown(
    this.data, {
    super.key,
    this.color,
    this.fontSize = 13.5,
  });

  final String data;
  final Color? color;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final primary = color ?? SemColors.textPrimary;
    final body = TextStyle(fontSize: fontSize, height: 1.5, color: primary);
    final strong = body.copyWith(fontWeight: FontWeight.w700);
    final heading = body.copyWith(fontWeight: FontWeight.w700, height: 1.3);
    final code = body.copyWith(
      fontFamily: 'monospace',
      fontFamilyFallback: const ['Courier New', 'monospace'],
      fontSize: fontSize - 1,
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
      h1: heading.copyWith(fontSize: fontSize + 5),
      h2: heading.copyWith(fontSize: fontSize + 4),
      h3: heading.copyWith(fontSize: fontSize + 2),
      h4: heading.copyWith(fontSize: fontSize + 1),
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
      data: data,
      styleSheet: style,
      shrinkWrap: true,
      selectable: true,
    );
  }
}
