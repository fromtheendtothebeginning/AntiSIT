import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'package:campus_core/campus_core.dart';
import '../ext_text.dart';

/// 发布目标平台。
enum PublishProvider {
  github('GitHub', 'https://github.com/settings/tokens'),
  gitee('Gitee', 'https://gitee.com/profile/personal_access_tokens');

  const PublishProvider(this.label, this.tokenUrl);

  final String label;

  /// 去这里创建 Personal Access Token。
  final String tokenUrl;

  static PublishProvider fromName(String? name) => PublishProvider.values
      .firstWhere((p) => p.name == name, orElse: () => PublishProvider.github);
}

/// 发布设置：发到哪个平台的哪个仓库、哪个分支；Token 与私钥走 [SecureStore]。
class PublishConfig {
  const PublishConfig({
    required this.provider,
    required this.owner,
    required this.repo,
    this.branch = '',
  });

  final PublishProvider provider;
  final String owner;
  final String repo;

  /// 空 = 用仓库的默认分支。
  final String branch;

  String get repoInput => owner.isEmpty || repo.isEmpty ? '' : '$owner/$repo';

  Map<String, Object?> toJson() => {
    'provider': provider.name,
    'owner': owner,
    'repo': repo,
    if (branch.isNotEmpty) 'branch': branch,
  };

  static PublishConfig? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final owner = '${raw['owner'] ?? ''}'.trim();
    final repo = '${raw['repo'] ?? ''}'.trim();
    if (owner.isEmpty || repo.isEmpty) return null;
    return PublishConfig(
      provider: PublishProvider.fromName('${raw['provider'] ?? ''}'),
      owner: owner,
      repo: repo,
      branch: '${raw['branch'] ?? ''}'.trim(),
    );
  }

  /// 源目录前缀（App 添加源后按 `<base>market.json` 拉目录）：GitHub 走 jsDelivr，Gitee 用官方 raw。
  String sourceBase(String branch) => provider == PublishProvider.github
      ? 'https://cdn.jsdelivr.net/gh/$owner/$repo@$branch/'
      : 'https://gitee.com/$owner/$repo/raw/$branch/';

  /// 直装包地址前缀（与源目录同镜像；包路径带版本号，升版本就是新 URL，不怕 CDN 缓存旧包）。
  String zipBase(String branch) => sourceBase(branch);

  /// 分享给别人「添加源」时填的值：GitHub 用 `owner/repo`（App 自动拼 jsDelivr），
  /// Gitee 用完整 raw 地址。
  String sourceInput(String branch) =>
      provider == PublishProvider.github ? '$owner/$repo' : sourceBase(branch);

  /// 解析用户填的仓库：`owner/repo`、`https://github.com/owner/repo`、
  /// `https://gitee.com/owner/repo`（可带 .git / 尾斜杠）；[FormatException] 的消息可直接给用户看。
  static PublishConfig parse({
    required PublishProvider provider,
    required String input,
    String branch = '',
  }) {
    var s = input.trim();
    if (s.isEmpty) {
      throw FormatException(etx('ext.publish.model.repoHint'));
    }
    if (s.startsWith('http://') || s.startsWith('https://')) {
      final uri = Uri.tryParse(s);
      if (uri == null || uri.host.isEmpty) {
        throw FormatException(etx('ext.publish.model.badAddress', [s]));
      }
      final expected = provider == PublishProvider.github
          ? 'github.com'
          : 'gitee.com';
      if (uri.host != expected) {
        throw FormatException(
          etx('ext.publish.model.wrongProvider', [provider.label, expected]),
        );
      }
      s = uri.path;
    }
    s = s.replaceAll(RegExp(r'/+$'), '');
    if (s.endsWith('.git')) s = s.substring(0, s.length - 4);
    final parts = s.split('/').where((p) => p.isNotEmpty).toList();
    if (parts.length != 2 ||
        !RegExp(r'^[\w.-]+$').hasMatch(parts[0]) ||
        !RegExp(r'^[\w.-]+$').hasMatch(parts[1])) {
      throw FormatException(etx('ext.publish.model.badFormat', [input]));
    }
    return PublishConfig(
      provider: provider,
      owner: parts[0],
      repo: parts[1],
      branch: branch.trim(),
    );
  }
}

/// 发布成功后的分享信息。
class PublishResult {
  const PublishResult({
    required this.provider,
    required this.owner,
    required this.repo,
    required this.branch,
    required this.sourceInput,
    required this.fingerprint,
    required this.installCode,
    required this.zipUrl,
    required this.id,
    required this.name,
    required this.version,
  });

  final PublishProvider provider;
  final String owner;
  final String repo;
  final String branch;

  /// 别人在「插件市场 → 插件源 → 添加第三方源」里填的值。
  final String sourceInput;

  /// 发布密钥的公钥指纹（别人添加源时要核对）。
  final String fingerprint;

  /// 直装二维码内容：`{"antisit":"ext","url":…,"sha256":…}`。
  final String installCode;

  final String zipUrl;
  final String id;
  final String name;
  final String version;

  /// 给作者复制的一段分享文案。
  String get shareText => etx('ext.publish.model.shareText', [
    name,
    version,
    installCode,
    sourceInput,
    fingerprint,
    sourceCode,
  ]);

  /// 源二维码内容：`{"antisit":"source","repo":…,"fingerprint":…}`。
  /// 别人在「市场 → 插件源 → 扫一扫添加源」扫这张码，App 会拉目录并核对指纹。
  String get sourceCode => jsonEncode({
    'antisit': 'source',
    'repo': sourceInput,
    if (branch.isNotEmpty) 'branch': branch,
    if (fingerprint.isNotEmpty) 'fingerprint': fingerprint,
    'name': name,
  });
}

/// 发布一条自定义主题到签名市场源：主题本身 + 市场条目需要的元数据。
class ThemePublishRequest {
  const ThemePublishRequest({
    required this.theme,
    required this.id,
    required this.version,
    this.desc = '',
    this.author = '',
    this.icon = '',
  });

  /// 本机的一份自定义主题（配色来源）。
  final JsonThemePlugin theme;

  /// 市场条目 id（也写进主题文件，安装时要求两者一致）。
  final String id;
  final String version;
  final String desc;

  /// 留空时用仓库所有者。
  final String author;
  final String icon;
}

/// 主题发布成功后的分享信息（与拓展同源：靠源二维码 / 源地址让别人添加源）。
class ThemePublishResult {
  const ThemePublishResult({
    required this.provider,
    required this.owner,
    required this.repo,
    required this.branch,
    required this.sourceInput,
    required this.fingerprint,
    required this.themeUrl,
    required this.id,
    required this.name,
    required this.version,
  });

  final PublishProvider provider;
  final String owner;
  final String repo;
  final String branch;

  /// 别人在「插件市场 → 插件源 → 添加第三方源」里填的值。
  final String sourceInput;
  final String fingerprint;
  final String themeUrl;
  final String id;
  final String name;
  final String version;

  /// 源二维码内容：`{"antisit":"source","repo":…,"fingerprint":…}`。
  String get sourceCode => jsonEncode({
    'antisit': 'source',
    'repo': sourceInput,
    if (branch.isNotEmpty) 'branch': branch,
    if (fingerprint.isNotEmpty) 'fingerprint': fingerprint,
    'name': name,
  });

  String get shareText => etx('ext.publish.model.themeShareText', [
    name,
    version,
    sourceInput,
    fingerprint,
    sourceCode,
  ]);
}

/// 发布签名密钥（Ed25519）。私钥只在本机加密存储里，绝不上传。
class PublishKey {
  const PublishKey({
    required this.keyId,
    required this.privateKey,
    required this.publicKey,
  });

  final String keyId;

  /// base64 的 32 字节种子。
  final String privateKey;

  /// base64 的 32 字节公钥。
  final String publicKey;

  Map<String, Object?> toJson() => {
    'keyId': keyId,
    'privateKey': privateKey,
    'publicKey': publicKey,
  };

  static PublishKey? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final priv = '${raw['privateKey'] ?? ''}'.trim();
    final pub = '${raw['publicKey'] ?? ''}'.trim();
    if (priv.isEmpty || pub.isEmpty) return null;
    return PublishKey(
      keyId: '${raw['keyId'] ?? 'author'}'.trim().isEmpty
          ? 'author'
          : '${raw['keyId']}'.trim(),
      privateKey: priv,
      publicKey: pub,
    );
  }
}

/// 公钥指纹：`sha256(公钥字节)` 的前 12 位十六进制，按 4 位一组。
/// 与市场工具 / App 添加源时的算法完全一致。
String publishKeyFingerprint(String publicKeyBase64) {
  final bytes = base64Decode(publicKeyBase64);
  final hex = sha256.convert(bytes).toString().toUpperCase();
  final head = hex.substring(0, 12);
  return '${head.substring(0, 4)}-${head.substring(4, 8)}-${head.substring(8, 12)}';
}
