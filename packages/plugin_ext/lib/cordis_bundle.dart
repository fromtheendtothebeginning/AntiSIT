import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'cordis_runtime.dart';
import 'extension_item.dart';
import 'ext_text.dart';
import 'package:campus_core/campus_core.dart';

/// Cordis 拓展的清单（`ext.json`）。
class CordisManifest {
  const CordisManifest({
    required this.id,
    required this.name,
    required this.main,
    this.desc = '',
    this.version = '0.1.0',
    this.style = '',
    this.permissions = const [],
    this.minAppVersion = '',
    this.role = 'application',
    this.requires = const [],
    this.api = const [],
  });

  final String id;
  final String name;
  final String desc;
  final String version;
  final String main;
  final String style;
  final List<String> permissions;
  final String minAppVersion;

  /// 清单里的角色声明（`application` / `dependency`）；当前仅解析保存。
  final String role;

  /// 清单里的依赖声明（原样保存）；当前安装规划读取的是市场目录条目的 `requires`，不是这里。
  final List<String> requires;

  /// 本插件对外声明的接口名；当前仅市场安装/更新时把这里的名字登记到接口注册表，
  /// 运行时调用尚未接入。
  final List<String> api;

  static const int nameMaxLength = ExtensionItem.nameMaxLength;
  static const int descMaxLength = ExtensionItem.descMaxLength;

  /// 只接受简单 id：安装目录、存储 key 都拿它拼接，不能带路径分隔符。
  static final RegExp idPattern = RegExp(r'^[a-z0-9][a-z0-9._-]{2,63}$');

  /// manifest 里的入口 / 样式只能是包内相对路径，不能借 `..` 或盘符逃出目录。
  static String _safePath(String raw, String field) {
    final s = raw.replaceAll('\\', '/');
    if (s.startsWith('/') || RegExp(r'^[A-Za-z]:').hasMatch(s)) {
      throw FormatException(etx('ext.manifest.fieldRelative', [field]));
    }
    final norm = p.posix.normalize(s);
    if (norm == '..' || norm.startsWith('../') || norm.startsWith('/')) {
      throw FormatException(etx('ext.manifest.fieldOutside', [field]));
    }
    return norm;
  }

  static CordisManifest parse(Object? json) {
    if (json is! Map) {
      throw FormatException(etx('ext.manifest.notObject'));
    }
    String s(String key) => '${json[key] ?? ''}'.trim();
    final id = s('id');
    if (!idPattern.hasMatch(id)) {
      throw FormatException(etx('ext.manifest.badId'));
    }
    final name = s('name');
    if (name.isEmpty) {
      throw FormatException(etx('ext.manifest.missingName'));
    }
    if (name.length > nameMaxLength) {
      throw FormatException(etx('ext.manifest.nameMax', [nameMaxLength]));
    }
    final desc = s('desc');
    if (desc.length > descMaxLength) {
      throw FormatException(etx('ext.manifest.descMax', [descMaxLength]));
    }
    final mainRaw = s('main');
    final main = mainRaw.isEmpty ? '' : _safePath(mainRaw, 'main');
    if (main.isEmpty) {
      throw FormatException(etx('ext.manifest.missingMain'));
    }
    if (!main.endsWith('.js')) {
      throw FormatException(etx('ext.manifest.mainNotJs'));
    }
    final style = s('style').isEmpty ? '' : _safePath(s('style'), 'style');
    if (style.isNotEmpty && !style.endsWith('.css')) {
      throw FormatException(etx('ext.manifest.styleNotCss'));
    }
    final permissions = <String>[];
    final rawPermissions = json['permissions'];
    if (rawPermissions != null) {
      if (rawPermissions is! List) {
        throw FormatException(etx('ext.manifest.permissionsNotArray'));
      }
      for (final raw in rawPermissions) {
        final value = '$raw'.trim();
        if (value.isEmpty) continue;
        if (!permissions.contains(value)) permissions.add(value);
      }
    }
    final rawRequires = json['requires'];
    final rawApi = json['api'];
    return CordisManifest(
      id: id,
      name: name,
      desc: desc,
      version: s('version').isEmpty ? '0.1.0' : s('version'),
      main: main,
      style: style,
      permissions: permissions,
      minAppVersion: s('minAppVersion'),
      role: s('role') == 'dependency' ? 'dependency' : 'application',
      requires: [
        if (rawRequires is List)
          for (final r in rawRequires)
            if (r is String && r.trim().isNotEmpty) r.trim(),
      ],
      api: [
        if (rawApi is List)
          for (final a in rawApi)
            if (a is String && a.trim().isNotEmpty) a.trim(),
      ],
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    if (desc.isNotEmpty) 'desc': desc,
    'version': version,
    'main': main,
    if (style.isNotEmpty) 'style': style,
    if (permissions.isNotEmpty) 'permissions': permissions,
    if (minAppVersion.isNotEmpty) 'minAppVersion': minAppVersion,
    if (role != 'application') 'role': role,
    if (requires.isNotEmpty) 'requires': requires,
    if (api.isNotEmpty) 'api': api,
  };
}

/// 读一个已解压的 Cordis 拓展目录，生成 WebView 页面。
class CordisBundleLoader {
  CordisBundleLoader._();

  static int get maxMainBytes =>
      PluginConfig.intOf('plugin_ext', 'limits.cordisMainMaxBytes', 512 * 1024);
  static int get maxStyleBytes => PluginConfig.intOf(
    'plugin_ext',
    'limits.cordisStyleMaxBytes',
    128 * 1024,
  );

  /// 入口必须与 `ext.json` 的 main 同源，防止清单把入口指到别处。
  static Future<CordisPage> load(
    ExtensionItem item, {
    required String appVersion,
    bool headless = false,
  }) async {
    if (item.url.startsWith('asset:')) {
      return _loadAsset(item, appVersion, headless: headless);
    }
    final mainFile = File(item.url);
    final dir = mainFile.parent;
    final manifestFile = File(p.join(dir.path, 'ext.json'));
    if (!await manifestFile.exists()) {
      throw FormatException(etx('ext.manifest.noManifest'));
    }
    final manifest = CordisManifest.parse(
      jsonDecode(await manifestFile.readAsString()),
    );
    final expectedMain = p.normalize(p.join(dir.path, manifest.main));
    if (p.normalize(mainFile.path) != expectedMain) {
      throw FormatException(etx('ext.manifest.entryMismatch'));
    }
    final mainJs = await _readBounded(mainFile, maxMainBytes, 'main.js');
    var css = '';
    if (manifest.style.isNotEmpty) {
      final styleFile = File(p.normalize(p.join(dir.path, manifest.style)));
      if (!p.isWithin(dir.path, styleFile.path)) {
        throw FormatException(etx('ext.manifest.styleOutside'));
      }
      if (await styleFile.exists()) {
        css = await _readBounded(styleFile, maxStyleBytes, 'style.css');
      }
    }
    return CordisRuntime.buildPage(
      item: item,
      mainJs: mainJs,
      css: css,
      allowNetwork: item.gated && item.permissions.contains('network'),
      appVersion: appVersion,
      headless: headless,
    );
  }

  /// 内置 Cordis 拓展直接读 Flutter asset（`asset:<main.js 的 key>`）。
  static Future<CordisPage> _loadAsset(
    ExtensionItem item,
    String appVersion, {
    bool headless = false,
  }) async {
    final mainKey = item.url.substring('asset:'.length);
    final dirKey = p.url.dirname(mainKey);
    final manifestKey = p.url.join(dirKey, 'ext.json');
    final manifestRaw = await rootBundle.loadString(manifestKey);
    final manifest = CordisManifest.parse(jsonDecode(manifestRaw));
    final expected = p.url.normalize(p.url.join(dirKey, manifest.main));
    if (p.url.normalize(mainKey) != expected) {
      throw FormatException(etx('ext.manifest.builtinEntryMismatch'));
    }
    final mainJs = await rootBundle.loadString(mainKey);
    if (mainJs.length > maxMainBytes) {
      throw FormatException(etx('ext.manifest.builtinMainTooBig'));
    }
    var css = '';
    if (manifest.style.isNotEmpty) {
      css = await rootBundle.loadString(p.url.join(dirKey, manifest.style));
      if (css.length > maxStyleBytes) {
        throw FormatException(etx('ext.manifest.builtinStyleTooBig'));
      }
    }
    return CordisRuntime.buildPage(
      item: item,
      mainJs: mainJs,
      css: css,
      // 内置拓展只走 antiSIT 通道，不需要页面自己联网。
      allowNetwork: false,
      appVersion: appVersion,
      headless: headless,
    );
  }

  /// 异步有界读取：仍先检查体积上限（512KB / 128KB），但不把同步磁盘读
  /// 塞进 UI isolate 的构建路径。
  static Future<String> _readBounded(
    File file,
    int maxBytes,
    String label,
  ) async {
    final length = await file.length();
    if (length > maxBytes) {
      throw FormatException(
        etx('ext.manifest.fileTooBig', [
          label,
          (length / 1024).round(),
          maxBytes ~/ 1024,
        ]),
      );
    }
    return file.readAsString();
  }
}
