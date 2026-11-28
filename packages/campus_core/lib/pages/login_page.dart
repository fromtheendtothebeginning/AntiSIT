import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../api_client.dart';
import '../app_state.dart';
import '../host.dart';
import '../widgets/common.dart';
import 'connect_page.dart';

/// 登录页：填学号与统一身份认证密码，本机直接登录学校系统。
/// 不在校园网 / 校内 VPN 时，可到「更多设置」里填代理服务器。
/// 不强制登录：可「先逛逛」进入游客模式。
class LoginPage extends StatefulWidget {
  const LoginPage({super.key, this.initialError});

  final String? initialError;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _form = GlobalKey<FormState>();

  final _sid = TextEditingController();
  final _campusPwd = TextEditingController();

  bool _busy = false;
  bool _hidePwd = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    final st = AppState.I;
    _sid.text = st.creds.studentId;
    _campusPwd.text = st.creds.password;
    _error = widget.initialError;
  }

  @override
  void dispose() {
    _sid.dispose();
    _campusPwd.dispose();
    super.dispose();
  }

  /// 存校园凭据 → 用凭据查询一次（失败会抛，方便立刻发现填错）。
  Future<void> _login() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final st = AppState.I;
    try {
      st.creds
        ..studentId = _sid.text.trim()
        ..password = _campusPwd.text;
      await st.setDemo(false);
      await st.persistDirect();
      st.statusInfo = null;
      st.studentInfo = null;
      await ApiClient.I.status();
      if (!mounted) return;
      _goHome();
    } catch (e) {
      if (mounted) {
        setState(() => _error = e is ApiError ? e.message : e.toString());
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 回主壳：主壳属于宿主包，core 不认识它，由宿主注入 builder。
  void _goHome() {
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => hostShellBuilder()),
      (route) => false,
    );
  }

  Future<void> _guest() async => _goHome();

  Future<void> _demo() async {
    await AppState.I.setDemo(true);
    if (!mounted) return;
    _goHome();
  }

  @override
  Widget build(BuildContext context) {
    final st = AppState.I;
    final proxy = st.proxy;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Image.asset(
                        'assets/sit-mark.png',
                        width: 76,
                        height: 76,
                        // 测试环境拿不到 asset，缺图不该让整页报错。
                        errorBuilder: (_, __, ___) =>
                            const Icon(Icons.school_outlined, size: 64),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'AntiSIT',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.bold,
                        color: SemColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      proxy == null
                          ? '连接校园内网 · 本机直接访问学校系统'
                          : '经 ${proxy.label}连接校园内网',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        color: SemColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 18),
                    ..._fields(st),
                    if (_error != null) ...[
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: SemColors.dangerSoft,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: SemColors.danger.withValues(alpha: 0.3),
                          ),
                        ),
                        child: Text(
                          _error!,
                          style: TextStyle(
                            fontSize: 13,
                            color: SemColors.danger,
                            height: 1.5,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    const SizedBox(height: 6),
                    FilledButton(
                      onPressed: _busy ? null : _login,
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      child: _busy
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.4,
                                color: Colors.white,
                              ),
                            )
                          : const Text('登录并进入', style: TextStyle(fontSize: 15)),
                    ),
                    const SizedBox(height: 4),
                    ListenableBuilder(
                      listenable: AppState.I,
                      builder: (_, __) => CheckboxListTile(
                        value: AppState.I.remember,
                        onChanged: (v) => AppState.I.setRemember(v ?? true),
                        title: const Text(
                          '记住密码，掉线自动重登',
                          style: TextStyle(fontSize: 13),
                        ),
                        controlAffinity: ListTileControlAffinity.leading,
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Expanded(
                          child: TextButton(
                            onPressed: _busy ? null : _guest,
                            child: const Text(
                              '先逛逛（免登录）',
                              style: TextStyle(fontSize: 13),
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 1,
                          height: 18,
                          child: ColoredBox(color: SemColors.border),
                        ),
                        Expanded(
                          child: TextButton(
                            onPressed: _busy
                                ? null
                                : () => Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => const ConnectPage(),
                                    ),
                                  ),
                            child: const Text(
                              '更多设置',
                              style: TextStyle(fontSize: 13),
                            ),
                          ),
                        ),
                        if (kDebugMode) ...[
                          SizedBox(
                            width: 1,
                            height: 18,
                            child: ColoredBox(color: SemColors.border),
                          ),
                          Expanded(
                            child: TextButton(
                              onPressed: _busy ? null : _demo,
                              child: const Text(
                                '演示模式',
                                style: TextStyle(fontSize: 13),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 10),
                    PageNotes(
                      lines: [
                        '用学号和统一身份认证密码直接连学校系统（教务 / 学工 / 校园卡），凭据只存本机。',
                        proxy == null
                            ? '设备需处于校园网或校内 VPN；校外可到「更多设置 → 代理服务器」填 socks5 / http 代理。'
                            : '当前经 ${proxy.url} 访问学校系统。',
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 校园账号字段：学校（可切换已存档案）+ 学号 + 统一身份认证密码。
  List<Widget> _fields(AppState st) {
    final schools = st.schools.isEmpty ? [st.school] : st.schools;
    return [
      DropdownButtonFormField<String>(
        initialValue: schools.any((s) => s.name == st.school.name)
            ? st.school.name
            : schools.first.name,
        decoration: const InputDecoration(labelText: '学校', isDense: true),
        items: [
          for (final s in schools)
            DropdownMenuItem(value: s.name, child: Text(s.name)),
        ],
        onChanged: schools.length <= 1
            ? null
            : (v) {
                final s = schools.firstWhere((e) => e.name == v);
                st.setSchool(s);
                setState(() {});
              },
      ),
      const SizedBox(height: 4),
      Text(
        '只有一所学校档案；如需增改（教务/学工等系统地址）请点下方「更多设置」。',
        style: TextStyle(fontSize: 11, color: SemColors.textMuted, height: 1.5),
      ),
      const SizedBox(height: 12),
      GlassField(
        label: '学号',
        controller: _sid,
        prefixIcon: const Icon(Icons.badge_outlined),
        validator: (v) => (v == null || v.trim().isEmpty) ? '请输入学号' : null,
      ),
      const SizedBox(height: 14),
      GlassField(
        label: '统一身份认证密码',
        controller: _campusPwd,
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
        validator: (v) => (v == null || v.isEmpty) ? '请输入密码' : null,
        onSubmitted: (_) => _busy ? null : _login(),
      ),
    ];
  }
}
