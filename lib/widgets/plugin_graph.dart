import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import '../host_text.dart';

part 'plugin_graph_focus.dart';

/// 依赖关系图的纯数据（与 widget 解耦，布局算法可单测）。
class PluginGraph {
  const PluginGraph({required this.nodes, required this.edges});

  /// 从注册表取节点与边：功能插件 + 主题插件都做节点。
  /// 硬依赖画实线（启停联动），软依赖画虚线；工具卡片对工具中心的挂载边也是虚线。
  factory PluginGraph.fromRegistry(PluginRegistry registry) {
    // 精简构建允许可选依赖缺席，关系图中只连接实际存在的节点。
    final tools = {
      for (final p in registry.features) p.id: p.tools(registry).firstOrNull,
    };
    return PluginGraph(
      nodes: [
        for (final p in registry.features)
          PluginGraphNode(
            id: p.id,
            label: p.name,
            core: !p.removable,
            toolIcon: tools[p.id]?.icon,
          ),
        for (final t in registry.themes)
          PluginGraphNode(id: t.id, label: t.name, theme: true),
      ],
      edges: [
        for (final p in registry.features)
          for (final d in p.dependencies)
            if (tools.containsKey(d)) PluginGraphEdge(p.id, d),
        for (final p in registry.features)
          for (final d in p.optionalDependencies)
            if (tools.containsKey(d)) PluginGraphEdge(p.id, d, optional: true),
        if (registry.byId(PluginIds.tools) != null)
          for (final p in registry.features)
            if (p.id != PluginIds.tools && tools[p.id] != null)
              PluginGraphEdge(p.id, PluginIds.tools, host: true),
      ],
    );
  }

  final List<PluginGraphNode> nodes;
  final List<PluginGraphEdge> edges;

  /// 与 [id] 直接相连的节点（两个方向都算）。
  bool linked(String a, String b) => edges.any(
    (e) => (e.from == a && e.to == b) || (e.from == b && e.to == a),
  );

  /// 优先展示有上下游的课表。精简构建里也尽量从有连线的插件开始。
  PluginGraphNode? focus(String? id) {
    final byId = {for (final n in nodes) n.id: n};
    final from = {for (final e in edges) e.from};
    final to = {for (final e in edges) e.to};
    return byId[id] ??
        byId[PluginIds.timetable] ??
        byId[from.where(to.contains).firstOrNull] ??
        byId[from.firstOrNull] ??
        nodes.firstOrNull;
  }

  PluginGraph only(PluginRelation kind) {
    final filtered = edges.where((e) => e.relation == kind).toList();
    final ids = {
      for (final e in filtered) ...[e.from, e.to],
    };
    return PluginGraph(
      nodes: nodes.where((n) => ids.contains(n.id)).toList(),
      edges: filtered,
    );
  }

  /// 单向合并同一对插件的多种关系。反向边独立保留，缺席的可选插件没有可跳转节点。
  List<PluginNeighbor> neighbors(String id, {required bool incoming}) {
    final relations = <String, Set<PluginRelation>>{};
    for (final e in edges) {
      if ((incoming ? e.to : e.from) != id) continue;
      final other = incoming ? e.from : e.to;
      (relations[other] ??= {}).add(e.relation);
    }
    return [
      for (final n in nodes)
        if (relations[n.id] case final kinds?) (node: n, kinds: kinds),
    ];
  }
}

typedef PluginNeighbor = ({PluginGraphNode node, Set<PluginRelation> kinds});

extension PluginNeighborLabel on PluginNeighbor {
  String describe(PluginGraphNode focus, {required bool incoming}) =>
      ht('pluginManager.graphLink', [
        incoming ? node.label : focus.label,
        incoming ? focus.label : node.label,
        kinds.map((k) => k.label).join('、'),
      ]);
}

class PluginGraphNode {
  const PluginGraphNode({
    required this.id,
    required this.label,
    this.core = false,
    this.theme = false,
    this.toolIcon,
  });

  final String id;
  final String label;

  /// 核心插件（不可停用）。
  final bool core;

  /// 是否主题插件。
  final bool theme;
  final IconData? toolIcon;

  IconData get icon {
    if (theme) return Icons.palette_outlined;
    if (core) return Icons.lock_outline_rounded;
    return toolIcon ??
        switch (id) {
          PluginIds.timetable => Icons.calendar_month_outlined,
          PluginIds.reminder => Icons.notifications_none_rounded,
          PluginIds.courseCloud || PluginIds.fluidCloud => Icons.cloud_outlined,
          PluginIds.ai => Icons.auto_awesome_outlined,
          PluginIds.tools => Icons.grid_view_rounded,
          PluginIds.camera => Icons.photo_camera_outlined,
          PluginIds.scan => Icons.qr_code_scanner_rounded,
          PluginIds.ecard => Icons.credit_card_rounded,
          PluginIds.webview => Icons.language_rounded,
          PluginIds.risk => Icons.shield_outlined,
          _ => Icons.extension_outlined,
        };
  }
}

enum PluginRelation {
  required,
  optional,
  host;

  Color get color => switch (this) {
    required => SemColors.accent,
    optional => SemColors.warning,
    host => SemColors.success,
  };

  String get label => switch (this) {
    required => ht('pluginManager.graphRequired'),
    optional => ht('pluginManager.graphOptional'),
    host => ht('pluginManager.graphHost'),
  };
}

/// 一条依赖边：[from] 依赖 [to]，箭头指向被依赖方。
/// [host] = 挂载关系（卡片显示在对方页面上），不参与启停联动。
class PluginGraphEdge {
  const PluginGraphEdge(
    this.from,
    this.to, {
    this.optional = false,
    this.host = false,
  });

  final String from;
  final String to;
  final bool optional;

  /// 挂载边（工具卡片 → 工具中心），画虚线、不联动启停。
  final bool host;

  /// 虚线边（可选依赖 / 挂载）不参与分层与启停联动。
  bool get soft => optional || host;

  PluginRelation get relation => host
      ? PluginRelation.host
      : optional
      ? PluginRelation.optional
      : PluginRelation.required;
}

/// 分层布局结果（画布坐标，纯数据）。
class PluginGraphLayout {
  const PluginGraphLayout(this.rects, this.size, this.depth);

  final Map<String, Rect> rects;
  final Size size;

  /// 每个节点的依赖深度（0 = 不依赖任何插件）。
  final Map<String, int> depth;

  static const double nodeW = 124;
  static const double nodeH = 48;
  static const double colGap = 48;
  static const double rowGap = 14;

  /// 分层布局：列 = 依赖深度（深度大的在左，箭头一律从左上指向右下，基础件在右），
  /// 同层内按邻居平均行号排两遍减少交叉。仅单独查看可选或挂载关系时用它们分层。
  static PluginGraphLayout compute(
    PluginGraph graph, {
    bool includeSoft = false,
  }) {
    if (graph.nodes.isEmpty) {
      return const PluginGraphLayout(
        <String, Rect>{},
        Size.zero,
        <String, int>{},
      );
    }
    final dependencies = <String, List<String>>{
      for (final n in graph.nodes) n.id: <String>[],
    };
    for (final e in graph.edges) {
      if (!includeSoft && e.soft) continue;
      if (dependencies.containsKey(e.to)) dependencies[e.from]?.add(e.to);
    }

    final depth = <String, int>{};
    final visiting = <String>{};
    int depthOf(String id) {
      final cached = depth[id];
      if (cached != null) return cached;
      if (!visiting.add(id)) return 0; // 成环：回边不参与加深
      var d = 0;
      for (final dep in dependencies[id] ?? const <String>[]) {
        final dd = depthOf(dep) + 1;
        if (dd > d) d = dd;
      }
      visiting.remove(id);
      depth[id] = d;
      return d;
    }

    var maxDepth = 0;
    for (final n in graph.nodes) {
      final d = depthOf(n.id);
      if (d > maxDepth) maxDepth = d;
    }

    final cols = <int, List<String>>{};
    for (final n in graph.nodes) {
      cols.putIfAbsent(maxDepth - depthOf(n.id), () => <String>[]).add(n.id);
    }

    final row = <String, double>{};
    for (final ids in cols.values) {
      for (var i = 0; i < ids.length; i++) {
        row[ids[i]] = i.toDouble();
      }
    }
    for (var pass = 0; pass < 2; pass++) {
      for (final key in cols.keys.toList()..sort()) {
        final ids = cols[key]!;
        if (ids.length < 2) continue;
        final score = <String, double>{};
        for (var i = 0; i < ids.length; i++) {
          final neighbors = <double>[];
          for (final e in graph.edges) {
            if (e.from == ids[i]) {
              final o = row[e.to];
              if (o != null) neighbors.add(o);
            } else if (e.to == ids[i]) {
              final o = row[e.from];
              if (o != null) neighbors.add(o);
            }
          }
          score[ids[i]] = neighbors.isEmpty
              ? i.toDouble()
              : neighbors.reduce((a, b) => a + b) / neighbors.length;
        }
        final sorted = List<String>.from(ids)
          ..sort((a, b) {
            final c = score[a]!.compareTo(score[b]!);
            return c != 0 ? c : row[a]!.compareTo(row[b]!);
          });
        cols[key] = sorted;
        for (var i = 0; i < sorted.length; i++) {
          row[sorted[i]] = i.toDouble();
        }
      }
    }

    var maxRows = 1;
    for (final ids in cols.values) {
      if (ids.length > maxRows) maxRows = ids.length;
    }
    final rects = <String, Rect>{};
    // 单行图的跨列连线要从下沿绕行。
    final bottomGap = maxRows == 1 && maxDepth > 1 ? rowGap : 0.0;
    for (final entry in cols.entries) {
      final ids = entry.value;
      final x = entry.key * (nodeW + colGap);
      // 每列按整行对齐，跨列连线才有连续的行间空隙可走。
      final offset = ((maxRows - ids.length) ~/ 2) * (nodeH + rowGap);
      for (var i = 0; i < ids.length; i++) {
        rects[ids[i]] = Rect.fromLTWH(
          x,
          offset + i * (nodeH + rowGap),
          nodeW,
          nodeH,
        );
      }
    }
    final hasOuterArc = graph.edges.any(
      (e) => depth[e.from] == 0 && depth[e.to] == 0,
    );
    return PluginGraphLayout(
      rects,
      Size(
        (maxDepth + 1) * (nodeW + colGap) - colGap + (hasOuterArc ? 24 : 0),
        maxRows * (nodeH + rowGap) - rowGap + bottomGap,
      ),
      depth,
    );
  }
}

/// 管理页只画当前插件的直接关系。全屏时使用分层布局，可双指放大、拖动。
class PluginGraphView extends StatelessWidget {
  const PluginGraphView({
    super.key,
    required this.graph,
    required PluginGraphLayout this.layout,
    this.selected,
    this.off = const <String>{},
    this.onTap,
  }) : onMore = null,
       focus = null;

  const PluginGraphView.focused({
    super.key,
    required this.graph,
    required PluginGraphNode this.focus,
    required this.off,
    required ValueChanged<String> this.onTap,
    required void Function(List<PluginNeighbor>, bool) this.onMore,
  }) : layout = null,
       selected = null;

  final PluginGraph graph;
  final PluginGraphLayout? layout;
  final PluginGraphNode? focus;
  final String? selected;
  final void Function(List<PluginNeighbor>, bool incoming)? onMore;

  /// 已停用的插件（画成灰的）。
  final Set<String> off;

  /// 点节点的回调。
  final ValueChanged<String>? onTap;

  @override
  Widget build(BuildContext context) {
    final sel = selected;
    final layout = this.layout;
    if (layout == null) {
      return _FocusGraph(
        graph: graph,
        focus: focus!,
        off: off,
        onTap: onTap!,
        onMore: onMore!,
      );
    }
    return InteractiveViewer(
      // 起点已经是整张图，用户只能放大；放大后的边界自然限制在内容里
      minScale: 1,
      maxScale: 8,
      child: SizedBox.expand(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: SizedBox(
            width: layout.size.width,
            height: layout.size.height,
            child: Stack(
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: _EdgePainter(
                      graph: graph,
                      layout: layout,
                      selected: sel,
                    ),
                  ),
                ),
                for (final n in graph.nodes)
                  if (layout.rects[n.id] != null)
                    Positioned.fromRect(
                      rect: layout.rects[n.id]!,
                      child: _NodeCard(
                        node: n,
                        off: off.contains(n.id),
                        selected: sel == n.id,
                        // 选中某个节点后，与它无关的节点压暗，连线才看得清
                        dimmed:
                            sel != null &&
                            sel != n.id &&
                            !graph.linked(sel, n.id),
                        onTap: onTap == null ? null : () => onTap!(n.id),
                      ),
                    ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 关系图的画布底色：用页面底色（比卡面深），节点才有地方浮起来。
Color pluginGraphCanvasFill() => SemColors.bg;

/// 节点底色 = 卡面色叠在画布上。**不能**写成 `SemColors.card.withValues(alpha: …)`：
/// card 自带透明度，withValues 会覆盖掉它，深色下变成白底白字看不清。
Color pluginGraphNodeFill() =>
    Color.alphaBlend(SemColors.card, pluginGraphCanvasFill());

class _NodeCard extends StatelessWidget {
  const _NodeCard({
    required this.node,
    required this.off,
    required this.selected,
    required this.dimmed,
    this.onTap,
  });

  final PluginGraphNode node;
  final bool off;
  final bool selected;
  final bool dimmed;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tint = node.theme
        ? SemColors.success
        : (node.core ? SemColors.warning : SemColors.accent);
    final card = Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
      decoration: BoxDecoration(
        color: pluginGraphNodeFill(),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: selected ? tint : SemColors.border,
          width: selected ? 1.8 : 1,
        ),
        boxShadow: selected
            ? [BoxShadow(color: tint.withValues(alpha: 0.28), blurRadius: 10)]
            : null,
      ),
      child: Row(
        children: [
          Icon(
            off ? Icons.pause_circle_outline_rounded : node.icon,
            size: 15,
            color: off ? SemColors.textMuted : tint,
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              node.label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                height: 1.15,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: off ? SemColors.textSecondary : SemColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: dimmed ? Opacity(opacity: 0.35, child: card) : card,
    );
  }
}

class _EdgePainter extends CustomPainter {
  _EdgePainter({required this.graph, required this.layout, this.selected});

  final PluginGraph graph;
  final PluginGraphLayout layout;
  final String? selected;

  @override
  void paint(Canvas canvas, Size size) {
    for (final e in graph.edges) {
      final a = layout.rects[e.from];
      final b = layout.rects[e.to];
      if (a == null || b == null) continue;
      final focused =
          selected == null || selected == e.from || selected == e.to;
      final color = e.relation.color.withValues(
        alpha: selected == null ? 0.78 : (focused ? 0.95 : 0.15),
      );
      final forwards = b.center.dx >= a.center.dx;
      final sameColumn = a.left == b.left;
      final offset = e.host ? 8.0 : (e.optional ? -8.0 : 0.0);
      final start = Offset(forwards ? a.right : a.left, a.center.dy + offset);
      final end = Offset(
        sameColumn || !forwards ? b.right : b.left,
        b.center.dy + offset,
      );
      final bend = sameColumn ? 26.0 : PluginGraphLayout.colGap * 0.6;
      final path = Path()..moveTo(start.dx, start.dy);
      if ((end.dx - start.dx).abs() > PluginGraphLayout.colGap) {
        // 跳过一列或多列时，从出发节点相邻的行间隙横穿，不让线被中间节点遮断。
        final dy = (PluginGraphLayout.nodeH + PluginGraphLayout.rowGap) / 2;
        final below = b.center.dy >= a.center.dy && a.bottom < size.height;
        final y = a.center.dy + (below || a.top == 0 ? dy : -dy) + offset / 3;
        final dx = PluginGraphLayout.colGap / 2 * (forwards ? 1 : -1);
        path
          ..cubicTo(start.dx + dx, start.dy, start.dx, y, start.dx + dx, y)
          ..lineTo(end.dx - dx, y)
          ..cubicTo(end.dx, y, end.dx - dx, end.dy, end.dx, end.dy);
      } else {
        path.cubicTo(
          start.dx + (forwards ? bend : -bend),
          start.dy,
          end.dx + (sameColumn || !forwards ? bend : -bend),
          end.dy,
          end.dx,
          end.dy,
        );
      }
      _drawRelation(
        canvas,
        path,
        e.relation,
        color,
        focused && selected != null ? 2 : 1.5,
      );
      // 箭头（指向被依赖方）
      final dir = forwards && !sameColumn ? 1.0 : -1.0;
      canvas.drawPath(
        Path()
          ..moveTo(end.dx, end.dy)
          ..lineTo(end.dx - dir * 6, end.dy - 4)
          ..lineTo(end.dx - dir * 6, end.dy + 4)
          ..close(),
        Paint()..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _EdgePainter old) =>
      old.graph != graph || old.layout != layout || old.selected != selected;
}
