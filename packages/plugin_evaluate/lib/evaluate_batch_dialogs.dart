import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'evaluate_batch.dart';
import 'evaluate_text.dart';

/// 「全部打分」确认弹窗：返回选中的统一分数，取消返回 null。
Future<double?> showFillAllDialog(
  BuildContext context, {
  required int count,
  required double score,
}) async {
  var value = score;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => AlertDialog(
        title: Text(eva('batch.fillAll')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              eva('fillAll.body', [count]),
              style: const TextStyle(fontSize: 13, height: 1.7),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Slider(
                    value: value,
                    min: 0,
                    max: 100,
                    divisions: 20,
                    label: value.toInt().toString(),
                    onChanged: (v) => setLocal(() => value = v),
                  ),
                ),
                SizedBox(
                  width: 40,
                  child: Text(
                    value.toInt().toString(),
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: SemColors.accent,
                    ),
                  ),
                ),
              ],
            ),
            Text(
              eva('fillAll.note'),
              style: TextStyle(
                fontSize: 11.5,
                height: 1.6,
                color: SemColors.textMuted,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(eva('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(eva('common.start')),
          ),
        ],
      ),
    ),
  );
  return ok == true ? value : null;
}

/// 「全部提交」二次确认弹窗：返回是否确认（提交不可撤销）。
Future<bool> showSubmitAllConfirm(
  BuildContext context, {
  required int count,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(eva('submitAll.title')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            eva('submitAll.body', [count]),
            style: const TextStyle(fontSize: 13, height: 1.7),
          ),
          const SizedBox(height: 8),
          Text(
            eva('submitAll.warning'),
            style: const TextStyle(fontSize: 11.5, height: 1.6),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(eva('common.rethink')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(eva('common.confirmSubmit')),
        ),
      ],
    ),
  );
  return confirmed == true;
}

/// 批量操作结果弹窗：失败与「回了成功但复查没变」分开列。
Future<void> showBatchResultDialog(
  BuildContext context, {
  required BatchResult result,
  required bool submitted,
}) async {
  final problems = [
    ...result.failures,
    for (final u in result.unconfirmed) eva('result.unconfirmedOne', [u]),
  ];
  final String headline;
  if (!result.checked) {
    headline = eva('result.unchecked', [result.done]);
  } else if (submitted) {
    headline = problems.isEmpty
        ? eva('result.allSubmitted')
        : eva('result.someSubmitted', [result.done, problems.length]);
  } else {
    headline = problems.isEmpty
        ? eva('result.allSavedNote')
        : eva('result.someSaved', [result.done, problems.length]);
  }
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(
        submitted
            ? eva('result.titleSubmitted', [result.done])
            : eva('result.titleSaved', [result.done]),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (result.skipped > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                eva('result.skipped', [result.skipped]),
                style: const TextStyle(fontSize: 12.5, height: 1.6),
              ),
            ),
          if (problems.isEmpty)
            Text(headline, style: const TextStyle(fontSize: 12.5, height: 1.6))
          else
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      headline,
                      style: const TextStyle(fontSize: 12.5, height: 1.6),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      problems.join('\n\n'),
                      style: const TextStyle(fontSize: 12.5, height: 1.6),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(ctx),
          child: Text(eva('common.ok')),
        ),
      ],
    ),
  );
}
