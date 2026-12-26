import 'package:flutter/material.dart';
import 'package:campus_core/campus_core.dart';

/// 已结束的课 / 日程的淡化比例（与历史视觉一致）。
const double kTimetableDimOpacity = 0.55;

/// 把「整块再乘 0.55 透明度」预先合成成不透明底色，省去逐条 Opacity 的离屏合成层。
Color ttDimBackground(Color background, [Color? under]) => Color.alphaBlend(
  background.withValues(alpha: background.a * kTimetableDimOpacity),
  under ?? SemColors.bg,
);

/// 前景色先按原样压在 [backdrop] 上，再按 0.55 淡到 [under]（默认页面底色）里。
/// 结果是不透明色，直接交给文字 / 描边使用，画出来与整块半透明一致。
Color ttDimColor(Color color, Color backdrop, {Color? under}) {
  final composite = Color.alphaBlend(color, backdrop);
  return Color.alphaBlend(
    composite.withValues(alpha: composite.a * kTimetableDimOpacity),
    under ?? SemColors.bg,
  );
}

/// 默认 AppCard 未淡化前的实际卡面观感（供卡内控件的预合成做背景）。
Color ttRawCardSurface() {
  final base = Color.alphaBlend(SemColors.card, SemColors.bg);
  return Color.alphaBlend(
    base.withValues(alpha: appCardSurfaceOpacity),
    SemColors.bg,
  );
}
