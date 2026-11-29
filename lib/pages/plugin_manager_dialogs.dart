import 'package:flutter/material.dart';

import '../host_text.dart';

/// 连带停用确认弹窗：列出会跟着停掉的插件，返回 true 表示用户确认。
Future<bool> confirmCascadeDisable(
  BuildContext context, {
  required String pluginName,
  required List<String> goneNames,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(ht('pluginManager.cascadeTitle')),
      content: Text(
        ht('pluginManager.cascadeBody', [
          pluginName,
          goneNames.map((n) => '· $n').join('\n'),
        ]),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(ht('common.cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(ht('pluginManager.cancelAll')),
        ),
      ],
    ),
  );
  return ok == true;
}

/// 停用当前正在使用的 AI 提供商的确认弹窗，返回 true 表示用户确认。
Future<bool> confirmDisableActiveProvider(
  BuildContext context, {
  required String providerLabel,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(ht('pluginManager.disableProviderTitle')),
      content: Text(ht('pluginManager.disableProviderBody', [providerLabel])),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(ht('common.cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(ht('pluginManager.disable')),
        ),
      ],
    ),
  );
  return ok == true;
}
