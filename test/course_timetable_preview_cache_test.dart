import 'dart:async';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_timetable/plugin_timetable.dart';
import 'package:plugin_timetable/timetable_text.dart';
import 'package:shared_preferences/shared_preferences.dart';

TimetablePreviewData _data(String name, {int weekCount = 3}) =>
    TimetablePreviewData(
      title: '抢课预览',
      weekCount: weekCount,
      courses: [
        TimetablePreviewCourse(
          id: 'pv-0',
          name: name,
          sectionName: '01 班',
          place: 'A101',
          teachers: '李老师',
          code: 'K001',
          kind: 'target',
          day: 0,
          startSlot: 0,
          endSlot: 1,
          weeks: const {1, 2},
          weeksInferred: false,
        ),
      ],
    );

void main() {
  Future<void> pumpPage(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(1080, 1900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: page));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    SecureStore.I = MemorySecureStore();
    await AppState.I.load();
    await PluginI18n.load(kTimetableTextId);
    AppState.I.autoRefreshTools = true;
  });

  testWidgets('缓存预览先显示旧课表，自动刷新后替换', (tester) async {
    final gate = Completer<TimetablePreviewData>();
    var calls = 0;
    await pumpPage(
      tester,
      TimetablePreviewPage(
        data: _data('旧课程'),
        fromCache: true,
        refresh: () {
          calls++;
          return gate.future;
        },
      ),
    );
    expect(find.text('旧课程'), findsOneWidget);
    expect(calls, 1);
    expect(find.byIcon(Icons.refresh_rounded), findsOneWidget);

    gate.complete(_data('新课程'));
    await tester.pumpAndSettle();
    expect(find.text('新课程'), findsOneWidget);
    expect(find.text('旧课程'), findsNothing);
  });

  testWidgets('关闭自动刷新时缓存预览不请求，手动刷新可用', (tester) async {
    AppState.I.autoRefreshTools = false;
    var calls = 0;
    await pumpPage(
      tester,
      TimetablePreviewPage(
        data: _data('旧课程'),
        fromCache: true,
        refresh: () async {
          calls++;
          return _data('新课程');
        },
      ),
    );
    expect(calls, 0);
    expect(find.text('旧课程'), findsOneWidget);
    expect(find.byIcon(Icons.schedule_rounded), findsOneWidget);

    await tester.tap(find.byIcon(Icons.refresh_rounded));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(find.text('新课程'), findsOneWidget);
    expect(find.text('旧课程'), findsNothing);
  });

  testWidgets('预览刷新失败保留旧课表并显示失败状态', (tester) async {
    final gate = Completer<TimetablePreviewData>();
    var calls = 0;
    await pumpPage(
      tester,
      TimetablePreviewPage(
        data: _data('旧课程'),
        fromCache: true,
        refresh: () {
          calls++;
          return gate.future;
        },
      ),
    );
    expect(calls, 1);
    gate.completeError(StateError('offline'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('旧课程'), findsOneWidget);
    expect(find.byIcon(Icons.cloud_off_outlined), findsOneWidget);
  });

  testWidgets('刷新后周次减少会把当前周收敛到合法范围', (tester) async {
    AppState.I.autoRefreshTools = false;
    var calls = 0;
    await pumpPage(
      tester,
      TimetablePreviewPage(
        data: _data('旧课程', weekCount: 5),
        fromCache: true,
        refresh: () async {
          calls++;
          return _data('新课程', weekCount: 2);
        },
      ),
    );
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.byIcon(Icons.chevron_right));
      await tester.pumpAndSettle();
    }
    expect(find.textContaining('第 5 周'), findsWidgets);

    await tester.tap(find.byIcon(Icons.refresh_rounded));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(find.text('新课程'), findsOneWidget);
    expect(find.textContaining('第 2 周'), findsWidgets);
    expect(find.textContaining('第 5 周'), findsNothing);
  });
}
