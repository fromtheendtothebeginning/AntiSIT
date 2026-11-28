import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../widgets/common.dart';

const String _anticraftRepo =
    'https://github.com/fromtheendtothebeginning/anticraft';

/// 代理从哪来：现成开源服务把自己的 EasyConnect 隧道发布成 socks / http 端口，
/// 复制地址填到上方即可；也可以自建或换用任何可进校园内网的代理。
class ConnectSelfHostCard extends StatelessWidget {
  const ConnectSelfHostCard({super.key});

  Future<void> _openRepo(BuildContext context, String url) async {
    try {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: url));
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('已复制链接：$url'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Widget _repoLink(BuildContext context, String label, String url) => InkWell(
    onTap: () => _openRepo(context, url),
    borderRadius: BorderRadius.circular(8),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(Icons.open_in_new, size: 15, color: SemColors.accent),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                color: SemColors.accent,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '代理从哪来',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
          ),
          const SizedBox(height: 8),
          Text(
            '只要能把流量送进校园内网就行，常见两种：',
            style: TextStyle(
              fontSize: 12.5,
              color: SemColors.textSecondary,
              height: 1.7,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '① 现成服务：anticraft 校园服务网站把你的 EasyConnect 隧道发布成 socks / http 端口，'
            '把网站「校园服务」里显示的 host:socks_port（或 host:http_port）填到上方即可，'
            '不需要在手机上再挂 VPN。',
            style: TextStyle(
              fontSize: 12.5,
              color: SemColors.textSecondary,
              height: 1.7,
            ),
          ),
          _repoLink(
            context,
            'github.com/fromtheendtothebeginning/anticraft（GPL-3.0）',
            _anticraftRepo,
          ),
          const SizedBox(height: 8),
          Text(
            '② 自建或换用任意 SOCKS5 / HTTP(S) 代理：公司 VPN、路由器插件、'
            '自建 frp / ss 等只要能进校园内网都行。',
            style: TextStyle(
              fontSize: 12.5,
              color: SemColors.textSecondary,
              height: 1.7,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '本项目 GPL-3.0 开源：可自由使用、学习、修改与再分发；再分发或衍生作品必须同样以'
            ' GPL-3.0 开源并提供完整源码；软件不含任何担保。',
            style: TextStyle(
              fontSize: 11.5,
              color: SemColors.textMuted,
              height: 1.6,
            ),
          ),
        ],
      ),
    );
  }
}
