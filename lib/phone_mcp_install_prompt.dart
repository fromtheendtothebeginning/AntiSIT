import 'dart:convert';

/// DSH Go 桥接插件随 AntiSIT 的测试版 Release 一起发布。
const dshGoPluginVersion = '0.2.0';
const dshGoPluginAssetName = 'dsh-antisit-bridge-0.2.0.tgz';
const dshGoPluginReleaseTag = 'dev-1.49.5-dev.5';

const _githubRelease =
    'https://github.com/fromtheendtothebeginning/AntiSIT/releases/download/';
const _giteeRelease = 'https://gitee.com/ender123/AntiSIT/releases/download/';

String _assetUrl(String base, String name) =>
    '$base$dshGoPluginReleaseTag/$name';

/// 给 DSH Go 本机引擎 Agent 的安装提示词。只含公开下载地址，绝不包含令牌。
String dshGoPluginInstallPrompt() {
  final giteeTgz = _assetUrl(_giteeRelease, dshGoPluginAssetName);
  final githubTgz = _assetUrl(_githubRelease, dshGoPluginAssetName);
  return [
    '请在本机引擎安装 AntiSIT 的 DSH Go 桥接插件（dsh-antisit-bridge $dshGoPluginVersion）。',
    '如果当前 DSH Go 连接的是电脑或远程主机，请不要安装，先告诉我切回本机引擎。',
    '下载地址（任选其一，失败就换另一个）：',
    '- Gitee：$giteeTgz',
    '  校验：$giteeTgz.sha256',
    '- GitHub：$githubTgz',
    '  校验：$githubTgz.sha256',
    '请下载并校验 SHA-256，然后按 DSH Go 插件安装流程安装到当前本机引擎并启用；需要重启引擎时告诉我。',
    '如果本机引擎已装过旧版 dsh-antisit-bridge，请先升级/替换为 $dshGoPluginVersion 再重启。',
    '安装完成后请提醒我：回到 AntiSIT 的「MCP 连接」复制连接配置，再在 DSH Go 输入框上方点「连接 AntiSIT」。',
  ].join('\n');
}

/// DSH Go 插件的 composer 动作读取这段配对 JSON（或直接读取裸令牌）。
String dshGoPairingConfig({required String endpoint, required String token}) =>
    jsonEncode({
      'kind': 'antisit-mcp',
      'v': 1,
      'url': endpoint,
      'token': token,
    });
