import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';

/// 成绩单只消费学校下发的单科绩点，本地唯一的计算是加权汇总。
void main() {
  test('学校绩点与学分绩原样保留，汇总只用可参与的数字绩点与正学分', () {
    final grades = <Map<String, dynamic>>[
      {'kcmc': '数值课甲', 'cj': '92', 'xf': '4.0', 'jd': '4.25', 'xfjd': '17.000'},
      {'kcmc': '数值课乙', 'cj': '92', 'xf': '2.0', 'jd': '3.10', 'xfjd': '6.200'},
      {'kcmc': '等级课', 'cj': '优', 'xf': '1.0', 'jd': 0, 'xfjd': 0.0},
      {'kcmc': '通过制', 'cj': 'P', 'xf': '3.0', 'jd': null, 'xfjd': ''},
      {'kcmc': '零学分', 'cj': '90', 'xf': '0.0', 'jd': '4.0'},
      {'kcmc': '缺学分', 'cj': '90', 'xf': '', 'jd': '4.0'},
    ];

    final result = summarizeJwxtGrades(grades);
    final rows = (result['grades'] as List).cast<Map<String, dynamic>>();

    expect(rows[0]['cj'], '92');
    expect(rows[0]['jd'], '4.25', reason: '不能按 92/10-5 改写成 4.2');
    expect(rows[0]['xfjd'], '17.000', reason: '学校的学分绩不被本地重算覆盖');
    expect(rows[1]['jd'], '3.10');
    expect(rows[1]['xfjd'], '6.200');
    expect(rows[2]['jd'], 0, reason: '数字 0 是有效绩点');
    expect(rows[3]['jd'], isNull, reason: '缺绩点不补成 0');
    expect(rows[3]['xfjd'], '', reason: '缺学分绩也不补成 0');
    // (4.25×4 + 3.10×2 + 0×1) / (4 + 2 + 1) = 23.2 / 7
    expect(result['gpa'], 3.3143);
    expect(result['count'], 6, reason: '不参与汇总的课仍要出现在成绩单里');
  });

  test('缺数字绩点时不按成绩猜，全部无效时汇总为 null', () {
    final result = summarizeJwxtGrades([
      {'kcmc': '数值课缺绩点', 'cj': '92', 'xf': '4.0', 'jd': '', 'xfjd': ''},
      {'kcmc': '通过制', 'cj': 'P', 'xf': '2.0', 'jd': null, 'xfjd': null},
    ]);
    expect(result['gpa'], isNull);
    expect((result['grades'] as List).length, 2);
  });
}
