import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../app_state.dart';
import '../core_text.dart';
import '../widgets/common.dart';
import 'connect_self_host_card.dart';
import 'login_page.dart';

/// 用空体登录请求探测服务器：401 / 422 都说明该地址上跑着同一套开放接口。
Future<String> probeServerEndpoint(String url) async {
  try {
    final resp = await http
        .post(
          Uri.parse('$url/api/login'),
          headers: {'Content-Type': 'application/json'},
          body: '{}',
        )
        .timeout(const Duration(seconds: 15));
    final ok = [400, 401, 422].contains(resp.statusCode);
    return ok
        ? coreT('connect.server.probeOk', [url, resp.statusCode])
        : coreT('connect.server.probeBad', [resp.statusCode]);
  } catch (e) {
    return coreT('connect.server.probeFailed', [e]);
  }
}

/// 服务器模式段：服务器地址卡 + 登录状态卡 + 自建服务器指引。
class ConnectServerSection extends StatelessWidget {
  const ConnectServerSection({
    super.key,
    required this.server,
    required this.probing,
    required this.probe,
    required this.onProbe,
    required this.onSave,
    required this.demo,
    required this.loggedIn,
    required this.username,
    required this.serverUrl,
    required this.remember,
    required this.onRememberChanged,
    this.campusCard,
  });

  final TextEditingController server;

  /// 正在测试连接（按钮显示转圈）。
  final bool probing;

  /// 上一次测试连接的结果文案；null = 还没测过。
  final String? probe;
  final VoidCallback onProbe;

  /// 保存服务器设置（异步，供「保存并登录」等待）。
  final Future<void> Function() onSave;
  final bool demo;
  final bool loggedIn;
  final String? username;
  final String serverUrl;

  /// 是否记住密码并自动重登（只有服务器模式有这个开关）。
  final bool remember;
  final ValueChanged<bool> onRememberChanged;

  /// 校园卡凭据卡（校付宝本机直连用）；null = 不显示。
  final Widget? campusCard;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                coreT('connect.server.title'),
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                ),
              ),
              const SizedBox(height: 10),
              GlassField(
                label: coreT('connect.server.host'),
                controller: server,
                keyboardType: TextInputType.url,
                hintText: '192.168.1.10:8000 / my.server.cn:8443',
                prefixIcon: const Icon(Icons.dns_outlined),
                helperText: coreT('connect.server.hostHint'),
                helperMaxLines: 2,
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: probing ? null : onProbe,
                    child: probing
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(coreT('connect.test')),
                  ),
                  OutlinedButton(
                    onPressed: () => server.clear(),
                    child: Text(coreT('connect.server.clear')),
                  ),
                  if (kDebugMode)
                    OutlinedButton(
                      onPressed: () {
                        server.text = AppState.localUrl;
                      },
                      child: Text(coreT('connect.server.localDebug')),
                    ),
                ],
              ),
              if (probe != null) ...[
                const SizedBox(height: 8),
                Text(
                  probe!,
                  style: TextStyle(
                    fontSize: 12,
                    color: SemColors.textSecondary,
                    height: 1.6,
                  ),
                ),
              ],
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      onPressed: onSave,
                      child: Text(coreT('connect.creds.save')),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      // 保存后再跳登录页；页面在跳转前可能已被销毁。
                      onPressed: () async {
                        await onSave();
                        if (!context.mounted) return;
                        Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => const LoginPage()),
                        );
                      },
                      child: Text(coreT('connect.server.saveAndLogin')),
                    ),
                  ),
                ],
              ),
              const Divider(height: 16),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: const Icon(Icons.lock_outline),
                title: Text(coreT('connect.server.remember')),
                value: remember,
                onChanged: onRememberChanged,
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        AppCard(
          child: Row(
            children: [
              Icon(
                demo
                    ? Icons.science_outlined
                    : (loggedIn ? Icons.check_circle : Icons.info_outline),
                color: demo
                    ? SemColors.accent
                    : (loggedIn ? SemColors.success : SemColors.textMuted),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  demo
                      ? coreT('connect.server.demoOn')
                      : (loggedIn
                            ? coreT('connect.server.loggedIn', [
                                username ?? '',
                                serverUrl.isEmpty
                                    ? coreT('connect.server.noAddress')
                                    : serverUrl,
                              ])
                            : coreT('connect.server.loggedOut')),
                  style: TextStyle(
                    fontSize: 12.5,
                    color: SemColors.textSecondary,
                    height: 1.6,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (campusCard != null) ...[const SizedBox(height: 10), campusCard!],
        const SizedBox(height: 10),
        const ConnectSelfHostCard(),
      ],
    );
  }
}
