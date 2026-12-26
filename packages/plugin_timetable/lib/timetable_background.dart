import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 课表自定义背景：本机图片路径 + 淡显程度（存 SharedPreferences 独立键，
/// 不进云端课表——本地文件路径同步出去没有意义）。
class TtBackground extends ChangeNotifier {
  TtBackground._();
  static final TtBackground I = TtBackground._();

  static const _kPath = 'tt_background_path';
  static const _kOpacity = 'tt_background_opacity';

  /// 默认淡显：照片垫在课表底下要浅到不干扰读课。
  static const double defaultOpacity = 0.16;
  static const double minOpacity = 0.05;
  static const double maxOpacity = 0.5;

  String? path;
  double opacity = defaultOpacity;
  bool loaded = false;

  /// 当前可见淡显程度：拖动只更新它，不通知整个 [TtBackground]，课表主体不重建。
  final ValueNotifier<double> opacityVisual = ValueNotifier<double>(
    defaultOpacity,
  );
  bool _opacityDirty = false;

  /// 供测试写入状态；正常流程走 [load] / [set]。
  @visibleForTesting
  void debugFill({String? path, double opacity = defaultOpacity}) {
    this.path = path;
    this.opacity = opacity;
    opacityVisual.value = opacity;
    _opacityDirty = false;
  }

  /// 从本地设置读取背景路径与淡显程度。
  Future<void> load() async {
    final sp = await SharedPreferences.getInstance();
    path = sp.getString(_kPath);
    opacity = sp.getDouble(_kOpacity) ?? defaultOpacity;
    opacityVisual.value = opacity;
    _opacityDirty = false;
    loaded = true;
    notifyListeners();
  }

  Future<void> _persist() async {
    final sp = await SharedPreferences.getInstance();
    if (path == null) {
      await sp.remove(_kPath);
    } else {
      await sp.setString(_kPath, path!);
    }
    await sp.setDouble(_kOpacity, opacity);
  }

  /// 设置背景图路径；换图 / 清除时删掉旧的本机副本，别攒一串相册拷贝。
  Future<void> set(String? newPath) async {
    if (newPath == path) return;
    final old = path;
    path = newPath;
    await _persist();
    notifyListeners();
    if (old != null && old != newPath) {
      try {
        final f = File(old);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
  }

  double _clampOpacity(double v) => v.clamp(minOpacity, maxOpacity);

  /// 直接提交淡显程度（滑块快速拖动请用 [previewOpacity] + [commitOpacity]）。
  Future<void> setOpacity(double v) async {
    opacity = _clampOpacity(v);
    opacityVisual.value = opacity;
    _opacityDirty = false;
    await _persistOpacity();
    notifyListeners();
  }

  /// 只改内存里的可见淡显值：只通知背景那一层，不写盘、不重建课表网格。
  void previewOpacity(double v) {
    final next = _clampOpacity(v);
    if ((opacity - next).abs() < 0.0001) return;
    opacity = next;
    _opacityDirty = true;
    opacityVisual.value = next;
  }

  /// 松手：把最终淡显值写盘一次。
  Future<void> commitOpacity() async {
    if (!_opacityDirty) return;
    _opacityDirty = false;
    await _persistOpacity();
  }

  Future<void> _persistOpacity() async {
    final sp = await SharedPreferences.getInstance();
    await sp.setDouble(_kOpacity, opacity);
  }

  /// 把图库里选中的图拷进应用目录（picker 给的是临时文件，随时会被清掉）。
  Future<String?> copyIntoAppDir(String pickedPath) async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final ext = pickedPath.contains('.')
          ? pickedPath.substring(pickedPath.lastIndexOf('.'))
          : '.jpg';
      final target = File(
        '${dir.path}/tt_background_${DateTime.now().millisecondsSinceEpoch}$ext',
      );
      await File(pickedPath).copy(target.path);
      return target.path;
    } catch (_) {
      return null; // 拷贝失败就没有背景，不影响课表本身
    }
  }
}
