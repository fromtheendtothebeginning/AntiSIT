import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_electricity/plugin_electricity.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ElectricityWatchService.I.resetForTest();
    AppState.I.demo = true;
    AppState.I.autoRefreshTools = true;
    DemoData.eleBalance = 23.45;
  });

  tearDown(() {
    ElectricityWatchService.I.resetForTest();
    AppState.I.demo = false;
    AppState.I.autoRefreshTools = true;
  });

  testWidgets('电费页用余额历史显示预计可用时间，并可进入提醒设置', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: ElectricityPage()));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();

    expect(find.textContaining('日均 ¥'), findsOneWidget);
    expect(find.textContaining('预计可用至'), findsOneWidget);
    expect(find.text('历史数据不足，暂无法预测可用时间'), findsNothing);

    await tester.tap(find.byIcon(Icons.notifications_none_outlined));
    await tester.pumpAndSettle();

    expect(find.text('低余额提醒'), findsOneWidget);
    expect(find.text('余额阈值（元）'), findsOneWidget);
    expect(find.text('预计可用天数阈值'), findsOneWidget);
  });
}
