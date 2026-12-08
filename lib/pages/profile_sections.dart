import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import '../host_text.dart';
import 'profile_identity.dart';

/// 「我的」页头部卡：登录后显示模式与学校，未登录 / 演示模式给登录入口。
Widget profileHeaderCard(
  BuildContext context, {
  required AppState st,
  required bool loggedIn,
  required VoidCallback? onTap,
}) {
  // 登录后的顶部换成可编辑身份卡（自定义名称 / 头像）；未登录 / 演示模式还是登录入口。
  if (loggedIn && !st.demo) return ProfileIdentityCard(st: st);
  return AppCard(
    onTap: onTap,
    child: Row(
      children: [
        CircleAvatar(
          radius: 28,
          backgroundColor: SemColors.accentSoft,
          child: Icon(Icons.person_outline, size: 30, color: SemColors.accent),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                st.demo
                    ? ht('profile.demoMode')
                    : (st.direct
                          ? ht('profile.noCreds')
                          : ht('profile.notLoggedIn')),
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: SemColors.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: st.demo
                    ? null
                    : () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const LoginPage()),
                      ),
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                ),
                child: Text(
                  st.demo ? ht('profile.demoDataHint') : ht('profile.goLogin'),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// 未登录 / 演示模式下的登录入口卡。
Widget profileGuestCard({required AppState st, required VoidCallback onTap}) {
  return AppCard(
    padding: EdgeInsets.zero,
    child: ListTile(
      leading: Icon(Icons.login_rounded, color: SemColors.accent),
      title: Text(
        st.direct ? ht('profile.guestFillCreds') : ht('profile.guestLogin'),
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        st.demo
            ? (st.direct
                  ? ht('profile.guestDemoDirect')
                  : ht('profile.guestDemoServer'))
            : (st.direct
                  ? ht('profile.guestFillDesc')
                  : ht('profile.guestLoginDesc')),
        style: const TextStyle(fontSize: 12),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    ),
  );
}

/// 校园凭据未填写完整的提示条。
Widget profileCredentialsBanner({required bool direct}) {
  return Container(
    padding: const EdgeInsets.all(12),
    margin: const EdgeInsets.only(bottom: 10),
    decoration: BoxDecoration(
      color: SemColors.dangerSoft,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: SemColors.danger.withValues(alpha: 0.3)),
    ),
    child: Text(
      direct
          ? ht('profile.credsMissingDirect')
          : ht('profile.credsMissingServer'),
      style: TextStyle(fontSize: 12.5, color: SemColors.danger, height: 1.6),
    ),
  );
}

/// 未开启 AI 自动识别验证码的提示条。
Widget profileCaptchaBanner() {
  return Container(
    padding: const EdgeInsets.all(12),
    margin: const EdgeInsets.only(bottom: 10),
    decoration: BoxDecoration(
      color: SemColors.warning.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: SemColors.warning.withValues(alpha: 0.35)),
    ),
    child: Text(
      ht('profile.captchaHint'),
      style: TextStyle(fontSize: 12.5, color: SemColors.warning, height: 1.6),
    ),
  );
}

/// 退出登录卡。
Widget profileLogoutCard({required VoidCallback onLogout}) {
  return AppCard(
    padding: EdgeInsets.zero,
    child: ListTile(
      leading: Icon(Icons.logout, color: SemColors.danger),
      title: Text(
        ht('profile.logoutTitle'),
        style: TextStyle(color: SemColors.danger, fontWeight: FontWeight.w600),
      ),
      onTap: onLogout,
    ),
  );
}

/// 退出演示模式卡。
Widget profileDemoExitCard() {
  return AppCard(
    padding: EdgeInsets.zero,
    child: ListTile(
      leading: Icon(Icons.science_outlined, color: SemColors.accent),
      title: Text(
        ht('profile.exitDemo'),
        style: TextStyle(color: SemColors.accent, fontWeight: FontWeight.w600),
      ),
      onTap: () async {
        await AppState.I.setDemo(false);
      },
    ),
  );
}

/// 页底说明、数据来源与版本 / 协议信息。
List<Widget> profileFooter({
  required AppState st,
  required String? version,
  required VoidCallback onLicense,
}) {
  return [
    const SizedBox(height: 14),
    if (st.direct) PageNotes(lines: [ht('profile.noteDirect')]),
    const SizedBox(height: 6),
    Center(
      child: Text(
        st.direct
            ? ht('profile.footerDirect')
            : (st.serverUrl.isEmpty
                  ? ht('profile.footerServerNoUrl')
                  : ht('profile.footerServer', [st.serverUrl])),
        style: TextStyle(fontSize: 11, color: SemColors.textMuted),
      ),
    ),
    const SizedBox(height: 6),
    Center(
      child: GestureDetector(
        onTap: onLicense,
        child: Text(
          [if (version != null) version, ht('profile.license')].join(' · '),
          style: TextStyle(
            fontSize: 11,
            color: SemColors.textMuted,
            height: 1.5,
          ),
        ),
      ),
    ),
  ];
}
