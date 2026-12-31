import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';

import '../host_text.dart';
import '../widgets/plugin_graph.dart';
import 'plugin_manager_sections.dart';

class PluginGraphCard extends StatelessWidget {
  const PluginGraphCard({
    super.key,
    required this.registry,
    required this.selected,
    required this.onSelected,
    required this.onToggleFeature,
  });

  final PluginRegistry registry;
  final String? selected;
  final ValueChanged<String> onSelected;
  final Future<void> Function(FeaturePlugin, bool) onToggleFeature;

  @override
  Widget build(BuildContext context) {
    final graph = PluginGraph.fromRegistry(registry);
    final focus = graph.focus(selected);
    if (focus == null) return const SizedBox.shrink();
    final off = {
      for (final f in registry.features)
        if (!registry.isEnabled(f.id)) f.id,
    };

    Future<void> pick([
      List<PluginNeighbor>? group,
      bool incoming = false,
    ]) async {
      final id = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: SemColors.menuBg,
        builder: (_) => _PluginPicker(
          choices:
              group ??
              [
                for (final n in graph.nodes)
                  (node: n, kinds: <PluginRelation>{}),
              ],
          focus: focus,
          off: off,
          incoming: incoming,
        ),
      );
      if (context.mounted && id != null) onSelected(id);
    }

    Future<void> overview() async {
      final id = await Navigator.of(context).push<String>(
        MaterialPageRoute(
          builder: (_) => _Overview(graph: graph, off: off),
        ),
      );
      if (context.mounted && id != null) onSelected(id);
    }

    return AppCard(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  ht('pluginManager.graphTitle'),
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
              ),
              IconButton(
                tooltip: ht('pluginManager.graphSearch'),
                icon: const Icon(Icons.search_rounded, size: 22),
                color: SemColors.accent,
                onPressed: pick,
              ),
              TextButton.icon(
                onPressed: overview,
                icon: const Icon(Icons.open_in_full_rounded, size: 16),
                label: Text(ht('pluginManager.graphOverview')),
              ),
            ],
          ),
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Container(
              color: pluginGraphCanvasFill(),
              child: PluginGraphView.focused(
                graph: graph,
                focus: focus,
                off: off,
                onTap: (id) => id == focus.id ? pick() : onSelected(id),
                onMore: pick,
              ),
            ),
          ),
          if (graph.edges.any((e) => e.from == focus.id || e.to == focus.id))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: pluginGraphLegend(),
            )
          else
            const SizedBox(height: 12),
          pluginSelectedPanel(
            registry,
            id: focus.id,
            icon: focus.icon,
            onToggleFeature: onToggleFeature,
          ),
        ],
      ),
    );
  }
}

/// 既能查找清单中的任意插件，也能展开一排未显示完的相邻插件。
class _PluginPicker extends StatefulWidget {
  const _PluginPicker({
    required this.choices,
    required this.focus,
    required this.off,
    required this.incoming,
  });

  final List<PluginNeighbor> choices;
  final PluginGraphNode focus;
  final Set<String> off;
  final bool incoming;

  @override
  State<_PluginPicker> createState() => _PluginPickerState();
}

class _PluginPickerState extends State<_PluginPicker> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final results = widget.choices
        .where(
          (n) =>
              n.node.label.toLowerCase().contains(_query) ||
              n.node.id.toLowerCase().contains(_query),
        )
        .toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: FractionallySizedBox(
        heightFactor: 0.8,
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: TextField(
                  onChanged: (value) =>
                      setState(() => _query = value.trim().toLowerCase()),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search_rounded),
                    hintText: ht('pluginManager.graphSearch'),
                  ),
                ),
              ),
              Expanded(
                child: results.isEmpty
                    ? Center(child: Text(ht('pluginManager.graphNoResults')))
                    : ListView.builder(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        itemCount: results.length,
                        itemBuilder: (context, i) {
                          final choice = results[i];
                          final node = choice.node;
                          final disabled = widget.off.contains(node.id);
                          return ListTile(
                            leading: Icon(
                              disabled ? Icons.pause_circle_outline : node.icon,
                            ),
                            title: Text(node.label),
                            subtitle: choice.kinds.isEmpty
                                ? null
                                : Text(
                                    choice.describe(
                                      widget.focus,
                                      incoming: widget.incoming,
                                    ),
                                  ),
                            trailing: node.id == widget.focus.id
                                ? const Icon(Icons.check_rounded)
                                : disabled
                                ? Text(ht('pluginManager.disabledChip'))
                                : null,
                            onTap: () => Navigator.pop(context, node.id),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Overview extends StatefulWidget {
  const _Overview({required this.graph, required this.off});
  final PluginGraph graph;
  final Set<String> off;

  @override
  State<_Overview> createState() => _OverviewState();
}

class _OverviewState extends State<_Overview> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final graph = _index == 0
        ? widget.graph
        : widget.graph.only(PluginRelation.values[_index - 1]);
    return Scaffold(
      backgroundColor: pluginGraphCanvasFill(),
      appBar: glassAppBar(context, title: Text(ht('pluginManager.graphTitle'))),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              GlassTabs(
                labels: [
                  ht('pluginManager.graphAll'),
                  for (final kind in PluginRelation.values) kind.label,
                ],
                index: _index,
                onChanged: (index) => setState(() => _index = index),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: graph.edges.isEmpty && _index != 0
                    ? Center(child: Text(ht('pluginManager.graphEmpty')))
                    : PluginGraphView(
                        key: ValueKey(_index),
                        graph: graph,
                        layout: PluginGraphLayout.compute(
                          graph,
                          includeSoft: _index != 0,
                        ),
                        off: widget.off,
                        onTap: (id) => Navigator.pop(context, id),
                      ),
              ),
              const SizedBox(height: 16),
              pluginGraphLegend(),
            ],
          ),
        ),
      ),
    );
  }
}
