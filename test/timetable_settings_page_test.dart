import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_reminder/plugin_reminder.dart';
import 'package:plugin_timetable/plugin_timetable.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 上课提醒、淡化已上完的课、学期设置收进「课程表设置」二级页（两处入口进同一页）；
/// 调休设置是课表页「更多」菜单里的独立二级页（不再在设置页里，也不再是底部弹层）。
void main() {
  /// 带提醒插件的注册表：验证两页各自的条目。
  PluginRegistry registry() => PluginRegistry(
    features: const [TimetablePlugin(), ReminderPlugin()],
    capabilities: const {PluginIds.reminder: ReminderCapabilityImpl()},
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppState.I.load();
    await ClassReminderService.I.loadEnabled();
    AppState.I.dimCompleted = true;
    TimetableStore.instance.semesters = {};
    TimetableStore.instance.active = '';
    // 自定义作息是静态状态：每个用例从默认表开始
    TimetableStore.slotStarts = TimetableStore.defaultSlotStarts;
    TimetableStore.slotEnds = TimetableStore.defaultSlotEnds;
    PluginRegistry.I = registry();
  });

  Future<void> pump(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: child));
    await tester.pumpAndSettle();
  }

  /// 某一行开关的当前值。
  bool? switchValue(WidgetTester tester, String title) => tester
      .widget<SwitchListTile>(
        find.ancestor(
          of: find.text(title),
          matching: find.byType(SwitchListTile),
        ),
      )
      .value;

  /// 只灌某一批设置条目（「我的 → 设置」那批 / 课表设置页那批）。
  Future<void> pumpTiles(
    WidgetTester tester,
    List<Widget> Function(BuildContext) tiles,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(builder: (c) => Column(children: tiles(c))),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('「课程表设置」二级页', () {
    testWidgets('四行都在：学期 / 上课时间 / 上课提醒 / 上完的课淡化显示', (tester) async {
      await pump(tester, const TimetableSettingsPage(semesterKey: '2026-3'));
      expect(find.text('课程表设置'), findsOneWidget, reason: '页面标题');
      expect(find.text('学期设置'), findsOneWidget);
      expect(find.text('上课时间'), findsOneWidget);
      expect(find.text('上课提醒'), findsOneWidget, reason: '提醒插件的条目投在这一页');
      expect(find.text('上完的课淡化显示'), findsOneWidget);
      expect(
        find.text('调休设置'),
        findsNothing,
        reason: '调休已搬去课表页「更多」菜单，设置页不再重复入口',
      );
    });

    testWidgets('上课时间：点开是二级页，页里保存 / 恢复默认', (tester) async {
      await pump(tester, const TimetableSettingsPage(semesterKey: '2026-3'));
      expect(find.textContaining('默认作息'), findsOneWidget);

      await tester.tap(find.text('上课时间'));
      await tester.pumpAndSettle();
      expect(
        find.byType(TimetableSlotTimesPage),
        findsOneWidget,
        reason: '不再弹小窗',
      );
      expect(find.text('第1节'), findsOneWidget);
      expect(find.text('10:15'), findsOneWidget, reason: '默认早三 10:15 上课');
      expect(find.text('保存'), findsOneWidget);

      // 换成自定义表 → 设置页标「自定义」；页里「恢复默认」清回去
      final starts = List<String>.from(TimetableStore.slotStarts)
        ..[0] = '08:30';
      final ends = List<String>.from(TimetableStore.slotEnds)..[0] = '09:15';
      await TimetableStore.setSlotTimes(starts: starts, ends: ends);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.textContaining('自定义作息'), findsOneWidget);

      await tester.tap(find.text('上课时间'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('恢复默认'));
      await tester.pumpAndSettle();
      expect(TimetableStore.slotTimesCustomized, isFalse);
      expect(TimetableStore.slotStarts[2], '10:15');
    });

    testWidgets('从「配置」进来（不带学期）：改的是课表最近显示过的那个学期', (tester) async {
      TimetableStore.instance.active = '2026-3';
      final tt = TimetableStore.instance.semester('2026', '3');
      tt.startDate = '2025-09-01';
      tt.weekCount = 18;

      await pump(tester, const TimetableSettingsPage());
      expect(find.textContaining('起点 2025-09-01 · 共 18 周'), findsOneWidget);
    });

    testWidgets('学期设置是二级页：点开有起点 / 周数，保存后回设置页', (tester) async {
      final tt = TimetableStore.instance.semester('2026', '3');
      tt.startDate = '2025-09-01';
      tt.weekCount = 18;
      await pump(tester, const TimetableSettingsPage(semesterKey: '2026-3'));

      await tester.tap(find.text('学期设置'));
      await tester.pumpAndSettle();
      expect(find.byType(TimetableSemesterPage), findsOneWidget);
      expect(find.text('学期起点（第 1 周周一）'), findsOneWidget);
      expect(find.text('保存'), findsOneWidget);

      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(find.byType(TimetableSemesterPage), findsNothing);
      expect(find.text('学期设置'), findsOneWidget, reason: '回到课程表设置');
    });

    testWidgets('提醒插件停用后，这一页里就没有上课提醒', (tester) async {
      PluginRegistry.I = PluginRegistry(features: const [TimetablePlugin()]);
      await pump(tester, const TimetableSettingsPage(semesterKey: '2026-3'));
      expect(find.text('上课提醒'), findsNothing);
      expect(find.text('上完的课淡化显示'), findsOneWidget, reason: '课表自己的条目照旧');
    });

    testWidgets('淡化显示的开关点得动，界面跟着重绘', (tester) async {
      AppState.I.setDimCompleted(true);
      await pump(tester, const TimetableSettingsPage(semesterKey: '2026-3'));
      expect(switchValue(tester, '上完的课淡化显示'), isTrue);

      await tester.tap(find.text('上完的课淡化显示'));
      await tester.pumpAndSettle();
      expect(AppState.I.dimCompleted, isFalse);
      expect(switchValue(tester, '上完的课淡化显示'), isFalse, reason: '得跟着重绘，不能看着像卡住');
    });
  });

  group('入口', () {
    testWidgets('课表页菜单：调休设置直接进独立二级页，学期设置仍在「课程表设置」里', (tester) async {
      PluginRegistry.I = PluginRegistry(features: const [TimetablePlugin()]);
      await pump(tester, const TimetablePage());

      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      expect(find.text('课程表设置'), findsOneWidget);
      expect(find.text('调休设置'), findsOneWidget, reason: '调休入口直接挂在「更多」菜单上');
      expect(find.text('学期设置'), findsNothing, reason: '学期设置仍收在「课程表设置」里');

      // 调休设置 → 独立二级页（不是底部弹层）
      await tester.tap(find.text('调休设置'));
      await tester.pumpAndSettle();
      expect(find.byType(TimetableAdjustPage), findsOneWidget);
      expect(find.text('暂无调休规则'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();

      // 课程表设置里不再有调休行
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      await tester.tap(find.text('课程表设置'));
      await tester.pumpAndSettle();
      expect(find.text('学期设置'), findsOneWidget);
      expect(find.text('调休设置'), findsNothing);
    });

    testWidgets('「我的 → 设置」里不再有「课程表设置」：入口挪到了「配置」', (tester) async {
      await pumpTiles(tester, (c) => PluginRegistry.I.settingsTiles(c));
      expect(find.text('课程表设置'), findsNothing);
      expect(find.text('上课提醒'), findsNothing);
      expect(find.text('上完的课淡化显示'), findsNothing);
    });

    testWidgets('「我的 → 配置」里的课表入口：点进去就是「课程表设置」', (tester) async {
      await pumpTiles(tester, (c) => PluginRegistry.I.configTiles(c));
      expect(find.text('课程表设置'), findsOneWidget);
      await tester.tap(find.text('课程表设置'));
      await tester.pumpAndSettle();
      expect(find.byType(TimetableSettingsPage), findsOneWidget);
    });

    testWidgets('「课程表设置」那批条目：只有两个开关，没有入口行', (tester) async {
      await pumpTiles(
        tester,
        (c) => PluginRegistry.I.timetableSettingsTiles(c),
      );
      expect(find.text('上课提醒'), findsOneWidget);
      expect(find.text('上完的课淡化显示'), findsOneWidget);
      expect(find.text('课程表设置'), findsNothing, reason: '入口在「我的 → 配置」那边');
    });
  });
}
