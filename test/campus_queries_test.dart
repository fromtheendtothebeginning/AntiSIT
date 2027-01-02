import 'dart:async';
import 'dart:convert';

import 'package:campus_core/campus_core.dart';
import 'package:campus_service/pages/phone_mcp_page.dart';
import 'package:campus_service/plugins/bootstrap.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:plugin_ext/plugin_ext.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Probe extends FeaturePlugin {
  _Probe(this.handler);
  final CampusQueryHandler handler;
  @override
  String get id => 'probe';
  @override
  String get name => id;
  @override
  String get description => id;
  @override
  Map<CampusQuery, CampusQueryHandler> get campusQueries => {
    CampusQuery.bills: handler,
  };
}

/// 访问权限页里某张卡片（按标题找）内的「全选 / 取消全选」按钮。
Finder _toggleAllIn(String cardTitle, String label) => find.descendant(
  of: find.ancestor(of: find.text(cardTitle), matching: find.byType(AppCard)),
  matching: find.widgetWithText(TextButton, label),
);

void main() {
  final old = PluginRegistry.I;
  final denied = throwsA(isA<CampusReadError>());
  late CampusReadApi api;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TimetableStore.instance.resetForImport();
    AppState.I.demo = true;
    PluginRegistry.I = buildAppRegistry();
    api = CampusReadApi(PluginRegistry.I, allowed: CampusScope.values.toSet());
  });
  tearDown(() {
    PluginRegistry.I = old;
    AppState.I.demo = false;
    TimetableStore.instance.resetForImport();
  });

  test('真实清单贡献全部只读查询，演示数据不暴露用户标识、原始控制字段和付款码', () async {
    expect(api.queries, unorderedEquals(CampusQuery.values));
    expect(api.queries, hasLength(13));
    for (final query in api.queries) {
      expect(query.description, isNot(startsWith('reads.')));
      expect(query.scope.label, isNot(startsWith('reads.')));
      expect(kSensitivePermissions, contains(query.scope.permission));
      final result = await api.call(query.tool, {});
      expect(result, isNotEmpty, reason: query.tool);
      expect(
        jsonEncode(result),
        isNot(
          matches(
            RegExp(
              r'"(?:student|student_id|sid|xh|xh_id|raw|token|password|code|dorm|card_balance|routeinfo|jxb_id|do_jxb_id|signup|hdms|params|jgh_id)"\s*:',
            ),
          ),
        ),
        reason: query.tool,
      );
      if (query == CampusQuery.bills) {
        expect(result['entries'], hasLength(20));
        expect(result['hasMore'], true);
        expect(result['expenseTotal'], isPositive);
      }
      if (query == CampusQuery.grades) expect(result['items'], isNotEmpty);
      if (query == CampusQuery.courses) expect(result['scopes'], isNotEmpty);
      if (query == CampusQuery.academic) {
        expect(result['categories'], isNotEmpty);
      }
      if (query == CampusQuery.evaluation) expect(result['pending'], 5);
    }
  });

  test('按日只返回实际课次和当天日程，校验日历日期', () async {
    SharedPreferences.setMockInitialValues({
      'campus_timetable': jsonEncode({
        'version': 1,
        'active': '2025-3',
        'semesters': {
          '2025-3': {
            'startDate': '2025-09-01',
            'weekCount': 2,
            'courses': [
              {
                'id': 'a',
                'name': '数学',
                'day': 0,
                'slotStart': 0,
                'slotEnd': 1,
                'weekStart': 1,
                'weekEnd': 2,
              },
              {'id': 'b', 'name': '英语', 'day': 1, 'weekStart': 1, 'weekEnd': 2},
            ],
            'events': [
              {'id': 'e1', 'name': '例会', 'date': '2025-09-01'},
              {
                'id': 'e2',
                'name': '明天',
                'date': '2025-09-02',
                'note': 'other-day',
              },
            ],
          },
        },
      }),
    });
    await TimetableStore.instance.load();
    final day = await api.call('get_timetable', {'date': '2025-09-01'});
    expect((day['effectiveCourses'] as List).single['name'], '数学');
    expect((day['events'] as List).single['name'], '例会');
    expect(jsonEncode(day), isNot(contains('other-day')));
    expect(day, isNot(contains('courses')));
    await expectLater(
      api.call('get_timetable', {'date': '2025-02-29'}),
      denied,
    );
  });

  test('非法参数、未授权、写操作和已停用插件都不会取数', () async {
    final restricted = CampusReadApi(
      PluginRegistry.I,
      allowed: {CampusScope.bills},
    );
    expect(restricted.queries, [CampusQuery.bills]);
    await expectLater(restricted.call('get_grades', {}), denied);
    await expectLater(api.call('ecardRecharge', {}), denied);
    await expectLater(api.call('get_grades', {'xnm': '2025'}), denied);
    await expectLater(
      api.call('get_electricity_history', {'days': 366}),
      denied,
    );
    for (final args in [
      {'page': 0},
      {'page': '1'},
      {'page': 1.5},
      {'month': '2099-12'},
      {'month': '2024-13'},
      {'month': '2024-2'},
      {'token': 'unexpected'},
      [],
    ]) {
      await expectLater(
        restricted.call(
          'get_ecard_bills',
          args,
          authorize: (_) async => fail('非法参数不能触发授权'),
        ),
        denied,
      );
    }
    await PluginRegistry.I.disable(PluginIds.ecard);
    expect(restricted.queries, isEmpty);
    await expectLater(restricted.call('get_ecard_bills', {}), denied);
  });

  test('授权前后和在途切换账号丢弃结果，异常不回传原文', () async {
    final pending = Completer<CampusJson>();
    final probe = _Probe((_) => pending.future);
    final guarded = CampusReadApi(
      PluginRegistry(features: [probe]),
      allowed: {CampusScope.bills},
    );
    await expectLater(
      guarded.call(
        'get_ecard_bills',
        {},
        authorize: (_) async {
          AppState.I.sessionEpoch++;
        },
      ),
      denied,
    );
    final result = guarded.call('get_ecard_bills', {});
    AppState.I.sessionEpoch++;
    pending.complete({'private': 'discard'});
    await expectLater(result, denied);
    final broken = CampusReadApi(
      PluginRegistry(
        features: [
          _Probe((_) async => throw StateError('sensitive upstream error')),
        ],
      ),
      allowed: {CampusScope.bills},
    );
    await expectLater(
      broken.call('get_ecard_bills', {}),
      throwsA(predicate((e) => e.toString() == 'query_failed')),
    );
  });

  testWidgets('拓展按声明列工具，通用调用与账单快捷方式共享授权、撤销和后台限制', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final context = tester.element(find.byType(Scaffold));
    ExtBridge bridge({
      bool headless = false,
      List<String> permissions = const ['ecard_bills'],
    }) => ExtBridge(
      extId: 'test',
      context: context,
      headless: headless,
      item: ExtensionItem(
        id: 'test',
        name: '测试',
        url: '',
        permissions: permissions,
        permissionsEnforced: true,
      ),
    );
    final ext = bridge();
    final queries = await ext.call('campus.list', {}) as List;
    expect(queries.single['name'], 'get_ecard_bills');
    final args = {
      'name': 'get_ecard_bills',
      'arguments': {'month': '2025-02'},
    };
    await expectLater(
      bridge(permissions: []).call('campus.call', args),
      denied,
    );
    await expectLater(ext.call('campus.call', {'name': 'get_grades'}), denied);
    final first = ext.call('campus.call', args);
    await tester.pumpAndSettle();
    expect(find.textContaining('校园卡消费明细'), findsWidgets);
    await tester.tap(find.text('允许'));
    await tester.pumpAndSettle();
    expect((await first as Map)['month'], '2025-02');
    final direct = await ext.call('ecard.bills', args['arguments']) as Map;
    expect(direct['month'], '2025-02');
    await expectLater(bridge(headless: true).call('campus.call', args), denied);
    await ExtConsentService.I.deny('test', 'campus.ecard_bills');
    await expectLater(ext.call('ecard.bills', {}), throwsArgumentError);
    await expectLater(ext.call('campus.call', args), throwsArgumentError);
  });

  testWidgets('不支持后台的平台：MCP 连接默认关闭且只读权限全开，切后台立即撤销', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: PhoneMcpPage(port: 0, backgroundSupported: false),
      ),
    );
    expect(find.text('MCP 连接'), findsOneWidget);
    final start = find.widgetWithText(FilledButton, '开启连接');
    expect(tester.widget<FilledButton>(start).onPressed, isNotNull);
    expect(find.text('显示令牌'), findsNothing);
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(find.byType(ChoiceChip), findsNothing);
    final run =
        tester.widget<FilledButton>(start).onPressed!
            as Future<void> Function();
    await tester.runAsync(run);
    await tester.pumpAndSettle();
    expect(find.text('停止连接'), findsOneWidget);
    expect(find.byTooltip('显示令牌'), findsOneWidget);
    expect(find.byType(CheckboxListTile), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(find.text('停止连接'), findsNothing);
    expect(tester.widget<FilledButton>(start).onPressed, isNotNull);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  testWidgets('访问权限卡片内容与边框保持 16dp 内边距', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: PhoneMcpPage(port: 0)));
    final tileFinder = find.ancestor(
      of: find.byIcon(Icons.verified_user_outlined),
      matching: find.byType(ListTile),
    );
    expect(tileFinder, findsOneWidget);
    expect(tester.widget<ListTile>(tileFinder).contentPadding, isNull);
    final cardFinder = find.ancestor(
      of: tileFinder,
      matching: find.byType(AppCard),
    );
    expect(cardFinder, findsOneWidget);
    final cardRect = tester.getRect(cardFinder);
    final iconRect = tester.getRect(find.byIcon(Icons.verified_user_outlined));
    final arrowRect = tester.getRect(find.byIcon(Icons.chevron_right));
    expect(iconRect.left - cardRect.left, greaterThanOrEqualTo(16));
    expect(cardRect.right - arrowRect.right, greaterThanOrEqualTo(16));
  });

  testWidgets('后台模式切后台保持连接，通知停止后撤销授权', (tester) async {
    const channel = MethodChannel('antisit/phone_mcp_background');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <String>[];
    int? expiresAtMs;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      switch (call.method) {
        case 'ensureNotificationPermission':
          return true;
        case 'start':
          expiresAtMs = call.arguments['expiresAtMs'] as int?;
          return true;
        case 'stop':
          return true;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      const MaterialApp(home: PhoneMcpPage(port: 0, backgroundSupported: true)),
    );
    // 没有「允许本机其他应用连接」开关：支持后台时始终后台运行，时长直接可选。
    expect(find.byType(SwitchListTile), findsNothing);
    expect(find.byType(ChoiceChip), findsNWidgets(5));
    final start = find.widgetWithText(FilledButton, '开启连接');
    final run =
        tester.widget<FilledButton>(start).onPressed!
            as Future<void> Function();
    await tester.runAsync(run);
    await tester.pumpAndSettle();
    expect(find.text('停止连接'), findsOneWidget);
    expect(find.textContaining('后台运行中'), findsOneWidget);
    expect(
      calls,
      containsAllInOrder(['ensureNotificationPermission', 'start']),
    );
    expect(expiresAtMs, isNotNull);
    final ttl = expiresAtMs! - DateTime.now().millisecondsSinceEpoch;
    expect(ttl, greaterThan(59 * 60 * 1000));
    expect(ttl, lessThanOrEqualTo(60 * 60 * 1000));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(find.text('停止连接'), findsOneWidget);
    expect(find.textContaining('后台运行中'), findsOneWidget);

    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'antisit/phone_mcp_background',
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('stopRequested'),
      ),
      (_) {},
    );
    await tester.pump();
    expect(find.text('停止连接'), findsNothing);
    expect(calls, contains('stop'));
    expect(find.byType(SwitchListTile), findsNothing);
    expect(find.byType(ChoiceChip), findsNWidgets(5));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  testWidgets('拒绝通知权限时不启动后台连接', (tester) async {
    const channel = MethodChannel('antisit/phone_mcp_background');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return call.method == 'ensureNotificationPermission' ? false : true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      const MaterialApp(home: PhoneMcpPage(port: 0, backgroundSupported: true)),
    );
    final start = find.widgetWithText(FilledButton, '开启连接');
    final run =
        tester.widget<FilledButton>(start).onPressed!
            as Future<void> Function();
    await tester.runAsync(run);
    await tester.pumpAndSettle();
    expect(find.textContaining('没有通知权限'), findsOneWidget);
    expect(find.text('停止连接'), findsNothing);
    expect(calls, ['ensureNotificationPermission']);
    expect(tester.widget<FilledButton>(start).onPressed, isNotNull);
  });

  testWidgets('申请通知权限时的短暂 inactive 不取消后台启动', (tester) async {
    const channel = MethodChannel('antisit/phone_mcp_background');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final permission = Completer<bool>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'ensureNotificationPermission') {
        return permission.future;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      const MaterialApp(home: PhoneMcpPage(port: 0, backgroundSupported: true)),
    );
    final start = find.widgetWithText(FilledButton, '开启连接');
    final run =
        tester.widget<FilledButton>(start).onPressed!
            as Future<void> Function();
    final pending = tester.runAsync(run);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    permission.complete(true);
    await pending;
    await tester.pumpAndSettle();
    expect(find.text('停止连接'), findsOneWidget);
    expect(find.textContaining('后台运行中'), findsOneWidget);
    await tester.tap(find.text('停止连接'));
    await tester.pumpAndSettle();
    expect(find.text('停止连接'), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  testWidgets('复制安装提示词包含 GitHub/Gitee 附件地址且不含令牌', (tester) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    String? clipboard;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard = (call.arguments as Map)['text'] as String?;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.pumpWidget(const MaterialApp(home: PhoneMcpPage(port: 0)));
    expect(find.textContaining('请在本机引擎安装'), findsNothing);
    expect(find.textContaining('dsh-antisit-bridge-0.3.0.tgz'), findsNothing);
    expect(
      find.textContaining('https://gitee.com/ender123/AntiSIT/releases'),
      findsNothing,
    );
    PackageInfo.setMockInitialValues(
      appName: 'AntiSIT',
      packageName: 'test',
      version: '1.49.5-dev.6',
      buildNumber: '1',
      buildSignature: '',
    );
    final copy = find.text('复制安装提示词');
    await tester.scrollUntilVisible(
      copy,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(copy);
    await tester.pumpAndSettle();
    expect(clipboard, isNotNull);
    expect(
      clipboard,
      contains(
        'https://gitee.com/ender123/AntiSIT/releases/download/dev-1.49.5-dev.6/dsh-antisit-bridge-0.3.0.tgz',
      ),
    );
    expect(
      clipboard,
      contains(
        'https://github.com/fromtheendtothebeginning/AntiSIT/releases/download/dev-1.49.5-dev.6/dsh-antisit-bridge-0.3.0.tgz',
      ),
    );
    expect(clipboard, contains('.sha256'));
    expect(clipboard, isNot(contains('Bearer')));
    expect(clipboard, contains('MCP 连接'));
    expect(clipboard, isNot(contains('电脑连接')));
    expect(find.text('已复制安装提示词，请到 DSH Go 粘贴发送。'), findsOneWidget);
  });

  testWidgets('后台模式可选最长 3 小时并复制连接配置', (tester) async {
    const channel = MethodChannel('antisit/phone_mcp_background');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    int? expiresAtMs;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'ensureNotificationPermission':
          return true;
        case 'start':
          expiresAtMs = call.arguments['expiresAtMs'] as int?;
          return true;
        case 'stop':
          return true;
      }
      return null;
    });
    String? clipboard;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard = (call.arguments as Map)['text'] as String?;
      }
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    });
    await tester.pumpWidget(
      const MaterialApp(home: PhoneMcpPage(port: 0, backgroundSupported: true)),
    );
    // 不需要先开任何开关，五个时长选项直接可选。
    for (final label in ['15 分钟', '30 分钟', '1 小时', '2 小时', '3 小时']) {
      expect(find.widgetWithText(ChoiceChip, label), findsOneWidget);
    }
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '1 小时'))
          .selected,
      isTrue,
    );
    await tester.tap(find.widgetWithText(ChoiceChip, '3 小时'));
    await tester.pump();
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '3 小时'))
          .selected,
      isTrue,
    );
    final start = find.widgetWithText(FilledButton, '开启连接');
    final run =
        tester.widget<FilledButton>(start).onPressed!
            as Future<void> Function();
    await tester.runAsync(run);
    await tester.pumpAndSettle();
    expect(expiresAtMs, isNotNull);
    final ttl = expiresAtMs! - DateTime.now().millisecondsSinceEpoch;
    expect(ttl, greaterThan(179 * 60 * 1000));
    expect(ttl, lessThanOrEqualTo(180 * 60 * 1000));
    expect(find.byType(ChoiceChip), findsNothing);
    final copy = find.text('复制连接配置');
    await tester.scrollUntilVisible(
      copy,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    // scrollUntilVisible 会把目标贴到视口顶边，正好被 extendBodyBehindAppBar 的顶栏盖住
    // 而点不到；先挪到视口中间。
    await Scrollable.ensureVisible(tester.element(copy), alignment: 0.5);
    await tester.pumpAndSettle();
    final pairingRect = tester.getRect(
      find.ancestor(
        of: copy,
        matching: find.byWidgetPredicate((widget) => widget is FilledButton),
      ),
    );
    final installRect = tester.getRect(
      find.ancestor(
        of: find.text('复制安装提示词'),
        matching: find.byWidgetPredicate((widget) => widget is OutlinedButton),
      ),
    );
    expect(pairingRect.left, installRect.left);
    expect(pairingRect.right, installRect.right);
    expect(pairingRect.width, greaterThan(250));
    expect(installRect.top, greaterThan(pairingRect.bottom));
    await tester.tap(copy);
    await tester.pumpAndSettle();
    final config = jsonDecode(clipboard!) as Map<String, dynamic>;
    expect(config['kind'], 'antisit-mcp');
    expect(config['v'], 1);
    expect(config['url'], startsWith('http://127.0.0.1:'));
    expect(config['url'], endsWith('/mcp'));
    expect((config['token'] as String).length, 32);
    expect(find.text('已复制连接配置，请到 DSH Go 点「连接 AntiSIT」。'), findsOneWidget);
    // 后台模式下电脑端的 adb 转发命令同样给出（同一回环端口）。
    await tester.scrollUntilVisible(
      find.textContaining('adb forward tcp:'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('后台运行中'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, 1000));
    await tester.pumpAndSettle();
    expect(find.text('停止连接'), findsOneWidget);
    await tester.tap(find.text('停止连接'));
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });
  testWidgets('权限在二级页管理：默认只读全开、全选切换、运行中锁定与停止后还原', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: PhoneMcpPage(port: 0, backgroundSupported: false),
      ),
    );
    final start = find.widgetWithText(FilledButton, '开启连接');
    expect(tester.widget<FilledButton>(start).onPressed, isNotNull);
    expect(find.byType(CheckboxListTile), findsNothing);
    final permissions = find.text('访问权限');
    final dshGo = find.text('DSH Go');
    expect(dshGo, findsOneWidget);
    await tester.scrollUntilVisible(
      permissions,
      20,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('只读权限：已开启 10 / 10 项'), findsOneWidget);
    expect(find.text('可写权限：已开启 0 / 6 项'), findsOneWidget);
    expect(dshGo, findsOneWidget);
    expect(
      tester.getTopLeft(dshGo).dy,
      lessThan(tester.getTopLeft(permissions).dy),
    );

    await tester.tap(permissions);
    await tester.pumpAndSettle();
    expect(find.text('只读权限'), findsOneWidget);
    for (final tile in tester.widgetList<CheckboxListTile>(
      find.byType(CheckboxListTile),
    )) {
      expect(
        tile.value,
        CampusScope.values.any((s) => s.label == (tile.title as Text).data),
      );
    }
    // 「完成」悬浮在底部，不随列表滚动；两张卡片各有自己的全选按钮。
    await tester.scrollUntilVisible(
      _toggleAllIn('只读权限', '取消全选'),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    // scrollUntilVisible 会把目标贴到视口顶边，被 extendBodyBehindAppBar 的顶栏盖住；挪到中间。
    await Scrollable.ensureVisible(
      tester.element(_toggleAllIn('只读权限', '取消全选')),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    await tester.tap(_toggleAllIn('只读权限', '取消全选'));
    await tester.pump();
    for (final tile in tester.widgetList<CheckboxListTile>(
      find.byType(CheckboxListTile),
    )) {
      expect(tile.value, isFalse);
    }
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(find.text('只读权限：已开启 0 / 10 项'), findsOneWidget);

    await tester.drag(find.byType(ListView), const Offset(0, 1000));
    await tester.pumpAndSettle();
    expect(find.text('至少开启一项权限后才能开启连接。'), findsOneWidget);
    expect(tester.widget<FilledButton>(start).onPressed, isNull);

    await tester.scrollUntilVisible(
      permissions,
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(permissions);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      _toggleAllIn('只读权限', '全选'),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await Scrollable.ensureVisible(
      tester.element(_toggleAllIn('只读权限', '全选')),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    await tester.tap(_toggleAllIn('只读权限', '全选'));
    await tester.pump();
    await tester.scrollUntilVisible(
      find.widgetWithText(CheckboxListTile, CampusScope.bills.label),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(
      find.widgetWithText(CheckboxListTile, CampusScope.bills.label),
    );
    await tester.pump();
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(find.text('只读权限：已开启 9 / 10 项'), findsOneWidget);

    await tester.drag(find.byType(ListView), const Offset(0, 1000));
    await tester.pumpAndSettle();
    final enabled = tester.widget<FilledButton>(start).onPressed!;
    await tester.runAsync(enabled as Future<void> Function());
    await tester.pumpAndSettle();
    expect(find.text('停止连接'), findsOneWidget);

    await tester.scrollUntilVisible(
      permissions,
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(permissions);
    await tester.pumpAndSettle();
    expect(find.text('连接开启中，停止连接后可修改权限。'), findsOneWidget);
    expect(find.text('完成'), findsNothing);
    for (final tile in tester.widgetList<CheckboxListTile>(
      find.byType(CheckboxListTile),
    )) {
      expect(tile.onChanged, isNull);
    }
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.drag(find.byType(ListView), const Offset(0, 1000));
    await tester.pumpAndSettle();
    await tester.tap(find.text('停止连接'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      permissions,
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('只读权限：已开启 10 / 10 项'), findsOneWidget);
  });
}
