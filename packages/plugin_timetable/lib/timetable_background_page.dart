import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'package:campus_core/campus_core.dart';

import 'timetable_background.dart';
import 'timetable_text.dart';

/// 「课表背景」二级页：选图 / 淡显程度 / 恢复默认。
///
/// 改动即时生效（[TtBackground] 的通知会带动课表页重建），没有保存按钮；返回即结束。
class TimetableBackgroundPage extends StatefulWidget {
  const TimetableBackgroundPage({super.key});

  @override
  State<TimetableBackgroundPage> createState() =>
      _TimetableBackgroundPageState();
}

class _TimetableBackgroundPageState extends State<TimetableBackgroundPage> {
  final _picker = ImagePicker();
  String? _error;
  bool _picking = false;

  Future<void> _pick() async {
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      final picked = await _picker.pickImage(source: ImageSource.gallery);
      if (picked == null) return;
      final saved = await TtBackground.I.copyIntoAppDir(picked.path);
      if (!mounted) return;
      if (saved == null) {
        setState(() => _error = tts('display.bgSaveFailed'));
        return;
      }
      await TtBackground.I.set(saved);
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // 背景状态（路径 / 淡显）与顶栏开关都要即时反映在页面上。
    return ListenableBuilder(
      listenable: Listenable.merge([AppState.I, TtBackground.I]),
      builder: (context, _) {
        final topInset = glassTopInset(context);
        final bg = TtBackground.I;
        return Scaffold(
          extendBodyBehindAppBar: glassTopBarEnabled,
          appBar: glassAppBar(context, title: Text(tts('settings.background'))),
          body: GlassFadedBody(
            barHeight: topInset,
            child: ListView(
              // 顶部让出悬浮顶栏
              padding: EdgeInsets.fromLTRB(12, 8 + topInset, 12, 24),
              children: [
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.image_outlined),
                        title: Text(tts('display.pickImage')),
                        subtitle: Text(
                          tts(
                            bg.path == null
                                ? 'display.bgEmpty'
                                : 'display.bgChange',
                          ),
                          style: const TextStyle(fontSize: 12),
                        ),
                        onTap: _picking ? null : _pick,
                      ),
                      if (_error != null)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: SemColors.dangerSoft,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            _error!,
                            style: TextStyle(
                              fontSize: 12,
                              color: SemColors.danger,
                              height: 1.5,
                            ),
                          ),
                        ),
                      if (bg.path != null) ...[
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: SizedBox(
                            height: 120,
                            width: double.infinity,
                            // 预览条只有 120 高：按实际像素解码，不读整张原图。
                            child: LayoutBuilder(
                              builder: (context, box) {
                                final dpr = MediaQuery.devicePixelRatioOf(
                                  context,
                                );
                                return Image.file(
                                  File(bg.path!),
                                  fit: BoxFit.cover,
                                  gaplessPlayback: true,
                                  cacheWidth: (box.maxWidth * dpr).round(),
                                  cacheHeight: (120 * dpr).round(),
                                  errorBuilder: (_, _, _) =>
                                      const SizedBox.shrink(),
                                );
                              },
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                AppCard(
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Text(
                            tts('display.bgOpacity'),
                            style: const TextStyle(fontSize: 13.5),
                          ),
                          // 拖动只更新这一小段：背景可见值局部重建，不通知整个
                          // TtBackground、不重建课表网格，松手才落盘一次。
                          Expanded(
                            child: ValueListenableBuilder<double>(
                              valueListenable: bg.opacityVisual,
                              builder: (context, opacity, _) => Slider(
                                value: opacity,
                                min: TtBackground.minOpacity,
                                max: TtBackground.maxOpacity,
                                onChanged: bg.path == null
                                    ? null
                                    : bg.previewOpacity,
                                onChangeEnd: bg.path == null
                                    ? null
                                    : (_) => bg.commitOpacity(),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 44,
                            child: ValueListenableBuilder<double>(
                              valueListenable: bg.opacityVisual,
                              builder: (context, opacity, _) => Text(
                                '${(opacity * 100).round()}%',
                                textAlign: TextAlign.end,
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                          ),
                        ],
                      ),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.restart_alt),
                        title: Text(tts('display.reset')),
                        enabled: bg.path != null,
                        onTap: bg.path == null ? null : () => bg.set(null),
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
}
