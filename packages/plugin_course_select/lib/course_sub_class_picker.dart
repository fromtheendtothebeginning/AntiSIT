import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'course_select_text.dart';

/// 弹出父子教学班的子教学班选择层，返回每个类别各选一个的结果；取消返回 null。
Future<List<CourseSubClassChoice>?> showCourseSubClassPicker(
  BuildContext context, {
  required CourseOffer offer,
  required CourseSection section,
  List<CourseSubClassChoice> current = const [],
}) {
  return showModalBottomSheet<List<CourseSubClassChoice>>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) =>
        CourseSubClassPicker(offer: offer, section: section, current: current),
  );
}

class CourseSubClassPicker extends StatefulWidget {
  const CourseSubClassPicker({
    super.key,
    required this.offer,
    required this.section,
    this.current = const [],
  });

  final CourseOffer offer;
  final CourseSection section;
  final List<CourseSubClassChoice> current;

  @override
  State<CourseSubClassPicker> createState() => _CourseSubClassPickerState();
}

class _CourseSubClassPickerState extends State<CourseSubClassPicker> {
  List<CourseSubClassGroup> _groups = const [];
  final Map<String, String> _selected = {};
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final groups = await ApiClient.I.subClassGroups(
        widget.offer,
        widget.section,
      );
      if (!mounted) return;
      final selected = <String, String>{};
      for (final group in groups) {
        for (final previous in widget.current) {
          if (previous.xsdm == group.xsdm &&
              group.options.any((o) => o.jxbId == previous.jxbId)) {
            selected[group.xsdm] = previous.jxbId;
            break;
          }
        }
      }
      setState(() {
        _groups = groups;
        _selected
          ..clear()
          ..addAll(selected);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is ApiError ? e.message : '$e';
      });
    }
  }

  bool get _complete =>
      _groups.isNotEmpty &&
      _groups.every((g) => (_selected[g.xsdm] ?? '').isNotEmpty);

  void _confirm() {
    if (!_complete) return;
    final out = <CourseSubClassChoice>[];
    for (final group in _groups) {
      final picked = _selected[group.xsdm];
      for (final option in group.options) {
        if (option.jxbId == picked) {
          out.add(CourseSubClassChoice.fromOption(option));
          break;
        }
      }
    }
    Navigator.of(context).pop(out);
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.offer.name.isNotEmpty
        ? widget.offer.name
        : widget.offer.id;
    final sectionName = widget.section.name.isEmpty
        ? crs('offer.sectionFallback')
        : widget.section.name;
    final height = MediaQuery.of(context).size.height * 0.82;
    return SizedBox(
      height: height,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 6),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        crs('subclass.title'),
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: SemColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        crs('subclass.subtitle', [title, sectionName]),
                        style: TextStyle(
                          fontSize: 12,
                          color: SemColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: crs('common.cancel'),
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
              ],
            ),
          ),
          if (!_loading && _error == null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
              child: Text(
                crs('subclass.hint'),
                style: TextStyle(fontSize: 12, color: SemColors.textMuted),
              ),
            ),
          Expanded(child: _body()),
          if (!_loading && _error == null)
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: Text(crs('common.cancel')),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: FilledButton(
                        onPressed: _complete ? _confirm : null,
                        child: Text(crs('subclass.confirm')),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _body() {
    if (_loading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(height: 10),
            Text(
              crs('subclass.loading'),
              style: TextStyle(fontSize: 12, color: SemColors.textMuted),
            ),
          ],
        ),
      );
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                crs('subclass.loadFailed', [_error ?? '']),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: SemColors.danger),
              ),
              const SizedBox(height: 10),
              OutlinedButton(
                onPressed: _load,
                child: Text(crs('subclass.retry')),
              ),
            ],
          ),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
      children: [
        for (final group in _groups) ...[
          Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 4),
            child: Text(
              group.xsmc.trim().isEmpty
                  ? crs('subclass.groupFallback', [group.xsdm])
                  : group.xsmc,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: SemColors.textPrimary,
              ),
            ),
          ),
          for (final option in group.options) _optionTile(group, option),
        ],
      ],
    );
  }

  Widget _optionTile(CourseSubClassGroup group, CourseSubClassOption option) {
    final picked = _selected[group.xsdm] == option.jxbId;
    final detail = [
      if (option.teacher.isNotEmpty) option.teacher,
      if (option.time.isNotEmpty) option.time,
      if (option.location.isNotEmpty) option.location,
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Material(
        color: picked
            ? SemColors.accent.withValues(alpha: 0.08)
            : SemColors.neutralSoft,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => setState(() {
            _selected[group.xsdm] = option.jxbId;
          }),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  picked
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_off_rounded,
                  size: 18,
                  color: picked ? SemColors.accent : SemColors.textMuted,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        option.name.isNotEmpty
                            ? option.name
                            : (option.teacher.isNotEmpty
                                  ? option.teacher
                                  : option.jxbId),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: SemColors.textPrimary,
                        ),
                      ),
                      if (detail.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            detail,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: SemColors.textMuted,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
