import 'package:flutter/material.dart';

import 'ext_consent.dart';
import 'extension_item.dart';
import 'ext_permissions.dart';
import 'ext_text.dart';

/// 权限管理弹窗：静态权限只读展示，运行时授权逐项开关。
///
/// 关闭某能力后，插件下次用到会重新询问或直接被拒；弹窗通知会立即停止。
Future<void> manageExtensionConsent(
  BuildContext context,
  ExtensionItem e, {
  required void Function(String message) toast,
}) async {
  final grants = await ExtConsentService.I.grants(e.id);
  if (!context.mounted) return;
  final staticLabels = describeSensitivePermissions(e.permissions);
  final caps = <String>{
    if (e.permissions.contains('notification')) 'notification.popup',
    if (e.permissions.contains('clipboard')) 'clipboard.read',
    if (e.permissions.contains('background')) 'background.keepalive',
    for (final permission in e.permissions)
      if (campusConsents.containsKey('campus.$permission'))
        'campus.$permission',
    ...grants.keys,
  }.toList()..sort();
  final state = <String, bool?>{for (final cap in caps) cap: grants[cap]};
  final reset = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialog) => AlertDialog(
        title: Text(etx('ext.consent.page.title', [e.name])),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (staticLabels.isNotEmpty) ...[
                  Text(
                    etx('ext.consent.page.declared'),
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  SizedBox(height: 4),
                  for (final label in staticLabels)
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        children: [
                          Icon(Icons.lock_outline, size: 16),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(label, style: TextStyle(fontSize: 13)),
                          ),
                        ],
                      ),
                    ),
                  SizedBox(height: 10),
                ],
                Text(
                  etx('ext.consent.page.runtime'),
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
                if (caps.isEmpty)
                  Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      etx('ext.consent.page.none'),
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                for (final cap in caps)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(ExtConsentService.describe(cap)),
                    subtitle: Text(
                      state[cap] == true
                          ? etx('ext.consent.page.allowed')
                          : (state[cap] == false
                                ? etx('ext.consent.page.denied')
                                : etx('ext.consent.page.notAsked')),
                      style: TextStyle(fontSize: 11.5),
                    ),
                    value: state[cap] == true,
                    onChanged: (value) async {
                      if (value) {
                        await ExtConsentService.I.allow(e.id, cap);
                      } else {
                        await ExtConsentService.I.deny(e.id, cap);
                      }
                      setDialog(() => state[cap] = value);
                    },
                  ),
                SizedBox(height: 6),
                Text(
                  etx('ext.consent.page.note'),
                  style: TextStyle(fontSize: 11.5),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(etx('common.close')),
          ),
          if (caps.isNotEmpty)
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(etx('ext.consent.page.resetAll')),
            ),
        ],
      ),
    ),
  );
  if (reset == true) {
    await ExtConsentService.I.revokeAll(e.id);
    toast(etx('ext.consent.page.resetted', [e.name]));
  }
}
