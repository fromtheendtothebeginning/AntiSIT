import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import 'theme_palette.dart';

/// 底栏条目：普通态 / 激活态图标 + 标签。
class GlassNavBarItem {
  const GlassNavBarItem(this.icon, this.activeIcon, this.label);

  final IconData icon;
  final IconData activeIcon;
  final String label;
}

/// 导航栏动态模糊的强度：随「导航栏不透明度」变化——越透模糊越强，
/// 让从底下穿过的内容始终是柔焦；默认 100% 时保留一层轻模糊。
@visibleForTesting
double glassNavBlurSigma(double opacity) {
  final t = ((opacity - 0.30) / 0.70).clamp(0.0, 1.0).toDouble();
  return 18.0 - 8.0 * t; // 30% → 18，100% → 10
}

/// 液态玻璃底栏：thumb 可拖拽、带动量回弹；页面横滑时由外壳通过 [dragPosition] 驱动同一位置。
///
/// 配色全部来自 [NavSkin]（面 / 滑块 / 描边 / 字色各一份）：底栏压在整页内容上，
/// 深色模式下页面底是深蓝，不能沿用卡片那套「白半透明面 + 灰字」的令牌。
class GlassNavBar extends StatefulWidget {
  const GlassNavBar({
    super.key,
    required this.items,
    required this.index,
    required this.onChanged,
    this.dragPosition,
    this.position,
  });

  final List<GlassNavBarItem> items;
  final int index;
  final ValueChanged<int> onChanged;

  /// 页面区域横滑时外壳给的连续位置（单位 = 格）；非 null（拖动中）滑块跟手，置回 null 后弹到落点。
  final ValueListenable<double?>? dragPosition;

  /// 把「当前连续位置」写出来（每帧都写）：页面照着它位移，就能与滑块共用同一套弹簧。
  final ValueNotifier<double>? position;

  @override
  State<GlassNavBar> createState() => _GlassNavBarState();
}

class _GlassNavBarState extends State<GlassNavBar>
    with SingleTickerProviderStateMixin {
  // unbounded：set value 不被默认 [0,1] 钳制，拖拽边界由自身 clamp 管理。
  late final AnimationController _ctrl = AnimationController.unbounded(
    vsync: this,
    duration: const Duration(milliseconds: 600),
  )..value = widget.index.toDouble();
  int _target = -1;
  double? _blurSigma;

  /// 选中项只在跨过半格时变化：单独通知文字/图标，不跟着每个弹簧 tick 重建整排。
  final ValueNotifier<int> _visual = ValueNotifier<int>(0);

  /// 底栏位置是否在变化（弹簧、点击落位、页面横滑跟手）。
  /// 移动期间不做实时背景采样，停稳后才恢复 BackdropFilter。
  final ValueNotifier<bool> _moving = ValueNotifier<bool>(false);
  ImageFilter? _blurFilter;

  /// 欠阻尼弹簧：轻微过冲的回弹手感。
  static final _spring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 220,
    ratio: 0.75,
  );

  /// 弹到目标格（可带初速度）。
  void _springTo(double target, [double velocity = 0]) {
    _target = target.round();
    _ctrl.animateWith(SpringSimulation(_spring, _ctrl.value, target, velocity));
    _syncMoving();
  }

  void _publish() {
    widget.position?.value = _ctrl.value;
    final n = widget.items.length;
    if (n > 0) {
      final pos = (widget.dragPosition?.value ?? _ctrl.value).clamp(
        0.0,
        (n - 1).toDouble(),
      );
      final visual = pos.round().clamp(0, n - 1);
      if (_visual.value != visual) _visual.value = visual;
    }
    _syncMoving();
  }

  void _syncMoving() {
    final moving = _ctrl.isAnimating || widget.dragPosition?.value != null;
    if (_moving.value != moving) _moving.value = moving;
  }

  void _onStatus(AnimationStatus _) => _syncMoving();

  /// 复用同一强度的 [ImageFilter]：页面重建时不重复构造模糊滤镜。
  ImageFilter _navBlur(double opacity) {
    final sigma = glassNavBlurSigma(opacity);
    if (_blurFilter == null || _blurSigma != sigma) {
      _blurSigma = sigma;
      _blurFilter = ImageFilter.blur(sigmaX: sigma, sigmaY: sigma);
    }
    return _blurFilter!;
  }

  @override
  void initState() {
    super.initState();
    _visual.value = widget.index.clamp(0, widget.items.length - 1);
    widget.dragPosition?.addListener(_onExternalDrag);
    _ctrl.addListener(_publish); // 所有位置变化都经过 _ctrl：弹簧、跟手、外部驱动
    _ctrl.addStatusListener(_onStatus);
    _publish();
  }

  /// 外壳在页面区域拖动：非 null → 滑块跟手；置回 null（松手）→ 从当前位置弹到落点。
  void _onExternalDrag() {
    final v = widget.dragPosition!.value;
    if (v == null) {
      _springTo(widget.index.toDouble());
    } else {
      _ctrl.value = v.clamp(0.0, (widget.items.length - 1).toDouble());
    }
    _syncMoving();
  }

  @override
  void didUpdateWidget(covariant GlassNavBar old) {
    super.didUpdateWidget(old);
    // 页面区域拖动中位置由外壳给，别在这儿再弹一次（会跟手指打架）。
    if (widget.dragPosition?.value != null) return;
    if (old.index != widget.index && widget.index != _target) {
      _springTo(widget.index.toDouble());
    }
  }

  @override
  void dispose() {
    widget.dragPosition?.removeListener(_onExternalDrag);
    _ctrl.removeListener(_publish);
    _ctrl.removeStatusListener(_onStatus);
    _ctrl.dispose();
    _visual.dispose();
    _moving.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.items.length;
    // 色板 + 不透明度都要跟着变：换主题 / 切深浅色 / 拖不透明度滑块都重建。
    return ListenableBuilder(
      listenable: Listenable.merge([
        SemColors.palette,
        AppState.I,
        AppState.I.navOpacityVisual,
      ]),
      builder: (context, _) {
        final palette = SemColors.p;
        // 用户可调的不透明度（0.30–1.00）只淡「面 / 滑块 / 描边」，字色保持原样。
        final opacity = AppState.I.navOpacity;
        final skin = palette.nav.withOpacity(opacity);
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
            child: Container(
              height: 66,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(22),
                // 投影留在玻璃外面：里面那层交给 ClipRRect 裁圆，裁完就画不出外投影。
                boxShadow: [
                  BoxShadow(
                    color: SemColors.shadow,
                    offset: const Offset(0, 8),
                    blurRadius: 24,
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(22),
                // 动态模糊裁在胶囊里：仅停稳时对后方内容实时采样；点按、拖动、
                // 页面横滑期间胶囊在动，改用同一皮肤的普通渐变面，避免每帧
                // 重采样整块背景。滤镜仍按强度缓存。
                child: ValueListenableBuilder<bool>(
                  valueListenable: _moving,
                  builder: (context, moving, _) {
                    final face = _face(skin, n);
                    if (moving) return face;
                    return BackdropFilter(
                      filter: _navBlur(opacity),
                      child: face,
                    );
                  },
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// 玻璃面：面 / 滑块 / 描边 / 字色都取 [NavSkin]，深浅两档各自配好，不在代码里硬编码高光。
  Widget _face(NavSkin skin, int n) => Container(
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(22),
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [skin.faceTop, skin.face],
        stops: const [0, 0.5],
      ),
      border: Border.all(color: skin.border),
    ),
    child: LayoutBuilder(
      builder: (context, cons) {
        final segW = cons.maxWidth / n;
        final drag = widget.dragPosition;
        return Stack(
          children: [
            // 只有滑块跟着弹簧/手指走；文字与图标不参与每帧重建。
            AnimatedBuilder(
              animation: drag == null ? _ctrl : Listenable.merge([_ctrl, drag]),
              builder: (context, _) {
                final pos = (drag?.value ?? _ctrl.value).clamp(
                  0.0,
                  (n - 1).toDouble(),
                );
                return Positioned(
                  left: pos * segW,
                  width: segW,
                  // 高度交给容器内区（66 − 边框 − 内边距），写死会超出被 Stack 裁掉。
                  top: 0,
                  bottom: 0,
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [skin.thumbTop, skin.thumb],
                      ),
                      border: Border.all(color: skin.thumbBorder),
                      boxShadow: [
                        BoxShadow(
                          color: SemColors.shadow,
                          offset: const Offset(0, 2),
                          blurRadius: 8,
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
            ValueListenableBuilder<int>(
              valueListenable: _visual,
              builder: (context, visual, _) => Row(
                children: [
                  for (var i = 0; i < n; i++)
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          if (i != widget.index) {
                            _springTo(i.toDouble());
                            HapticFeedback.selectionClick();
                            widget.onChanged(i);
                          }
                        },
                        onHorizontalDragStart: (_) {
                          _ctrl.stop();
                          _syncMoving();
                        },
                        onHorizontalDragUpdate: (d) =>
                            _ctrl.value = (_ctrl.value + d.primaryDelta! / segW)
                                .clamp(0.0, (n - 1).toDouble()),
                        onHorizontalDragEnd: (d) {
                          // 速度按「段/秒」，并先饱和，避免估计值爆炸。
                          final v = (d.velocity.pixelsPerSecond.dx / segW)
                              .clamp(-8.0, 8.0);
                          // 慢速拖拽就近落段；快速甩动（flick）借动量多滑 1 段。
                          var target = _ctrl.value.round().clamp(0, n - 1);
                          final next = target + (v > 0 ? 1 : -1);
                          if (v.abs() >= 5.0 && next >= 0 && next <= n - 1) {
                            target = next;
                          }
                          _springTo(target.toDouble(), v);
                          if (target != widget.index) {
                            HapticFeedback.selectionClick();
                            widget.onChanged(target);
                          }
                        },
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              widget.items[i].icon,
                              size: 22,
                              color: i == visual
                                  ? skin.inkActive
                                  : skin.inkIdle,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              widget.items[i].label,
                              maxLines: 1,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: i == visual
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: i == visual
                                    ? skin.inkActive
                                    : skin.inkIdle,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );
}
