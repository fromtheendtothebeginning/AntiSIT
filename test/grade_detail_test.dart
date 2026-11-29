import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_grades/plugin_grades.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 成绩详情（平时 / 期中 / 期末的比例与得分）：解析 + 底部弹层。
///
/// 协议见 docs/jwxt-grade-detail-api.md：正方只在详情页给分项，列表页只有总评。
void main() {
  group('详情页解析', () {
    String page(String rows, {String tail = ''}) =>
        '<html><body><h5><span class="red2">高等数学（上）1</span></h5>'
        '<table id="subtab"><thead><tr><td>成绩分项</td>'
        '<td>成绩分项比例</td><td>成绩</td></tr></thead>'
        // 这里用插值而不是字符串拼接：analyze 的 prefer_interpolation_to_compose_strings
        // 只在「纯字面量 + 变量」时才报，插值写法最省心。
        '<tbody>$rows</tbody></table>$tail</body></html>';

    test('三列都认：分项名 / 百分比 / 得分', () {
      final d = parseJwxtGradeDetail(
        page(
          '<tr><td>平时</td><td>30%</td><td>100</td></tr>'
          '<tr><td>期中</td><td>20%</td><td>100</td></tr>'
          '<tr><td>期末</td><td>50%</td><td>98</td></tr>'
          '<tr><td>总评</td><td></td><td>99</td></tr>',
          tail: '<span class="bigger-120">本课程期末强制打分为 否</span>',
        ),
      );
      expect(d, isNotNull);
      expect(d!.items.length, 3, reason: '总评行不算分项');
      expect(d.items[0], {'name': '平时', 'ratio': 30.0, 'score': '100'});
      expect(d.items[2]['score'], '98');
      expect(d.total, '99');
      expect(d.forcedFinal, isFalse);
    });

    test('分项名不固定：实验 / 过程 / 加分 也能认，不假设列序', () {
      final d = parseJwxtGradeDetail(
        page(
          '<tr><td>过程</td><td>40%</td><td>85</td></tr>'
          '<tr><td>实验</td><td>20%</td><td>90</td></tr>'
          '<tr><td>加分</td><td>10%</td><td>5</td></tr>',
        ),
      );
      expect(d!.items.map((e) => e['name']), ['过程', '实验', '加分']);
    });

    test('等级制课程：权重列空着也能解析，ratio 为 null', () {
      final d = parseJwxtGradeDetail(
        page('<tr><td>考核</td><td></td><td>合格</td></tr>'),
      );
      expect(d!.items.single['ratio'], isNull);
      expect(d.items.single['score'], '合格');
    });

    test('校方关掉分项展示：只剩总评一行，返回空分项而不是 null', () {
      final d = parseJwxtGradeDetail(
        page('<tr><td>总评</td><td></td><td>92</td></tr>'),
      );
      expect(d, isNotNull, reason: '能解析出总评就该给总评，别把整页当成坏数据');
      expect(d!.items, isEmpty);
      expect(d.total, '92');
    });

    test('没有 #subtab（登录页 / 改版）：返回 null，让页面降级显示总评', () {
      expect(parseJwxtGradeDetail('<html><body>用户登录</body></html>'), isNull);
    });

    test('单元格里的 &nbsp; 与嵌套标签不影响取值', () {
      final d = parseJwxtGradeDetail(
        page('<tr><td><font>平时</font>&nbsp;</td><td>30%</td><td>&nbsp;95</td></tr>'),
      );
      expect(d!.items.single['name'], '平时');
      expect(d.items.single['score'], '95');
    });
  });

  group('弹层', () {
    Future<void> open(WidgetTester tester, Map<String, dynamic> grade) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      AppState.I.demo = true;
      addTearDown(() => AppState.I.demo = false);
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: GradeDetailSheet(grade: grade))),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('演示模式点开一门课：给出平时 / 期中 / 期末与总评', (tester) async {
      await open(tester, {
        'kcmc': '高等数学(上)',
        'cj': '92',
        'xf': '4.0',
        'jd': 4.2,
        'kclbmc': '必修',
        'khfsmc': '考试',
        'xnmmc': '2026-2027学年',
        'xqmmc': '第一学期',
        'jxb_id': 'demo-jxb-1',
        'xh_id': 'demo-xh-1',
        'xnm': '2026',
        'xqm': '3',
      });
      expect(find.text('成绩详情'), findsOneWidget);
      expect(find.text('平时'), findsOneWidget);
      expect(find.text('期中'), findsOneWidget);
      expect(find.text('期末'), findsOneWidget);
      expect(find.text('总评'), findsOneWidget);
      expect(find.textContaining('总评 = '), findsOneWidget);
    });

    testWidgets('没有内部编号：说明只能看总评，不是报错', (tester) async {
      await open(tester, {
        'kcmc': '体育(二)',
        'cj': '合格',
        'xnmmc': '2026-2027学年',
        'xqmmc': '第一学期',
      });
      expect(find.textContaining('只能看总评'), findsOneWidget);
      expect(find.text('成绩详情加载失败'), findsNothing);
    });
  });
}
