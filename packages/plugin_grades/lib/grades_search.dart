import 'package:campus_core/campus_core.dart';

import 'grades_text.dart';

typedef GradesLoader =
    Future<Map<String, dynamic>> Function({
      String? xnm,
      String? xqm,
      required bool force,
    });

/// 成绩查询的本地搜索与筛选。只读取成绩行里已有的字段，不发起请求。

String _text(Object? v) => '${v ?? ''}'.trim();

/// 学期码 → 展示名（接口返回 1/2 序号，旧版网站学期码 3/12/16 也兼容）。
String gradeTermName(String? raw) => switch (_text(raw)) {
  '1' || '3' => gr('term.first'),
  '2' || '12' => gr('term.second'),
  '16' => gr('term.short'),
  final other => other,
};

/// 成绩卡的课程类别（`kclbmc`）；学校没给时为空串。
String gradeTypeOf(Map<String, dynamic> g) => _text(g['kclbmc']);

/// 一条成绩的任课教师，兼容多位教师的分隔符并保序去重。
List<String> gradeTeachers(Map<String, dynamic> g) {
  final seen = <String>{};
  final out = <String>[];
  for (final part in _text(g['jsxm']).split(RegExp(r'[;；,，、]'))) {
    final name = part.trim();
    if (name.isNotEmpty && seen.add(name)) out.add(name);
  }
  return out;
}

/// 成绩所属的学年学期展示名（学年 + 规范化后的学期）。
String gradeSemesterLabel(Map<String, dynamic> g) {
  final xq = gradeTermName(g['xqmmc']?.toString());
  return [_text(g['xnmmc']), xq].where((s) => s.isNotEmpty).join(' ');
}

/// 当前成绩里出现过的课程类别（保序去重）。
List<String> gradeTypeOptions(Iterable<Map<String, dynamic>> grades) {
  final seen = <String>{};
  final out = <String>[];
  for (final g in grades) {
    final type = gradeTypeOf(g);
    if (type.isNotEmpty && seen.add(type)) out.add(type);
  }
  return out;
}

/// 当前成绩里出现过的教师（保序去重；多教师课程会贡献每位教师）。
List<String> gradeTeacherOptions(Iterable<Map<String, dynamic>> grades) {
  final seen = <String>{};
  final out = <String>[];
  for (final g in grades) {
    for (final teacher in gradeTeachers(g)) {
      if (seen.add(teacher)) out.add(teacher);
    }
  }
  return out;
}

/// 一条成绩可被关键字命中的字段：课程基本信息、类型、教师与学期。
List<String> gradeSearchFields(Map<String, dynamic> g) {
  final out = <String>[];
  void add(Object? v) {
    final s = _text(v);
    if (s.isNotEmpty) out.add(s);
  }

  add(g['kcmc']);
  add(g['kch']);
  add(g['kclbmc']);
  add(g['kcxzmc']);
  add(g['khfsmc']);
  out.addAll(gradeTeachers(g));
  final semester = gradeSemesterLabel(g);
  add(semester);
  add(semester.replaceAll(RegExp(r'\s+'), ''));
  add(g['xnmmc']);
  add(gradeTermName(g['xqmmc']?.toString()));
  add(g['jxbmc']);
  add(g['kkbmmc']);
  return out;
}

/// 空白分隔的多个关键字须各自命中某个字段；字段内支持原文、全拼与首字母。
bool gradeMatchesQuery(Map<String, dynamic> g, String query) {
  final tokens = query.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty);
  if (tokens.isEmpty) return true;
  final fields = gradeSearchFields(g).map(PinyinSearchText.new).toList();
  return tokens.every((token) => fields.any((field) => field.matches(token)));
}

/// 关键字（跨字段且多词 AND）、课程类别（精确）、教师（精确成员）三者取交集。
List<Map<String, dynamic>> filterGrades(
  Iterable<Map<String, dynamic>> grades, {
  String query = '',
  String type = '',
  String teacher = '',
}) {
  final wantedType = type.trim();
  final wantedTeacher = teacher.trim();
  return [
    for (final g in grades)
      if ((wantedType.isEmpty || gradeTypeOf(g) == wantedType) &&
          (wantedTeacher.isEmpty || gradeTeachers(g).contains(wantedTeacher)) &&
          gradeMatchesQuery(g, query))
        g,
  ];
}
