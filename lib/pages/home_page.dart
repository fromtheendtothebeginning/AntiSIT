import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:campus_core/campus_core.dart';

import '../changelog.dart';
import '../host_text.dart';
import '../pages/boot_splash.dart';
import '../share_intake.dart';
import '../update_check.dart';
import '../widgets/update_dialog.dart';

/// 主导航壳：底栏与页面**全部由插件注册表组装**，插件停用或被构建期剔除后不会剩下空 tab。
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  static void showPlugin(BuildContext context, String id) {
    final shell = context.findAncestorStateOfType<_HomePageState>();
    if (shell == null) return;
    final index = PluginRegistry.I
        .navPages(shell.tab)
        .indexWhere((e) => e.$1.id == id);
    if (index >= 0) shell.tab.value = index;
  }

  @override
  State<HomePage> createState() => _HomePageState();
}

/// 单个底栏页的插件初始化门槛：幂等等待自己所属插件，结束（含失败降级）后才构建页面。
/// 用有状态门槛只在“加载面 → 真实页面”切换一次，之后父壳重建仍复用同一页面 State。
class _PluginReadyGate extends StatefulWidget {
  const _PluginReadyGate({
    super.key,
    required this.pluginId,
    required this.builder,
  });

  final String pluginId;
  final Widget Function() builder;

  @override
  State<_PluginReadyGate> createState() => _PluginReadyGateState();
}

class _PluginReadyGateState extends State<_PluginReadyGate> {
  bool _settled = false;

  @override
  void initState() {
    super.initState();
    final registry = PluginRegistry.I;
    _settled = registry.isInitialized(widget.pluginId);
    if (_settled) return;
    registry.ensureInitialized(widget.pluginId).whenComplete(() {
      if (mounted) setState(() => _settled = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_settled) return widget.builder();
    return const StartupLoadingView();
  }
}

class _HomePageState extends State<HomePage> implements NavSwipeHost {
  final ValueNotifier<int> tab = ValueNotifier(0);

  /// 页面区域横滑中的连续位置（单位 = 底栏格），松手置回 null 把位置交还给底栏弹簧；
  /// 单独用 ValueNotifier 是为了不每帧重建整棵页面树。
  final ValueNotifier<double?> _dragPos = ValueNotifier<double?>(null);

  /// 内页（[NavSwipeScope] 桥）越界拖动的锚点：起拖时的主界面格。null = 没在接。
  double? _bridgeFrom;

  /// 底栏**写出来**的当前滑块位置（每帧更新，含弹簧过程）：页面照着它位移，于是两者同一套弹簧。
  final ValueNotifier<double> _pos = ValueNotifier<double>(0);
  double _dragFrom = 0;

  /// 桌面入口动作的订阅（见 [AppLaunch]）。
  StreamSubscription<String>? _launchSub;

  /// 已经实体化过的底栏页 id：首帧只建当前页，随后预热相邻页，其余等滑近时再建；
  /// 建过就留在树里（Offstage），保持原来的常驻状态与页面内计时器。
  final Set<String> _materializedPageIds = <String>{};
  final _warmNeighbors = ValueNotifier(false);
  int _tabCount = 0;

  @override
  void initState() {
    super.initState();
    StartupTrace.mark('home.initState');
    // 插件启停会改变底栏格数，当前下标可能越界
    PluginRegistry.I.addListener(_clampTab);
    // 冷启动直接构建快捷方式指定的页，避免先创建课表再切到校园码。
    final pending = AppLaunch.I.takePending();
    if (pending != null) {
      _openLaunch(pending);
      _pos.value = tab.value.toDouble();
    }
    _launchSub = AppLaunch.I.actions.listen(_openLaunch);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      StartupTrace.mark('home.firstFrame');
      StartupTrace.printSummary();
      unawaited(_afterSessionRestored());
    });
  }

  Future<void> _afterSessionRestored() async {
    final pending = AppState.I.pendingCredentials;
    if (pending != null) await pending;
    if (!mounted) return;
    _warmNeighbors.value = true;
    unawaited(_checkUpdateOnStart());
    // 原生暂存了冷启动分享，待账号恢复再交付，避免在游客状态处理。
    ShareIntakeCoordinator.instance.uiReady();
    await AppState.I.ensureToolCacheLoaded();
    if (mounted && AppState.I.loggedIn) {
      await PluginRegistry.I.prefetchTools();
    }
  }

  /// 入口动作 → 底栏页：`ecard` 校园码 / `timetable` 课程表。
  void _openLaunch(String action) {
    if (!mounted) return;
    final pluginId = switch (action) {
      'ecard' => PluginIds.ecard,
      'timetable' => PluginIds.timetable,
      _ => null,
    };
    if (pluginId == null) return;
    final pages = PluginRegistry.I.navPages(tab);
    final index = pages.indexWhere((e) => e.$1.id == pluginId);
    if (index >= 0) tab.value = index;
  }

  /// 启动后静默查一次新版本：有就弹一次引导更新（点过「稍后」的不再弹，检查失败直接放过）。
  Future<void> _checkUpdateOnStart() async {
    await UpdateChecker.I.load();
    if (UpdateChecker.I.current.isEmpty) return; // 没有本机版本就没什么可比的
    // 升级后首次打开：先讲更新日志，关掉后再查有没有更新的，免得两个弹窗叠在一起
    if (mounted) await showChangelogIfUpdated(context, UpdateChecker.I.current);
    if (!mounted) return;
    await UpdateChecker.I.check();
    if (!mounted) return;
    final info = UpdateChecker.I.available;
    if (info != null && UpdateChecker.I.shouldPrompt) {
      await showUpdateDialog(context, info);
    }
  }

  @override
  void dispose() {
    _launchSub?.cancel();
    _warmNeighbors.dispose();
    PluginRegistry.I.removeListener(_clampTab);
    _dragPos.dispose();
    _pos.dispose();
    tab.dispose();
    super.dispose();
  }

  void _clampTab() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final last = PluginRegistry.I.navPages(tab).length - 1;
      if (last >= 0 && tab.value > last) tab.value = last;
    });
  }

  // 页面区域左右滑动切页：只在页面内部没接住这次横滑时生效（课表周视图等会先抢走手势，
  // 所以在那儿横滑是滚内容，不会误切底栏）；判据是滑块位置就近落格。

  double get _screenW {
    final w = MediaQuery.sizeOf(context).width;
    return w <= 0 ? 1 : w;
  }

  void _onDragStart(DragStartDetails _) {
    if (_tabCount < 2) return;
    // 从滑块**当前**位置起手（可能刚点过一下、还在弹），不然会跳一下
    _dragFrom = _pos.value;
    _dragPos.value = _dragFrom;
  }

  void _onDragUpdate(DragUpdateDetails d) {
    if (_tabCount < 2) return;
    final last = (_tabCount - 1).toDouble();
    // 与页面的直觉一致：content 往左拖 = 去下一格（像翻页），所以位置是「减去手指位移」
    final next = ((_dragPos.value ?? _dragFrom) - d.delta.dx / _screenW).clamp(
      0.0,
      last,
    );
    _dragPos.value = next;
    // 「界面实时跟着滑块切换」关掉时不在拖动中换页——等松手落位再换（见 AppState.followSlider）
    if (AppState.I.followSlider) {
      final nearest = next.round();
      if (nearest != tab.value) tab.value = nearest;
    }
  }

  void _onDragEnd(DragEndDetails d) {
    if (_tabCount < 2) return;
    final last = _tabCount - 1;
    // 格/秒；与底栏同一套：慢速拖拽就近落格，快速甩动借动量多滑一格
    final v = (-d.velocity.pixelsPerSecond.dx / _screenW).clamp(-8.0, 8.0);
    var target = (_dragPos.value ?? tab.value.toDouble()).round().clamp(
      0,
      last,
    );
    final next = target + (v > 0 ? 1 : -1);
    if (v.abs() >= 5.0 && next >= 0 && next <= last) target = next;
    _dragPos.value = null; // 交还弹簧：滑块从当前位置弹到落点
    if (target != tab.value) {
      HapticFeedback.selectionClick();
      tab.value = target;
    }
  }

  // 内页（拓展页等）滑出自身边界后的拖动镜像：内页手势在竞技场里赢过外层，
  // 越界量经 NavSwipeScope 转过来，位置机制与主界面原生手势同一条路。

  @override
  void navDragOver(double over) {
    // 界内拖动（over=0 且从未越界）不惊动主界面：起拖若恰逢切页弹簧，会掐断弹簧、把 tab 拽回上一格。
    if (over == 0 && _bridgeFrom == null) return;
    if (_tabCount < 2) return;
    _bridgeFrom ??= _pos.value;
    final last = (_tabCount - 1).toDouble();
    _dragPos.value = (_bridgeFrom! + over).clamp(0.0, last);
    // 与自身手势同一规则：「界面实时跟着滑块切换」开着才拖动中换格
    if (AppState.I.followSlider) {
      final nearest = _dragPos.value!.round();
      if (nearest != tab.value) tab.value = nearest;
    }
  }

  @override
  void navDragEnd(double velocityDx) {
    final from = _bridgeFrom;
    _bridgeFrom = null;
    final p = _dragPos.value;
    if (p == null) return; // 本次拖动没到过界外：主界面没什么可落位的
    final last = _tabCount - 1;
    var target = p.round().clamp(0, last);
    final v = (-velocityDx / _screenW).clamp(-8.0, 8.0);
    // 借一格只认「松手时还在界外（拖出一屏 5% 以上）且甩动方向与越界一致」。
    final over = from == null ? 0.0 : p - from;
    if (over.abs() > 0.05 && over * v > 0 && v.abs() >= 5.0) {
      final next = target + (v > 0 ? 1 : -1);
      if (next >= 0 && next <= last) target = next;
    }
    _dragPos.value = null; // 交还弹簧：滑块从当前位置弹到落点
    if (target != tab.value) {
      HapticFeedback.selectionClick();
      tab.value = target;
    }
  }

  @override
  void navDragCancel() {
    _bridgeFrom = null;
    _dragPos.value = null;
  }

  /// 退出演示模式（留在主导航界面，不跳登录页）。
  Future<void> _exitDemo() async {
    await AppState.I.setDemo(false);
  }

  @override
  Widget build(BuildContext context) {
    // 把主界面横滑桥挂到树上，内页滑到自身边界后经它把拖动转过来（见 [NavSwipeHost]）。
    return NavSwipeScope(
      host: this,
      child: ListenableBuilder(
        listenable: Listenable.merge([AppState.I, PluginRegistry.I]),
        builder: (context, _) {
          final demo = AppState.I.demo;
          final pages = PluginRegistry.I.navPages(tab);
          _tabCount = pages.length;
          // 只在插件或应用设置变化时刷新页面配置。拖动和回弹期间复用同一棵子树。
          final children = List<Widget?>.filled(pages.length, null);
          // 页面只等自己所属的插件就绪；未就绪的页在原位显示静态品牌面，
          // 不先渲染缺文案的页面，也不让别的慢插件挡住已经可用的页。
          Widget pageAt(int k) {
            // 校园码等页面在 initState 中读取账号。解密期间只允许本地课表先建。
            if (pages[k].$1.id != PluginIds.timetable &&
                AppState.I.pendingCredentials != null) {
              return StartupLoadingView(stage: ht('boot.readSettings'));
            }
            return children[k] ??= _PluginReadyGate(
              key: ValueKey('plugin-ready:${pages[k].$1.id}'),
              pluginId: pages[k].$1.id,
              builder: () => RepaintBoundary(
                key: ValueKey('page:${pages[k].$1.id}'),
                child: pages[k].$2.build(k),
              ),
            );
          }

          return ListenableBuilder(
            listenable: Listenable.merge([tab, _warmNeighbors]),
            builder: (context, _) {
              final i = tab.value;
              final index = pages.isEmpty ? 0 : i.clamp(0, pages.length - 1);
              void keepPage(int k) {
                if (k >= 0 && k < pages.length) {
                  _materializedPageIds.add(pages[k].$1.id);
                }
              }

              keepPage(index);
              if (_warmNeighbors.value) {
                keepPage(index - 1);
                keepPage(index + 1);
              }
              return Scaffold(
                // 底栏是浮在页面上的玻璃条：页面铺满整屏从它底下穿过，玻璃才有内容可折射；
                // 各页自己的滚动底距要按 MediaQuery.paddingOf(context).bottom（= 底栏高度）加。
                extendBody: true,
                body: pages.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(32),
                          child: Text(
                            ht('home.noPlugins'),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    : GestureDetector(
                        // translucent：页面空白处也要能起手势；内部真接住横滑时内层识别器先赢。
                        behavior: HitTestBehavior.translucent,
                        onHorizontalDragStart: _onDragStart,
                        onHorizontalDragUpdate: _onDragUpdate,
                        onHorizontalDragEnd: _onDragEnd,
                        onHorizontalDragCancel: () => _dragPos.value = null,
                        // 页面跟着底栏滑块的位置一起位移（同一套弹簧）。没用 PageView：
                        // 那样没去过的 tab 不会建，启动时的并发预取、校园码计时器这些「常驻」前提就没了。
                        child: ValueListenableBuilder<double>(
                          valueListenable: _pos,
                          builder: (context, rawPos, _) {
                            // 开关关掉时界面不跟滑块连续滑，只按「已落位的那一格」显示（松手才换）
                            final pos = AppState.I.followSlider
                                ? rawPos
                                : tab.value.toDouble();
                            final w = MediaQuery.sizeOf(context).width;
                            // 滑近哪一页就实体化哪一页；一旦建过就留在树里保持状态。
                            for (var k = 0; k < pages.length; k++) {
                              if ((k - pos).abs() < 0.999) keepPage(k);
                            }
                            return Stack(
                              children: [
                                for (var k = 0; k < pages.length; k++)
                                  if (_materializedPageIds.contains(
                                    pages[k].$1.id,
                                  ))
                                    Positioned.fill(
                                      key: ValueKey(pages[k].$1.id),
                                      // 只画当前页和拖动时露出的邻页，更远的页不画（状态照旧保留）
                                      child: Offstage(
                                        offstage: (k - pos).abs() >= 0.999,
                                        child: Transform.translate(
                                          offset: Offset((k - pos) * w, 0),
                                          child: TickerMode(
                                            enabled: (k - pos).abs() < 0.999,
                                            child: pageAt(k),
                                          ),
                                        ),
                                      ),
                                    ),
                              ],
                            );
                          },
                        ),
                      ),
                bottomNavigationBar: pages.isEmpty
                    ? null
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (demo)
                            Material(
                              color: Theme.of(
                                context,
                              ).colorScheme.tertiaryContainer,
                              child: SafeArea(
                                top: false,
                                child: SizedBox(
                                  height: 34,
                                  child: InkWell(
                                    onTap: _exitDemo,
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Icon(
                                          Icons.science_outlined,
                                          size: 15,
                                          color: Theme.of(
                                            context,
                                          ).colorScheme.onTertiaryContainer,
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          ht('home.demoBanner'),
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: Theme.of(
                                              context,
                                            ).colorScheme.onTertiaryContainer,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          GlassNavBar(
                            index: index,
                            onChanged: (v) => tab.value = v,
                            dragPosition: _dragPos,
                            position: _pos,
                            items: [
                              for (final (_, item) in pages)
                                GlassNavBarItem(
                                  item.icon,
                                  item.activeIcon,
                                  item.label,
                                ),
                            ],
                          ),
                        ],
                      ),
              );
            },
          );
        },
      ),
    );
  }
}
