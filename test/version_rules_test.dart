import 'package:campus_service/update_check.dart';
import 'package:flutter_test/flutter_test.dart';

/// 版本号规则：渠道判定、tag 归一、构建号、以及「发出去却谁也收不到」的体检。
///
/// 这里钉的是 2026-11-29 的实际事故：内测版基线 1.48.1 不大于稳定版 1.48.1，
/// 装过稳定版的用户切到内测渠道永远点不到更新（界面还写着「最新 v1.48.1-dev.14」）。
void main() {
  group('tag 归一与渠道判定', () {
    test('稳定版 tag 与内测版 tag 都剥掉前缀', () {
      expect(normalizeVersion('v1.48.1'), '1.48.1');
      expect(normalizeVersion(' 1.48.1 '), '1.48.1');
      expect(normalizeVersion('dev-1.48.2-dev.15'), '1.48.2-dev.15');
    });

    test('带预发布段的是内测版，不带的是稳定版', () {
      expect(channelOfVersion('1.48.1'), UpdateChannel.stable);
      expect(channelOfVersion('v1.48.1'), UpdateChannel.stable);
      expect(channelOfVersion('1.48.2-dev.15'), UpdateChannel.dev);
      expect(channelOfVersion('dev-1.48.2-dev.15'), UpdateChannel.dev);
    });

    test('tag 名按渠道拼：稳定版 v，内测版 dev-', () {
      expect(tagForVersion('1.48.2+223'), 'v1.48.2');
      expect(tagForVersion('1.48.2-dev.15+223'), 'dev-1.48.2-dev.15');
    });
  });

  group('基线 / 构建号', () {
    test('基线去掉预发布段与构建号', () {
      expect(versionBase('1.48.2-dev.15+223'), '1.48.2');
      expect(versionBase('1.48.1+221'), '1.48.1');
    });

    test('构建号读得出来，没写算 0', () {
      expect(buildNumberOf('1.48.2-dev.15+223'), 223);
      expect(buildNumberOf('1.48.2'), 0);
    });

    test('补丁位加一：段数不足三位补零', () {
      expect(bumpPatch('1.48.1'), '1.48.2');
      expect(bumpPatch('1.48'), '1.48.1');
      expect(bumpPatch('1'), '1.0.1');
    });
  });

  group('发版体检', () {
    test('内测版基线不大于最新稳定版：报错并给出该用的版本', () {
      final problems = versionProblems(
        version: '1.48.1-dev.14+222',
        stableVersions: const ['1.47.4', '1.48.0', '1.48.1'],
      );
      expect(problems, hasLength(1));
      expect(problems.single, contains('不大于最新稳定版 1.48.1'));
      expect(problems.single, contains('1.48.2-dev.N'), reason: '得写清该改成哪个版本');
    });

    test('内测版基线高一个补丁位：通过', () {
      expect(
        versionProblems(
          version: '1.48.2-dev.15+223',
          stableVersions: const ['1.48.0', '1.48.1'],
        ),
        isEmpty,
      );
    });

    test('稳定版本身不受这条限制', () {
      expect(
        versionProblems(
          version: '1.48.1+221',
          stableVersions: const ['1.48.0'],
        ),
        isEmpty,
      );
    });

    test('构建号不大于已发布的最大构建号：报错（手机拒绝覆盖安装）', () {
      final problems = versionProblems(
        version: '1.48.2-dev.15+222',
        stableVersions: const ['1.48.1'],
        maxBuildNumber: 222,
      );
      expect(problems, hasLength(1));
      expect(problems.single, contains('构建号 222'));
    });

    test('缺构建号：报错（versionCode 不变，装不上）', () {
      final problems = versionProblems(
        version: '1.48.2-dev.15',
        stableVersions: const ['1.48.1'],
      );
      expect(problems.single, contains('缺少构建号'));
    });
  });

  group('事故复现：稳定版用户切到内测渠道', () {
    test('1.48.1 装机的用户，内测版 1.48.1-dev.14 不算更新（旧规则下的真实表现）', () {
      expect(compareVersions('1.48.1-dev.14', '1.48.1'), lessThan(0));
    });

    test('改成 1.48.2 基线之后，两个方向都收得到', () {
      expect(compareVersions('1.48.2-dev.15', '1.48.1'), greaterThan(0),
          reason: '装稳定版 1.48.1 的人切内测渠道要能更新');
      expect(compareVersions('1.48.2-dev.15', '1.48.1-dev.14'), greaterThan(0),
          reason: '内测版之间也要继续往前走');
    });
  });
}
