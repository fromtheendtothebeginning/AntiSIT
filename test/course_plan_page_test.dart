import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_course_select/course_plan_page.dart';
import 'package:plugin_course_select/course_select_models.dart';
import 'package:plugin_course_select/course_select_text.dart';
import 'package:shared_preferences/shared_preferences.dart';

CoursePlanEntry _selectedEntry({String time = '周一1-2节{第1-16周}'}) =>
    CoursePlanEntry(
      key: 'selected:s1|sel1|高数',
      scopeId: 's1',
      offerId: 'o-sel',
      sectionId: 'sel1',
      name: '高数',
      sectionName: '01班',
      teacher: '李老师',
      rawTime: time,
      meetings: parseCourseMeetings(time),
      kind: CoursePlanKind.selected,
    );

CourseGrabTarget _target({
  required String name,
  required String sectionId,
  required String time,
  String teacher = '王老师',
}) {
  const scope = CourseScope(id: 's1', name: '主修', params: {});
  final offer = CourseOffer(
    id: 'o-$name',
    name: name,
    teacher: teacher,
    time: time,
    location: 'A101',
    credit: '2.0',
    capacity: 30,
    selected: 3,
    scopeId: 's1',
    raw: const {},
  );
  final section = CourseSection(
    id: sectionId,
    courseId: offer.id,
    name: '$name 01班',
    teacher: teacher,
    time: time,
    location: 'A101',
    capacity: 30,
    selected: 3,
    raw: const {},
  );
  return CourseGrabTarget(
    scope: scope,
    offer: offer,
    section: section,
    entry: targetPlanEntry(scope, offer, section),
  );
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppState.I.load();
    await PluginI18n.load(kCourseSelectTextId);
  });

  Future<void> pumpPage(
    WidgetTester tester, {
    required List<CourseGrabTarget> targets,
    required List<CoursePlanEntry> selected,
    bool selectedComplete = true,
    String? selectedErr,
    ValueChanged<String>? onRemove,
    VoidCallback? onPreview,
    void Function(bool?)? onResult,
    Size physicalSize = const Size(1080, 1900),
  }) async {
    tester.view.physicalSize = physicalSize;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async {
                  final result = await Navigator.of(context).push<bool>(
                    MaterialPageRoute<bool>(
                      builder: (_) => CoursePlanPage(
                        initialTargets: targets,
                        selected: selected,
                        selectedLoading: false,
                        selectedComplete: selectedComplete,
                        selectedErr: selectedErr,
                        onRemove: onRemove ?? (_) {},
                        onPreview: onPreview ?? () {},
                      ),
                    ),
                  );
                  onResult?.call(result);
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('渲染计划目标，移除后更新数量并通知父页面', (tester) async {
    final removed = <String>[];
    final targets = [
      _target(name: '线代', sectionId: 't1', time: '周二3-4节{第1-16周}'),
      _target(name: '体育', sectionId: 't2', time: '周三5-6节{第1-16周}'),
    ];
    await pumpPage(
      tester,
      targets: targets,
      selected: [_selectedEntry()],
      onRemove: removed.add,
    );

    expect(find.text('选课计划'), findsOneWidget);
    expect(find.text('已选 1 门 · 待抢 2 门'), findsOneWidget);
    expect(find.textContaining('线代'), findsWidgets);
    expect(find.text('王老师 · 周二3-4节{第1-16周}'), findsOneWidget);
    expect(find.text('批准并开始抢课（2 门）'), findsOneWidget);

    await tester.tap(find.byTooltip('移出计划').first);
    await tester.pump();
    expect(removed, ['target:s1|o-线代|t1']);
    expect(find.text('已选 1 门 · 待抢 1 门'), findsOneWidget);
  });

  testWidgets('有冲突时禁用批准，无冲突点击批准返回 true', (tester) async {
    final conflictTarget = _target(
      name: '线代',
      sectionId: 't-conflict',
      time: '周一1-2节{第1-16周}',
    );
    await pumpPage(
      tester,
      targets: [conflictTarget],
      selected: [_selectedEntry()],
    );
    final conflictButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '批准并开始抢课（1 门）'),
    );
    expect(conflictButton.onPressed, isNull);
    expect(find.textContaining('冲突：'), findsOneWidget);
    expect(find.text('存在未解决的冲突或已选状态不完整，暂时不能开始'), findsOneWidget);

    bool? result;
    final clean = _target(
      name: '体育',
      sectionId: 't-clean',
      time: '周三5-6节{第1-16周}',
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpPage(
      tester,
      targets: [clean],
      selected: [_selectedEntry()],
      onResult: (value) => result = value,
    );
    await tester.tap(find.text('批准并开始抢课（1 门）'));
    await tester.pumpAndSettle();
    expect(result, isTrue);
  });

  testWidgets('已选不完整时禁用批准并提示原因', (tester) async {
    await pumpPage(
      tester,
      targets: [_target(name: '体育', sectionId: 't1', time: '周三5-6节{第1-16周}')],
      selected: [_selectedEntry()],
      selectedComplete: false,
      selectedErr: '网络错误',
    );
    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '批准并开始抢课（1 门）'),
    );
    expect(button.onPressed, isNull);
    expect(find.textContaining('已选课程没有完整读到'), findsOneWidget);
  });

  testWidgets('空计划显示空态，预览触发回调且页面不退出', (tester) async {
    var previewed = 0;
    await pumpPage(
      tester,
      targets: const [],
      selected: [_selectedEntry()],
      onPreview: () => previewed++,
    );
    expect(find.text('还没有加入待抢课程'), findsOneWidget);
    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '批准并开始抢课（0 门）'),
    );
    expect(button.onPressed, isNull);

    await tester.tap(find.text('预览课表'));
    await tester.pump();
    expect(previewed, 1);
    expect(find.text('选课计划'), findsOneWidget);
  });

  testWidgets('窄屏下计划摘要、目标卡片、冲突提示和底栏无溢出', (tester) async {
    await pumpPage(
      tester,
      physicalSize: const Size(720, 1600),
      targets: [
        _target(
          name: '超长课程名称用于检查窄屏布局是否会溢出',
          sectionId: 't-narrow',
          time: '周一1-2节{第1-16周}',
          teacher: '超长教师姓名示例',
        ),
      ],
      selected: [_selectedEntry()],
    );
    expect(find.textContaining('超长课程名称'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
