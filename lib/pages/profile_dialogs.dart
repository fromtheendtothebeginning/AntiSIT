import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';

import '../host_text.dart';

/// 退出登录确认弹窗：说清会清掉什么，返回 true 表示用户确认退出。
Future<bool> confirmLogout(BuildContext context, {required bool direct}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(ht('profile.logoutTitle')),
      content: Text(
        AppState.siteDemo
            ? ht('profile.siteDemoLogout')
            : direct
            ? ht('profile.logoutBodyDirect')
            : ht('profile.logoutBodyServer'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(ht('common.cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(ht('profile.logout')),
        ),
      ],
    ),
  );
  return ok == true;
}
