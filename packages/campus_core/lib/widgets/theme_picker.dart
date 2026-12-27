import 'package:flutter/material.dart';

import '../core_text.dart';
import '../plugins/json_theme.dart';
import '../plugins/plugin.dart';
import '../plugins/registry.dart';
import 'common.dart';

/// 主题选择列表（单选）：「我的 → 外观」弹层与插件管理页共用这一份实现。
/// 主题包在首帧不再预载，展示列表前先补齐随包文案。
class ThemePickerList extends StatefulWidget {
  const ThemePickerList({
    super.key,
    this.showHeader = false,
    this.showDescriptions = true,
  });

  /// 是否显示标题与说明。
  final bool showHeader;

  /// 是否显示每个主题的介绍（外观选择器里关掉，介绍看「插件管理」）。
  final bool showDescriptions;

  @override
  State<ThemePickerList> createState() => _ThemePickerListState();
}

class _ThemePickerListState extends State<ThemePickerList> {
  late final Future<void> _assets = PluginRegistry.I
      .ensureAllPluginAssetsLoaded();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: _assets,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const SizedBox(
            height: 72,
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          );
        }
        return _ThemePickerBody(
          showHeader: widget.showHeader,
          showDescriptions: widget.showDescriptions,
        );
      },
    );
  }
}

class _ThemePickerBody extends StatelessWidget {
  const _ThemePickerBody({
    required this.showHeader,
    required this.showDescriptions,
  });

  final bool showHeader;
  final bool showDescriptions;

  @override
  Widget build(BuildContext context) {
    final registry = PluginRegistry.I;
    return ListenableBuilder(
      listenable: registry,
      builder: (context, _) {
        final active = registry.theme.id;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (showHeader)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      coreT('theme.title'),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: SemColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      coreT('theme.subtitle'),
                      style: TextStyle(
                        fontSize: 12,
                        color: SemColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            for (final t in registry.themes)
              ListTile(
                leading: _Swatch(theme: t),
                title: Text(
                  t.name,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: showDescriptions
                    ? Text(t.description, style: const TextStyle(fontSize: 12))
                    : null,
                trailing: Icon(
                  t.id == active
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  size: 20,
                  color: t.id == active
                      ? SemColors.accent
                      : SemColors.textMuted,
                ),
                onTap: () => registry.setTheme(t.id),
                // 只有导入的自定义主题可以长按删除。
                onLongPress: t is JsonThemePlugin
                    ? () async {
                        final ok = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: Text(coreT('theme.deleteTitle', [t.name])),
                            content: Text(coreT('theme.deleteBody')),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(ctx, false),
                                child: Text(coreT('action.cancel')),
                              ),
                              FilledButton(
                                onPressed: () => Navigator.pop(ctx, true),
                                child: Text(coreT('action.delete')),
                              ),
                            ],
                          ),
                        );
                        if (ok == true) await registry.removeTheme(t.id);
                      }
                    : null,
              ),
            const SizedBox(height: 6),
          ],
        );
      },
    );
  }
}

/// 打开主题选择弹层。
Future<void> showThemePicker(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: SemColors.menuBg,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => const SafeArea(
      child: SingleChildScrollView(child: ThemePickerList(showHeader: true)),
    ),
  );
}

/// 色板预览：底色 + 面底 + 强调色三层，一眼看出主题的气质。
class _Swatch extends StatelessWidget {
  const _Swatch({required this.theme});

  final ThemePlugin theme;

  @override
  Widget build(BuildContext context) {
    final p = theme.palette(Theme.of(context).brightness);
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: p.bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: SemColors.border),
      ),
      child: Center(
        child: Container(
          width: 18,
          height: 18,
          decoration: BoxDecoration(
            color: p.card,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: p.accent, width: 2),
          ),
        ),
      ),
    );
  }
}
