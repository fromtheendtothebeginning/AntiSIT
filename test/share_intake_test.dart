import 'dart:async';
import 'dart:io';

import 'package:campus_service/share_intake.dart';
import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_timetable/plugin_timetable.dart';
import 'package:plugin_ext/plugin_ext.dart' show ExtPlugin;

class _TestReceiver implements ShareCapability {
  int calls = 0;
  @override
  Future<List<ShareAction>> actions(ShareAttachment file) async => [
    ShareAction(
      title: '打开文档',
      source: '阅读器',
      icon: Icons.article,
      open: (_) async {
        calls++;
      },
    ),
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const codec = StandardMethodCodec();
  late List<String> calls;
  late Directory root;
  late PluginRegistry previousRegistry;

  setUp(() {
    previousRegistry = PluginRegistry.I;
    calls = [];
    root = Directory.systemTemp.createTempSync('antisit_share_test_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel(ShareIntakeCoordinator.channelName),
          (call) async {
            calls.add(call.method);
            return null;
          },
        );
  });

  tearDown(() {
    PluginRegistry.I = previousRegistry;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel(ShareIntakeCoordinator.channelName),
          null,
        );
    root.deleteSync(recursive: true);
  });

  File staged(String id) {
    final dir = Directory('${root.path}/shared_intake/$id')
      ..createSync(recursive: true);
    return File('${dir.path}/incoming.img')..writeAsBytesSync([1, 2, 3]);
  }

  Future<void> deliver(String method, Object? args) async {
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          ShareIntakeCoordinator.channelName,
          codec.encodeMethodCall(MethodCall(method, args)),
          (_) {},
        );
  }

  testWidgets('冷启动结果等 UI 就绪才交付；处理中再分享会排队，退出后清理副本', (tester) async {
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navKey, home: const Scaffold()),
    );
    final opened = <ShareAttachment>[];
    final gates = <Completer<void>>[];
    final notices = <String>[];
    final coordinator = ShareIntakeCoordinator(
      openReceiver: (_, input) async {
        opened.add(input);
        final gate = Completer<void>();
        gates.add(gate);
        await gate.future;
      },
      report: notices.add,
    );
    final first = staged('one');
    final second = staged('two');
    await coordinator.start();
    expect(calls, contains('markReady'));
    await deliver('onShare', {
      'kind': 'image',
      'path': first.path,
      'name': '校历.png',
      'mime': 'image/png',
    });
    await tester.pump();
    expect(opened, isEmpty, reason: '启动页未让出主导航前只排队');
    coordinator.uiReady();
    await tester.pump();
    expect(opened.map((e) => e.displayName), ['校历.png']);
    expect(first.existsSync(), isTrue, reason: '当前处理页还在用这份副本');

    await deliver('onShare', {
      'kind': 'xlsx',
      'path': second.path,
      'name': '新课表.xlsx',
      'mime':
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    });
    await tester.pump();
    expect(opened, hasLength(1), reason: '不能叠开第二个调课页覆盖正在编辑的内容');
    gates[0].complete();
    await tester.pump();
    await tester.pump();
    expect(opened.map((e) => e.displayName), ['校历.png', '新课表.xlsx']);
    expect(first.existsSync(), isFalse);
    expect(second.existsSync(), isTrue);
    gates[1].complete();
    await tester.pump();
    await tester.pump();
    expect(second.existsSync(), isFalse);
    expect(notices, isEmpty);
  });

  test('原生拒绝原因映射为提示，不打开页面也不留下半份文件', () async {
    final notices = <String>[];
    final coordinator = ShareIntakeCoordinator(
      openReceiver: (_, __) async => fail('错误结果不应打开页面'),
      report: notices.add,
    );
    await coordinator.start();
    coordinator.uiReady();
    await deliver('onShare', {'error': 'too_large'});
    await deliver('onShare', {'error': 'unreadable'});
    await deliver('onShare', {'error': 'unsupported'});
    await deliver('onShare', {'error': 'multiple'});
    await deliver('onShare', {'error': 'empty'});
    await Future<void>.delayed(Duration.zero);
    expect(notices, hasLength(5));
    expect(notices[0], contains('10 MB'));
    expect(notices[3], contains('一次只能'));
    expect(ShareIntakeCoordinator.errorText('empty'), contains('没有文件'));
  });

  testWidgets('默认路由从根 Navigator 压栈，选择课表调整后才打开预览', (tester) async {
    PluginRegistry.I = PluginRegistry(
      features: const [TimetablePlugin()],
      capabilities: const {PluginIds.timetable: TimetableCapabilityImpl()},
    );
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navKey,
        home: const Scaffold(body: Text('原页面')),
      ),
    );
    final tt = SemesterTt(name: '测试学期', startDate: '2026-09-07', weekCount: 20);
    TimetableStore.instance.semesters = {'2026-3': tt};
    TimetableStore.instance.active = '2026-3';
    TimetableStore.instance.loaded = true;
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
    final coordinator = ShareIntakeCoordinator();
    final copyDir = Directory('${root.path}/shared_intake/real')
      ..createSync(recursive: true);
    final copy = File('${copyDir.path}/incoming.xlsx')
      ..writeAsBytesSync(
        File('test/fixtures/timetable_excel_week18.xlsx').readAsBytesSync(),
      );
    await coordinator.start();
    coordinator.uiReady();
    await deliver('onShare', {
      'kind': 'xlsx',
      'path': copy.path,
      'name': '分享的课表.xlsx',
      'mime':
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    });
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('接收文件'), findsOneWidget);
    expect(find.text('确认调整'), findsNothing);
    await tester.tap(find.text('课表调整'));
    await tester.pumpAndSettle();
    expect(find.text('确认调整'), findsOneWidget);
    // 返回预览、再返回调课页，原页面仍在栈底；分享副本等调课页结束后才清理。
    await tester.pageBack();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('课表调整'), findsOneWidget);
    expect(copy.existsSync(), isTrue);
    await tester.pageBack();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text('接收文件'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('原页面'), findsOneWidget);
    expect(copy.existsSync(), isFalse, reason: '整个分享页退出后释放缓存副本');
  });

  testWidgets('普通附件只交给用户点选的拓展，退出后清理', (tester) async {
    final receiver = _TestReceiver();
    PluginRegistry.I = PluginRegistry(
      features: const [ExtPlugin()],
      capabilities: {PluginIds.ext: receiver},
    );
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navKey, home: const Scaffold()),
    );
    final copy = staged('pdf');
    final coordinator = ShareIntakeCoordinator();
    await coordinator.start();
    coordinator.uiReady();
    await deliver('onShare', {
      'kind': 'file',
      'path': copy.path,
      'name': '附件.pdf',
      'mime': 'application/pdf',
    });
    await tester.pumpAndSettle();
    expect(find.text('附件.pdf'), findsOneWidget);
    expect(find.text('拓展 · 阅读器'), findsOneWidget);
    expect(find.text('课表调整'), findsNothing);
    expect(receiver.calls, 0);
    await tester.tap(find.text('打开文档'));
    await tester.pumpAndSettle();
    expect(receiver.calls, 1);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(copy.existsSync(), isFalse);
  });

  testWidgets('页面打不开时给提示，仍释放收件副本且不卡住后续分享', (tester) async {
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navKey, home: const Scaffold()),
    );
    final notices = <String>[];
    var attempts = 0;
    final coordinator = ShareIntakeCoordinator(
      openReceiver: (_, __) async {
        attempts++;
        if (attempts == 1) throw StateError('课表插件未启用，无法打开 AI调课');
      },
      report: notices.add,
    );
    final file = staged('bad');
    await coordinator.start();
    coordinator.uiReady();
    await deliver('onShare', {
      'kind': 'xlsx',
      'path': file.path,
      'name': '课表.xlsx',
      'mime': 'xlsx',
    });
    await tester.pump();
    await tester.pump();
    expect(notices.single, contains('未启用'));
    expect(file.existsSync(), isFalse);
    final again = staged('again');
    await deliver('onShare', {
      'kind': 'image',
      'path': again.path,
      'name': '校历.png',
      'mime': 'image/png',
    });
    await tester.pump();
    await tester.pump();
    expect(attempts, 2, reason: '失败后队列要能继续');
  });
}
