import 'dart:convert';
import 'dart:io';

import 'package:campus_core/campus_core.dart';
import 'package:campus_service/host_text.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 文案表**从哪个路径读**的回归：这条真的救过整屏露 key 的事故。
///
/// 事故经过：宿主（根工程）的文案表照抄了插件的默认路径
/// `packages/campus_service/assets/i18n/zh.json`。插件包打进安装包时资产会落到
/// `packages/<包名>/…`，但**根工程自己的资产落在 `assets/…`**，那句在设备上永远
/// 读不到 → 整个「我的」页、底栏、更新日志弹窗全变成 `profile.title`、
/// `core.profileName`、`changelog.title` 这种 key。
///
/// 为什么原来的测试抓不到（关键，别删）：
/// 1. `test/flutter_test_config.dart` 直接把 JSON 读成内存表 `install` 进来，绕过了路径；
/// 2. 就算真走 rootBundle，**测试 bundle 里 `packages/campus_service/…` 也读得通**
///    （flutter test 的资产目录比安装包宽松），于是「读失败 → 露 key」在测试里
///    根本复现不了——实测两条路径都能读到，断言「有没有读到」全是绿的。
///
/// 所以这里断言的是**实际读到的路径**（[PluginI18n.loadedPath]），而不是
/// 「loaded == true」。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// 打包清单里的全部资产路径（真实安装包能读到的就是这些）。
  Future<Set<String>> bundledAssets() async {
    final raw = jsonDecode(await rootBundle.loadString('AssetManifest.json'));
    final out = <String>{};
    if (raw is Map) {
      for (final e in raw.entries) {
        out.add('$e.key');
        final v = e.value;
        if (v is List) {
          for (final one in v) {
            out.add('$one');
          }
        }
      }
    }
    return out;
  }

  test('宿主文案是从 assets/i18n/zh.json 读的，不是插件那套 packages/<包名>/ 路径', () async {
    PluginI18n.reset();
    addTearDown(PluginI18n.reset);
    await loadHostText();
    expect(PluginI18n.loaded(kHostTextId), isTrue);
    expect(
      PluginI18n.loadedPath(kHostTextId),
      kHostTextAsset,
      reason: '宿主读的路径不对：装机后整屏会露出 key（上次内测版就是这样）');
    // 读到的内容也要是真的：这几条正是截图里变成 key 的那一批。
    const expectOne = {
      'profile.title': '我的',
      'core.profileName': '我的',
      'changelog.title': '更新日志',
      'changelog.gotIt': '知道了',
      'pluginManager.title': '插件管理',
      'config.title': '配置',
      'update.title': '更新与迁移',
    };
    for (final e in expectOne.entries) {
      expect(ht(e.key), e.value, reason: '这条文案没读进来，界面上会露出 key：${e.key}');
    }
  });

  test('宿主文案表的路径在打包清单里', () async {
    final assets = await bundledAssets();
    expect(
      assets,
      contains(kHostTextAsset),
      reason: '宿主的文案表不在安装包的资产清单里：$kHostTextAsset',
    );
    expect(
      assets,
      isNot(contains(PluginI18n.assetFor(kHostTextId))),
      reason: '根工程的资产不会落到 packages/<包名>/ 下，用这条路径装机读不到',
    );
  });

  test('每个插件包的文案表都按默认路径读，且在打包清单里', () async {
    final assets = await bundledAssets();
    final missing = <String>[];
    for (final e in Directory('packages').listSync()) {
      if (e is! Directory) continue;
      final pkg = e.path.split(Platform.pathSeparator).last;
      if (!File('${e.path}/assets/i18n/zh.json').existsSync()) continue;
      final path = PluginI18n.assetFor(pkg);
      if (!assets.contains(path)) missing.add('$pkg → $path');
    }
    expect(
      missing,
      isEmpty,
      reason: '这些包的文案表没被打进资产清单：\n${missing.join('\n')}',
    );
  });
}
