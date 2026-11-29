import 'dart:io';

import 'package:campus_service/version_rules.dart';

/// 发版前的版本号体检。
///
/// 为什么要它：版本号出错时 **CI 是绿的**，只有用户发现「说有新版本却点不到」。
/// 2026-11-29 发 1.48.1-dev.14 就踩了：内测版基线（1.48.1）不大于已发布的稳定版
/// 1.48.1，semver 里预发布段算作比正式版旧，装过稳定版的人切到内测渠道永远更新不了。
///
/// 规则实体在 `lib/version_rules.dart`（纯函数 + 单测），这里只负责喂进去
/// 「已发布的版本号」与「最大构建号」。
///
/// 用法：
///   dart run tool/check_version.dart                       # 查 pubspec.yaml 里的版本
///   dart run tool/check_version.dart 1.48.2-dev.1+223
///   dart run tool/check_version.dart --exclude-tag=dev-1.48.2-dev.1
///
/// `--exclude-tag`：正在发的这个版本自己不算「已发布」——tag 推上去之后工作流才跑，
/// 不排除它就会把自己的构建号当成「不大于已发布的最大构建号」。
///
/// 仓库要能读到 tag（CI 里 actions/checkout 需要 fetch-depth: 0）。
Future<void> main(List<String> args) async {
  final excludeTags = <String>{};
  final positional = <String>[];
  for (final a in args) {
    if (a.startsWith('--exclude-tag=')) {
      final t = a.substring('--exclude-tag='.length).trim();
      if (t.isNotEmpty) excludeTags.add(t);
    } else if (!a.startsWith('-')) {
      positional.add(a);
    }
  }
  final version = positional.isNotEmpty ? positional.first : _pubspecVersion();
  if (version == null) {
    stderr.writeln('[版本号] 读不到 pubspec.yaml 里的 version');
    exit(2);
  }

  var maxBuild = 0;
  final stable = <String>[];
  for (final tag in await _tags()) {
    if (excludeTags.contains(tag)) continue;
    final v = await _versionAt(tag);
    if (v == null) continue;
    final b = buildNumberOf(v);
    if (b > maxBuild) maxBuild = b;
    if (!isPreReleaseVersion(v)) stable.add(versionBase(v));
  }

  final problems = versionProblems(
    version: version,
    stableVersions: stable,
    maxBuildNumber: maxBuild,
  );
  if (problems.isEmpty) {
    stdout.writeln('[版本号] $version 通过（已发布稳定版 ${stable.length} 个，最大构建号 $maxBuild）');
    stdout.writeln('[版本号] 将要打的 tag：${tagForVersion(version)}');
    return;
  }
  for (final p in problems) {
    stderr.writeln('[版本号] $p');
  }
  exit(1);
}

/// pubspec.yaml 顶部的 `version:` 行（含 `+构建号`）。
String? _pubspecVersion() {
  final f = File('pubspec.yaml');
  if (!f.existsSync()) return null;
  for (final line in f.readAsLinesSync()) {
    final m = RegExp(r'^version:\s*([0-9][0-9A-Za-z.+-]*)').firstMatch(line);
    if (m != null) return m.group(1);
  }
  return null;
}

/// 本地所有 tag（浅克隆拿不到 tag 时返回空表，此时只做「必须带构建号」这类自检）。
Future<List<String>> _tags() async {
  try {
    final r = await Process.run('git', ['tag', '--list']);
    if (r.exitCode != 0) return const [];
    return [
      for (final s in (r.stdout as String).split('\n'))
        if (s.trim().isNotEmpty) s.trim(),
    ];
  } catch (_) {
    return const [];
  }
}

/// 某个 tag 上 pubspec.yaml 里的版本号（取不到返回 null：tag 早于 version 字段时代）。
Future<String?> _versionAt(String tag) async {
  try {
    final r = await Process.run('git', ['show', '$tag:pubspec.yaml']);
    if (r.exitCode != 0) return null;
    final m = RegExp(
      r'^version:\s*([0-9][0-9A-Za-z.+-]*)',
      multiLine: true,
    ).firstMatch(r.stdout as String);
    return m?.group(1);
  } catch (_) {
    return null;
  }
}
