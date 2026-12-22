import 'package:flutter/material.dart';

import '../core_text.dart';
import '../direct/campus_direct.dart';
import '../widgets/common.dart';
import 'connect_common.dart';

/// 校园凭据卡（默认展开）：学号 / 密码 / 支付密码 / 寝室 / 姓名 / 年级。
///
/// 直连模式用全套；服务器模式填校付宝与抢课要用的几项（[showGrade] 关掉），
/// 标题与说明用 [title] / [hint] 换掉，卡片本体仍是同一个。
class ConnectCredentialsCard extends StatefulWidget {
  const ConnectCredentialsCard({
    super.key,
    required this.sid,
    required this.payPwd,
    required this.dormBuilding,
    required this.dormRoom,
    required this.realName,
    required this.testing,
    required this.probes,
    required this.onSave,
    required this.onTest,
    this.pwd,
    this.grade,
    this.title,
    this.hint,
    this.testLabel,
    this.payPasswordHint,
    this.showAuthPassword = true,
    this.showGrade = true,
  }) : assert(
         showAuthPassword == false || pwd != null,
         '显示统一身份认证密码框时必须给 pwd 控制器',
       ),
       assert(showGrade == false || grade != null, '显示年级框时必须给 grade 控制器');

  final TextEditingController sid;
  final TextEditingController payPwd;
  final TextEditingController dormBuilding;
  final TextEditingController dormRoom;
  final TextEditingController realName;

  /// 统一身份认证密码（直连与服务器模式抢课都会用到）。
  final TextEditingController? pwd;

  /// 年级（服务器模式不显示，可不给）。
  final TextEditingController? grade;

  /// 正在测试连接（按钮显示转圈）。
  final bool testing;

  /// 上一次测试结果；null = 还没测过。
  final List<ProbeResult>? probes;
  final VoidCallback onSave;
  final VoidCallback onTest;

  /// 卡片标题；null = 「校园凭据」。
  final String? title;

  /// 卡片底部说明；null = 不显示。
  final String? hint;

  /// 测试按钮文案；null = 「测试连接」。
  final String? testLabel;

  /// 支付密码字段的说明；null = 不显示。
  final String? payPasswordHint;

  /// 是否显示「统一身份认证密码」（服务器模式没有这一项）。
  final bool showAuthPassword;

  /// 是否显示「年级」（服务器模式用不到）。
  final bool showGrade;

  @override
  State<ConnectCredentialsCard> createState() => _ConnectCredentialsCardState();
}

class _ConnectCredentialsCardState extends State<ConnectCredentialsCard> {
  bool _open = true;
  bool _hidePwd = true;
  bool _hidePayPwd = true;

  @override
  Widget build(BuildContext context) {
    return ConnectCollapsibleCard(
      icon: Icons.badge_outlined,
      title: widget.title ?? coreT('connect.creds.title'),
      open: _open,
      onToggle: () => setState(() => _open = !_open),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 12),
          GlassField(
            label: coreT('connect.creds.studentId'),
            controller: widget.sid,
            prefixIcon: const Icon(Icons.badge_outlined),
          ),
          if (widget.showAuthPassword) ...[
            const SizedBox(height: 10),
            GlassField(
              label: coreT('connect.creds.password'),
              controller: widget.pwd, // assert 保证非空
              obscureText: _hidePwd,
              prefixIcon: const Icon(Icons.lock_outline),
              suffixIcon: IconButton(
                onPressed: () => setState(() => _hidePwd = !_hidePwd),
                icon: Icon(
                  _hidePwd
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                ),
              ),
            ),
          ],
          const SizedBox(height: 10),
          GlassField(
            label: coreT('connect.creds.payPassword'),
            controller: widget.payPwd,
            obscureText: _hidePayPwd,
            prefixIcon: const Icon(Icons.credit_card_outlined),
            suffixIcon: IconButton(
              onPressed: () => setState(() => _hidePayPwd = !_hidePayPwd),
              icon: Icon(
                _hidePayPwd
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
              ),
            ),
            helperText: widget.payPasswordHint,
            helperMaxLines: 3,
          ),
          const SizedBox(height: 10),
          // 楼号和寝室号分开填，内部仍拼成校付宝要的「24号楼1016」。
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: GlassField(
                  label: coreT('connect.creds.dormBuilding'),
                  controller: widget.dormBuilding,
                  prefixIcon: const Icon(Icons.apartment_outlined),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: GlassField(
                  label: coreT('connect.creds.dormRoom'),
                  controller: widget.dormRoom,
                  prefixIcon: const Icon(Icons.house_outlined),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          GlassField(
            label: coreT('connect.creds.realName'),
            controller: widget.realName,
            prefixIcon: const Icon(Icons.person_outline),
          ),
          if (widget.showGrade) ...[
            const SizedBox(height: 10),
            GlassField(
              label: coreT('connect.creds.grade'),
              controller: widget.grade, // assert 保证非空
              prefixIcon: const Icon(Icons.school_outlined),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: widget.onSave,
                  child: Text(coreT('connect.creds.save')),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  onPressed: widget.testing ? null : widget.onTest,
                  child: widget.testing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(widget.testLabel ?? coreT('connect.test')),
                ),
              ),
            ],
          ),
          if (widget.hint != null) ...[
            const SizedBox(height: 10),
            Text(
              widget.hint!,
              style: TextStyle(
                fontSize: 11,
                height: 1.6,
                color: SemColors.textMuted,
              ),
            ),
          ],
          if (widget.probes != null) ...[
            const SizedBox(height: 10),
            for (final p in widget.probes!)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      p.ok ? Icons.check_circle : Icons.error_outline,
                      size: 16,
                      color: p.ok ? SemColors.success : SemColors.danger,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '${p.name}：${p.detail}',
                        style: TextStyle(
                          fontSize: 12,
                          color: p.ok
                              ? SemColors.textSecondary
                              : SemColors.danger,
                          height: 1.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}
