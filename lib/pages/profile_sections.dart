import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import '../host_text.dart';

/// 「我的」页头部卡：登录后显示模式与学校，未登录 / 演示模式给登录入口。
Widget profileHeaderCard(
  BuildContext context, {
  required AppState st,
  required bool loggedIn,
  required VoidCallback? onTap,
}) {
  return AppCard(
    onTap: onTap,
    child: loggedIn && !st.demo
        ? Row(
            children: [
              CircleAvatar(
                radius: 28,
                backgroundColor: SemColors.accentSoft,
                child: st.direct
                    ? Text(
                        st.school.name.characters.first.toUpperCase(),
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          color: SemColors.accent,
                        ),
                      )
                    // 用户名 / 学号不外显（截图隐私）：服务器模式放通用人像
                    : Icon(
                        Icons.person_outline,
                        size: 30,
                        color: SemColors.accent,
                      ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  st.direct
                      ? ht('profile.modeDirect', [st.school.name])
                      : ht('profile.modeServer'),
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: SemColors.textPrimary,
                  ),
                ),
              ),
            ],
          )
        : Row(
            children: [
              CircleAvatar(
                radius: 28,
                backgroundColor: SemColors.accentSoft,
                child: Icon(
                  Icons.person_outline,
                  size: 30,
                  color: SemColors.accent,
                ),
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
                              MaterialPageRoute(
                                builder: (_) => const LoginPage(),
                              ),
                            ),
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                      ),
                      child: Text(
                        st.demo
                            ? ht('profile.demoDataHint')
                            : ht('profile.goLogin'),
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
        AppState.siteDemo
            ? ht('profile.siteDemoLogin')
            : (st.direct
                  ? ht('profile.guestFillCreds')
                  : ht('profile.guestLogin')),
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        AppState.siteDemo
            ? ht('profile.siteDemoLoginHint')
            : st.demo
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

/// 学籍信息卡：可点标题收起。
Widget profileStudentCard({
  required Map<String, dynamic>? info,
  required bool open,
  required bool configured,
  required VoidCallback onToggle,
}) {
  return AppCard(
    onTap: onToggle,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        profileSectionHeader(ht('profile.sectionStudent'), open),
        profileCollapsible(
          open,
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 6),
              if (info == null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    configured
                        ? ht('profile.autoGetFromTools')
                        : ht('profile.autoGetAfterCreds'),
                    style: TextStyle(fontSize: 12, color: SemColors.textMuted),
                  ),
                )
              else ...[
                profileKv(ht('profile.kvYear'), '${info['nj'] ?? '-'}'),
                profileKv(ht('profile.kvFaculty'), '${info['bmmc'] ?? '-'}'),
                profileKv(ht('profile.kvMajor'), '${info['zymc'] ?? '-'}'),
                profileKv(ht('profile.kvClass'), '${info['bjmc'] ?? '-'}'),
              ],
            ],
          ),
        ),
      ],
    ),
  );
}

/// 服务状态卡：连通状态、各项就绪情况与断开入口。
Widget profileServiceCard({
  required AppState st,
  required Map<String, dynamic>? status,
  required bool connected,
  required bool loading,
  required bool open,
  required VoidCallback onToggle,
  required VoidCallback onDisconnect,
}) {
  return AppCard(
    onTap: onToggle,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              ht('profile.serviceStatus'),
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
            ),
            const Spacer(),
            if (loading)
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: (connected ? SemColors.success : SemColors.warning)
                      .withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: (connected ? SemColors.success : SemColors.warning)
                        .withValues(alpha: 0.5),
                  ),
                ),
                child: Text(
                  st.direct
                      ? ht('profile.statusDirect')
                      : (connected
                            ? ht('profile.statusConnected')
                            : ht('profile.statusDisconnected')),
                  style: TextStyle(
                    fontSize: 11,
                    color: (st.direct || connected)
                        ? SemColors.success
                        : SemColors.warning,
                  ),
                ),
              ),
            const SizedBox(width: 4),
            Icon(
              open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
              size: 20,
              color: SemColors.textMuted,
            ),
          ],
        ),
        profileCollapsible(
          open,
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 10),
              Wrap(
                spacing: 14,
                runSpacing: 6,
                children: [
                  profileReadyChip(
                    ht('profile.readyCas'),
                    status?['cas_ready'] as bool?,
                  ),
                  profileReadyChip(
                    ht('profile.readyJwxt'),
                    status?['jwxt_ready'] as bool?,
                  ),
                  profileReadyChip(
                    ht('profile.readyPayPassword'),
                    status?['has_pay_password'] as bool?,
                  ),
                  profileReadyChip(
                    ht('profile.readyDorm'),
                    status?['has_dorm'] as bool?,
                  ),
                ],
              ),
              if (connected || st.direct)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: onDisconnect,
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor: SemColors.textSecondary,
                    ),
                    child: Text(
                      st.direct
                          ? ht('profile.clearDirectSession')
                          : ht('profile.disconnectVpnAction'),
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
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

Widget profileSectionHeader(String title, bool open) => Row(
  children: [
    Text(
      title,
      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
    ),
    const Spacer(),
    Icon(
      open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
      size: 20,
      color: SemColors.textMuted,
    ),
  ],
);

/// 可收起内容的高度过渡：顶部锚定的 AnimatedSize（默认居中会让内容在动画期间
/// 整体上下漂移），收起时留一个零高占位保持宽度。
Widget profileCollapsible(bool open, Widget content) => AnimatedSize(
  duration: const Duration(milliseconds: 220),
  curve: Curves.easeOutCubic,
  alignment: Alignment.topCenter,
  child: open ? content : const SizedBox(width: double.infinity, height: 0),
);

Widget profileReadyChip(String label, bool? ready) {
  final color = ready == true ? SemColors.success : SemColors.textMuted;
  return Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(
        ready == true
            ? Icons.check_circle_rounded
            : Icons.radio_button_unchecked,
        size: 14,
        color: color,
      ),
      const SizedBox(width: 4),
      Text(label, style: TextStyle(fontSize: 12, color: color)),
    ],
  );
}

Widget profileKv(String k, String v) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 5),
  child: Row(
    children: [
      SizedBox(
        width: 64,
        child: Text(
          k,
          style: TextStyle(fontSize: 13, color: SemColors.textMuted),
        ),
      ),
      Expanded(child: Text(v, style: const TextStyle(fontSize: 13))),
    ],
  ),
);
