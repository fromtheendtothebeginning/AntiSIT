// 发版预检：校园直连接口改过之后，必须有新鲜的真实验收记录。
//
// 记录来源：REAL_VERIFY=1 flutter test test/real/real_campus_smoke_test.dart
// 输出 docs/private/real-verify/latest.json（仅本地，不进 git）。
import 'dart:convert';
import 'dart:io';

const _directDir = 'packages/campus_core/lib/direct';
const _evidencePath = 'docs/private/real-verify/latest.json';

String? _gitOut(List<String> args) {
  final r = Process.runSync('git', args);
  if (r.exitCode != 0) return null;
  return r.stdout.toString();
}

Never _fail(String msg) {
  stderr.writeln('发版预检失败：$msg');
  exit(1);
}

void main() {
  final dirty = _gitOut(['status', '--porcelain', '--', _directDir]);
  if (dirty == null) _fail('无法执行 git status（请在仓库根目录运行）');
  if (dirty.trim().isNotEmpty) {
    _fail('$_directDir 有未提交改动，先提交或回退后再验收/发版');
  }

  final evidence = File(_evidencePath);
  var evidenceProblem = '没有验收记录 $_evidencePath';
  if (evidence.existsSync()) {
    try {
      final j = jsonDecode(evidence.readAsStringSync());
      if (j is! Map) throw const FormatException('不是 JSON 对象');
      if (j['ok'] != true) {
        evidenceProblem = '验收记录标记为失败（ok != true）';
      } else if (j['dirtyDirect'] == true) {
        evidenceProblem = '验收时 direct 有未提交改动，记录无效';
      } else {
        final tested = (j['testedCommit'] ?? '').toString().trim();
        final results = j['results'];
        if (tested.isEmpty) {
          evidenceProblem = '验收记录缺少 testedCommit';
        } else if (results is! List || results.isEmpty) {
          evidenceProblem = '验收记录没有结果项';
        } else if (Process.runSync('git', [
              'merge-base',
              '--is-ancestor',
              tested,
              'HEAD',
            ]).exitCode !=
            0) {
          evidenceProblem = '验收的提交 $tested 不在当前 HEAD 的历史里';
        } else {
          final diff = _gitOut([
            'diff',
            '--name-only',
            tested,
            'HEAD',
            '--',
            _directDir,
          ]);
          if (diff == null) {
            evidenceProblem = '无法比对验收提交与 HEAD';
          } else if (diff.trim().isEmpty) {
            stdout.writeln(
              '发版预检通过：真实验收记录（${(j['timestamp'] ?? '').toString()}）'
              '覆盖当前 $_directDir（testedCommit=${tested.substring(0, tested.length < 8 ? tested.length : 8)}）',
            );
            exit(0);
          } else {
            evidenceProblem =
                '验收之后 $_directDir 又有改动：${diff.trim().split('\n').join(', ')}';
          }
        }
      }
    } catch (e) {
      evidenceProblem = '验收记录无法解析：$e';
    }
  }

  // 没有新鲜记录时，只有在「自上一版本 tag 以来 direct 没改过」才放行。
  final prevTag = _gitOut(['describe', '--tags', '--abbrev=0', 'HEAD^']);
  if (prevTag != null && prevTag.trim().isNotEmpty) {
    final changed = _gitOut([
      'diff',
      '--name-only',
      prevTag.trim(),
      'HEAD',
      '--',
      _directDir,
    ]);
    if (changed != null && changed.trim().isEmpty) {
      stdout.writeln('发版预检通过：$_directDir 自 ${prevTag.trim()} 以来无改动（未要求真实验收）');
      exit(0);
    }
  }
  _fail(
    '$evidenceProblem。$_directDir 有改动，请先配置 docs/private/e2e.json 并运行：'
    'REAL_VERIFY=1 flutter test test/real/real_campus_smoke_test.dart',
  );
}
