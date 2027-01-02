import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 不提供 page 的技巧直接定位到贡献它的底栏页。
class UsageTip {
  const UsageTip(this.id, this.icon, this.title, this.detail, {this.page});
  final String id;
  final IconData icon;
  final String title;
  final String detail;
  final WidgetBuilder? page;
}

/// 已提示和已掌握分开记录，自动展示不计入学习进度。
class TipProgress extends ChangeNotifier {
  static final instance = TipProgress();
  static const _key = 'usage_tips_v1';
  SharedPreferences? _prefs;
  final _flags = <String>{};
  bool _claimed = false;
  bool get enabled => !_flags.contains('off');
  bool learned(String id) => _flags.contains('done/$id');
  bool eligible(String id) =>
      enabled && !learned(id) && !_flags.contains('seen/$id');

  void load(SharedPreferences prefs) {
    _prefs = prefs;
    _flags
      ..clear()
      ..addAll(prefs.getStringList(_key) ?? const []);
  }

  bool claim(String id) {
    if (_prefs == null || _claimed || !eligible(id)) return false;
    _claimed = true;
    seen(id);
    return true;
  }

  void seen(String id) {
    if (_flags.add('seen/$id')) _save();
  }

  void learn(String id) {
    if (_flags.add('done/$id')) _save();
  }

  void setEnabled(bool value) {
    if (value) {
      _flags.remove('off');
    } else {
      _flags.add('off');
    }
    _save();
  }

  void reset() {
    _flags.removeWhere((flag) => flag != 'off');
    _claimed = false;
    _save();
  }

  void _save() {
    unawaited(
      _prefs
          ?.setStringList(_key, _flags.toList())
          .catchError((Object _) => false),
    );
    notifyListeners();
  }
}

/// 等页面转场结束再领取额度，预建的相邻底栏页不消费提示。
class TipAnchor extends StatefulWidget {
  const TipAnchor({
    super.key,
    required this.id,
    required this.message,
    required this.child,
    this.active = true,
    this.below = true,
  });
  final String id;
  final String message;
  final Widget child;
  final bool active;
  final bool below;
  @override
  State<TipAnchor> createState() => _TipAnchorState();
}

class _TipAnchorState extends State<TipAnchor> {
  final _key = GlobalKey<TooltipState>();
  Timer? _timer;
  bool _visible = false;
  bool _active = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(TipAnchor oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final active =
        widget.active &&
        TickerMode.of(context) &&
        ModalRoute.isCurrentOf(context) == true;
    if (active == _active) return;
    _active = active;
    _timer?.cancel();
    _visible = false;
    if (!active) return;
    _timer = Timer(const Duration(milliseconds: 650), () {
      if (!TipProgress.instance.claim(widget.id)) return;
      setState(() => _visible = true);
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _key.currentState?.ensureTooltipVisible(),
      );
      _timer = Timer(
        const Duration(seconds: 6),
        () => setState(() => _visible = false),
      );
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => !_visible
      ? widget.child
      : Tooltip(
          key: _key,
          message: widget.message,
          preferBelow: widget.below,
          triggerMode: TooltipTriggerMode.manual,
          ignorePointer: true,
          margin: const EdgeInsets.symmetric(horizontal: 12),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.inverseSurface,
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: TextStyle(
            color: Theme.of(context).colorScheme.onInverseSurface,
            fontSize: 14,
          ),
          child: widget.child,
        );
}
