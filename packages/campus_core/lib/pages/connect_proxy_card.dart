import 'package:flutter/material.dart';

import '../api_error.dart';
import '../direct/proxy_config.dart';
import '../widgets/common.dart';
import 'connect_common.dart';

/// 校园网出口卡：不填 = 要求设备在校园网 / 校内 VPN 内；
/// 填 SOCKS5 或 HTTP(S) 代理后，App 的校园请求与内嵌网页都从这个出口出去。
class ConnectProxyCard extends StatefulWidget {
  const ConnectProxyCard({
    super.key,
    required this.controller,
    required this.current,
    required this.onSave,
    required this.onTest,
  });

  final TextEditingController controller;

  /// 当前已生效的配置（未填代理时为空）。
  final CampusProxyConfig? current;

  /// 保存并立即生效；格式不对时抛 FormatException 由卡片显示。
  final Future<void> Function() onSave;

  /// 用当前输入探测一次；返回一句结论。
  final Future<String> Function() onTest;

  @override
  State<ConnectProxyCard> createState() => _ConnectProxyCardState();
}

class _ConnectProxyCardState extends State<ConnectProxyCard> {
  bool _open = true;
  bool _testing = false;
  String? _result;
  String? _error;

  Future<void> _runTest() async {
    setState(() {
      _testing = true;
      _error = null;
      _result = null;
    });
    try {
      final r = await widget.onTest();
      if (mounted) setState(() => _result = r);
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _save() async {
    setState(() {
      _error = null;
      _result = null;
    });
    try {
      await widget.onSave();
      if (!mounted) return;
      setState(
        () => _result = widget.controller.text.trim().isEmpty
            ? '已保存：不使用代理（设备需在校园网内）'
            : '已保存：之后校园请求都走该代理',
      );
    } on FormatException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = widget.current;
    final desc = current == null
        ? '未配置代理：要求设备已连接校园网或校内 VPN'
        : '当前出口：${current.label} ${current.host}:${current.port}';
    return ConnectCollapsibleCard(
      icon: Icons.lan_outlined,
      title: '代理服务器（可选）',
      open: _open,
      onToggle: () => setState(() => _open = !_open),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 10),
          GlassField(
            label: '代理地址',
            controller: widget.controller,
            keyboardType: TextInputType.url,
            hintText: 'socks5://host:1080 或 http://host:8888',
            prefixIcon: const Icon(Icons.lan_outlined),
          ),
          const SizedBox(height: 8),
          Text(
            desc,
            style: TextStyle(
              fontSize: 12,
              color: SemColors.textSecondary,
              height: 1.6,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _testing ? null : _runTest,
                  child: _testing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('测试代理'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(onPressed: _save, child: const Text('保存')),
              ),
            ],
          ),
          if (_result != null) ...[
            const SizedBox(height: 8),
            Text(
              _result!,
              style: TextStyle(
                fontSize: 12,
                color: SemColors.success,
                height: 1.6,
              ),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: TextStyle(
                fontSize: 12,
                color: SemColors.danger,
                height: 1.6,
              ),
            ),
          ],
          const SizedBox(height: 4),
          Text(
            '填 host:port / http://host:port / https://host:port / socks5://host:port，'
            '带账号写成 user:pass@host:port。只影响本 App 访问校园系统的流量；'
            '内嵌网页只认 HTTP(S) 代理，SOCKS5 在网页里用不了。',
            style: TextStyle(
              fontSize: 11.5,
              color: SemColors.textMuted,
              height: 1.7,
            ),
          ),
        ],
      ),
    );
  }
}
