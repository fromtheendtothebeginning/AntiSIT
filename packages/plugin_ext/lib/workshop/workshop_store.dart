import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../cordis_bundle.dart';
import '../extension_item.dart';
import '../extension_store.dart';
import '../ext_permissions.dart';
import 'workshop_models.dart';
import 'workshop_templates.dart';
import '../ext_text.dart';
import 'package:campus_core/campus_core.dart';

/// 纯 CPU 的 SHA-256（顶层函数，供后台 isolate 执行）。
String sha256HexOfBytes(Uint8List bytes) => sha256.convert(bytes).toString();

/// 大文件的整份哈希才值得起一个 isolate；小文本（草稿多为几 KB）直接算更快，
/// 也避免测试 / 低配机为每次读文件付跨 isolate 调度成本。
const int workshopHashIsolateThreshold = 32 * 1024;

/// 「拓展工坊」的草稿工作区：`<文档目录>/ext-workshop/<id>/`，由内置工坊经
/// `ExtBridge` 的 `workshop.*` 读写；覆盖已有文件必须带上读到的 sha256 版本。
class WorkshopStore {
  WorkshopStore({Future<String> Function()? documentsDirectory})
    : _documentsDirectory =
          documentsDirectory ?? ExtensionStore.documentsDirectory;

  final Future<String> Function() _documentsDirectory;

  static int get maxTextBytes => PluginConfig.intOf(
    'plugin_ext',
    'limits.workshopMaxTextBytes',
    256 * 1024,
  );
  static int get maxSessionBytes => PluginConfig.intOf(
    'plugin_ext',
    'limits.workshopMaxSessionBytes',
    2 * 1024 * 1024,
  );
  static int get maxSkills =>
      PluginConfig.intOf('plugin_ext', 'limits.workshopMaxSkills', 100);
  static int get maxSkillBytes => PluginConfig.intOf(
    'plugin_ext',
    'limits.workshopMaxSkillBytes',
    64 * 1024,
  );
  static const Set<String> allowedExtensions = {
    '.js',
    '.json',
    '.css',
    '.html',
    '.md',
    '.txt',
  };

  static const String defaultConversationId = 'default';
  static final RegExp conversationIdPattern = RegExp(
    r'^[a-z0-9][a-z0-9._-]{0,63}$',
  );

  Future<String> rootDir() async =>
      '${await _documentsDirectory()}/ext-workshop';

  Future<String> draftDir(String id) async {
    if (!CordisManifest.idPattern.hasMatch(id)) {
      throw FormatException(etx('ext.workshop.draft.badId'));
    }
    return '${await rootDir()}/$id';
  }

  Future<List<WorkshopDraft>> listDrafts() async {
    final root = Directory(await rootDir());
    if (!root.existsSync()) return [];
    final out = <WorkshopDraft>[];
    for (final entity in root.listSync()) {
      if (entity is! Directory) continue;
      final draft = await _load(entity.path);
      if (draft != null) out.add(draft);
    }
    out.sort((a, b) => a.manifest.name.compareTo(b.manifest.name));
    return out;
  }

  Future<WorkshopDraft?> load(String id) async {
    final dir = await draftDir(id);
    return _load(dir);
  }

  Future<WorkshopDraft?> _load(String dir) async {
    final manifestFile = File(p.join(dir, 'ext.json'));
    if (!manifestFile.existsSync()) return null;
    try {
      final manifest = CordisManifest.parse(
        jsonDecode(manifestFile.readAsStringSync()),
      );
      if (p.basename(dir) != manifest.id) {
        debugPrint('[ext-workshop] 草稿目录 $dir 与 ext.json 的 id 不一致，已跳过');
        return null;
      }
      return WorkshopDraft(id: manifest.id, dir: dir, manifest: manifest);
    } catch (e) {
      debugPrint('[ext-workshop] 草稿 $dir 的 ext.json 读不了，已跳过：$e');
      return null;
    }
  }

  Future<WorkshopDraft> create({String? id, String? name}) async {
    final draftId =
        id ??
        'sit.agent-${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';
    if (!CordisManifest.idPattern.hasMatch(draftId)) {
      throw FormatException(etx('ext.workshop.draft.badIdFormat'));
    }
    final dir = Directory(await draftDir(draftId));
    if (dir.existsSync()) {
      throw FormatException(etx('ext.workshop.draft.idExists'));
    }
    dir.createSync(recursive: true);
    final safeName = (name ?? '').trim().isEmpty
        ? etx('ext.workshop.unnamed')
        : name!.trim();
    final manifest = CordisManifest(
      id: draftId,
      name: safeName,
      version: '0.1.0',
      main: 'main.js',
      style: 'style.css',
    );
    File(p.join(dir.path, 'ext.json')).writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert(manifest.toJson())}\n',
    );
    File(
      p.join(dir.path, 'main.js'),
    ).writeAsStringSync(workshopMainTemplate(safeName));
    File(p.join(dir.path, 'style.css')).writeAsStringSync(workshopCssTemplate);
    return WorkshopDraft(id: draftId, dir: dir.path, manifest: manifest);
  }

  /// 重命名拓展：只改 ext.json 的 name（id / 目录 / 代码都不动）。
  Future<WorkshopDraft> renameDraft(String draftId, String name) async {
    final clean = name.trim();
    if (clean.isEmpty) {
      throw FormatException(etx('ext.workshop.draft.emptyName'));
    }
    if (clean.length > CordisManifest.nameMaxLength) {
      throw FormatException(
        etx('ext.workshop.draft.nameMax', [CordisManifest.nameMaxLength]),
      );
    }
    final dir = await draftDir(draftId);
    final draft = await _load(dir);
    if (draft == null) {
      throw FormatException(etx('ext.workshop.missingManifest'));
    }
    final m = draft.manifest;
    final next = CordisManifest(
      id: m.id,
      name: clean,
      desc: m.desc,
      version: m.version,
      main: m.main,
      style: m.style,
      permissions: m.permissions,
      minAppVersion: m.minAppVersion,
    );
    File(p.join(dir, 'ext.json')).writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert(next.toJson())}\n',
    );
    return WorkshopDraft(id: draft.id, dir: draft.dir, manifest: next);
  }

  /// 删除草稿目录（桥接层会先拦已安装 / 内置的草稿）。
  Future<void> deleteDraft(String draftId) async {
    final dir = Directory(await draftDir(draftId));
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  }

  Future<List<WorkshopFile>> listFiles(String draftId) async {
    final dir = Directory(await draftDir(draftId));
    if (!dir.existsSync()) return const [];
    final out = <WorkshopFile>[];
    void walk(Directory d, int depth) {
      if (depth > 3) return;
      for (final e in d.listSync(followLinks: false)) {
        if (e is Directory) {
          if (p.basename(e.path).startsWith('.')) continue;
          walk(e, depth + 1);
        } else if (e is File) {
          if (p.basename(e.path).startsWith('.')) continue;
          final rel = p.relative(e.path, from: dir.path).replaceAll('\\', '/');
          if (rel.startsWith('..')) continue;
          out.add(WorkshopFile(path: rel, size: e.lengthSync()));
        }
      }
    }

    walk(dir, 0);
    out.sort((a, b) => a.path.compareTo(b.path));
    return out;
  }

  Future<String> readFile(String draftId, String path) async =>
      (await readFileVersioned(draftId, path)).content;

  Future<WorkshopFileContent> readFileVersioned(
    String draftId,
    String path,
  ) async {
    final file = _file(await draftDir(draftId), path);
    if (!file.existsSync()) {
      throw FormatException(etx('ext.workshop.draft.fileMissing'));
    }
    final length = file.lengthSync();
    if (length > maxTextBytes) {
      throw FormatException(
        etx('ext.workshop.draft.fileTooBig', [
          (length / 1024).round(),
          maxTextBytes ~/ 1024,
        ]),
      );
    }
    // 大文件：异步读 + 后台 isolate 算整份 SHA-256，不卡输入与动画。
    // 小文本：同步读就地算（草稿清单 / 自检常一次读多个小文件，微秒级完成，
    // 也避免把高频小读变成跨 isolate 调度）。
    final bytes = length >= workshopHashIsolateThreshold
        ? await file.readAsBytes()
        : file.readAsBytesSync();
    final version = await _hashBytes(bytes);
    return WorkshopFileContent(content: utf8.decode(bytes), version: version);
  }

  /// 整文件哈希：超过 [workshopHashIsolateThreshold] 的交给后台 isolate，小文件就地算。
  Future<String> _hashBytes(Uint8List bytes) async {
    if (bytes.length < workshopHashIsolateThreshold) {
      return sha256HexOfBytes(bytes);
    }
    return Isolate.run(() => sha256HexOfBytes(bytes));
  }

  /// 写入前的版本门：已有文件必须带 [expectedVersion] 且内容没变。
  Future<void> ensureWritable(
    String draftId,
    String path,
    String? expectedVersion,
  ) async {
    final file = _file(await draftDir(draftId), path);
    if (file.existsSync()) {
      if (expectedVersion == null || expectedVersion.isEmpty) {
        throw FormatException(
          etx('ext.workshop.draft.readBeforeOverwrite', [path]),
        );
      }
      final bytes = file.lengthSync() >= workshopHashIsolateThreshold
          ? await file.readAsBytes()
          : file.readAsBytesSync();
      final current = await _hashBytes(bytes);
      if (current != expectedVersion) {
        throw FormatException(
          etx('ext.workshop.draft.changedSinceRead', [path]),
        );
      }
    } else if (expectedVersion != null && expectedVersion.isNotEmpty) {
      throw FormatException(etx('ext.workshop.draft.goneReadAgain', [path]));
    }
  }

  /// 写入完整文件，返回新内容的哈希。
  Future<String> writeFile(
    String draftId,
    String path,
    String content, {
    String? expectedVersion,
  }) async {
    await ensureWritable(draftId, path, expectedVersion);
    final file = _file(await draftDir(draftId), path);
    final bytes = utf8.encode(content);
    if (bytes.length > maxTextBytes) {
      throw FormatException(
        etx('ext.workshop.draft.contentTooBig', [
          (bytes.length / 1024).round(),
          maxTextBytes ~/ 1024,
        ]),
      );
    }
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(bytes);
    return _hashBytes(bytes);
  }

  Future<void> ensureDeletable(
    String draftId,
    String path,
    String? expectedVersion,
  ) async {
    if (path == 'ext.json' || path == 'main.js') {
      throw FormatException(etx('ext.workshop.draft.entryNoDelete'));
    }
    final file = _file(await draftDir(draftId), path);
    if (!file.existsSync()) return;
    if (expectedVersion == null || expectedVersion.isEmpty) {
      throw FormatException(etx('ext.workshop.draft.readBeforeDelete', [path]));
    }
    final current = sha256.convert(file.readAsBytesSync()).toString();
    if (current != expectedVersion) {
      throw FormatException(etx('ext.workshop.draft.changedSinceRead', [path]));
    }
  }

  Future<void> deleteFile(
    String draftId,
    String path, {
    String? expectedVersion,
  }) async {
    await ensureDeletable(draftId, path, expectedVersion);
    final file = _file(await draftDir(draftId), path);
    if (file.existsSync()) file.deleteSync();
  }

  File _file(String dir, String rawPath) {
    final rel = _safeRelative(rawPath);
    if (rel == null) {
      throw FormatException(etx('ext.workshop.draft.relativePath'));
    }
    if (rel.split('/').any((part) => part.startsWith('.'))) {
      throw FormatException(etx('ext.workshop.draft.hiddenFile'));
    }
    final ext = p.extension(rel).toLowerCase();
    if (!allowedExtensions.contains(ext)) {
      throw FormatException(
        etx('ext.workshop.draft.textOnly', [allowedExtensions.join(' / ')]),
      );
    }
    final file = File(p.normalize(p.join(dir, rel)));
    if (!p.isWithin(dir, file.path)) {
      throw FormatException(etx('ext.workshop.pathOutside'));
    }
    return file;
  }

  static String? _safeRelative(String raw) {
    final s = raw.trim().replaceAll('\\', '/');
    if (s.isEmpty || s.startsWith('/') || RegExp(r'^[A-Za-z]:').hasMatch(s)) {
      return null;
    }
    final norm = p.posix.normalize(s);
    if (norm == '..' || norm.startsWith('../') || norm.startsWith('/')) {
      return null;
    }
    return norm;
  }

  /// 校验草稿：清单、入口、以及会在内置页里踩坑的写法。
  Future<List<String>> validate(String draftId) async {
    final draft = await load(draftId);
    if (draft == null) return [etx('ext.workshop.draft.manifestMissing')];
    final out = <String>[];
    final hasNetwork = draft.manifest.permissions.contains('network');
    final hasFiles = draft.manifest.permissions.contains('files');
    void checkJs(String code, {required bool isMain}) {
      if (isMain && !RegExp(r'export\s+default').hasMatch(code)) {
        out.add(etx('ext.workshop.draft.needExportDefault'));
      }
      if (RegExp(
        r'\blocalStorage\b|\bsessionStorage\b|document\.cookie',
      ).hasMatch(code)) {
        out.add(etx('ext.workshop.draft.noLocalStorage'));
      }
      if (!hasNetwork &&
          RegExp(r'\bfetch\s*\(|XMLHttpRequest').hasMatch(code)) {
        out.add(etx('ext.workshop.draft.needNetworkPermission'));
      }
      if (!hasFiles &&
          RegExp(
            r'\bctx\.files\b|\bantiSIT\.call\(\s*[\x27"]files\.',
          ).hasMatch(code)) {
        out.add(etx('ext.workshop.draft.needFilesPermission'));
      }
      // 权限门只在市场来源的拓展上生效：没声明就 reject 回网页，插件表现成「点了没反应」。
      for (final entry in kServicePermissions.entries) {
        if (draft.manifest.permissions.contains(entry.value)) continue;
        if (!RegExp('\\bctx\\.${entry.key}\\b').hasMatch(code)) continue;
        out.add(
          etx('ext.workshop.draft.needPermission', [entry.key, entry.value]),
        );
      }
      // ctx.app 本身是基础信息（id / name / version），只有跳外部应用才要 open 权限。
      if (!draft.manifest.permissions.contains('open') &&
          RegExp(
            r'\bctx\.app\.(?:openExternal|openMiniProgram)\b',
          ).hasMatch(code)) {
        out.add(etx('ext.workshop.draft.needPermission', ['app', 'open']));
      }
      if (RegExp(
        r"""<script[^>]+src\s*=\s*["']https?://""",
        caseSensitive: false,
      ).hasMatch(code)) {
        out.add(etx('ext.workshop.draft.noExternalScript'));
      }
    }

    final mainFile = File(p.normalize(p.join(draft.dir, draft.manifest.main)));
    if (!mainFile.existsSync()) {
      out.add(etx('ext.workshop.draft.mainMissing', [draft.manifest.main]));
    } else {
      checkJs(mainFile.readAsStringSync(), isMain: true);
    }
    for (final f in await listFiles(draftId)) {
      if (!f.path.toLowerCase().endsWith('.js') ||
          f.path == draft.manifest.main) {
        continue;
      }
      checkJs(await readFile(draftId, f.path), isMain: false);
    }
    if (draft.manifest.style.isNotEmpty) {
      final style = File(p.normalize(p.join(draft.dir, draft.manifest.style)));
      if (!style.existsSync()) {
        out.add(etx('ext.workshop.draft.styleMissing', [draft.manifest.style]));
      }
    }
    return out;
  }

  /// 草稿对应的临时 ExtensionItem（预览用）。
  ExtensionItem itemOf(WorkshopDraft draft) => ExtensionItem(
    id: draft.id,
    name: draft.manifest.name,
    url: p.normalize(p.join(draft.dir, draft.manifest.main)),
    desc: draft.manifest.desc,
    bundled: true,
    runtime: ExtensionItem.runtimeCordis,
    version: draft.manifest.version,
    permissions: draft.manifest.permissions,
    // 工坊草稿也是代码：预览与安装都走权限门，没声明就不能调用敏感接口。
    permissionsEnforced: true,
    minAppVersion: draft.manifest.minAppVersion,
  );

  /// 把草稿装进正式拓展清单。
  Future<ExtensionItem> install(String draftId) async {
    final draft = await load(draftId);
    if (draft == null) {
      throw FormatException(etx('ext.workshop.missingManifest'));
    }
    final problems = await validate(draftId);
    if (problems.isNotEmpty) throw FormatException(problems.join('\n'));
    final store = ExtensionStore.I;
    if (store.isBuiltin(draft.id)) {
      throw FormatException(etx('ext.workshop.builtinIdTaken'));
    }
    final target = await store.bundleDir(draft.id);
    final targetDir = Directory(target);
    if (targetDir.existsSync()) targetDir.deleteSync(recursive: true);
    targetDir.createSync(recursive: true);
    for (final f in await listFiles(draftId)) {
      final source = File(p.join(draft.dir, f.path));
      final dest = File(p.join(target, f.path));
      dest.parent.createSync(recursive: true);
      source.copySync(dest.path);
    }
    final existingList = store.items.where((e) => e.id == draft.id).toList();
    final existing = existingList.isEmpty ? null : existingList.first;
    final url = p.normalize(p.join(target, draft.manifest.main));
    final item = existing == null
        ? ExtensionItem(
            id: draft.id,
            name: draft.manifest.name,
            url: url,
            desc: draft.manifest.desc,
            bundled: true,
            runtime: ExtensionItem.runtimeCordis,
            version: draft.manifest.version,
            permissions: draft.manifest.permissions,
            permissionsEnforced: true,
            minAppVersion: draft.manifest.minAppVersion,
          )
        : existing.copyWith(
            url: url,
            bundled: true,
            runtime: ExtensionItem.runtimeCordis,
            version: draft.manifest.version,
            permissions: draft.manifest.permissions,
            permissionsEnforced: true,
            minAppVersion: draft.manifest.minAppVersion,
          );
    if (existing == null) {
      await store.add(item);
    } else {
      await store.update(item);
    }
    return item;
  }
}
