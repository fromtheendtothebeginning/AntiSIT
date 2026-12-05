import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'ext_text.dart';

/// 一条拓展：名字 + 打开内容（远程网址，或导入压缩包的本地入口）。
///
/// 内置拓展随包发布（见 [kBuiltinExtensions]），其余靠用户自己加或从市场装。
class ExtensionItem {
  const ExtensionItem({
    required this.id,
    required this.name,
    required this.url,
    this.desc = '',
    this.icon = '',
    this.bundled = false,
    this.builtin = false,
    this.version = '',
    this.sha256 = '',
    this.permissions = const [],
    this.fromMarket = false,
    this.permissionsEnforced = false,
    this.sourceId = '',
    this.minAppVersion = '',
    this.runtime = runtimeWeb,
  });

  /// 远程网页（书签形态，不跑 Cordis）。
  static const String runtimeWeb = 'web';

  /// 本地 Cordis 拓展：`url` 是入口 main.js 的绝对路径。
  static const String runtimeCordis = 'cordis';

  /// 旧版 html 压缩包：运行时已切换到 Cordis，这种只能提示迁移。
  static const String runtimeLegacy = 'legacy';

  /// 稳定 id：生成一次就跟着数据走（存储与数据隔离都按它，接口改名称不改 id）。
  final String id;
  final String name;

  /// 接口改卡片显示值（`card.setName` 等）的长度上限，与卡片上的位置对应。
  static const int nameMaxLength = 20;
  static const int descMaxLength = 60;
  static const int iconTextMaxLength = 4;

  /// 打开内容：远程拓展是 http(s) 网址；压缩包导入的是本地**入口 html 的绝对路径**。
  final String url;

  /// 简介：显示在卡片名称下方（可空）。
  final String desc;

  /// 自定义图标：`line:<name>` 镂空图标、图片网址，或短文字 / emoji（空 = 网站 favicon）。
  final String icon;

  /// 来自导入的压缩包（[url] 是本地入口文件路径，不是网址）。
  final bool bundled;

  /// 编译前固定的内置拓展：随包发布，用户不能删改（接口仍可改卡片显示值）。
  final bool builtin;

  /// 市场里装的才有：清单里的版本号（`''` = 没写）；版本或 [sha256] 变了都算有更新。
  final String version;

  /// 市场里装的才有：这份内容的 sha256（清单里记的值，装的时候校验过）。
  final String sha256;

  /// 市场清单里声明的权限。**只对 [fromMarket] 的拓展生效**：声明了才放行，否则拒。
  final List<String> permissions;

  /// 来自插件市场：接口按 [permissions] 放行；用户自己加的照旧能用全套接口。
  final bool fromMarket;

  /// 静态权限门是否生效（[fromMarket] 之外，**别人写的包**也一律生效）。
  ///
  /// 扫码安装 / 导入的压缩包都来自「别人写的代码」：内容只保证 sha256 一致、
  /// 不保证作者可信。早先权限门只看 [fromMarket]，于是这些来源的拓展不声明也能
  /// 用 storage / secrets / net / clipboard / notify——安装弹窗列的权限根本不执行，
  /// 比不列更误导。为兼容老数据，落盘缺这个字段时按 false（只认 [fromMarket]）。
  final bool permissionsEnforced;

  /// 权限门 / 网络开关的总闸：市场装的，或显式标记为「别人写的包」。
  bool get gated => fromMarket || permissionsEnforced;

  /// 装它的是哪个源：官方目录是 `''`，第三方源是那个源的 id；
  /// 用来挡住「另一个源拿同一 id 把已装的插件顶掉」。
  final String sourceId;

  /// 跑这条拓展需要的最低 App 版本（`''` = 没要求）：装不了 / 标「需升级 App」/ 打开拦截。
  final String minAppVersion;

  /// 运行形态：`web`（远程网页）/ `cordis`（本地插件）/ `legacy`（旧版 html 包，已不执行）。
  final String runtime;

  bool get isCordis => bundled && runtime == runtimeCordis;

  /// 当前 App 是否低于 [minAppVersion]。App 版本读不到（空串）不设门。
  bool needsNewerApp(String appVersion) =>
      minAppVersion.isNotEmpty &&
      appVersion.isNotEmpty &&
      compareVersions(appVersion, minAppVersion) < 0;

  /// 当前 App 版本的读取方式（判 [needsNewerApp] 用）：默认读 PackageInfo，
  /// 读不到给空串 = 不设门（软门，不挡人）。测试里整体替换。
  static Future<String> Function() appVersionLoader = _readPackageVersion;

  static Future<String> _readPackageVersion() async {
    // 单测（flutter_tester）里平台通道没人应答，PackageInfo 会永远等下去
    if (!kIsWeb && Platform.environment.containsKey('FLUTTER_TEST')) return '';
    try {
      return (await PackageInfo.fromPlatform()).version;
    } catch (_) {
      return '';
    }
  }

  /// 自定义图标是不是图片网址（否则按文字 / emoji 渲染）。
  bool get iconIsImage =>
      icon.startsWith('http://') || icon.startsWith('https://');

  /// 换几个字段（其余原样带走）：[withCard] 与编辑弹窗都走它，免得漏拷市场字段。
  ExtensionItem copyWith({
    String? name,
    String? url,
    String? desc,
    String? icon,
    bool? bundled,
    String? version,
    String? sha256,
    List<String>? permissions,
    bool? fromMarket,
    bool? permissionsEnforced,
    String? sourceId,
    String? minAppVersion,
    String? runtime,
  }) => ExtensionItem(
    id: id,
    name: name ?? this.name,
    url: url ?? this.url,
    desc: desc ?? this.desc,
    icon: icon ?? this.icon,
    bundled: bundled ?? this.bundled,
    builtin: builtin,
    version: version ?? this.version,
    sha256: sha256 ?? this.sha256,
    permissions: permissions ?? this.permissions,
    fromMarket: fromMarket ?? this.fromMarket,
    permissionsEnforced: permissionsEnforced ?? this.permissionsEnforced,
    sourceId: sourceId ?? this.sourceId,
    minAppVersion: minAppVersion ?? this.minAppVersion,
    runtime: runtime ?? this.runtime,
  );

  /// 换掉卡片上的显示值；只传要换的字段，null = 保持原值。
  ExtensionItem withCard({String? name, String? desc, String? icon}) =>
      copyWith(name: name, desc: desc, icon: icon);

  /// 卡片副标题那行：市场装的写来源与版本、别人给的包说明来源、远程拓展直接写网址。
  String get urlLine {
    if (!bundled) return url;
    if (runtime == runtimeLegacy) return etx('ext.item.legacyLabel');
    if (!fromMarket) {
      return permissionsEnforced
          ? etx('ext.item.localImportedLabel')
          : etx('ext.item.localLabel');
    }
    return version.isEmpty
        ? etx('ext.item.marketLabel')
        : etx('ext.item.marketVersionLabel', [version]);
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'url': url,
    if (desc.isNotEmpty) 'desc': desc,
    if (icon.isNotEmpty) 'icon': icon,
    if (bundled) 'bundled': true,
    if (version.isNotEmpty) 'version': version,
    if (sha256.isNotEmpty) 'sha256': sha256,
    if (permissions.isNotEmpty) 'permissions': permissions,
    if (fromMarket) 'market': true,
    if (permissionsEnforced) 'enforced': true,
    if (sourceId.isNotEmpty) 'source': sourceId,
    if (minAppVersion.isNotEmpty) 'minAppVersion': minAppVersion,
    if (runtime != runtimeWeb) 'runtime': runtime,
    // builtin 不落盘：只有编译前的固定清单能置这个标记
  };

  /// 生成一个 id：时间戳只到微秒（一次导入多条会撞 id），末尾再加进程内自增序号区分。
  static int _idSeq = 0;
  static String newId() =>
      'e${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}'
      '${(_idSeq++).toRadixString(36)}';

  /// 用户手输的网址：没写协议按 https 补；必须能解析出 http(s) 的 host，否则不算数。
  static String? normalizeUrl(String input) {
    var s = input.trim();
    if (s.isEmpty) return null;
    if (!s.contains('://')) s = 'https://$s';
    final uri = Uri.tryParse(s);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return null;
    }
    if (uri.host.isEmpty) return null;
    return uri.toString();
  }

  /// 解析一条（导入 / 落盘回读）：缺 id 现生成、缺名字用域名、网址必须合法，
  /// `builtin` 一律忽略；市场字段缺省即为「不是市场装的」。
  static ExtensionItem parse(Object? raw) {
    if (raw is! Map) throw FormatException(etx('ext.item.jsonObject'));
    final bundled = raw['bundled'] == true;
    final rawUrl = '${raw['url'] ?? ''}'.trim();
    // 本地包存的是入口文件路径，不走网址校验；远程拓展必须能当网址用
    final url = bundled ? rawUrl : normalizeUrl(rawUrl);
    if (url == null || url.isEmpty) {
      throw FormatException(
        etx('ext.item.badUrl', [
          rawUrl.isEmpty ? etx('ext.item.emptyUrl') : rawUrl,
        ]),
      );
    }
    final name = '${raw['name'] ?? ''}'.trim();
    final id = '${raw['id'] ?? ''}'.trim();
    final perms = raw['permissions'];
    final rawRuntime = '${raw['runtime'] ?? ''}'.trim();
    // 旧落盘数据：远程是网页；本地压缩包还没 runtime 字段 = 旧版 html 包。
    final runtime = rawRuntime.isNotEmpty
        ? rawRuntime
        : (bundled ? runtimeLegacy : runtimeWeb);
    return ExtensionItem(
      id: id.isEmpty ? newId() : id,
      name: name.isEmpty
          ? (bundled ? etx('ext.item.localName') : Uri.parse(url).host)
          : name,
      url: url,
      desc: '${raw['desc'] ?? ''}'.trim(),
      icon: '${raw['icon'] ?? ''}'.trim(),
      bundled: bundled,
      version: '${raw['version'] ?? ''}'.trim(),
      sha256: '${raw['sha256'] ?? ''}'.trim(),
      permissions: perms is List ? [for (final p in perms) '$p'] : const [],
      fromMarket: raw['market'] == true,
      // 老数据没有这个字段：只认市场来源（保持原有行为，不把用户自己加的也锁上）
      permissionsEnforced: raw['enforced'] == true,
      sourceId: '${raw['source'] ?? ''}'.trim(),
      minAppVersion: '${raw['minAppVersion'] ?? ''}'.trim(),
      runtime: runtime,
    );
  }

  /// 导入入口：接受单条对象，也接受一个数组；空数组 / 坏 JSON 直接抛错。
  static List<ExtensionItem> parseImported(String text) {
    final raw = jsonDecode(text);
    final list = raw is List ? raw : [raw];
    if (list.isEmpty) throw FormatException(etx('ext.item.emptyImport'));
    return [for (final e in list) ExtensionItem.parse(e)];
  }
}

/// `x.y.z[-pre]` 比大小，[minAppVersion] / 拓展依赖版本判定用。
///
/// 规则与 semver 对齐：先比 x.y.z（位数不等按 0 补、非数字段当 0）；
/// base 相同时，预发布版 **低于** 正式版（1.48.3-dev.2 < 1.48.3），
/// 预发布段之间按「数字段比数字、数字低于字母、前缀相同时短的更低」比较。
/// 不抛异常：脏数据（x.y / 空串）按 0 处理，页面不能因为一条坏清单崩掉。
int compareVersions(String a, String b) {
  String clean(String v) {
    final s = v.trim();
    final plus = s.indexOf('+');
    return plus >= 0 ? s.substring(0, plus) : s;
  }

  final left = clean(a);
  final right = clean(b);
  final leftDash = left.indexOf('-');
  final rightDash = right.indexOf('-');
  final leftBase = leftDash >= 0 ? left.substring(0, leftDash) : left;
  final rightBase = rightDash >= 0 ? right.substring(0, rightDash) : right;
  final leftPre = leftDash >= 0 ? left.substring(leftDash + 1) : '';
  final rightPre = rightDash >= 0 ? right.substring(rightDash + 1) : '';

  List<int> baseParts(String v) => [
    for (final s in v.split('.'))
      int.tryParse(RegExp(r'^\d+').stringMatch(s) ?? '') ?? 0,
  ];
  final x = baseParts(leftBase);
  final y = baseParts(rightBase);
  for (var i = 0; i < (x.length > y.length ? x.length : y.length); i++) {
    final xi = i < x.length ? x[i] : 0;
    final yi = i < y.length ? y[i] : 0;
    if (xi != yi) return xi < yi ? -1 : 1;
  }
  if (leftPre.isEmpty && rightPre.isEmpty) return 0;
  if (leftPre.isEmpty) return 1; // 正式版高于预发布
  if (rightPre.isEmpty) return -1;

  final lp = leftPre.split('.');
  final rp = rightPre.split('.');
  for (var i = 0; i < (lp.length > rp.length ? lp.length : rp.length); i++) {
    if (i >= lp.length) return -1; // 前缀相同，短的更低
    if (i >= rp.length) return 1;
    final li = int.tryParse(lp[i]);
    final ri = int.tryParse(rp[i]);
    if (li != null && ri != null) {
      if (li != ri) return li < ri ? -1 : 1;
      continue;
    }
    if (li != null) return -1; // 数字段低于字母段
    if (ri != null) return 1;
    final cmp = lp[i].compareTo(rp[i]);
    if (cmp != 0) return cmp < 0 ? -1 : 1;
  }
  return 0;
}
