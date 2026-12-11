import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_timetable/plugin_timetable.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 「上课时间」二级页：11 节列表、恢复默认原地更新、保存后 pop 回上一层。
void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppState.I.load();
    TimetableStore.slotStarts = TimetableStore.defaultSlotStarts;
    TimetableStore.slotEnds = TimetableStore.defaultSlotEnds;
  });

  /// 从一张假页面推入，才能验证「保存后页面关掉」。
  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const TimetableSlotTimesPage(),
                  ),
                ),
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
  }

  testWidgets('11 节都在；恢复默认把自定义作息清回默认表', (tester) async {
    final starts = List<String>.from(TimetableStore.slotStarts)..[0] = '08:30';
    final ends = List<String>.from(TimetableStore.slotEnds)..[0] = '09:15';
    await TimetableStore.setSlotTimes(starts: starts, ends: ends);

    await open(tester);
    expect(find.byType(TimetableSlotTimesPage), findsOneWidget);
    expect(find.text('第1节'), findsOneWidget);
    expect(find.text('08:30'), findsOneWidget);
    expect(find.text('10:15'), findsOneWidget, reason: '第 3 节默认 10:15');

    await tester.tap(find.text('恢复默认'));
    await tester.pumpAndSettle();
    expect(find.text('08:30'), findsNothing);
    expect(find.text('08:20'), findsOneWidget, reason: '页面原地刷新成默认表');
    expect(TimetableStore.slotTimesCustomized, isFalse);
    expect(
      find.byType(TimetableSlotTimesPage),
      findsOneWidget,
      reason: '恢复默认不退出',
    );
  });

  testWidgets('保存后页面关掉（回上一层）', (tester) async {
    await open(tester);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.byType(TimetableSlotTimesPage), findsNothing);
    expect(find.text('打开'), findsOneWidget);
  });
}
