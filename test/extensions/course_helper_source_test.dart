import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 学习通签到是可安装的第三方拓展源码（extensions/anticraft.course-helper）。
/// App 已不再内置任何拓展（编译前固定清单整个删掉了），这里校验源码清单与市场字段，
/// 并守住拓展包的资产目录里不会再出现内置拓展。
void main() {
  test('宿主不再内置拓展：plugin_ext 资产里没有 builtin 目录', () {
    final pubspec = File('packages/plugin_ext/pubspec.yaml').readAsStringSync();
    expect(pubspec, isNot(contains('assets/builtin')));
    expect(
      Directory('packages/plugin_ext/assets/builtin').existsSync(),
      isFalse,
    );
  });

  test('第三方拓展源码清单与市场字段完整', () {
    final dir = Directory('extensions/anticraft.course-helper');
    expect(dir.existsSync(), isTrue);
    final manifest =
        jsonDecode(File('${dir.path}/ext.json').readAsStringSync())
            as Map<String, dynamic>;
    expect(manifest['id'], 'anticraft.course-helper');
    expect(manifest['type'], 'bundle');
    expect(manifest['runtime'], 'cordis');
    expect(manifest['main'], 'main.js');
    expect(manifest['style'], 'style.css');
    expect(manifest['version'], matches(RegExp(r'^\d+\.\d+\.\d+$')));
    expect(manifest['author'], isNotEmpty);
    expect(manifest['category'], '学习');
    expect(manifest['icon'], 'line:checklist');
    expect(
      manifest['permissions'],
      containsAll(<String>[
        'storage',
        'secrets',
        'network',
        'login',
        'camera',
        'clipboard',
      ]),
    );
    expect(File('${dir.path}/main.js').existsSync(), isTrue);
    expect(File('${dir.path}/style.css').existsSync(), isTrue);
    expect(File('${dir.path}/LICENSE').existsSync(), isTrue);
    expect(File('${dir.path}/NOTICE.md').existsSync(), isTrue);
  });

  test('拓展只通过通用宿主接口调用系统能力', () {
    final js = File(
      'extensions/anticraft.course-helper/main.js',
    ).readAsStringSync();
    for (final token in [
      'ctx.net.request',
      'ctx.login.open',
      'ctx.login.clear',
      'ctx.scan.open',
      'ctx.clipboard.read',
      'ctx.secrets.',
      'ctx.storage.',
      'pptSign/stuSignajax',
      'v2/apis/active/getPPTActiveInfo',
      'widget/weixin/sign/stuSignController/preSign',
      'locationResult',
      'https://anticraft.top/api/location/reverse',
      'messageName',
      'makeMapPicker',
      'userLogin4Uname.do',
      'wprd0',
      'landmark',
    ]) {
      expect(js, contains(token), reason: '缺少 $token');
    }
    expect(js, isNot(contains('localStorage')));
    expect(js, isNot(contains('document.cookie')));
  });
}
