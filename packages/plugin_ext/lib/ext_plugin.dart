import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'ext_notification.dart';
import 'ext_auto_refresh.dart';
import 'ext_mcp.dart';
import 'ext_share.dart';
import 'extension_store.dart';
import 'extensions_page.dart';
import 'ext_text.dart';
import 'market/market_page.dart';

/// 拓展：Cordis 小工具与网址书签，用户自己添加、从插件市场安装或用拓展工坊生成。
///
/// 默认开启、依赖 WebView 内核（启用本插件会连带启用 `webview`，停内核则一起停）；
/// 没有随包发布的拓展，全部靠用户自己加或从市场装（拓展工坊也在市场）。
class ExtPlugin extends FeaturePlugin {
  const ExtPlugin();

  @override
  List<UsageTip> usageTips(PluginRegistry registry) => [
    UsageTip(
      'ext.market',
      Icons.storefront_outlined,
      etx('tips.title'),
      etx('tips.detail'),
      page: (_) => const MarketPage(),
    ),
  ];

  static const pluginId = 'ext';

  @override
  String get id => pluginId;
  @override
  String get name => '拓展';
  @override
  String get description => etx('ext.plugin.desc');
  @override
  List<String> get dependencies => const [PluginIds.webview];

  /// MCP 安装拓展：市场 / 网址 zip / 网址书签三种方式，每次都要在手机上确认。
  @override
  Map<CampusWrite, CampusWriteHandler> get campusWrites => const {
    CampusWrite.extension: CampusWriteHandler(
      prepareExtensionInstall,
      lookup: lookupExtension,
    ),
  };

  /// AI 是软依赖：`ai.chat` 只在 AI 插件可用时工作，没装 / 停用 / 没配置就报错回网页。
  /// 扫一扫同理：插件在就显示右上角入口。
  @override
  List<String> get optionalDependencies => const [
    PluginIds.ai,
    PluginIds.scan,
    PluginIds.camera,
  ];

  @override
  bool get defaultEnabled => true;

  /// 启动就把「前台巡检」挂上：到点的拓展定时通知由系统闹钟在进程外拉起，
  /// 前台时 Android 会压掉横幅，只能靠巡检从通知栏捞出来补一条页内横幅。
  @override
  Future<void> init() async {
    // 随包走的文案表与可调参数：读不到就退回 key / 代码默认值，不影响页面起来。
    await Future.wait([
      PluginI18n.load(kExtTextId),
      PluginConfig.load('plugin_ext'),
    ]);
    // 横幅上要显示「哪个拓展发的」：把清单查询注入给通知模块，避免它反向依赖清单
    ExtNotificationService.extNameResolver = (extId) {
      for (final item in ExtensionStore.I.items) {
        if (item.id == extId) return item.name;
      }
      return '';
    };
    try {
      ExtNotificationService.instance.watchForeground();
    } catch (e) {
      debugPrint('[ext] 通知巡检启动失败：$e');
    }
    // 不打开拓展页也自动刷新：冷启动 / 回前台 / 前台常驻周期跑 headless 拓展。
    // 自动刷新可能读取校园数据，等本机会话恢复后再启动计时。
    final pending = AppState.I.pendingCredentials;
    if (pending != null) await pending;
    try {
      ExtAutoRefresh.I.start();
    } catch (e) {
      debugPrint('[ext] 自动刷新启动失败：$e');
    }
  }

  @override
  List<PluginNavItem> navItems(
    PluginRegistry registry,
    ValueListenable<int> tab,
  ) => [
    PluginNavItem(
      icon: Icons.extension_outlined,
      activeIcon: Icons.extension,
      label: etx('ext.plugin.navLabel'),
      order: 40,
      build: (_) => const ExtensionsPage(),
    ),
  ];
}

/// 插件包入口：清单生成器（tool/gen_plugins.dart）按包名登记这个常量。
/// 编译期开关为真时（--dart-define=EXCLUDE_EXT=true）这条连同包内代码一起不可达，被摇树丢掉。
const PluginBundle pluginBundle = PluginBundle(
  features: [ExtPlugin()],
  capabilities: {PluginIds.ext: ExtShareCapability()},
);
