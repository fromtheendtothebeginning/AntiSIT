import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'package:campus_core/campus_core.dart';

import 'bundle_import.dart';
import 'cordis_bundle.dart';
import 'extension_item.dart';
import 'extension_store.dart';
import 'ext_text.dart';

/// 下载并校验过、但还没解压安装的扫码拓展包。
class ScannedBundle {
  const ScannedBundle({
    required this.bytes,
    required this.manifest,
    required this.sha256,
  });

  final List<int> bytes;
  final CordisManifest manifest;

  /// 实际算出来的（也就是二维码里要求的）sha256，入列时一起存。
  final String sha256;
}

/// 下载 / 校验 / 入列没过：[code] 是稳定的原因码（MCP 按它回错误），[message] 给用户看。
class ScannedInstallError extends StateError {
  ScannedInstallError(this.code, String message) : super(message);

  /// `too_big` / `hash_mismatch` / `id_mismatch` / `download_failed` / `id_exists`。
  final String code;
}

/// 扫码安装：二维码 → 下载 → **校验 sha256** → 读 ext.json → 解压入列。
///
/// 只接受 https 且必须带 sha256（二维码可能被换成另一张图），对不上连解压都不做。
class ScannedBundleInstaller {
  ScannedBundleInstaller({ExtensionStore? store})
    : store = store ?? ExtensionStore.I;

  final ExtensionStore store;

  /// 压缩包原始字节上限（解压后的 8 MB / 200 文件限制在 [extractBundle] 里）。
  static int get maxBytes => PluginConfig.intOf(
    'plugin_ext',
    'limits.scannedMaxBytes',
    12 * 1024 * 1024,
  );

  /// 测试注入点：替身下载（不联网）。默认走真实 HTTP。
  @visibleForTesting
  static Future<List<int>> Function(Uri url)? debugDownload;

  Future<ScannedBundle> download(ScanBundleOutcome spec) async {
    final uri = Uri.tryParse(spec.url);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      throw FormatException(etx('ext.scanned.mustHttps'));
    }
    final bytes = debugDownload != null
        ? await debugDownload!(uri)
        : await _httpDownload(uri);
    if (bytes.length > maxBytes) {
      throw ScannedInstallError(
        'too_big',
        etx('ext.scanned.tooBig', [maxBytes ~/ 1024 ~/ 1024]),
      );
    }
    final actual = sha256.convert(bytes).toString();
    if (actual != spec.sha256.toLowerCase()) {
      throw ScannedInstallError(
        'hash_mismatch',
        etx('ext.scanned.hashMismatch'),
      );
    }
    final manifest = readBundleManifest(bytes);
    if (spec.id != null && spec.id!.isNotEmpty && spec.id != manifest.id) {
      throw ScannedInstallError(
        'id_mismatch',
        etx('ext.scanned.idMismatch', [manifest.id, spec.id]),
      );
    }
    return ScannedBundle(bytes: bytes, manifest: manifest, sha256: actual);
  }

  Future<ExtensionItem> install(ScannedBundle bundle) async {
    final manifest = bundle.manifest;
    if (store.items.any((e) => e.id == manifest.id)) {
      throw ScannedInstallError(
        'id_exists',
        etx('ext.scanned.idExists', [manifest.id]),
      );
    }
    final dir = await store.bundleDir(manifest.id);
    final ExtBundle extracted;
    try {
      extracted = extractBundle(bytes: bundle.bytes, dir: dir);
    } on FormatException catch (e) {
      throw StateError(etx('ext.market.install.packageBroken', [e.message]));
    } on FileSystemException catch (e) {
      throw StateError(etx('ext.market.install.unzipFailed', [e.message]));
    }
    final item = ExtensionItem(
      id: manifest.id,
      name: manifest.name,
      url: extracted.entry,
      desc: manifest.desc,
      bundled: true,
      runtime: ExtensionItem.runtimeCordis,
      version: manifest.version,
      sha256: bundle.sha256,
      permissions: manifest.permissions,
      // 扫码装的包来自「别人写的代码」：内容只保证 sha256 一致，不保证作者可信。
      // 必须走权限门，否则安装弹窗里列给用户的权限一条都不会执行。
      permissionsEnforced: true,
      minAppVersion: manifest.minAppVersion,
    );
    await store.add(item);
    return item;
  }

  static Future<List<int>> _httpDownload(Uri uri) async {
    final res = await http
        .get(
          uri,
          headers: const {
            'Accept': 'application/zip,application/octet-stream,*/*',
          },
        )
        .timeout(const Duration(seconds: 30));
    if (res.statusCode != 200) {
      throw ScannedInstallError(
        'download_failed',
        etx('ext.scanned.downloadFailed', [res.statusCode]),
      );
    }
    return res.bodyBytes;
  }
}
