import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_grades/plugin_grades.dart';

Map<String, dynamic> grade({
  String kcmc = '高等数学',
  String? kclbmc = '必修',
  String? kcxzmc = '主修',
  String? khfsmc = '考试',
  String? jsxm = '张老师;李老师',
  String xnmmc = '2025-2026学年',
  String? xqmmc = '3',
  String? kch = 'B1221031',
  String? jxbmc = '2501387',
  String? kkbmmc = '数理学院',
}) => {
  'kcmc': kcmc,
  'kclbmc': kclbmc,
  'kcxzmc': kcxzmc,
  'khfsmc': khfsmc,
  'jsxm': jsxm,
  'xnmmc': xnmmc,
  'xqmmc': xqmmc,
  'kch': kch,
  'jxbmc': jxbmc,
  'kkbmmc': kkbmmc,
};

void main() {
  test('学期码规范化与多位教师拆分去重', () {
    expect(gradeTermName('1'), '第一学期');
    expect(gradeTermName('3'), '第一学期');
    expect(gradeTermName('2'), '第二学期');
    expect(gradeTermName('12'), '第二学期');
    expect(gradeTermName('16'), '短学期');
    expect(gradeTermName(' 夏季 '), '夏季');
    expect(gradeTermName(null), '');
    expect(gradeTeachers({'jsxm': ' 张三；李四、王五;张三,赵六，王五 '}), [
      '张三',
      '李四',
      '王五',
      '赵六',
    ]);
    expect(gradeTeachers({'jsxm': ' ; ， '}), isEmpty);
    expect(gradeTeachers({'jsxm': null}), isEmpty);
    expect(
      gradeSemesterLabel(grade(xnmmc: '2025-2026学年', xqmmc: '12')),
      '2025-2026学年 第二学期',
    );
    expect(gradeSemesterLabel(grade(xnmmc: '', xqmmc: '3')), '第一学期');
  });

  test('类型与教师选项保序去重，跳空字段并收集多教师', () {
    final rows = [
      grade(kclbmc: '必修', jsxm: '张老师;李老师'),
      grade(kclbmc: '通识选修课', jsxm: '李老师、王老师'),
      grade(kclbmc: ' ', jsxm: '张老师'),
      grade(kclbmc: null, jsxm: '赵老师'),
      grade(kclbmc: '选修', jsxm: '王老师'),
    ];
    expect(gradeTypeOptions(rows), ['必修', '通识选修课', '选修']);
    expect(gradeTeacherOptions(rows), ['张老师', '李老师', '王老师', '赵老师']);
    expect(gradeTypeOptions(const []), isEmpty);
    expect(gradeTeacherOptions(const []), isEmpty);
  });

  test('关键字覆盖课程、类型、教师、学期及其元信息，忽略大小写', () {
    final g = grade(kcmc: '程序设计基础', kch: 'B1221076', khfsmc: '考查');
    for (final q in [
      '',
      '   ',
      '程序',
      'cxsj',
      'ChengXu',
      'b1221076',
      '必修',
      '主修',
      '考查',
      '张老师',
      'zhanglaoshi',
      '李老师',
      '2025-2026',
      '第一学期',
      '2025-2026学年 第一',
      '2025-2026学年第一学期',
      '2025-2026学年第一',
      '2501387',
      '数理学院',
    ]) {
      expect(gradeMatchesQuery(g, q), isTrue, reason: '应命中：$q');
    }
    expect(gradeMatchesQuery(g, '法学'), isFalse);
    expect(gradeMatchesQuery(g, '第二学期'), isFalse);
  });

  test('多关键字分行匹配且须全部命中，字段缺失不伪造命中', () {
    final g = grade();
    expect(gradeMatchesQuery(g, ' 必修   张老师 '), isTrue);
    expect(gradeMatchesQuery(g, '2025 第一 数学'), isTrue);
    expect(gradeMatchesQuery(g, '必修 王老师'), isFalse);
    final empty = <String, dynamic>{};
    expect(gradeMatchesQuery(empty, ''), isTrue);
    expect(gradeMatchesQuery(empty, '必修'), isFalse);
    expect(gradeSearchFields(empty), isEmpty);
    final noTeacher = grade(jsxm: null);
    expect(gradeMatchesQuery(noTeacher, '数学'), isTrue);
    expect(gradeMatchesQuery(noTeacher, '张老师'), isFalse);
    expect(gradeTeachers(noTeacher), isEmpty);
  });

  test('类型、教师精确筛选与关键字、学期文本取交集并保持原顺序', () {
    final a = grade(kcmc: '高等数学', kclbmc: '必修', jsxm: '张老师;李老师');
    final b = grade(
      kcmc: '大学英语',
      kclbmc: '选修',
      jsxm: '李老师',
      xnmmc: '2025-2026学年',
      xqmmc: '12',
    );
    final c = grade(
      kcmc: '线性代数',
      kclbmc: '必修',
      jsxm: '李老师',
      xnmmc: '2026-2027学年',
      xqmmc: '3',
    );
    final rows = [a, b, c];
    expect(filterGrades(rows), rows);
    expect(filterGrades(rows, query: '数学'), [a]);
    expect(filterGrades(rows, type: '必修'), [a, c]);
    expect(filterGrades(rows, teacher: '李老师'), [a, b, c]);
    expect(filterGrades(rows, query: '第一学期'), [a, c]);
    expect(
      filterGrades(rows, query: '第一学期', type: '必修', teacher: '李'),
      isEmpty,
    );
    expect(filterGrades(rows, query: '第一学期', type: ' 必修 ', teacher: '李老师'), [
      a,
      c,
    ]);
    expect(filterGrades(rows, query: '2025', type: '必修', teacher: '李老师'), [a]);
    expect(filterGrades(rows, type: 'must'), isEmpty);
    expect(
      filterGrades(rows, teacher: '李'),
      isEmpty,
      reason: '教师筛选须精确成员，不做子串匹配',
    );
    expect(filterGrades(rows, query: '2025-2026', type: '选修'), [b]);
    expect(filterGrades(rows, query: '2026-2027', teacher: '李老师'), [c]);
  });
}
