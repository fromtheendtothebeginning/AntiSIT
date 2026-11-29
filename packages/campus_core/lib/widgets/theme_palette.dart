import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 底部主导航栏的成分配色。
///
/// 以前的底栏直接复用 `navSolid` / `thumb` / `border` / `textMuted`，还硬编码了
/// `Colors.white.withValues(alpha: 0.16 / 0.25)` 两档高光。那套令牌是给「玻璃卡面」
/// 设计的（深色下就是一层半透明白），压到导航栏上会变成浅灰底 + 浅灰字，
/// 深色模式里前后景对比只剩 1~2:1，字基本读不出来。
///
/// 导航栏单独一套「面 / 滑块 / 描边 / 字色」：深浅两档各按自己的底配，
/// 面上任意位置（含顶部高光与选中滑块）与字色的对比度都不低于 4.5:1。
class NavSkin {
  const NavSkin({
    required this.face,
    required this.faceTop,
    required this.thumb,
    required this.thumbTop,
    required this.border,
    required this.thumbBorder,
    required this.inkActive,
    required this.inkIdle,
  });

  final Color face; // 面底（压在页面内容上的那层）。
  final Color faceTop; // 面上沿高光（只铺上半段）。
  final Color thumb; // 选中滑块底。
  final Color thumbTop; // 滑块上沿高光。
  final Color border; // 面描边。
  final Color thumbBorder; // 滑块描边。
  final Color inkActive; // 选中项的图标 / 文字。
  final Color inkIdle; // 未选中项的图标 / 文字。

  /// 按 [opacity] 缩放「面 / 滑块 / 描边」的 alpha（字色不动）。
  ///
  /// 底栏可选「更透一点」：只有面与块变透、字保持原样，才不会调低不透明度就把
  /// 未选中项一起调没。0.3 是下限（再透，压在浅色课格上就分不清面在哪）；
  /// 1.0 = 原样（与色板完全一致）。
  NavSkin withOpacity(double opacity) {
    final a = opacity.clamp(0.30, 1.0);
    if ((a - 1).abs() < 0.0001) return this;
    Color f(Color c) => c.withValues(alpha: c.a * a);
    // 顶部高光是不透明合成色（本意就是「压在上面那一层」），按同一比例淡出，
    // 否则面变透了、顶上那条仍然实心，看起来像一条亮边。
    Color top(Color c) => Color.lerp(
      c.withValues(alpha: 1),
      face,
      a,
    )!.withValues(alpha: c.a * a);
    return NavSkin(
      face: f(face),
      faceTop: top(faceTop),
      thumb: f(thumb),
      thumbTop: f(thumbTop),
      border: f(border),
      thumbBorder: f(thumbBorder),
      inkActive: inkActive,
      inkIdle: inkIdle,
    );
  }

  /// 两档之间按 [t] 插值（「外观」滑块拖动时的实时预览用）。
  static NavSkin lerp(NavSkin a, NavSkin b, double t) {
    if (t <= 0) return a;
    if (t >= 1) return b;
    Color m(Color x, Color y) => Color.lerp(x, y, t)!;
    return NavSkin(
      face: m(a.face, b.face),
      faceTop: m(a.faceTop, b.faceTop),
      thumb: m(a.thumb, b.thumb),
      thumbTop: m(a.thumbTop, b.thumbTop),
      border: m(a.border, b.border),
      thumbBorder: m(a.thumbBorder, b.thumbBorder),
      inkActive: m(a.inkActive, b.inkActive),
      inkIdle: m(a.inkIdle, b.inkIdle),
    );
  }
}

/// 液态玻璃色板：浅色 = 晨光玻璃（#E3E9F2 底 + 白 55% 玻璃面），深色 = 夜景色（#0B1322 底 + 白 8% 玻璃面）。
/// 强调双色分工：钢蓝（链接 / 激活）+ 香槟金（主 CTA / 关键数字 / 警告语义）。
class GlassPalette {
  const GlassPalette({
    required this.isDark,
    required this.bg,
    required this.card,
    required this.cardElevated,
    required this.navPill,
    required this.navSolid,
    required this.nav,
    required this.menuBg,
    required this.border,
    required this.borderStrong,
    required this.inputFill,
    required this.stripe,
    required this.thumb,
    required this.overlay,
    required this.shadow,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.accent,
    required this.accentSoft,
    required this.accentStrong,
    required this.gold,
    required this.goldSoft,
    required this.success,
    required this.successSoft,
    required this.danger,
    required this.dangerSoft,
  });

  final bool isDark;
  final Color bg; // 页面底色。
  final Color card; // 玻璃卡面。
  final Color cardElevated; // 次级玻璃面（嵌套控件底）。
  final Color navPill; // 周切换 / 日切换那类小胶囊条的底色。
  final Color navSolid; // 底部主导航栏底色：比 navPill 再实一档，压在课表格子上也不糊。
  final NavSkin nav; // 底部主导航栏成分配色（面 / 滑块 / 描边 / 字色）。
  final Color menuBg; // 弹窗 / 菜单近实底。
  final Color border; // 玻璃描边。
  final Color borderStrong; // 输入框 / 独立控件描边。
  final Color inputFill; // 输入框填充。
  final Color stripe; // 条带 / 分组底。
  final Color thumb; // 滑块 Tab 的滑动 thumb 面。
  final Color overlay; // 弹窗遮罩。
  final Color shadow; // 卡片外投影色。
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color accent; // 月光钢蓝。
  final Color accentSoft;
  final Color accentStrong;
  final Color gold; // 香槟金（唯一强调色）。
  final Color goldSoft;
  final Color success;
  final Color successSoft;
  final Color danger;
  final Color dangerSoft;

  static const light = GlassPalette(
    isDark: false,
    bg: Color(0xFFE3E9F2),
    card: Color(0x8CFFFFFF), // 白 55%
    cardElevated: Color(0x66FFFFFF), // 白 40%
    navPill: Color(0xC7FFFFFF), // 白 78%（周切换胶囊条）
    navSolid: Color(0xF0FFFFFF), // 白 94%（底部主导航栏：压在课格子上文字也清晰）
    nav: NavSkin(
      face: Color(0xF0FFFFFF), // 白 94%
      faceTop: Color(0xF2FFFFFF), // 顶部再亮一档
      thumb: Color(0xD9FFFFFF), // 白 85%
      thumbTop: Color(0xE3FFFFFF),
      border: Color(0xB3FFFFFF), // 白 70%
      thumbBorder: Color(0x4216233A), // 淡墨线：白滑块压在白面上靠它分界
      inkActive: Color(0xFF3E639B), // 与 accent 一致
      inkIdle: Color(0xAD16233A), // ink 68%，浅底上也够 4.5:1
    ),
    menuBg: Color(0xF7FFFFFF), // 白 97%
    border: Color(0xB3FFFFFF), // 白 70%
    borderStrong: Color(0xF2FFFFFF), // 白 95%
    inputFill: Color(0xB8FFFFFF), // 白 72%
    stripe: Color(0x0A0B1322), // #0B1322 4%
    thumb: Color(0xD9FFFFFF), // 白 85%
    overlay: Color(0x590B1322), // 35%
    shadow: Color(0x1F030712), // 12%
    textPrimary: Color(0xFF16233A),
    textSecondary: Color(0xBF16233A), // 75%
    textMuted: Color(0x8516233A), // 52%
    accent: Color(0xFF3E639B),
    accentSoft: Color(0x1A3E639B), // 10%
    accentStrong: Color(0x293E639B), // 16%
    gold: Color(0xFF8A6420), // 浅色下加深保证对比
    goldSoft: Color(0x38E4B863), // 22%
    success: Color(0xFF1E7F46),
    successSoft: Color(0x2934C759), // 16%
    danger: Color(0xFFC3372B),
    dangerSoft: Color(0x1FFF3B30), // 12%
  );

  static const dark = GlassPalette(
    isDark: true,
    bg: Color(0xFF0B1322),
    card: Color(0x14FFFFFF), // 白 8%
    cardElevated: Color(0x0FFFFFFF), // 白 6%
    navPill: Color(0x47FFFFFF), // 白 28%（周切换胶囊条）
    navSolid: Color(0x85FFFFFF), // 白 52%（底部主导航栏：深色下也压得住课格子）
    // ⚠️ 底栏不能用上面那套「白面积半透明」令牌：深色页面底本身就是深蓝，
    // 再铺一层白半透明的面 + 灰字，字与面的对比只剩 1.0~2.5:1，白字读不成。
    // 这里换成「深色面 + 亮字」：面是墨底 94% + 顶部高光，选中项用提亮的冷蓝，未选中用白 72%。
    nav: NavSkin(
      face: Color(0xF00B1322), // 墨底 94%
      faceTop: Color(0xFF252C39), // 顶部高光（已合成，是不透明色）
      thumb: Color(0x1AFFFFFF), // 白 10%
      thumbTop: Color(0x33FFFFFF), // 白 20%
      border: Color(0x26FFFFFF), // 白 15%
      thumbBorder: Color(0x4DFFFFFF), // 白 30%
      inkActive: Color(0xFFC6DAF2), // 提亮的钢蓝：比 accent 亮两档，压在滑块上也 ≥4.5:1
      inkIdle: Color(0xB8FFFFFF), // 白 72%
    ),
    menuBg: Color(0xF5111A2B), // #111A2B 96%
    border: Color(0x26FFFFFF), // 白 15%
    borderStrong: Color(0x52FFFFFF), // 白 32%
    inputFill: Color(0x29FFFFFF), // 白 16%
    stripe: Color(0x0DFFFFFF), // 白 5%
    thumb: Color(0x29FFFFFF), // 白 16%
    overlay: Color(0x99030712), // 60%
    shadow: Color(0x73030712), // 45%
    textPrimary: Color(0xF2FFFFFF), // 白 95%
    textSecondary: Color(0x9EFFFFFF), // 白 62%
    textMuted: Color(0x6BFFFFFF), // 白 42%
    accent: Color(0xFF93B1D4),
    accentSoft: Color(0x1F93B1D4), // 12%
    accentStrong: Color(0x3393B1D4), // 20%
    gold: Color(0xFFE4B863),
    goldSoft: Color(0x24E4B863), // 14%
    success: Color(0xFF3DDC97),
    successSoft: Color(0x293DDC97), // 16%
    danger: Color(0xFFFF6B5E),
    dangerSoft: Color(0x24FF5A4A), // 14%
  );

  /// 两套色板按 [t] 线性插值（0 = [a] 原样、1 = [b] 原样）；`isDark` 取更近的那一档。
  /// 拖动「外观」滑块时整站配色靠它渐变，每个令牌（含 alpha）都 `Color.lerp`。
  static GlassPalette lerp(GlassPalette a, GlassPalette b, double t) {
    if (t <= 0) return a;
    if (t >= 1) return b;
    Color mix(Color x, Color y) => Color.lerp(x, y, t)!;
    return GlassPalette(
      isDark: t >= 0.5 ? b.isDark : a.isDark,
      bg: mix(a.bg, b.bg),
      card: mix(a.card, b.card),
      cardElevated: mix(a.cardElevated, b.cardElevated),
      navPill: mix(a.navPill, b.navPill),
      navSolid: mix(a.navSolid, b.navSolid),
      nav: NavSkin.lerp(a.nav, b.nav, t),
      menuBg: mix(a.menuBg, b.menuBg),
      border: mix(a.border, b.border),
      borderStrong: mix(a.borderStrong, b.borderStrong),
      inputFill: mix(a.inputFill, b.inputFill),
      stripe: mix(a.stripe, b.stripe),
      thumb: mix(a.thumb, b.thumb),
      overlay: mix(a.overlay, b.overlay),
      shadow: mix(a.shadow, b.shadow),
      textPrimary: mix(a.textPrimary, b.textPrimary),
      textSecondary: mix(a.textSecondary, b.textSecondary),
      textMuted: mix(a.textMuted, b.textMuted),
      accent: mix(a.accent, b.accent),
      accentSoft: mix(a.accentSoft, b.accentSoft),
      accentStrong: mix(a.accentStrong, b.accentStrong),
      gold: mix(a.gold, b.gold),
      goldSoft: mix(a.goldSoft, b.goldSoft),
      success: mix(a.success, b.success),
      successSoft: mix(a.successSoft, b.successSoft),
      danger: mix(a.danger, b.danger),
      dangerSoft: mix(a.dangerSoft, b.dangerSoft),
    );
  }

  /// 由「底色 + 面底 + 强调色」派生整套令牌，非玻璃主题用它构造。
  factory GlassPalette.flat({
    required bool isDark,
    required Color bg,
    required Color surface,
    required Color accent,
    required Color gold,
    required Color success,
    required Color danger,
    required Color text,
  }) {
    Color soft(Color c, double a) => c.withValues(alpha: a);
    const ink = Color(0xFF0B1322); // 遮罩 / 投影的中性基色（浅色下当墨色用）。
    return GlassPalette(
      isDark: isDark,
      bg: bg,
      card: surface,
      cardElevated: isDark ? soft(Colors.white, 0.06) : soft(ink, 0.03),
      navPill: surface,
      navSolid: surface,
      // 非玻璃主题的面是实底，导航栏就在同色面上做「滑块 + 描边」，不再叠半透明层。
      nav: NavSkin(
        face: surface,
        faceTop: isDark
            ? Color.alphaBlend(soft(Colors.white, 0.10), surface)
            : surface,
        thumb: isDark ? soft(Colors.white, 0.10) : soft(ink, 0.04),
        thumbTop: isDark ? soft(Colors.white, 0.16) : soft(ink, 0.02),
        border: isDark ? soft(Colors.white, 0.15) : soft(ink, 0.10),
        thumbBorder: isDark ? soft(Colors.white, 0.30) : soft(ink, 0.18),
        inkActive: accent,
        inkIdle: soft(text, isDark ? 0.78 : 0.68),
      ),
      menuBg: surface,
      border: isDark ? soft(Colors.white, 0.12) : soft(ink, 0.12),
      borderStrong: isDark ? soft(Colors.white, 0.26) : soft(ink, 0.26),
      inputFill: isDark ? soft(Colors.white, 0.08) : soft(ink, 0.04),
      stripe: isDark ? soft(Colors.white, 0.05) : soft(ink, 0.04),
      thumb: isDark ? soft(Colors.white, 0.18) : Colors.white,
      overlay: soft(ink, isDark ? 0.60 : 0.35),
      shadow: soft(ink, isDark ? 0.45 : 0.12),
      textPrimary: text,
      textSecondary: soft(text, 0.75),
      textMuted: soft(text, 0.52),
      accent: accent,
      accentSoft: soft(accent, 0.10),
      accentStrong: soft(accent, 0.16),
      gold: gold,
      goldSoft: soft(gold, 0.18),
      success: success,
      successSoft: soft(success, 0.14),
      danger: danger,
      dangerSoft: soft(danger, 0.12),
    );
  }
}

/// 场景光斑：圆心、半径、颜色。玻璃主题的「折射感」来自这些光斑透出玻璃面。
class GlassWell {
  const GlassWell(this.center, this.radius, this.color);

  final Alignment center;
  final double radius;
  final Color color;
}

/// 液态玻璃的默认光井（复刻 anticlass body::before 场景光井）。
const kGlassWellsLight = <GlassWell>[
  GlassWell(Alignment(0.7, -0.84), 1.6, Color(0x807C9CC4)),
  GlassWell(Alignment(-0.84, 0.84), 1.4, Color(0x47E4B863)),
  GlassWell(Alignment(-0.1, -0.2), 1.3, Color(0x2933517A)),
];

const kGlassWellsDark = <GlassWell>[
  GlassWell(Alignment(0.7, -0.84), 1.6, Color(0x477C9CC4)),
  GlassWell(Alignment(-0.84, 0.84), 1.4, Color(0x5933517A)),
  GlassWell(Alignment(0.1, -0.1), 1.3, Color(0x1AE4B863)),
];

/// 语义色入口：取值随 [SemColors.p] 当前色板变化，由 CampusApp 在每次构建时按主题模式写入。
class SemColors {
  static GlassPalette _p = GlassPalette.light;

  /// 当前色板。
  static GlassPalette get p => _p;

  static set p(GlassPalette value) {
    if (identical(_p, value)) return;
    _p = value;
    palette.value = value;
  }

  /// 色板变化通知：只在 [p] 真的换成另一个对象时触发（拓展 WebView 页跟着切主题）。
  static final ValueNotifier<GlassPalette> palette =
      ValueNotifier<GlassPalette>(_p);

  static bool get isDark => p.isDark;
  static Color get accent => p.accent;
  static Color get accentSoft => p.accentSoft;
  static Color get accentStrong => p.accentStrong;
  static Color get success => p.success;
  static Color get successSoft => p.successSoft;
  static Color get danger => p.danger;
  static Color get dangerSoft => p.dangerSoft;
  static Color get warning => p.gold; // 待办 / 警告 = 香槟金。
  static Color get info => p.accent; // 信息 = 钢蓝。
  static Color get infoSoft => p.accentSoft;
  static Color get neutralSoft => p.cardElevated;
  static Color get border => p.border;
  static Color get textPrimary => p.textPrimary;
  static Color get textSecondary => p.textSecondary;
  static Color get textMuted => p.textMuted;
  static Color get bg => p.bg;
  static Color get card => p.card;
  static Color get cardElevated => p.cardElevated;
  static Color get navPill => p.navPill;
  static Color get navSolid => p.navSolid;
  static NavSkin get nav => p.nav;
  static Color get menuBg => p.menuBg;
  static Color get borderStrong => p.borderStrong;
  static Color get inputFill => p.inputFill;
  static Color get stripe => p.stripe;
  static Color get thumb => p.thumb;
  static Color get overlay => p.overlay;
  static Color get shadow => p.shadow;
}

/// 当前正在用的场景光斑（[GlassBackground] 每次构建时写入），页面转场垫底复用同一份。
class GlassScene {
  GlassScene._();

  static List<GlassWell>? wells;
}

/// 只画场景底的一半（底色 + 光斑），给 [GlassBackground] 和「转场垫底」共用。
///
/// 一帧一张图：底色 + 光斑全部用 [CustomPaint] 画，而不是叠若干 DecoratedBox。
/// 转场垫底会同时存在好几份（每层路由一份），光斑又是每帧都要重画的大面积径向
/// 渐变——合成起来的图层越多，转场越容易掉帧（issue #20）。
class GlassScenePaint extends StatelessWidget {
  const GlassScenePaint({super.key, this.wells});

  final List<GlassWell>? wells;

  @override
  Widget build(BuildContext context) {
    final dark = SemColors.isDark;
    final spots = wells ?? (dark ? kGlassWellsDark : kGlassWellsLight);
    return CustomPaint(
      painter: _ScenePainter(bg: SemColors.bg, spots: spots),
      // 放进 Stack / Positioned.fill 时由外层决定尺寸。
      size: Size.infinite,
    );
  }
}

/// 场景底绘制：先铺底色，再按 GlassWell 的圆心 / 半径画径向渐变。
class _ScenePainter extends CustomPainter {
  const _ScenePainter({required this.bg, required this.spots});

  final Color bg;
  final List<GlassWell> spots;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas.drawRect(Offset.zero & size, Paint()..color = bg);
    for (final w in spots) {
      // 圆心是 [-1, 1] 归一化坐标，半径是相对短边的倍数（与 RadialGradient 同口径）。
      final center = Offset(
        (w.center.x + 1) / 2 * size.width,
        (w.center.y + 1) / 2 * size.height,
      );
      final radius = w.radius * size.shortestSide;
      if (radius <= 0) continue;
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [w.color, w.color.withValues(alpha: 0)],
            stops: const [0, 0.62],
          ).createShader(Rect.fromCircle(center: center, radius: radius)),
      );
    }
  }

  @override
  bool shouldRepaint(_ScenePainter old) =>
      old.bg != bg || !identical(old.spots, spots);
}

/// 全局场景底：底色 + 若干柔和光源光斑；不传 [wells] 就用液态玻璃的默认光井。
class GlassBackground extends StatelessWidget {
  const GlassBackground({super.key, required this.child, this.wells});

  final Widget child;
  final List<GlassWell>? wells;

  @override
  Widget build(BuildContext context) {
    final dark = SemColors.isDark;
    // 记下当前光斑：转场垫底要复用同一份，撤掉时才不会跳。
    GlassScene.wells = wells;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
        systemNavigationBarIconBrightness: dark
            ? Brightness.light
            : Brightness.dark,
      ),
      child: Stack(
        children: [
          Positioned.fill(child: GlassScenePaint(wells: wells)),
          child,
        ],
      ),
    );
  }
}
