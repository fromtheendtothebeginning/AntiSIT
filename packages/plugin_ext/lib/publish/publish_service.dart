import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';

import '../workshop/workshop_models.dart';
import '../workshop/workshop_store.dart';
import '../ext_icon.dart';
import 'publish_models.dart';
import 'publish_repository.dart';
import 'publish_settings.dart';
import '../ext_text.dart';
import 'package:campus_core/campus_core.dart';

typedef PublishRepositoryFactory =
    PublishRepository Function(PublishConfig config, String token);

/// 把工坊草稿发布成一份「第三方市场源」：仓库里维护 `ext/<id>/`、
/// `dist/<id>/<版本>.zip`、`market.json` 与签名；私钥只在本机加密存储，绝不上传。
class PublishService {
  PublishService({
    WorkshopStore? workshop,
    PublishRepositoryFactory? repositoryFactory,
  }) : workshop = workshop ?? WorkshopStore(),
       _repositoryFactory = repositoryFactory ?? defaultPublishRepository;

  final WorkshopStore workshop;
  final PublishRepositoryFactory _repositoryFactory;

  /// 与市场工具 `kMaxZipBytes` 一致。
  static int get maxBundleBytes => PluginConfig.intOf(
    'plugin_ext',
    'limits.publishMaxBytes',
    2 * 1024 * 1024,
  );

  Future<PublishResult> publish({
    required WorkshopDraft draft,
    required PublishConfig config,
    required String token,
    required Future<bool> Function() confirmCreateRepo,
    void Function(String step)? onStep,
  }) async {
    onStep?.call(etx('ext.publish.service.stepCheck'));
    final problems = await workshop.validate(draft.id);
    if (problems.isNotEmpty) {
      throw FormatException(
        etx('ext.publish.service.validateFailed', [problems.join('\n')]),
      );
    }

    onStep?.call(etx('ext.publish.service.stepPack'));
    final sources = <String, List<int>>{};
    for (final f in await workshop.listFiles(draft.id)) {
      sources[f.path] = utf8.encode(await workshop.readFile(draft.id, f.path));
    }
    final zip = _zip(sources);
    if (zip.length > maxBundleBytes) {
      throw StateError(
        etx('ext.publish.service.bundleTooBig', [
          (zip.length / 1024).toStringAsFixed(0),
          maxBundleBytes ~/ 1024,
        ]),
      );
    }
    final sha = sha256.convert(zip).toString();

    final (:repo, :branch) = await _prepareRepo(
      config: config,
      token: token,
      confirmCreateRepo: confirmCreateRepo,
      onStep: onStep,
    );

    onStep?.call(etx('ext.publish.service.stepCatalog'));
    final key = await PublishSettings.ensureKey();
    final manifest = draft.manifest;
    final version = manifest.version.trim().isEmpty
        ? '0.1.0'
        : manifest.version.trim();
    final zipRel = 'dist/${manifest.id}/$version.zip';
    final entry = await _catalogEntry(
      draft: draft,
      owner: config.owner,
      version: version,
      zipRel: zipRel,
      sha: sha,
      size: zip.length,
    );
    final existing = await _existingEntries(repo, branch, key);
    final entries = <Map<String, Object?>>[
      for (final e in existing)
        if ('${e['id'] ?? ''}'.trim() != manifest.id) e,
      entry,
    ]..sort((a, b) => '${a['id']}'.compareTo('${b['id']}'));
    final catalog = _catalogJson(key: key, entries: entries);
    final signature = await _sign(catalog, key);

    onStep?.call(etx('ext.publish.service.stepUpload'));
    final message = etx('ext.publish.service.commitMessage', [
      manifest.id,
      version,
    ]);
    for (final file in sources.entries) {
      await repo.putFile(
        'ext/${manifest.id}/${file.key}',
        file.value,
        branch: branch,
        message: message,
      );
    }
    await repo.putFile(zipRel, zip, branch: branch, message: message);
    // 先传包、再传目录、最后传签名：别人任何时刻拉到的都是「验签通过且产物齐全」的版本
    await repo.putFile(
      'market.json',
      utf8.encode(catalog),
      branch: branch,
      message: message,
    );
    await repo.putFile(
      'market.json.sig',
      utf8.encode('$signature\n'),
      branch: branch,
      message: message,
    );

    final zipUrl = '${config.zipBase(branch)}$zipRel';
    onStep?.call(etx('common.done'));
    return PublishResult(
      provider: config.provider,
      owner: config.owner,
      repo: config.repo,
      branch: branch,
      sourceInput: config.sourceInput(branch),
      fingerprint: publishKeyFingerprint(key.publicKey),
      installCode: jsonEncode({
        'antisit': 'ext',
        'url': zipUrl,
        'sha256': sha,
        'id': manifest.id,
        'name': manifest.name,
        'version': version,
      }),
      zipUrl: zipUrl,
      id: manifest.id,
      name: manifest.name,
      version: version,
    );
  }

  /// 发布一条自定义主题到签名市场源（与拓展共用目录、签名密钥与镜像约定）。
  ///
  /// 产物：`themes/<id>/<version>.json`（可复现的主题 JSON）+ 合并后的
  /// `market.json` 与 `market.json.sig`；先传产物、再传目录、最后传签名。
  Future<ThemePublishResult> publishTheme({
    required ThemePublishRequest request,
    required PublishConfig config,
    required String token,
    required Future<bool> Function() confirmCreateRepo,
    void Function(String step)? onStep,
  }) async {
    onStep?.call(etx('ext.publish.service.stepCheck'));
    final id = request.id.trim();
    if (!kThemeIdPattern.hasMatch(id)) {
      throw FormatException(etx('ext.publish.service.themeBadId'));
    }
    final version = request.version.trim();
    if (!RegExp(r'^\d+\.\d+\.\d+$').hasMatch(version)) {
      throw FormatException(etx('ext.publish.service.themeBadVersion'));
    }
    final name = request.theme.name.trim();
    final desc = request.desc.trim();
    final author = request.author.trim().isEmpty
        ? config.owner
        : request.author.trim();
    final icon = request.icon.trim();
    if (name.isEmpty || name.length > 20) {
      throw FormatException(etx('ext.publish.service.themeBadName'));
    }
    if (desc.isEmpty || desc.length > 60) {
      throw FormatException(etx('ext.publish.service.themeBadDesc'));
    }
    if (author.length > 24) {
      throw FormatException(etx('ext.publish.service.themeAuthorTooLong'));
    }
    if (!_validThemeIcon(icon)) {
      throw FormatException(etx('ext.publish.service.themeBadIcon'));
    }

    final theme = JsonThemePlugin(
      id: id,
      name: name,
      desc: desc,
      author: author,
      light: request.theme.light,
      dark: request.theme.dark,
    );
    final bytes = _themeJsonBytes(theme);
    final maxBytes = PluginConfig.intOf(
      'plugin_ext',
      'limits.themeMaxBytes',
      256 * 1024,
    );
    if (bytes.length > maxBytes) {
      throw StateError(
        etx('ext.publish.service.themeTooBig', [maxBytes ~/ 1024]),
      );
    }
    final sha = sha256.convert(bytes).toString();
    final themeRel = 'themes/$id/$version.json';

    final (:repo, :branch) = await _prepareRepo(
      config: config,
      token: token,
      confirmCreateRepo: confirmCreateRepo,
      onStep: onStep,
    );

    onStep?.call(etx('ext.publish.service.stepCatalog'));
    final key = await PublishSettings.ensureKey();
    final existing = await _existingEntries(repo, branch, key);
    for (final e in existing) {
      if ('${e['id'] ?? ''}'.trim() == id &&
          '${e['type'] ?? ''}'.trim() != 'theme') {
        throw StateError(etx('ext.publish.service.themeIdTaken', [id]));
      }
    }
    final entry = <String, Object?>{
      'id': id,
      'name': name,
      'desc': desc,
      'author': author,
      'category': etx('ext.market.view.themeCategory'),
      if (icon.isNotEmpty) 'icon': icon,
      'type': 'theme',
      'version': version,
      'theme': themeRel,
      'sha256': sha,
      'size': bytes.length,
    };
    final entries = <Map<String, Object?>>[
      for (final e in existing)
        if ('${e['id'] ?? ''}'.trim() != id) e,
      entry,
    ]..sort((a, b) => '${a['id']}'.compareTo('${b['id']}'));
    final catalog = _catalogJson(key: key, entries: entries);
    final signature = await _sign(catalog, key);

    onStep?.call(etx('ext.publish.service.stepUpload'));
    final message = etx('ext.publish.service.commitMessage', [id, version]);
    await repo.putFile(themeRel, bytes, branch: branch, message: message);
    await repo.putFile(
      'market.json',
      utf8.encode(catalog),
      branch: branch,
      message: message,
    );
    await repo.putFile(
      'market.json.sig',
      utf8.encode('$signature\n'),
      branch: branch,
      message: message,
    );

    onStep?.call(etx('common.done'));
    return ThemePublishResult(
      provider: config.provider,
      owner: config.owner,
      repo: config.repo,
      branch: branch,
      sourceInput: config.sourceInput(branch),
      fingerprint: publishKeyFingerprint(key.publicKey),
      themeUrl: '${config.zipBase(branch)}$themeRel',
      id: id,
      name: name,
      version: version,
    );
  }

  /// 仓库连接 + 分支确定（拓展与主题发布共用）。
  Future<({PublishRepository repo, String branch})> _prepareRepo({
    required PublishConfig config,
    required String token,
    required Future<bool> Function() confirmCreateRepo,
    void Function(String step)? onStep,
  }) async {
    onStep?.call(
      etx('ext.publish.service.stepConnect', [config.provider.label]),
    );
    final repo = _repositoryFactory(config, token);
    var info = await repo.repo();
    if (info == null) {
      final ok = await confirmCreateRepo();
      if (!ok) throw StateError(etx('ext.publish.service.repoMissing'));
      onStep?.call(etx('ext.publish.service.stepCreateRepo'));
      info = await repo.create();
    }
    if (info.private) {
      throw StateError(etx('ext.publish.service.repoPrivate'));
    }
    final branch = config.branch.trim().isEmpty
        ? info.defaultBranch
        : config.branch.trim();
    if (branch.isEmpty) {
      throw StateError(etx('ext.publish.service.noDefaultBranch'));
    }
    return (repo: repo, branch: branch);
  }

  /// 主题图标规则：`line:<镂空图标名>`、http(s) 图片网址，或不超过 4 个字。
  static bool _validThemeIcon(String icon) {
    if (icon.isEmpty) return true;
    if (icon.startsWith('line:')) {
      return ExtIcon.lineIcons.containsKey(icon.substring(5));
    }
    if (icon.startsWith('http://') || icon.startsWith('https://')) {
      return icon.length <= 300;
    }
    return icon.length <= 4;
  }

  /// 可复现的主题 JSON 字节：固定 key 顺序 + 2 空格缩进 + 末尾换行。
  static List<int> _themeJsonBytes(JsonThemePlugin theme) {
    final text = const JsonEncoder.withIndent('  ').convert(theme.toJson());
    return utf8.encode('$text\n');
  }

  /// 目录里的一条：字段与 AntiSIT-market 的 `CatalogEntry` 对齐。
  /// 作者 / 分类优先取 `ext.json` 里作者自己写的，没有就用仓库所有者 / 其他。
  Future<Map<String, Object?>> _catalogEntry({
    required WorkshopDraft draft,
    required String owner,
    required String version,
    required String zipRel,
    required String sha,
    required int size,
  }) async {
    Map<String, Object?> ext = const {};
    try {
      final raw = jsonDecode(await workshop.readFile(draft.id, 'ext.json'));
      if (raw is Map) ext = Map<String, Object?>.from(raw);
    } catch (_) {}
    final m = draft.manifest;
    String s(String key) => '${ext[key] ?? ''}'.trim();
    final author = s('author').isEmpty ? owner : s('author');
    final category = s('category').isEmpty
        ? etx('ext.market.entry.otherCategory')
        : s('category');
    final icon = s('icon');
    return {
      'id': m.id,
      'name': m.name,
      'desc': m.desc,
      'author': author,
      'category': category,
      if (icon.isNotEmpty) 'icon': icon,
      'type': 'bundle',
      'runtime': 'cordis',
      'version': version,
      'zip': zipRel,
      'sha256': sha,
      'size': size,
      'permissions': m.permissions,
      if (m.minAppVersion.isNotEmpty) 'minAppVersion': m.minAppVersion,
    };
  }

  /// 仓库里已有的目录条目（同一个仓库可以放多条拓展）。
  /// 目录来自**另一把密钥**或没有内嵌公钥时直接停：不能把别人的源接管过来。
  Future<List<Map<String, Object?>>> _existingEntries(
    PublishRepository repo,
    String branch,
    PublishKey key,
  ) async {
    final file = await repo.file('market.json', branch: branch);
    if (file == null) return const [];
    if (file.bytes == null) {
      throw StateError(etx('ext.publish.service.catalogReadFailed'));
    }
    final catalogText = utf8.decode(file.bytes!);
    final Object? raw;
    try {
      raw = jsonDecode(catalogText);
    } catch (e) {
      throw StateError(etx('ext.publish.service.catalogParseFailed', [e]));
    }
    if (raw is! Map) {
      throw StateError(etx('ext.publish.service.catalogNotObject'));
    }
    if (raw['schema'] != 1) {
      throw StateError(
        etx('ext.publish.service.schemaUnknown', [raw['schema']]),
      );
    }
    final declared = '${raw['publicKey'] ?? ''}'.trim();
    if (declared.isEmpty) {
      throw StateError(etx('ext.publish.service.catalogNoPublicKey'));
    }
    if (declared != key.publicKey) {
      throw StateError(etx('ext.publish.service.catalogOtherKey'));
    }
    final sigFile = await repo.file('market.json.sig', branch: branch);
    if (sigFile?.bytes == null) {
      throw StateError(etx('ext.publish.service.catalogNoSignature'));
    }
    final valid = await _verify(
      catalogText,
      signature: utf8.decode(sigFile!.bytes!).trim(),
      publicKey: key.publicKey,
    );
    if (!valid) {
      throw StateError(etx('ext.publish.service.catalogSignatureFailed'));
    }
    final list = raw['extensions'];
    if (list is! List) {
      throw StateError(etx('ext.publish.service.catalogNoExtensions'));
    }
    return [
      for (final e in list)
        if (e is Map) Map<String, Object?>.from(e),
    ];
  }

  static List<int> _zip(Map<String, List<int>> sources) {
    final names = sources.keys.where((n) => !_skipInZip(n)).toList()..sort();
    final archive = Archive();
    for (final name in names) {
      archive.addFile(ArchiveFile.bytes(name, sources[name]!));
    }
    // 固定时间戳 + 固定压缩级别：内容不变时 sha256 不变，避免「同一版算更新」
    return ZipEncoder().encodeBytes(
      archive,
      level: DeflateLevel.defaultCompression,
      modified: DateTime.utc(2020, 1, 1),
    );
  }

  /// 与市场工具 `skipInZip` 一致：说明文件 / 版本控制文件 / `_` 开头的目录不进包，
  /// 但源码仍然会上传到 `ext/<id>/` 让仓库可读。
  static bool _skipInZip(String relative) {
    for (final seg in relative.split('/')) {
      if (seg.startsWith('_')) return true;
    }
    final base = relative.split('/').last;
    return base == 'README.md' ||
        base == '.gitignore' ||
        base == '.DS_Store' ||
        base == 'Thumbs.db';
  }

  static String _catalogJson({
    required PublishKey key,
    required List<Map<String, Object?>> entries,
  }) {
    final map = <String, Object?>{
      'schema': 1,
      'keyId': key.keyId,
      'publicKey': key.publicKey,
      'extensions': entries,
    };
    return '${const JsonEncoder.withIndent('  ').convert(map)}\n';
  }

  static Future<String> _sign(String catalog, PublishKey key) async {
    final pair = SimpleKeyPairData(
      base64Decode(key.privateKey),
      publicKey: SimplePublicKey(
        base64Decode(key.publicKey),
        type: KeyPairType.ed25519,
      ),
      type: KeyPairType.ed25519,
    );
    final sig = await Ed25519().sign(utf8.encode(catalog), keyPair: pair);
    return base64Encode(sig.bytes);
  }

  static Future<bool> _verify(
    String catalog, {
    required String signature,
    required String publicKey,
  }) async {
    try {
      final sig = base64Decode(signature);
      final pub = base64Decode(publicKey);
      if (sig.length != 64 || pub.length != 32) return false;
      return await Ed25519().verify(
        utf8.encode(catalog),
        signature: Signature(
          sig,
          publicKey: SimplePublicKey(pub, type: KeyPairType.ed25519),
        ),
      );
    } catch (_) {
      return false;
    }
  }
}
