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
        page(
          '<tr><td><font>平时</font>&nbsp;</td><td>30%</td><td>&nbsp;95</td></tr>',
        ),
      );
      expect(d!.items.single['name'], '平时');
      expect(d.items.single['score'], '95');
    });
  });

  group('成绩行课程信息', () {
    test('保留教师、课程号、班级号与开课学院；GUID 课程号回退到可读代码', () {
      final rows = parseJwxtGradeRows([
        {
          'kcmc': '高等数学(上)',
          'cj': '92',
          'kch': 'B1221031',
          'jsxm': '张三;李四',
          'jxbmc': '2501387',
          'kkbmmc': '数学学院',
          'jxb_id': 'JXB1',
        },
        {
          'kcmc': '毛泽东思想和中国特色社会主义理论体系概论',
          'cj': '88',
          'kch': '385F94B64B058BEFE065E2219BB20201',
          'kch_id': 'B1221004',
        },
      ]);
      expect(rows[0]['kch'], 'B1221031');
      expect(rows[0]['jsxm'], '张三;李四');
      expect(rows[0]['jxbmc'], '2501387');
      expect(rows[0]['kkbmmc'], '数学学院');
      expect(rows[1]['kch'], 'B1221004', reason: '32 位内部 ID 不能当课程号展示');
    });
  });

  group('弹层', () {
    Future<void> open(
      WidgetTester tester,
      Map<String, dynamic> grade, {
      Size size = const Size(1080, 2400),
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      AppState.I.demo = true;
      addTearDown(() => AppState.I.demo = false);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: GradeDetailSheet(grade: grade)),
        ),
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

    testWidgets('服务器模式：后端还没这条接口（404）→ 说明只能看总评，不是加载失败', (tester) async {
      // 真 HTTP 在 widget 测试里会被框架拦成 400，所以这里注入 loader：
      // 只验证「404 这条分支」的界面表现（是不是说人话、有没有退回总评）。
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      // 不调 AppState.I.load()：同文件第二个用例再读一次会卡在 SecureStore，
      // 这里只需要 mode / demo 两个字段。
      AppState.I.demo = false;
      AppState.I.mode = AppMode.server;
      addTearDown(() => AppState.I.mode = AppMode.server);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GradeDetailSheet(
              grade: {
                'kcmc': '高等数学(上)',
                'cj': '92',
                'jxb_id': 'j-1',
                'xh_id': 'xh-1',
                'jsxm': '李老师',
                'kch': 'B1221031',
              },
              loadDetail: (_) async => throw ApiError('Not Found', 404),
            ),
          ),
        ),
      );
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (find.textContaining('服务器还没更新').evaluate().isNotEmpty) break;
      }

      // 不许说「加载失败」——那是网络/学校的问题；这里是后端版本没跟上。
      expect(find.text('成绩详情加载失败'), findsNothing);
      expect(find.textContaining('服务器还没更新'), findsOneWidget);
      expect(find.textContaining('92'), findsWidgets, reason: '总评仍然要能看到');
      expect(find.text('李老师'), findsOneWidget, reason: '课程信息不依赖分项接口');
      expect(find.text('B1221031'), findsOneWidget);
    });

    testWidgets('服务器模式：成绩行没有内部编号 → 说「后端版本旧」，不说「这门课没有编号」', (tester) async {
      AppState.I.demo = false;
      AppState.I.mode = AppMode.server;
      addTearDown(() => AppState.I.mode = AppMode.server);
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GradeDetailSheet(
              grade: {'kcmc': '高等数学(上)', 'cj': '92'},
              loadDetail: (_) async => throw StateError('不该走到取分项'),
            ),
          ),
        ),
      );
      // 别用 pumpAndSettle：加载态里有 CircularProgressIndicator（无限动画），
      // 一旦这一帧没被替换掉，settle 永远等不到「静止」。
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (find.textContaining('后端版本较旧').evaluate().isNotEmpty) break;
      }
      expect(find.textContaining('后端版本较旧'), findsOneWidget);
      expect(find.textContaining('92'), findsWidgets);
    });

    testWidgets('第二次点开同一门课：走缓存，不再请求学校', (tester) async {
      // 这条锁的就是「只查一次」：第一次拿完分项要落盘，再点开直接读缓存。
      var calls = 0;
      final grade = <String, dynamic>{
        'kcmc': '高等数学(上)',
        'cj': '92',
        'jxb_id': 'j-cache',
        'xh_id': 'xh-cache',
        'xnm': '2026',
        'xqm': '3',
      };

      Future<void> pumpSheet() async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: GradeDetailSheet(
                grade: grade,
                loadDetail: (_) async {
                  calls++;
                  return {
                    'ok': true,
                    'data': {
                      'items': [
                        {'name': '平时', 'ratio': 30.0, 'score': '88'},
                        {'name': '期末', 'ratio': 70.0, 'score': '94'},
                      ],
                      'total': '92',
                    },
                  };
                },
              ),
            ),
          ),
        );
        for (var i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          if (find.text('平时').evaluate().isNotEmpty) break;
        }
      }

      SharedPreferences.setMockInitialValues({});
      AppState.I.demo = false;
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);

      await pumpSheet();
      expect(calls, 1, reason: '第一次必须真查');
      expect(find.text('平时'), findsOneWidget);

      // 换掉整个 widget（模拟关掉弹层再点开）：应该直接命中缓存
      await tester.pumpWidget(const SizedBox());
      await pumpSheet();
      expect(calls, 1, reason: '第二次不该再请求学校');
      expect(find.text('平时'), findsOneWidget, reason: '缓存里也有一模一样的分项');
      expect(find.textContaining('分项已缓存'), findsOneWidget, reason: '要说明这是缓存');
    });

    testWidgets('总评变了（学校改了分）：缓存自动失效，重新查一次', (tester) async {
      var calls = 0;
      Future<int> openWithCj(String cj) async {
        final g = <String, dynamic>{
          'kcmc': '大学物理',
          'cj': cj,
          'jxb_id': 'j-cj',
          'xh_id': 'xh-cj',
          'xnm': '2026',
          'xqm': '3',
        };
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: GradeDetailSheet(
                grade: g,
                loadDetail: (_) async {
                  calls++;
                  return {
                    'ok': true,
                    'data': {
                      'items': [
                        {'name': '期末', 'ratio': 100.0, 'score': cj},
                      ],
                      'total': cj,
                    },
                  };
                },
              ),
            ),
          ),
        );
        for (var i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          if (find.text('期末').evaluate().isNotEmpty) break;
        }
        return calls;
      }

      SharedPreferences.setMockInitialValues({});
      AppState.I.demo = false;
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);

      expect(await openWithCj('88'), 1);
      await tester.pumpWidget(const SizedBox());
      expect(await openWithCj('88'), 1, reason: '分数没变：命缓存');
      await tester.pumpWidget(const SizedBox());
      // 总评变了 = 这门课出新数据了，旧缓存必须绕过
      expect(await openWithCj('92'), 2, reason: '总评变了就得重新查');
    });

    testWidgets('没拿到分项（学校只给总评）：不写缓存，下次还会再问一次', (tester) async {
      var calls = 0;
      final g = <String, dynamic>{
        'kcmc': '体育(三)',
        'cj': '合格',
        'jxb_id': 'j-empty',
        'xh_id': 'xh-empty',
        'xnm': '2026',
        'xqm': '3',
      };
      Future<void> pumpSheet() async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: GradeDetailSheet(
                grade: g,
                loadDetail: (_) async {
                  calls++;
                  return {
                    'ok': true,
                    'data': {'items': <dynamic>[], 'total': '合格'},
                  };
                },
              ),
            ),
          ),
        );
        for (var i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          if (find.textContaining('没有公开').evaluate().isNotEmpty) break;
        }
      }

      SharedPreferences.setMockInitialValues({});
      AppState.I.demo = false;
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await pumpSheet();
      await tester.pumpWidget(const SizedBox());
      await pumpSheet();
      expect(calls, 2, reason: '空分项不缓存：学校可能之后补公开，别把「没有」当成结论存下来');
    });

    testWidgets('显示教师、课程号、班级号与开课学院', (tester) async {
      await open(tester, {
        'kcmc': '高等数学(上)',
        'cj': '92',
        'jxb_id': 'j-info',
        'xh_id': 'xh-info',
        'jsxm': '张三;李四',
        'kch': 'B1221031',
        'jxbmc': '2501387',
        'kkbmmc': '数学学院',
      });
      expect(find.text('教师'), findsOneWidget);
      expect(find.text('张三、李四'), findsOneWidget);
      expect(find.text('课程号'), findsOneWidget);
      expect(find.text('B1221031'), findsOneWidget);
      expect(find.text('班级号'), findsOneWidget);
      expect(find.text('2501387'), findsOneWidget);
      expect(find.text('开课学院'), findsOneWidget);
      expect(find.text('数学学院'), findsOneWidget);
    });

    testWidgets('没有分项编号时课程信息照常显示，空字段不占行', (tester) async {
      await open(tester, {
        'kcmc': '体育(二)',
        'cj': '合格',
        'jsxm': '王老师',
        'kch': 'B1221090',
      });
      expect(find.text('教师'), findsOneWidget);
      expect(find.text('王老师'), findsOneWidget);
      expect(find.text('课程号'), findsOneWidget);
      expect(find.text('B1221090'), findsOneWidget);
      expect(find.text('班级号'), findsNothing);
      expect(find.text('开课学院'), findsNothing);
      expect(find.textContaining('只能看总评'), findsOneWidget);
    });

    testWidgets('窄屏多位教师换行不溢出', (tester) async {
      await open(tester, {
        'kcmc': '高等数学(上)',
        'cj': '92',
        'jxb_id': 'j-long',
        'xh_id': 'xh-long',
        'jsxm': '张三;李四;王五;赵六;钱七;孙八',
        'kch': 'B1221031',
        'jxbmc': '2501387',
        'kkbmmc': '数学学院',
      }, size: const Size(720, 1800));
      expect(tester.takeException(), isNull);
      expect(find.text('张三、李四、王五、赵六、钱七、孙八'), findsOneWidget);
    });

    test('成绩页本机缓存 key 已升到 v2，旧缓存不再读取', () {
      expect(gradesPageCacheKey('', ''), 'grades:v2:all:all');
      expect(gradesPageCacheKey('2025', '3'), 'grades:v2:2025:3');
      expect(gradesPageCacheKey('', ''), isNot('grades:all:all'));
    });
  });
}
