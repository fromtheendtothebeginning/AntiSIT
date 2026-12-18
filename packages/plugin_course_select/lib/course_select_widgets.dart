import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'course_select_text.dart';

/// 同一门课的教师选择器：多位教师时以胶囊标签点选。
class CourseTeacherPicker extends StatelessWidget {
  const CourseTeacherPicker({
    super.key,
    required this.teachers,
    required this.selected,
    required this.onSelected,
    this.allowAll = false,
  });

  final List<String> teachers;
  final String selected;
  final ValueChanged<String> onSelected;

  /// 是否在最前面提供“全部”选项（选中时回调空字符串）。
  final bool allowAll;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            crs('offer.teacherLabel'),
            style: TextStyle(fontSize: 12, color: SemColors.textMuted),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              if (allowAll)
                ChoiceChip(
                  label: Text(crs('offer.allTeachers')),
                  selected: selected.isEmpty,
                  onSelected: (_) => onSelected(''),
                  labelStyle: const TextStyle(fontSize: 12),
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              for (final name in teachers)
                ChoiceChip(
                  label: Text(
                    name.isEmpty ? crs('offer.teacherUnknown') : name,
                  ),
                  selected: name == selected,
                  onSelected: (_) => onSelected(name),
                  labelStyle: const TextStyle(fontSize: 12),
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
            ],
          ),
        ],
      ),
    );
  }
}
