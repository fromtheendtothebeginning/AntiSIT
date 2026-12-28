import 'dart:io';
import 'dart:typed_data';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_timetable/plugin_timetable.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _AiFeature extends FeaturePlugin {
  const _AiFeature();

  @override
  String get id => PluginIds.ai;

  @override
  String get name => 'AI';

  @override
  String get description => '测试用 AI 能力';
}

class _FakeAi implements AiCapability {
  @override
  bool available = true;
  int calls = 0;
  int failures = 0;
  final callsSeen = <(Uint8List, String, String, int)>[];

  @override
  Future<void> load() async {}

  @override
  Future<List<HolidayRule>> parseHolidayImage(
    Uint8List image, {
    required String startDate,
    required int weekCount,
    String mime = 'image/png',
  }) async {
    calls++;
    callsSeen.add((image, mime, startDate, weekCount));
    if (failures > 0) {
      failures--;
      throw ApiError('模型拒绝识别');
    }
    return const [HolidayRule(date: '2026-10-01', type: 'off')];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppState.I.load();
    TimetableStore.instance.semesters = {};
    TimetableStore.instance.active = '';
    TimetableStore.instance.loaded = true;
    PluginRegistry.I = PluginRegistry(features: const [TimetablePlugin()]);
  });

  SemesterTt seed({String startDate = '2026-09-07', bool withCourses = true}) {
    final tt = SemesterTt(name: '测试学期', startDate: startDate, weekCount: 20);
    TimetableStore.instance.semesters['2026-3'] = tt;
    TimetableStore.instance.active = '2026-3';
    if (withCourses) {
      for (var d = 0; d < 5; d++) {
        tt.courses.add(
          TtCourse(
            id: 'oop-$d',
            name: '面向对象程序设计课程设计',
            place: '奉贤机房',
            teachers: '于万钧',
            day: d,
            slotStart: 0,
            slotEnd: 3,
            weekType: 'all',
            weekStart: 1,
            weekEnd: 19,
          ),
        );
      }
    }
    return tt;
  }

  Future<void> openShared(WidgetTester tester, TimetableIntake input) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: TimetableAdjustPage(semesterKey: '2026-3', intake: input),
      ),
    );
    await tester.pump();
    // 读取缓存里的分享副本是真实文件 I/O，要让测试事件循环跑一小会儿。
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 80)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('分享的 xlsx 自动进本机预览，确认前后都不先写调整', (tester) async {
    final tt = seed();
    final revisionBefore = TimetableStore.revision.value;
    const path = 'test/fixtures/timetable_excel_week18.xlsx';
    await openShared(
      tester,
      const TimetableIntake(
        path: path,
        displayName: '测试安排.xlsx',
        mime:
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        kind: TimetableIntakeKind.spreadsheet,
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('确认调整'), findsOneWidget, reason: '已自动打开已有确认预览');
    expect(find.textContaining('二教I106'), findsWidgets);
    expect(tt.courseChanges, isEmpty);
    expect(tt.courseChangeGroups, isEmpty);
    expect(TimetableStore.revision.value, revisionBefore);
  });

  testWidgets('分享的表格缺少学期起点：保留收件和文件名，不导入也不清掉', (tester) async {
    final tt = seed(startDate: '');
    const path = 'test/fixtures/timetable_excel_week18.xlsx';
    await openShared(
      tester,
      const TimetableIntake(
        path: path,
        displayName: '测试安排.xlsx',
        mime:
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        kind: TimetableIntakeKind.spreadsheet,
      ),
    );
    expect(find.byKey(const ValueKey('tt-shared-intake')), findsOneWidget);
    expect(find.text('测试安排.xlsx'), findsOneWidget);
    expect(find.textContaining('设定学期起点'), findsWidgets);
    expect(find.text('确认调整'), findsNothing);
    expect(tt.courseChanges, isEmpty);
    final retry = tester.widget<OutlinedButton>(
      find.byKey(const ValueKey('tt-shared-retry')),
    );
    expect(retry.onPressed, isNull);
    expect(File(path).existsSync(), isTrue);
  });

  testWidgets('分享的图片只把原始字节和真实 MIME 交给已配置的识图模型', (tester) async {
    final ai = _FakeAi();
    PluginRegistry.I = PluginRegistry(
      features: const [TimetablePlugin(), _AiFeature()],
      capabilities: {PluginIds.ai: ai},
    );
    final tt = seed();
    final dir = Directory.systemTemp.createTempSync('antisit_shared_img_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/incoming.img')
      ..writeAsBytesSync([0x52, 0x49, 0x46, 0x46, 9, 9]);
    await openShared(
      tester,
      TimetableIntake(
        path: file.path,
        displayName: '校历.webp',
        mime: 'image/webp',
        kind: TimetableIntakeKind.image,
      ),
    );
    expect(ai.calls, 1);
    expect(ai.callsSeen.single.$1, [0x52, 0x49, 0x46, 0x46, 9, 9]);
    expect(ai.callsSeen.single.$2, 'image/webp');
    expect(ai.callsSeen.single.$3, '2026-09-07');
    expect(ai.callsSeen.single.$4, 20);
    expect(tt.adjustments.single.date, '2026-10-01');
    expect(tt.adjustments.single.type, 'off');
    expect(find.byKey(const ValueKey('tt-shared-retry')), findsNothing);
    expect(file.existsSync(), isTrue, reason: '副本由页面外的收件周期清理');
  });

  testWidgets('未配置识图模型时分享图片不调用也不上传；配置后无需重进页面即可重试', (tester) async {
    final ai = _FakeAi()..available = false;
    PluginRegistry.I = PluginRegistry(
      features: const [TimetablePlugin(), _AiFeature()],
      capabilities: {PluginIds.ai: ai},
    );
    final tt = seed();
    final dir = Directory.systemTemp.createTempSync('antisit_shared_img_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/incoming.img')
      ..writeAsBytesSync([0xff, 0xd8, 0xff]);
    await openShared(
      tester,
      TimetableIntake(
        path: file.path,
        displayName: '校历.jpg',
        mime: 'image/jpeg',
        kind: TimetableIntakeKind.image,
      ),
    );
    expect(ai.calls, 0);
    expect(tt.adjustments, isEmpty);
    expect(find.byKey(const ValueKey('tt-shared-intake')), findsOneWidget);
    expect(find.textContaining('未配置 AI'), findsWidgets);
    final retry = tester.widget<OutlinedButton>(
      find.byKey(const ValueKey('tt-shared-retry')),
    );
    expect(retry.onPressed, isNotNull, reason: '按钮可点但能力层会再检查配置，不会直接上传');
    await tester.tap(find.byKey(const ValueKey('tt-shared-retry')));
    await tester.pump();
    expect(ai.calls, 0);
    expect(tt.adjustments, isEmpty);
    ai.available = true;
    await tester.tap(find.byKey(const ValueKey('tt-shared-retry')));
    await tester.pump();
    await tester.pump();
    expect(ai.calls, 1);
    expect(tt.adjustments.single.date, '2026-10-01');
    expect(file.existsSync(), isTrue);
  });

  testWidgets('分享图片识别失败零写入，保留副本并可点重试成功', (tester) async {
    final ai = _FakeAi()..failures = 1;
    PluginRegistry.I = PluginRegistry(
      features: const [TimetablePlugin(), _AiFeature()],
      capabilities: {PluginIds.ai: ai},
    );
    final tt = seed();
    final dir = Directory.systemTemp.createTempSync('antisit_shared_img_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/incoming.img')
      ..writeAsBytesSync([0x89, 0x50, 0x4e, 0x47]);
    await openShared(
      tester,
      TimetableIntake(
        path: file.path,
        displayName: '校历.png',
        mime: 'image/png',
        kind: TimetableIntakeKind.image,
      ),
    );
    expect(ai.calls, 1);
    expect(tt.adjustments, isEmpty);
    expect(find.text('模型拒绝识别'), findsOneWidget);
    expect(file.existsSync(), isTrue);
    final retry = tester.widget<OutlinedButton>(
      find.byKey(const ValueKey('tt-shared-retry')),
    );
    expect(retry.onPressed, isNotNull);
    await tester.tap(find.byKey(const ValueKey('tt-shared-retry')));
    await tester.pumpAndSettle();
    expect(ai.calls, 2);
    expect(tt.adjustments.single.date, '2026-10-01');
    expect(find.text('模型拒绝识别'), findsNothing);
    expect(find.byKey(const ValueKey('tt-shared-retry')), findsNothing);
  });
}
