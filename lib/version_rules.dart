/// 版本号规则的**纯函数**（不碰 Flutter、不碰网络）：更新渠道判定、版本比较、
/// 发版前体检。单独一个文件，`tool/check_version.dart` 才跑得动——它是 `dart run`
/// 直接执行，import 到 Flutter 就编译不过。
library;

/// 更新渠道：稳定版只跟正式 tag，内测版跟带预发布段的开发 tag（`1.48.2-dev.1`）。
enum UpdateChannel { stable, dev }

/// 持久化键（渠道值），改名字等于丢用户选择。
String channelKey(UpdateChannel c) =>
    c == UpdateChannel.stable ? 'stable' : 'dev';

/// 界面上的叫法（「稳定版」/「内测版」）不在这里：这个文件必须保持纯 Dart
/// （见文件头），取文案要 import Flutter。渠道名在宿主侧，见
/// [update_check.dart] 的 `channelLabel`（文案表 key 是 update.channelStable /
/// update.channelDev）。

/// 版本号（或 tag）属于哪个渠道：带 `-dev.N` / `-rc2` 这类预发布段的是内测版。
UpdateChannel channelOfVersion(String version) =>
    isPreReleaseVersion(version) ? UpdateChannel.dev : UpdateChannel.stable;

/// 版本号里是否带预发布段（`-dev.14` / `-rc1`）。
bool isPreReleaseVersion(String version) =>
    normalizeVersion(version).split('+').first.contains('-');

/// 'v1.13.5' / ' 1.13.5 ' → '1.13.5'；内测版的 tag 还带 `dev-` 前缀
/// （`dev-1.48.2-dev.1`，与 release.yml / release_gitee.sh 的约定一致）→ '1.48.2-dev.1'。
///
/// 不剥这个前缀会出大问题：`dev-1.48.1-dev.1` 按 `.` 切出来是 ["dev-1", 48, 1]，
/// 首个数字段变成 0，比 1.47.4 还小，内测版用户永远等不到提示。
String normalizeVersion(String raw) {
  var s = raw.trim();
  if (s.startsWith('dev-')) s = s.substring(4);
  if (s.startsWith('v') || s.startsWith('V')) s = s.substring(1);
  return s;
}

/// 预发布版本的基线：`1.48.2-dev.14` → `1.48.2`；正式版原样返回（去掉构建号）。
String versionBase(String version) =>
    normalizeVersion(version).split('+').first.split('-').first;

/// 构建号（versionCode）：`1.48.2-dev.14+223` → 223；没写就返回 0。
int buildNumberOf(String version) {
  final v = normalizeVersion(version);
  final plus = v.indexOf('+');
  if (plus < 0) return 0;
  return int.tryParse(v.substring(plus + 1)) ?? 0;
}

/// 补丁位加一：`1.48.1` → `1.48.2`（段数不足三位就补零）。
String bumpPatch(String base) {
  final nums = [
    for (final s in versionBase(base).split('.')) int.tryParse(s) ?? 0,
  ];
  while (nums.length < 3) {
    nums.add(0);
  }
  nums[2] = nums[2] + 1;
  return nums.join('.');
}

/// 版本号对应的 tag 名（与 release.yml / release_gitee.sh 同一套约定）。
String tagForVersion(String version) {
  final v = normalizeVersion(version).split('+').first;
  return isPreReleaseVersion(v) ? 'dev-$v' : 'v$v';
}

/// 版本号比较：a 新于 b 返回正数、旧返回负数、等价返回 0。
/// 只比数字段（1.13 与 1.13.0 等价），构建号不参与，尾部预发布标记算「比正式版旧」。
int compareVersions(String a, String b) {
  final (na, pa) = _splitVersion(a);
  final (nb, pb) = _splitVersion(b);
  final len = na.length > nb.length ? na.length : nb.length;
  for (var i = 0; i < len; i++) {
    final x = i < na.length ? na[i] : 0;
    final y = i < nb.length ? nb[i] : 0;
    if (x != y) return x > y ? 1 : -1;
  }
  if (pa == pb) return 0;
  if (pa.isEmpty) return 1; // 正式版 > 预发布
  if (pb.isEmpty) return -1;
  // 预发布段不能按字典序比：rc10 < rc2、alpha < beta 都会反。
  return _comparePreRelease(pa, pb);
}

/// 预发布段比较：先按 `.` / `-` 切段，每段再拆「字母前缀 + 数字后缀」按 (alpha, num) 比。
/// 这样 rc2 < rc10、alpha < beta、rc1 < rc1.1；纯数字段比纯字母段新。
int _comparePreRelease(String a, String b) {
  final pa = a.split(RegExp(r'[.-]')).where((s) => s.isNotEmpty).toList();
  final pb = b.split(RegExp(r'[.-]')).where((s) => s.isNotEmpty).toList();
  final len = pa.length > pb.length ? pa.length : pb.length;
  for (var i = 0; i < len; i++) {
    if (i >= pa.length) return -1; // 前缀相同，段多的更新（rc1 < rc1.1）
    if (i >= pb.length) return 1;
    final c = _compareSegment(pa[i], pb[i]);
    if (c != 0) return c;
  }
  return 0;
}

/// 单个预发布段比较：rc10 拆成 ('rc', 10)，10 拆成 ('', 10)，beta 拆成 ('beta', -1)。
int _compareSegment(String a, String b) {
  final (ka, na) = _splitSegment(a);
  final (kb, nb) = _splitSegment(b);
  if (ka != kb) return ka.compareTo(kb) > 0 ? 1 : -1;
  if (na == nb) return 0;
  return na > nb ? 1 : -1;
}

(String, int) _splitSegment(String s) {
  final m = RegExp(r'^([A-Za-z]*)(\d*)$').firstMatch(s);
  if (m == null) return (s.toLowerCase(), -1); // 认不出的段按整串文字比
  final num = m.group(2)!;
  return (m.group(1)!.toLowerCase(), num.isEmpty ? -1 : int.parse(num));
}

/// 'v1.13.5+92' → ([1, 13, 5], '')；'1.14.0-rc1' → ([1, 14, 0], 'rc1')。
(List<int>, String) _splitVersion(String raw) {
  final s = normalizeVersion(raw).split('+').first;
  final parts = s.split('-');
  final nums = [for (final p in parts.first.split('.')) int.tryParse(p) ?? 0];
  return (nums, parts.length > 1 ? parts.sublist(1).join('-') : '');
}

/// 发版前的体检：返回所有问题（空列表 = 可以发）。
///
/// 背景（2026-11-29 实际踩到）：内测版一直用 `1.48.1-dev.N`，而 1.48.1 作为稳定版
/// 发出去之后，同一个数字基线的内测版在 semver 里**比正式版旧**：
/// compareVersions('1.48.1-dev.14', '1.48.1') < 0。于是装过稳定版 1.48.1 的用户切到
/// 内测版渠道，界面写着「最新 v1.48.1-dev.14」，却永远点不到更新。
///
/// 结论是一条硬规则：**内测版的基线必须比最新稳定版高一个补丁位**
/// （稳定版 1.48.1 → 内测版 1.48.2-dev.1）。
///
/// [version] pubspec.yaml 里的完整版本（含 `+构建号`）；[stableVersions] 已发布的稳定版
/// 版本号（不带 v）；[maxBuildNumber] 已发布 tag 里最大的构建号。
List<String> versionProblems({
  required String version,
  required Iterable<String> stableVersions,
  int maxBuildNumber = 0,
}) {
  final problems = <String>[];
  final v = normalizeVersion(version);
  if (v.isEmpty) return ['pubspec.yaml 里没读到 version'];
  if (!v.contains('+')) {
    problems.add('版本号缺少构建号：Android 靠 versionCode 判断能否覆盖安装，必须写 +N（当前 $v）');
  }
  final build = buildNumberOf(v);
  if (build > 0 && build <= maxBuildNumber) {
    problems.add('构建号 $build 不大于已发布的最大构建号 $maxBuildNumber：手机会拒绝覆盖安装');
  }
  final stable = <String>[];
  for (final s in stableVersions) {
    if (!isPreReleaseVersion(s)) stable.add(versionBase(s));
  }
  stable.sort(compareVersions);
  final newestStable = stable.isEmpty ? null : stable.last;
  if (newestStable != null && isPreReleaseVersion(v)) {
    final base = versionBase(v);
    if (compareVersions(base, newestStable) <= 0) {
      problems.add(
        '内测版基线 $base 不大于最新稳定版 $newestStable：'
        'semver 里预发布段算作比正式版旧，装过稳定版 $newestStable 的用户永远收不到 $v。'
        '把基线升一个补丁位：${bumpPatch(newestStable)}-dev.N',
      );
    }
  }
  return problems;
}
