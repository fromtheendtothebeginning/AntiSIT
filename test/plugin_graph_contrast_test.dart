import 'dart:math' as math;

import 'package:campus_core/campus_core.dart';
import 'package:campus_service/pages/plugin_manager_page.dart';
import 'package:campus_service/widgets/plugin_graph.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_theme_glass/plugin_theme_glass.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 深色模式下关系图看不清的回归：节点底色曾写成 card.withValues(alpha: 0.92) 被刷成近白，白底白字；这里用真实渲染颜色钉对比度。
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PluginRegistry.I = PluginRegistry(
      features: const [
        _Node('lib'),
        _Node('app', deps: ['lib']),
      ],
      themes: const [GlassTheme()],
    );
  });

  /// WCAG 对比度
  double contrast(Color a, Color b) {
    final la = a.computeLuminance();
    final lb = b.computeLuminance();
    final hi = math.max(la, lb);
    final lo = math.min(la, lb);
    return (hi + 0.05) / (lo + 0.05);
  }

  for (final dark in [true, false]) {
    final mode = dark ? '深色' : '浅色';

    testWidgets('$mode模式：节点文字在节点底色上读得清，且节点浮在画布上', (tester) async {
      SemColors.p = dark ? GlassPalette.dark : GlassPalette.light;
      addTearDown(() => SemColors.p = GlassPalette.light);
      tester.view.physicalSize = const Size(1080, 2600);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const MaterialApp(home: PluginManagerPage()));
      await tester.pumpAndSettle();

      // 画布（内凹的井）
      final canvasBox = tester.widget<Container>(
        find
            .ancestor(
              of: find.byType(PluginGraphView),
              matching: find.byType(Container),
            )
            .first,
      );
      final canvas = canvasBox.color!;

      Color checkLabel(String name) {
        final label = find.descendant(
          of: find.byType(PluginGraphView),
          matching: find.text(name),
        );
        final nodeText = tester.widget<Text>(label);
        final nodeBox = tester.widget<Container>(
          find.ancestor(of: label, matching: find.byType(Container)).first,
        );
        final fill = (nodeBox.decoration! as BoxDecoration).color!;
        final ink = Color.alphaBlend(nodeText.style!.color!, fill);
        expect(
          contrast(ink, fill),
          greaterThan(4.5),
          reason: '$mode：$name 文字与节点底色对比不足',
        );
        return fill;
      }

      final focus = checkLabel('插件app');
      final fill = checkLabel('插件lib');
      expect(contrast(focus, canvas), greaterThan(3), reason: '焦点与画布需明显区分');
      expect(contrast(focus, fill), greaterThan(3), reason: '焦点与相邻节点需明显区分');
      expect(
        fill.computeLuminance(),
        greaterThan(canvas.computeLuminance()),
        reason: '$mode：节点要浮在画布上',
      );
      if (dark) {
        expect(
          contrast(fill, canvas),
          greaterThan(1.15),
          reason: '深色下节点与画布几乎同色，就看不出节点边界了',
        );
      }
    });
  }
}

class _Node extends FeaturePlugin {
  const _Node(this.id, {this.deps = const []});

  @override
  final String id;
  final List<String> deps;

  @override
  String get name => '插件$id';
  @override
  String get description => '测试插件';
  @override
  List<String> get dependencies => deps;
}
