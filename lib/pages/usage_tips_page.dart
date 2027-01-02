import 'dart:async';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';

import '../host_text.dart';
import 'home_page.dart';
import 'phone_mcp_page.dart';
import 'plugin_manager_page.dart';

typedef _Entry = ({String owner, UsageTip tip});
final _progress = TipProgress.instance;

List<_Entry> _entries() => [
  (
    owner: '',
    tip: UsageTip(
      'host.mcp',
      Icons.devices_outlined,
      ht('tips.mcp'),
      ht('tips.mcpDetail'),
      page: (_) => const PhoneMcpPage(),
    ),
  ),
  for (final plugin in PluginRegistry.I.enabled)
    for (final tip in plugin.usageTips(PluginRegistry.I))
      (owner: plugin.id, tip: tip),
  (
    owner: '',
    tip: UsageTip(
      'host.plugins',
      Icons.extension_outlined,
      ht('tips.plugins'),
      ht('tips.pluginsDetail'),
      page: (_) => const PluginManagerPage(),
    ),
  ),
];

Future<void> openTips(BuildContext context) async {
  final entry = await Navigator.of(
    context,
  ).push<_Entry>(MaterialPageRoute(builder: (_) => const UsageTipsPage()));
  if (entry != null && context.mounted) await _go(context, entry);
}

Future<void> _go(BuildContext context, _Entry entry) async {
  final page = entry.tip.page;
  if (page == null) {
    HomePage.showPlugin(context, entry.owner);
    return;
  }
  if (entry.owner.isNotEmpty) {
    await PluginRegistry.I.ensureInitialized(entry.owner);
  }
  if (!context.mounted || !_entries().any((e) => e.tip.id == entry.tip.id)) {
    return;
  }
  await Navigator.of(context).push(MaterialPageRoute(builder: page));
}

Future<bool> _detail(BuildContext context, UsageTip tip) async {
  final go = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(tip.icon, size: 32, color: SemColors.accent),
            const SizedBox(height: 12),
            Text(tip.title, style: Theme.of(ctx).textTheme.titleLarge),
            const SizedBox(height: 10),
            Text(tip.detail, style: const TextStyle(height: 1.6)),
            const SizedBox(height: 20),
            Align(
              alignment: Alignment.centerRight,
              child: Wrap(
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: Text(ht('tips.done')),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: Text(ht('tips.go')),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
  if (go != null) _progress.learn(tip.id);
  return go == true;
}

class UsageTipsPage extends StatelessWidget {
  const UsageTipsPage({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([PluginRegistry.I, _progress]),
    builder: (context, _) {
      final entries = _entries();
      final count = entries.where((e) => _progress.learned(e.tip.id)).length;
      final inset = glassTopInset(context);
      return Scaffold(
        extendBodyBehindAppBar: glassTopBarEnabled,
        appBar: glassAppBar(context, title: Text(ht('tips.title'))),
        body: GlassFadedBody(
          barHeight: inset,
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              12,
              inset + 4,
              12,
              24 + MediaQuery.paddingOf(context).bottom,
            ),
            children: [
              AppCard(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            ht('tips.progress', [count, entries.length]),
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 10),
                          LinearProgressIndicator(
                            value: count / entries.length,
                            color: SemColors.accent,
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ],
                      ),
                    ),
                    for (final entry in entries)
                      ListTile(
                        leading: Icon(entry.tip.icon),
                        title: Text(entry.tip.title),
                        trailing: _progress.learned(entry.tip.id)
                            ? Icon(
                                Icons.check_circle_outline,
                                color: SemColors.success,
                              )
                            : const Icon(Icons.chevron_right),
                        onTap: () async {
                          if (await _detail(context, entry.tip) &&
                              context.mounted) {
                            Navigator.pop(context, entry);
                          }
                        },
                      ),
                  ],
                ),
              ),
              AppCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    SwitchListTile(
                      title: Text(ht('tips.enable')),
                      value: _progress.enabled,
                      onChanged: _progress.setEnabled,
                    ),
                    ListTile(
                      title: Text(ht('tips.reset')),
                      trailing: const Icon(Icons.restart_alt),
                      onTap: () {
                        _progress.reset();
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(ht('tips.resetDone'))),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class TipRecommendation extends StatefulWidget {
  const TipRecommendation({super.key});
  @override
  State<TipRecommendation> createState() => _TipRecommendationState();
}

class _TipRecommendationState extends State<TipRecommendation> {
  Timer? _timer;
  String? _current;
  bool _active = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final active =
        TickerMode.of(context) && ModalRoute.isCurrentOf(context) == true;
    if (active == _active) return;
    _active = active;
    _timer?.cancel();
    if (active && _current != null && _progress.eligible(_current!)) {
      // 在技巧中心重置后，旧卡片不再占用展示位置。
      _current = null;
    }
    if (active && _current == null) {
      _timer = Timer(const Duration(milliseconds: 650), () {
        final scroll = Scrollable.maybeOf(context)?.position;
        if (scroll != null &&
            (scroll.pixels > 0 || scroll.isScrollingNotifier.value)) {
          return;
        }
        final next = _entries()
            .where((e) => _progress.eligible(e.tip.id))
            .firstOrNull;
        if (next != null && _progress.claim(next.tip.id)) {
          setState(() => _current = next.tip.id);
        }
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([PluginRegistry.I, _progress]),
    builder: (context, _) {
      final entries = _entries();
      final current = entries.where((e) => e.tip.id == _current).firstOrNull;
      if (current == null ||
          !_progress.enabled ||
          _progress.learned(current.tip.id)) {
        return const SizedBox.shrink();
      }
      final next = entries
          .where((e) => _progress.eligible(e.tip.id))
          .firstOrNull;
      return AppCard(
        bottomGap: 10,
        padding: const EdgeInsets.fromLTRB(16, 4, 6, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.lightbulb_outline,
                  color: SemColors.accent,
                  size: 19,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    ht('tips.title'),
                    style: TextStyle(color: SemColors.accent),
                  ),
                ),
                IconButton(
                  onPressed: () => setState(() => _current = null),
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                  icon: const Icon(Icons.close, size: 18),
                ),
              ],
            ),
            Text(
              current.tip.title,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Wrap(
              spacing: 8,
              children: [
                TextButton(
                  onPressed: () async {
                    if (await _detail(context, current.tip) &&
                        context.mounted) {
                      await _go(context, current);
                    }
                  },
                  child: Text(ht('tips.more')),
                ),
                if (next != null)
                  TextButton(
                    onPressed: () {
                      _progress.seen(next.tip.id);
                      setState(() => _current = next.tip.id);
                    },
                    child: Text(ht('tips.next')),
                  ),
              ],
            ),
          ],
        ),
      );
    },
  );
}
