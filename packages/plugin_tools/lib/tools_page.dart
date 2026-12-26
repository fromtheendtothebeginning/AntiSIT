import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';

import 'tools_text.dart';

/// 工具宫格：卡片全部由工具插件贡献，这里只负责排版、预取与整理。
/// 整理后可直接拖卡片换位置，尺寸条在 1×1 / 1×3 / 2×3（默认）/ 2×2 间切换或拖右下角细调。
class ToolsPage extends StatefulWidget {
  const ToolsPage({super.key});

  @override
  State<ToolsPage> createState() => _ToolsPageState();
}

class _ToolsPageState extends State<ToolsPage> {
  /// 是否处于整理状态：显示尺寸条与缩放角标、卡片可直接拖动。
  bool _editing = false;

  /// 当前选中的工具卡片（顶部尺寸条作用于它）。
  String? _selectedCardId;

  @override
  void initState() {
    super.initState();
    _prefetch();
  }

  /// 预取各工具插件的卡面速览（电费余额、二课学分…），拿不到就保持默认副标题。
  Future<void> _prefetch() async {
    // 工具页是速览缓存的第一个消费者：先读本机快照刷新卡面，再按设置决定是否联网预取。
    await AppState.I.ensureToolCacheLoaded();
    if (mounted) setState(() {});
    if (!AppState.I.loggedIn) return;
    await PluginRegistry.I.prefetchTools();
    if (mounted) setState(() {});
  }

  Future<void> _openSorter() async {
    // 用整页而不是底部弹层：弹层的「下拉关闭」手势会跟拖拽手柄抢。
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const ToolOrderPage()));
    if (mounted) setState(() {});
  }

  void _setEditing(bool value) {
    if (_editing == value) return;
    setState(() {
      _editing = value;
      if (value) {
        // 先选第一张，尺寸条立即可用；长按入口随后会改成被按住那张。
        final entries = PluginRegistry.I.toolEntries;
        _selectedCardId = entries.isEmpty ? null : entries.first.$1;
      } else {
        _selectedCardId = null;
      }
    });
  }

  void _selectCard(String id) {
    if (!_editing || _selectedCardId == id) return;
    setState(() => _selectedCardId = id);
  }

  @override
  Widget build(BuildContext context) {
    final tools = PluginRegistry.I.toolCards;
    // 整页监听 AppState：顶栏开关改完要连 Scaffold 一起重建。
    return ListenableBuilder(
      listenable: AppState.I,
      builder: (context, _) {
        // 先算顶栏留白：extendBodyBehindAppBar 之后 body 里的 MediaQuery 已扣掉状态栏，
        // 放进 body 再算会少一个状态栏的高度。
        final topInset = glassTopInset(context);
        // 扫一扫插件在就显示顶栏入口（按能力取用，不 import 它的包）
        final scan = PluginRegistry.I.capability<ScanCapability>(
          PluginIds.scan,
        );
        return Scaffold(
          extendBodyBehindAppBar: glassTopBarEnabled,
          appBar: glassAppBar(
            context,
            title: Text(tl('page.title')),
            actions: [
              if (_editing)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: TextButton(
                    onPressed: () => _setEditing(false),
                    style: TextButton.styleFrom(
                      foregroundColor: SemColors.accent,
                      textStyle: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    child: Text(tl('page.done')),
                  ),
                )
              else ...[
                // 扫一扫：与二课活动页同一个入口能力（扫到二课码直接进签到 / 活动详情），
                // 扫一扫插件停用时不显示这个按钮。
                if (scan != null)
                  IconButton(
                    onPressed: () => scan.open(context),
                    icon: const Icon(Icons.qr_code_scanner_outlined),
                    tooltip: tl('page.scan'),
                  ),
                if (tools.length > 1 || PluginRegistry.I.hasCustomToolSizes)
                  IconButton(
                    onPressed: _openSorter,
                    icon: const Icon(Icons.swap_vert_rounded),
                    tooltip: tl('page.sort'),
                  ),
                if (tools.isNotEmpty)
                  IconButton(
                    onPressed: () => _setEditing(true),
                    icon: const Icon(Icons.dashboard_customize_outlined),
                    tooltip: tl('page.organize'),
                  ),
              ],
            ],
          ),
          // 自己监听注册表：启停插件 / 换顺序 / 改尺寸后立刻重排，不等壳层重建。
          body: GlassFadedBody(
            barHeight: topInset,
            child: ListenableBuilder(
              listenable: Listenable.merge([PluginRegistry.I, AppState.I]),
              builder: (context, _) {
                final entries = PluginRegistry.I.toolEntries;
                final selectedId = entries.any((e) => e.$1 == _selectedCardId)
                    ? _selectedCardId
                    : null;
                final selectedSize = selectedId == null
                    ? null
                    : PluginRegistry.I.toolSize(selectedId);
                return LoginGate(
                  child: entries.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(32),
                            child: Text(
                              tl('page.empty'),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13,
                                color: SemColors.textMuted,
                                height: 1.7,
                              ),
                            ),
                          ),
                        )
                      : GestureDetector(
                          // 点空白 / 列表下方退出整理：卡片与宫格已各有一层，这里补整页范围。
                          behavior: HitTestBehavior.translucent,
                          onTap: _editing ? () => _setEditing(false) : null,
                          child: Column(
                            children: [
                              Expanded(
                                child: ListView(
                                  // 底部让出玻璃浮层底栏；整理态时这份留白交给尺寸条，不重复叠。
                                  padding: EdgeInsets.only(
                                    bottom: _editing
                                        ? 12
                                        : 16 +
                                              MediaQuery.paddingOf(
                                                context,
                                              ).bottom,
                                  ),
                                  children: [
                                    FlexibleCardGrid(
                                      padding: EdgeInsets.fromLTRB(
                                        12,
                                        4 + topInset,
                                        12,
                                        8,
                                      ),
                                      items: [
                                        for (final (id, tool) in entries)
                                          FlexibleGridItem(
                                            id: id,
                                            size: PluginRegistry.I.toolSize(id),
                                            builder: (context, size, editing) =>
                                                _toolCard(
                                                  context,
                                                  tool,
                                                  size,
                                                  editing,
                                                ),
                                          ),
                                      ],
                                      selectedId: selectedId,
                                      onSelected: _selectCard,
                                      editing: _editing,
                                      onEditingChanged: _setEditing,
                                      onOrderChanged: (ids) =>
                                          PluginRegistry.I.setToolOrder(ids),
                                      onSizeChanged: (id, size) =>
                                          PluginRegistry.I.setToolSize(
                                            id,
                                            size,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                              // 尺寸条放页面下方、底栏上方：顶部留给标题，单手拇指够得着。
                              if (_editing)
                                Padding(
                                  padding: EdgeInsets.fromLTRB(
                                    12,
                                    4,
                                    12,
                                    8 + MediaQuery.paddingOf(context).bottom,
                                  ),
                                  child: CardSizeBar(
                                    size: selectedSize,
                                    onChanged: (size) {
                                      final id = selectedId;
                                      if (id != null) {
                                        PluginRegistry.I.setToolSize(id, size);
                                      }
                                    },
                                  ),
                                ),
                            ],
                          ),
                        ),
                );
              },
            ),
          ),
        );
      },
    );
  }

  /// 一张工具卡片：按尺寸档位的排版取向分流（小方格 / 横条 / 竖条 / 完整卡）。
  Widget _toolCard(
    BuildContext context,
    PluginTool tool,
    GridCardSize size,
    bool editing,
  ) {
    final scheme = Theme.of(context).colorScheme;
    // 排版按尺寸档位的「取向」分，而不是逐个比大小：加档位只需在这里补一种排法。
    final kind = size.kind;
    final tile = kind == GridCardKind.iconOnly;
    final bar = kind == GridCardKind.row;
    final narrow = kind == GridCardKind.stack;
    final tall = size == GridCardSize.tall;
    void open() => Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => tool.open()))
        .then((_) {
          if (mounted) setState(() {});
        });

    if (tile) {
      // 1x1 只显示图标：这么小放名字会被截成两三个字，图标反而更好认。
      return AppCard(
        bottomGap: 0,
        radius: 14,
        padding: EdgeInsets.zero,
        onTap: editing ? null : open,
        child: Center(
          child: Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: tool.color.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(tool.icon, color: tool.color, size: 20),
          ),
        ),
      );
    }

    final iconBlock = Container(
      padding: EdgeInsets.all(tall || bar ? 7 : 8),
      decoration: BoxDecoration(
        color: tool.color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(tall || bar ? 9 : 10),
      ),
      child: Icon(tool.icon, color: tool.color, size: tall || bar ? 20 : 24),
    );

    if (bar) {
      // 1x3 横条：图标在左、标题与状态在右，只占一行高。
      return AppCard(
        bottomGap: 0,
        radius: 16,
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        onTap: editing ? null : open,
        child: Row(
          children: [
            iconBlock,
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tool.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14.5,
                      height: 1.15,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    tool.subtitle(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.25,
                      color: scheme.outline,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    if (narrow) {
      // 2x1 竖条：卡面仅 55dp 宽，图标块 32dp、标题竖排两行，副标题放不下。
      return AppCard(
        bottomGap: 0,
        radius: 16,
        padding: const EdgeInsets.fromLTRB(8, 8, 6, 8),
        onTap: editing ? null : open,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: tool.color.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(tool.icon, color: tool.color, size: 18),
            ),
            const Spacer(),
            Text(
              tool.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 11.5,
                height: 1.2,
              ),
            ),
          ],
        ),
      );
    }

    final title = Text(
      tool.title,
      maxLines: tall ? 2 : 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontWeight: FontWeight.bold,
        fontSize: tall ? 13.5 : 15,
        height: tall ? 1.18 : 1.15,
      ),
    );
    final subtitle = Text(
      tool.subtitle(),
      maxLines: tall ? 2 : 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: tall ? 11 : 12,
        height: 1.3,
        color: scheme.outline,
      ),
    );

    return AppCard(
      // 宫格自己控制间距：卡片必须正好填满单元，否则拖起来比占位框小一圈。
      bottomGap: 0,
      radius: 16,
      padding: EdgeInsets.all(tall ? 10 : 14),
      onTap: editing ? null : open,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          iconBlock,
          const Spacer(),
          title,
          const SizedBox(height: 2),
          subtitle,
        ],
      ),
    );
  }
}

/// 拖拽排序页：按住右侧手柄上下拖，松手即存（宫格立刻跟着变）。
class ToolOrderPage extends StatefulWidget {
  const ToolOrderPage({super.key});

  @override
  State<ToolOrderPage> createState() => _ToolOrderPageState();
}

class _ToolOrderPageState extends State<ToolOrderPage> {
  /// 本地副本：拖拽过程中先动它，松手再写回注册表。
  late List<(String, PluginTool)> _items = PluginRegistry.I.toolEntries;

  void _onReorder(int oldIndex, int newIndex) {
    setState(() {
      if (newIndex > oldIndex) newIndex -= 1;
      _items.insert(newIndex, _items.removeAt(oldIndex));
    });
    PluginRegistry.I.setToolOrder([for (final e in _items) e.$1]);
  }

  Future<void> _reset() async {
    await PluginRegistry.I.setToolOrder(const []);
    if (mounted) setState(() => _items = PluginRegistry.I.toolEntries);
  }

  Future<void> _resetSizes() async {
    await PluginRegistry.I.resetToolSizes();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    // 排序页也要跟着 AppState 重建：顶栏开关改了 Scaffold 的取参。
    return ListenableBuilder(
      listenable: AppState.I,
      builder: (context, _) {
        // 先算顶栏留白：body 里的 MediaQuery 已扣掉状态栏。
        final topInset = glassTopInset(context);
        return Scaffold(
          extendBodyBehindAppBar: glassTopBarEnabled,
          appBar: glassAppBar(
            context,
            title: Text(tl('order.title')),
            actions: [
              if (PluginRegistry.I.hasCustomToolSizes)
                TextButton(
                  onPressed: _resetSizes,
                  child: Text(
                    tl('order.resetSizes'),
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              TextButton(
                onPressed: _reset,
                child: Text(
                  tl('order.reset'),
                  style: const TextStyle(fontSize: 13),
                ),
              ),
            ],
          ),
          body: GlassFadedBody(
            barHeight: topInset,
            child: ListView(
              padding: EdgeInsets.fromLTRB(12, 4 + topInset, 12, 24),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 2, 6, 10),
                  child: Text(
                    tl('order.hint'),
                    style: TextStyle(
                      fontSize: 12,
                      color: SemColors.textMuted,
                      height: 1.5,
                    ),
                  ),
                ),
                AppCard(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: ReorderableListView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    buildDefaultDragHandles: false,
                    padding: EdgeInsets.zero,
                    itemCount: _items.length,
                    onReorder: _onReorder,
                    itemBuilder: (context, i) {
                      final (pluginId, tool) = _items[i];
                      return ListTile(
                        key: ValueKey(pluginId),
                        leading: Container(
                          padding: const EdgeInsets.all(7),
                          decoration: BoxDecoration(
                            color: tool.color.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: Icon(tool.icon, color: tool.color, size: 20),
                        ),
                        title: Text(
                          tool.title,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          tool.subtitle(),
                          style: const TextStyle(fontSize: 12),
                        ),
                        trailing: ReorderableDragStartListener(
                          index: i,
                          child: Padding(
                            padding: const EdgeInsets.all(6),
                            child: Icon(
                              Icons.drag_handle_rounded,
                              color: SemColors.textMuted,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
