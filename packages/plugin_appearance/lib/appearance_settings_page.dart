import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'appearance_text.dart';

/// 外观二级页：主题单选、深浅色（跟随系统 / 浅色 / 深色）与若干界面开关。
/// 滑块拖到中间时配色在浅深色板间插值；「跟随滑块」控制界面是否实时跟着切，关掉则松手才切。
class AppearanceSettingsPage extends StatefulWidget {
  const AppearanceSettingsPage({super.key});

  @override
  State<AppearanceSettingsPage> createState() => _AppearanceSettingsPageState();
}

class _AppearanceSettingsPageState extends State<AppearanceSettingsPage> {
  /// 深浅色滑块的连续位置：0=跟随系统 / 1=浅色 / 2=深色。
  final ValueNotifier<double> _appearancePos = ValueNotifier<double>(1);

  @override
  void initState() {
    super.initState();
    _appearancePos.value = _appearanceIndex.toDouble();
    _appearancePos.addListener(_previewAppearance);
  }

  @override
  void dispose() {
    _appearancePos.removeListener(_previewAppearance);
    _appearancePos.dispose();
    AppState.I.setAppearancePreview(null);
    super.dispose();
  }

  int get _appearanceIndex => switch (AppState.I.themeMode) {
    ThemeMode.light => 1,
    ThemeMode.dark => 2,
    _ => 0,
  };

  /// 导入主题：粘贴主题 JSON，校验通过即入列并切换，错误就地显示。
  Future<void> _importTheme(BuildContext context) async {
    final ctrl = TextEditingController();
    String? error;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(at('importDialog.title')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  at('importDialog.hint'),
                  style: const TextStyle(fontSize: 12.5),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: ctrl,
                  maxLines: 8,
                  autofocus: true,
                  style: const TextStyle(fontSize: 12, height: 1.5),
                  decoration: InputDecoration(
                    hintText: at('importDialog.placeholder'),
                  ),
                ),
                if (error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    error!,
                    style: TextStyle(
                      fontSize: 12,
                      color: SemColors.danger,
                      height: 1.5,
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(at('importDialog.cancel')),
            ),
            FilledButton(
              onPressed: () {
                try {
                  final t = JsonThemePlugin.parse(ctrl.text);
                  PluginRegistry.I.addTheme(t);
                  setD(() => error = null);
                  Navigator.pop(ctx, true);
                } on FormatException catch (e) {
                  setD(() => error = e.message);
                }
              },
              child: Text(at('importDialog.confirm')),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
    if (ok == true && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(at('importDialog.done')),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  /// 滑块每动一点就更新整站配色预览（量化在 AppState 里做，避免每帧重建）。
  void _previewAppearance() {
    final systemDark =
        WidgetsBinding.instance.platformDispatcher.platformBrightness ==
        Brightness.dark;
    AppState.I.setAppearancePreview(
      appearanceDarkness(_appearancePos.value, systemDark: systemDark),
    );
  }

  @override
  Widget build(BuildContext context) {
    final st = AppState.I;
    // 整页监听 AppState：顶栏样式开关也在本页，改完要连 Scaffold 一起重建。
    return ListenableBuilder(
      listenable: Listenable.merge([st, PluginRegistry.I]),
      builder: (context, _) {
        // 先算顶栏留白：body 里的 MediaQuery 已扣掉状态栏。
        final topInset = glassTopInset(context);
        return Scaffold(
          extendBodyBehindAppBar: glassTopBarEnabled,
          appBar: glassAppBar(context, title: Text(at('page.title'))),
          body: GlassFadedBody(
            barHeight: topInset,
            child: ListView(
              padding: EdgeInsets.fromLTRB(12, 8 + topInset, 12, 24),
              children: [
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        at('theme.title'),
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const ThemePickerList(showDescriptions: false),
                      const SizedBox(height: 4),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed: () => _importTheme(context),
                          icon: const Icon(Icons.file_open_outlined, size: 18),
                          label: Text(at('theme.import')),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        at('page.appearance'),
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 12),
                      GlassTabs(
                        labels: [
                          at('mode.system'),
                          at('mode.light'),
                          at('mode.dark'),
                        ],
                        index: _appearanceIndex,
                        position: _appearancePos,
                        onChanged: (i) => st.setThemeMode(switch (i) {
                          1 => ThemeMode.light,
                          2 => ThemeMode.dark,
                          _ => ThemeMode.system,
                        }),
                      ),
                      const SizedBox(height: 6),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                AppCard(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: SwitchListTile(
                    secondary: const Icon(Icons.swipe_outlined),
                    title: Text(at('page.followSlider')),
                    value: st.followSlider,
                    onChanged: (v) => st.setFollowSlider(v),
                  ),
                ),
                const SizedBox(height: 10),
                AppCard(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: SwitchListTile(
                    secondary: const Icon(Icons.keyboard_backspace_rounded),
                    title: Text(at('page.predictiveBack')),
                    value: st.predictiveBack,
                    onChanged: (v) => st.setPredictiveBack(v),
                  ),
                ),
                if (st.predictiveBack) ...[
                  const SizedBox(height: 10),
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.animation_rounded, size: 20),
                            const SizedBox(width: 10),
                            Text(
                              at('page.predictiveBackStyle'),
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          at('page.predictiveBackHint'),
                          style: const TextStyle(fontSize: 12, height: 1.5),
                        ),
                        const SizedBox(height: 12),
                        GlassTabs(
                          labels: [at('page.styleSlide'), at('page.styleFade')],
                          index:
                              st.predictiveBackStyle == PredictiveBackStyle.fade
                              ? 1
                              : 0,
                          onChanged: (i) => st.setPredictiveBackStyle(
                            i == 1
                                ? PredictiveBackStyle.fade
                                : PredictiveBackStyle.slide,
                          ),
                        ),
                        const SizedBox(height: 6),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.gradient_rounded,
                            size: 20,
                            color: SemColors.textSecondary,
                          ),
                          const SizedBox(width: 10),
                          Text(
                            at('navOpacity.title'),
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const Spacer(),
                          ValueListenableBuilder<double>(
                            valueListenable: st.navOpacityVisual,
                            builder: (context, opacity, _) => Text(
                              '${(opacity * 100).round()}%',
                              style: TextStyle(
                                fontSize: 13,
                                color: SemColors.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        at('navOpacity.hint'),
                        style: const TextStyle(fontSize: 12, height: 1.5),
                      ),
                      ValueListenableBuilder<double>(
                        valueListenable: st.navOpacityVisual,
                        builder: (context, opacity, _) => Slider(
                          value: opacity,
                          min: PluginConfig.doubleOf(
                            'plugin_appearance',
                            'navOpacity.min',
                            0.30,
                          ),
                          max: PluginConfig.doubleOf(
                            'plugin_appearance',
                            'navOpacity.max',
                            1.00,
                          ),
                          divisions: PluginConfig.intOf(
                            'plugin_appearance',
                            'navOpacity.divisions',
                            70,
                          ),
                          label: '${(opacity * 100).round()}%',
                          onChanged: st.previewNavOpacity,
                          onChangeEnd: (_) => st.commitNavOpacity(),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                AppCard(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: SwitchListTile(
                    secondary: const Icon(Icons.movie_filter_outlined),
                    title: Text(at('page.bootAnimation')),
                    subtitle: Text(
                      at('page.bootAnimationHint'),
                      style: const TextStyle(fontSize: 12),
                    ),
                    value: st.bootAnimation,
                    onChanged: (v) => st.setBootAnimation(v),
                  ),
                ),
                const SizedBox(height: 10),
                AppCard(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: SwitchListTile(
                    secondary: const Icon(Icons.blur_on_rounded),
                    title: Text(at('page.glassTopBar')),
                    subtitle: Text(
                      at('page.glassTopBarHint'),
                      style: const TextStyle(fontSize: 12),
                    ),
                    value: st.glassTopBar,
                    onChanged: (v) => st.setGlassTopBar(v),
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
