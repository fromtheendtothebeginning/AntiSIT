import 'dart:convert';

import 'package:campus_service/phone_mcp_install_prompt.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('安装提示词指向 AntiSIT Release 的 GitHub/Gitee 插件附件且不含令牌', () {
    final prompt = dshGoPluginInstallPrompt('1.49.5-dev.6');
    for (final host in [
      'https://gitee.com/ender123/AntiSIT/releases/download/',
      'https://github.com/fromtheendtothebeginning/AntiSIT/releases/download/',
    ]) {
      final base = '${host}dev-1.49.5-dev.6/$dshGoPluginAssetName';
      expect(prompt, contains(base));
      expect(prompt, contains('$base.sha256'));
    }
    expect(prompt, contains('dsh-antisit-bridge $dshGoPluginVersion'));
    expect(prompt, contains('本机引擎'));
    expect(prompt, contains('电脑或远程主机'));
    expect(prompt, contains('SHA-256'));
    expect(prompt, contains('连接 AntiSIT'));
    expect(prompt, contains('升级/替换为 0.3.0'));
    expect(prompt, contains('MCP 连接'));
    expect(prompt, isNot(contains('电脑连接')));
    expect(prompt.toLowerCase(), isNot(contains('token')));
    expect(prompt, isNot(contains('Bearer')));
    expect(prompt, isNot(contains('127.0.0.1')));
  });

  test('配对配置是插件接受的 antisit-mcp JSON', () {
    final decoded =
        jsonDecode(
              dshGoPairingConfig(
                endpoint: 'http://127.0.0.1:17653/mcp',
                token: 'AbCdEfGhIjKlMnOpQrStUvWxYz012345',
              ),
            )
            as Map<String, dynamic>;
    expect(decoded, {
      'kind': 'antisit-mcp',
      'v': 1,
      'url': 'http://127.0.0.1:17653/mcp',
      'token': 'AbCdEfGhIjKlMnOpQrStUvWxYz012345',
    });
  });
}
