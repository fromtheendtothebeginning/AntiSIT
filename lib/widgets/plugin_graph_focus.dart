part of 'plugin_graph.dart';

/// 上排指向焦点，焦点指向下排。只在两排之间绘制连线，节点随系统字号自然增高。
class _FocusGraph extends StatelessWidget {
  const _FocusGraph({
    required this.graph,
    required this.focus,
    required this.off,
    required this.onTap,
    required this.onMore,
  });

  final PluginGraph graph;
  final PluginGraphNode focus;
  final Set<String> off;
  final ValueChanged<String> onTap;
  final void Function(List<PluginNeighbor>, bool) onMore;

  @override
  Widget build(BuildContext context) {
    final incoming = graph.neighbors(focus.id, incoming: true);
    final outgoing = graph.neighbors(focus.id, incoming: false);
    return CustomPaint(
      painter: _DotGrid(SemColors.textPrimary.withValues(alpha: 0.1)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: Column(
              children: [
                if (incoming.isNotEmpty) _branch(incoming, incoming: true),
                _FocusNode(
                  node: focus,
                  off: off.contains(focus.id),
                  selected: true,
                  onTap: () => onTap(focus.id),
                ),
                if (outgoing.isNotEmpty) _branch(outgoing, incoming: false),
                if (incoming.isEmpty && outgoing.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      ht('pluginManager.graphIndependent'),
                      style: TextStyle(
                        fontSize: 12,
                        color: SemColors.textSecondary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _branch(List<PluginNeighbor> neighbors, {required bool incoming}) =>
      LayoutBuilder(
        builder: (context, constraints) {
          final cellWidth =
              MediaQuery.textScalerOf(context).scale(12).clamp(12, 24) * 7;
          final limit = (constraints.maxWidth / cellWidth).floor().clamp(1, 5);
          final visible = neighbors.take(limit).toList();
          final more = neighbors.length > limit
              ? TextButton(
                  onPressed: () => onMore(neighbors, incoming),
                  child: Text(
                    ht('pluginManager.graphMore', [neighbors.length]),
                  ),
                )
              : null;
          final connectors = CustomPaint(
            size: const Size(double.infinity, 42),
            painter: _BranchPainter(visible, incoming),
          );
          return SizedBox(
            width: (visible.length * 148).toDouble(),
            child: Column(
              children: [
                if (incoming && more != null) more,
                if (!incoming) connectors,
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final neighbor in visible)
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: _FocusNode(
                              node: neighbor.node,
                              off: off.contains(neighbor.node.id),
                              relation: neighbor.describe(
                                focus,
                                incoming: incoming,
                              ),
                              onTap: () => onTap(neighbor.node.id),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (incoming) connectors,
                if (!incoming && more != null) more,
              ],
            ),
          );
        },
      );
}

class _FocusNode extends StatelessWidget {
  const _FocusNode({
    required this.node,
    required this.off,
    required this.onTap,
    this.selected = false,
    this.relation,
  });

  final PluginGraphNode node;
  final bool off;
  final VoidCallback onTap;
  final bool selected;
  final String? relation;

  @override
  Widget build(BuildContext context) {
    final accent = off ? SemColors.textSecondary : SemColors.accent;
    final ink = selected
        ? (SemColors.isDark ? SemColors.bg : Colors.white)
        : (off ? SemColors.textSecondary : SemColors.textPrimary);
    final radius = BorderRadius.circular(selected ? 16 : 12);
    final icon = Icon(
      off ? Icons.pause_circle_outline_rounded : node.icon,
      size: selected ? 22 : 19,
      color: selected ? ink : accent,
    );
    final label = Text(
      node.label,
      textAlign: TextAlign.center,
      maxLines: selected ? null : 2,
      overflow: selected ? null : TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: selected ? 15 : 12.5,
        height: 1.25,
        color: ink,
        fontWeight: FontWeight.w600,
      ),
    );
    return Semantics(
      button: true,
      selected: selected,
      label: [
        relation ?? node.label,
        if (off) ht('pluginManager.disabledChip'),
      ].join('，'),
      excludeSemantics: true,
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        decoration: BoxDecoration(
          color: selected
              ? Color.alphaBlend(accent, SemColors.bg)
              : pluginGraphNodeFill(),
          border: selected ? null : Border.all(color: SemColors.border),
          borderRadius: radius,
          boxShadow: [
            BoxShadow(
              color: selected
                  ? accent.withValues(alpha: 0.22)
                  : SemColors.shadow,
              offset: Offset(0, selected ? 4 : 2),
              blurRadius: selected ? 10 : 4,
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: radius,
            onTap: onTap,
            child: selected
                ? Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        icon,
                        const SizedBox(width: 8),
                        Flexible(child: label),
                        const SizedBox(width: 6),
                        Icon(Icons.expand_more_rounded, color: ink, size: 18),
                      ],
                    ),
                  )
                : Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 3,
                      vertical: 9,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [icon, const SizedBox(height: 5), label],
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

class _DotGrid extends CustomPainter {
  const _DotGrid(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    for (var x = 8.0; x < size.width; x += 16) {
      for (var y = 8.0; y < size.height; y += 16) {
        canvas.drawCircle(Offset(x, y), 0.9, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DotGrid old) => color != old.color;
}

class _BranchPainter extends CustomPainter {
  _BranchPainter(this.neighbors, this.incoming);
  final List<PluginNeighbor> neighbors;
  final bool incoming;

  @override
  void paint(Canvas canvas, Size size) {
    final count = neighbors.length;
    for (var i = 0; i < count; i++) {
      final kinds = neighbors[i].kinds.toList();
      for (var j = 0; j < kinds.length; j++) {
        final kind = kinds[j];
        final offset = (j - (kinds.length - 1) / 2) * 10;
        final outer = (i + 0.5) * size.width / count + offset;
        final inner = size.width / 2 + (i - (count - 1) / 2) * 20 + offset;
        final start = incoming ? outer : inner;
        final end = incoming ? inner : outer;
        final h = size.height;
        final path = Path()
          ..moveTo(start, 0)
          ..cubicTo(start, h * 0.62, end, h * 0.28, end, h - 5);
        _drawRelation(canvas, path, kind, kind.color, 1.8);
        canvas.drawPath(
          Path()
            ..moveTo(end - 4, h - 7)
            ..lineTo(end, h)
            ..lineTo(end + 4, h - 7)
            ..close(),
          Paint()..color = kind.color,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_BranchPainter old) =>
      old.neighbors != neighbors || old.incoming != incoming;
}

void _drawRelation(
  Canvas canvas,
  Path path,
  PluginRelation kind,
  Color color,
  double width,
) {
  final paint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeWidth = width
    ..color = color;
  if (kind == PluginRelation.required) {
    canvas.drawPath(path, paint);
    return;
  }
  final dash = kind == PluginRelation.optional ? 5.0 : 0.5;
  for (final metric in path.computeMetrics()) {
    for (var d = 0.0; d < metric.length; d += dash + 4) {
      canvas.drawPath(metric.extractPath(d, d + dash), paint);
    }
  }
}

/// 跟随当前页面重建，保证切换主题后图例和连线使用同一套颜色。
Widget pluginGraphLegend() => Wrap(
  alignment: WrapAlignment.center,
  spacing: 18,
  runSpacing: 6,
  children: [
    for (final kind in PluginRelation.values)
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CustomPaint(
            size: const Size(22, 12),
            painter: _LegendPainter(kind, kind.color),
          ),
          const SizedBox(width: 6),
          Text(
            kind.label,
            style: TextStyle(fontSize: 12, color: SemColors.textSecondary),
          ),
        ],
      ),
  ],
);

class _LegendPainter extends CustomPainter {
  const _LegendPainter(this.kind, this.color);
  final PluginRelation kind;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    _drawRelation(
      canvas,
      Path()
        ..moveTo(0, y)
        ..lineTo(size.width, y),
      kind,
      color,
      2,
    );
  }

  @override
  bool shouldRepaint(_LegendPainter old) =>
      old.kind != kind || old.color != color;
}
