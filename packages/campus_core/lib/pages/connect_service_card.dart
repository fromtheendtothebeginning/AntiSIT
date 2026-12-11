import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core_text.dart';
import '../widgets/common.dart';
import 'connect_common.dart';

/// 连接设置顶部的「服务状态」卡：连通状态、各项登录就绪情况与断开入口。
///
/// 以前挂在「我的」页；现在收进连接设置，按当前模式（服务器 / 直连）展示。
class ConnectServiceCard extends StatelessWidget {
  const ConnectServiceCard({
    super.key,
    required this.st,
    required this.status,
    required this.connected,
    required this.loading,
    required this.open,
    required this.onToggle,
    required this.onDisconnect,
  });

  final AppState st;
  final Map<String, dynamic>? status;
  final bool connected;
  final bool loading;
  final bool open;
  final VoidCallback onToggle;
  final VoidCallback onDisconnect;

  @override
  Widget build(BuildContext context) {
    final ready = st.direct || connected;
    final color = ready ? SemColors.success : SemColors.warning;
    return ConnectCollapsibleCard(
      icon: Icons.wifi_tethering_rounded,
      title: coreT('connect.service.title'),
      open: open,
      onToggle: onToggle,
      actions: [
        if (loading)
          const SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        else
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: color.withValues(alpha: 0.5)),
            ),
            child: Text(
              st.direct
                  ? coreT('connect.service.statusDirect')
                  : (connected
                        ? coreT('connect.service.statusConnected')
                        : coreT('connect.service.statusDisconnected')),
              style: TextStyle(fontSize: 11, color: color),
            ),
          ),
      ],
      content: Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 14,
              runSpacing: 6,
              children: [
                _ReadyChip(
                  coreT('connect.service.readyCas'),
                  status?['cas_ready'] as bool?,
                ),
                _ReadyChip(
                  coreT('connect.service.readyJwxt'),
                  status?['jwxt_ready'] as bool?,
                ),
                // 支付密码 / 寝室现在都是**本机**凭据（校园码与电费走本机直连校付宝，
                // 服务器模式不再从服务器读这两项），所以不看服务端 status。
                _ReadyChip(
                  coreT('connect.service.readyPayPassword'),
                  st.creds.hasPay,
                ),
                _ReadyChip(
                  coreT('connect.service.readyDorm'),
                  st.creds.hasDorm,
                ),
              ],
            ),
            if (ready)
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
                        ? coreT('connect.service.clearDirectSession')
                        : coreT('connect.service.disconnectVpnAction'),
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ReadyChip extends StatelessWidget {
  const _ReadyChip(this.label, this.ready);

  final String label;
  final bool? ready;

  @override
  Widget build(BuildContext context) {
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
}
