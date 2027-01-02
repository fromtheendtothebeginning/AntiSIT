import 'dart:async';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_ecard/plugin_ecard.dart';
import 'package:shared_preferences/shared_preferences.dart';

EcardBillEntry _entry({
  EcardBillKind kind = EcardBillKind.expense,
  String title = '第一食堂',
  String billName = '校园卡消费',
  String routeInfo = '校园卡余额',
  double? amount = 12.5,
  bool? incoming,
  DateTime? time,
}) => EcardBillEntry(
  kind: kind,
  title: title,
  billName: billName,
  routeInfo: routeInfo,
  amountYuan: amount,
  signedAmountYuan: amount == null
      ? null
      : (kind == EcardBillKind.recharge ? amount : -amount),
  incoming: incoming ?? kind == EcardBillKind.recharge,
  paidAt: time ?? DateTime(2026, 12, 21, 12, 30),
);

EcardBillPage _page(
  List<EcardBillEntry> entries, {
  int page = 1,
  int? totalPages = 1,
  bool? hasMore,
  double? expense = 12.5,
  double? recharge,
}) => EcardBillPage(
  entries: entries,
  page: page,
  totalPages: totalPages,
  hasMore: hasMore ?? false,
  expenseTotal: expense,
  rechargeTotal: recharge,
);

void main() {
  group('校园卡账单解析', () {
    test('官方字段：消费与充值方向、金额、合计、时间和可选信息', () {
      final raw = {
        'totalPage': '2',
        'totlist': [
          {'tradetype': 2, 'tot': -35.5},
          {'tradetype': 1, 'tot': '100'},
          {'tradetype': '9', 'tot': 8},
        ],
        'list': [
          {
            'tradetype': 2,
            'amount': '-12.5',
            'shopname': ' 第一食堂 ',
            'billname': '微信支付',
            'routeinfo': '校园卡余额',
            'paytime': '202612211230',
          },
          {
            'tradetype': '1',
            'amount': 100,
            'billname': '支付宝充值',
            'routeinfo': '支付宝',
            'paytime': '202612200815',
          },
          {'tradetype': 7, 'amount': '4.2'},
        ],
      };
      final p = parseEcardBillPage(raw, page: 1, pageSize: 3);
      expect(p.entries, hasLength(3));
      expect(p.entries[0].kind, EcardBillKind.expense);
      expect(p.entries[0].incoming, isFalse);
      expect(p.entries[0].title, '第一食堂');
      expect(p.entries[0].billName, '微信支付');
      expect(p.entries[0].routeInfo, '校园卡余额');
      expect(p.entries[0].amountYuan, 12.5);
      expect(p.entries[0].paidAt, DateTime(2026, 12, 21, 12, 30));
      expect(p.entries[1].kind, EcardBillKind.recharge);
      expect(p.entries[1].incoming, isTrue);
      expect(p.entries[1].amountYuan, 100);
      expect(p.entries[2].kind, EcardBillKind.other);
      expect(p.entries[2].incoming, isTrue);
      expect(p.expenseTotal, 35.5);
      expect(p.rechargeTotal, 100);
      expect(p.totalPages, 2);
      expect(p.hasMore, isTrue);
    });

    test('无合计/结构缺失不伪造数据，分页总数缺失按返回长度判断', () {
      final p = parseEcardBillPage(
        {
          'list': [
            {'tradetype': 2, 'amount': 3},
          ],
        },
        page: 1,
        pageSize: 1,
      );
      expect(p.expenseTotal, isNull);
      expect(p.rechargeTotal, isNull);
      expect(p.totalPages, isNull);
      expect(p.hasMore, isTrue);
      final empty = parseEcardBillPage(
        {'list': [], 'totlist': []},
        page: 2,
        pageSize: 20,
      );
      expect(empty.entries, isEmpty);
      expect(empty.hasMore, isFalse);
      expect(parseEcardBillPage({'totalPage': 3}, page: 2).hasMore, isFalse);
      final last = parseEcardBillPage({
        'list': [
          {'tradetype': 2, 'amount': 1},
        ],
        'totalPage': 2,
      }, page: 2);
      expect(last.hasMore, isFalse);
    });

    test('非法时间、缺失金额或字段只影响该值，不整页崩溃', () {
      expect(parseEcardBillTime('202602301200'), isNull);
      expect(parseEcardBillTime('202612212460'), isNull);
      expect(parseEcardBillTime('bad'), isNull);
      expect(parseEcardBillTime('202402290000'), DateTime(2024, 2, 29));
      final e = parseEcardBillPage({
        'list': [
          {'tradetype': 2, 'amount': 'not-a-number'},
        ],
      }, page: 1).entries.single;
      expect(e.amountYuan, isNull);
      expect(e.paidAt, isNull);
      expect(
        parseEcardBillPage({
          'list': [
            {'tradetype': 2, 'amount': -0.5},
          ],
        }, page: 1).entries.single.incoming,
        isFalse,
      );
    });

    test('格式异常明确报错，不伪装为空月份', () {
      expect(() => parseEcardBillPage(null, page: 1), throwsFormatException);
      expect(
        () => parseEcardBillPage({'list': 'broken'}, page: 1),
        throwsFormatException,
      );
      expect(
        () => parseEcardBillPage({
          'list': ['broken'],
        }, page: 1),
        throwsFormatException,
      );
      expect(
        () => parseEcardBillPage({'list': [], 'totlist': {}}, page: 1),
        throwsFormatException,
      );
      expect(
        () => parseEcardBillPage({
          'list': [],
          'totlist': [1],
        }, page: 1),
        throwsFormatException,
      );
    });

    test('演示合成数据分两页且不访问真实接口', () async {
      SharedPreferences.setMockInitialValues({});
      await AppState.I.load();
      AppState.I.demo = true;
      addTearDown(() => AppState.I.demo = false);
      final first = await ApiClient.I.ecardBills(month: DateTime(2026, 12));
      expect(first.entries, hasLength(20));
      expect(first.hasMore, isTrue);
      expect(first.expenseTotal, isNotNull);
      expect(first.rechargeTotal, 200);
      expect(first.entries.where((e) => e.incoming), hasLength(2));
      final second = await ApiClient.I.ecardBills(
        month: DateTime(2026, 12),
        page: 2,
      );
      expect(second.entries, hasLength(6));
      expect(second.hasMore, isFalse);
    });
  });

  group('校园卡消费明细界面', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await AppState.I.load();
      await PluginI18n.load(kEcardTextId);
      EcardBillsCache.I.clear();
    });

    tearDown(() {
      AppState.I.demo = false;
      AppState.I.autoRefreshTools = true;
      EcardBillsCache.I.clear();
    });

    Future<void> pump(
      WidgetTester tester,
      Widget page, {
      Size size = const Size(900, 1900),
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: page));
    }

    testWidgets('默认当前月：展示收支合计、消费/充值方向、商户与详情', (tester) async {
      final now = DateTime.now();
      DateTime? askedMonth;
      await pump(
        tester,
        EcardBillsPage(
          initialMonth: now,
          loader: (month, page) async {
            askedMonth = month;
            expect(page, 1);
            return _page(
              [
                _entry(
                  title: '第一食堂',
                  billName: '校园卡消费',
                  routeInfo: '校园卡余额',
                  amount: 12.5,
                ),
                _entry(
                  kind: EcardBillKind.recharge,
                  title: '',
                  billName: '支付宝充值',
                  routeInfo: '支付宝',
                  amount: 100,
                ),
              ],
              expense: 12.5,
              recharge: 100,
            );
          },
        ),
      );
      await tester.pumpAndSettle();
      expect(askedMonth, DateTime(now.year, now.month));
      expect(find.text('${now.year}年${now.month}月'), findsOneWidget);
      expect(find.text('本月支出'), findsOneWidget);
      expect(find.text('本月充值'), findsOneWidget);
      expect(find.text('¥12.50'), findsOneWidget);
      expect(find.text('¥100.00'), findsOneWidget);
      expect(find.text('第一食堂'), findsOneWidget);
      expect(find.text('-¥12.50'), findsOneWidget);
      expect(find.text('+¥100.00'), findsOneWidget);
      expect(find.text('支付宝充值'), findsNWidgets(2));
      expect(find.text('2026-12-21 12:30'), findsNWidgets(2));
      expect(find.text('消费'), findsOneWidget);
      expect(find.text('充值'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('默认路径把成功结果写成当前月快照，重开可直接读取', (tester) async {
      AppState.I.demo = true;
      await pump(tester, const EcardBillsPage());
      await tester.pumpAndSettle();
      final now = DateTime.now();
      final snapshot = EcardBillsCache.I.read(
        'demo',
        month: DateTime(now.year, now.month),
        pageSize: 20,
      );
      expect(snapshot, isNotNull);
      expect(snapshot!.entries, isNotEmpty);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('缓存先展示；关自动刷新不请求，刷新按钮强制更新且同刻只发一次', (tester) async {
      AppState.I.demo = true;
      AppState.I.autoRefreshTools = false;
      final cache = EcardBillsCache(persistent: true);
      final now = DateTime.now();
      final month = DateTime(now.year, now.month);
      cache.putFirst(
        'demo',
        month: month,
        pageSize: 20,
        page: _page([_entry(title: '缓存商户')]),
      );
      await cache.pendingWrites;
      cache.clear();
      var calls = 0;
      final pending = <Completer<EcardBillPage>>[];
      await pump(
        tester,
        EcardBillsPage(
          initialMonth: month,
          cache: cache,
          loader: (map, page) {
            calls++;
            final c = Completer<EcardBillPage>();
            pending.add(c);
            return c.future;
          },
        ),
      );
      await tester.pump();
      expect(calls, 0, reason: '开关关闭且已有缓存时不自动请求');
      expect(find.text('缓存商户'), findsOneWidget);
      var bar = tester.widget<ToolRefreshBar>(find.byType(ToolRefreshBar));
      expect(bar.fromCache, isTrue);
      expect(bar.refreshing, isFalse);
      expect(bar.failed, isFalse);

      final refreshIcon = find.descendant(
        of: find.byType(ToolRefreshBar),
        matching: find.byIcon(Icons.refresh_rounded),
      );
      expect(refreshIcon, findsOneWidget);
      await tester.tap(refreshIcon);
      await tester.pump();
      expect(calls, 1, reason: '点刷新按钮即使关闭自动刷新也强制请求');
      bar = tester.widget<ToolRefreshBar>(find.byType(ToolRefreshBar));
      expect(bar.refreshing, isTrue);
      final button = tester.widget<IconButton>(
        find.ancestor(of: refreshIcon, matching: find.byType(IconButton)),
      );
      expect(button.onPressed, isNull, reason: '刷新中按钮禁用');
      bar.onRefresh();
      await tester.pump();
      expect(calls, 1, reason: '刷新未完成时再次触发不叠加请求');

      pending[0].completeError(ApiError('offline'));
      await tester.pumpAndSettle();
      expect(find.text('缓存商户'), findsOneWidget, reason: '失败保留缓存内容');
      bar = tester.widget<ToolRefreshBar>(find.byType(ToolRefreshBar));
      expect(bar.failed, isTrue);
      expect(bar.fromCache, isTrue);
      expect(bar.refreshing, isFalse);
      expect(find.text('刷新失败，显示本地数据'), findsOneWidget);

      bar.onRefresh();
      await tester.pump();
      expect(calls, 2, reason: '失败后按钮可再次重试');
      pending[1].complete(_page([_entry(title: '刷新后的商户')], expense: 20));
      await tester.pumpAndSettle();
      expect(find.text('刷新后的商户'), findsOneWidget);
      expect(find.text('缓存商户'), findsNothing);
      expect(find.text('¥20.00'), findsOneWidget);
      bar = tester.widget<ToolRefreshBar>(find.byType(ToolRefreshBar));
      expect(bar.fromCache, isFalse);
      expect(bar.failed, isFalse);
      expect(bar.refreshing, isFalse);
      expect(find.text('已是最新数据'), findsOneWidget);
    });

    testWidgets('自动刷新开着时已有缓存也后台请求，缓存先显示且成功后替换', (tester) async {
      AppState.I.demo = true;
      AppState.I.autoRefreshTools = true;
      final cache = EcardBillsCache();
      final now = DateTime.now();
      final month = DateTime(now.year, now.month);
      cache.putFirst(
        'demo',
        month: month,
        pageSize: 20,
        page: _page([_entry(title: '缓存商户')]),
      );
      var calls = 0;
      final pending = <Completer<EcardBillPage>>[];
      await pump(
        tester,
        EcardBillsPage(
          initialMonth: month,
          cache: cache,
          loader: (map, page) {
            calls++;
            final c = Completer<EcardBillPage>();
            pending.add(c);
            return c.future;
          },
        ),
      );
      await tester.pump();
      expect(calls, 1, reason: '缓存不设年龄门槛，自动刷新开启即后台拉新');
      expect(find.text('缓存商户'), findsOneWidget);
      var bar = tester.widget<ToolRefreshBar>(find.byType(ToolRefreshBar));
      expect(bar.refreshing, isTrue);
      expect(bar.fromCache, isTrue);
      pending[0].complete(_page([_entry(title: '最新商户')]));
      await tester.pumpAndSettle();
      expect(calls, 1);
      expect(find.text('最新商户'), findsOneWidget);
      bar = tester.widget<ToolRefreshBar>(find.byType(ToolRefreshBar));
      expect(bar.refreshing, isFalse);
      expect(bar.fromCache, isFalse);
    });

    testWidgets('自动刷新关闭且月份从未缓存时仍首次加载，避免只剩空页面', (tester) async {
      AppState.I.demo = true;
      AppState.I.autoRefreshTools = false;
      final cache = EcardBillsCache();
      var calls = 0;
      await pump(
        tester,
        EcardBillsPage(
          cache: cache,
          loader: (month, page) async {
            calls++;
            return _page([_entry(title: '首次加载商户')]);
          },
        ),
      );
      await tester.pumpAndSettle();
      expect(calls, 1);
      expect(find.text('首次加载商户'), findsOneWidget);
      expect(find.byType(ToolRefreshBar), findsOneWidget);
    });

    testWidgets('空月份显示空态；首次失败显示原因并可重试', (tester) async {
      var calls = 0;
      await pump(
        tester,
        EcardBillsPage(
          loader: (month, page) async {
            calls++;
            if (calls == 1) return _page(const [], expense: null);
            if (calls == 2) throw ApiError('查询服务暂时不可用');
            return _page([_entry(title: '重试后的商户')]);
          },
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('本月暂无收支记录'), findsOneWidget);
      expect(find.text('可切换到其他月份查看'), findsOneWidget);
      expect(find.text('—'), findsNWidgets(2));
      // 下拉刷新触发失败，保留空态并由顶部刷新条提示，再点同款刷新按钮重试。
      final refresh = tester
          .state<RefreshIndicatorState>(find.byType(RefreshIndicator))
          .show();
      await tester.pump();
      await tester.pumpAndSettle();
      await refresh;
      final bar = tester.widget<ToolRefreshBar>(find.byType(ToolRefreshBar));
      expect(bar.failed, isTrue);
      expect(bar.refreshing, isFalse);
      expect(find.text('刷新失败，显示本地数据'), findsOneWidget);
      bar.onRefresh();
      await tester.pumpAndSettle();
      expect(find.text('重试后的商户'), findsOneWidget);
      expect(find.text('刷新失败，显示本地数据'), findsNothing);
      expect(find.text('已是最新数据'), findsOneWidget);
      expect(calls, 3);
    });

    testWidgets('首次加载失败：全页错误态重试，换月清空旧结果且迟到响应不回写', (tester) async {
      var calls = 0;
      final pending = <Completer<EcardBillPage>>[];
      await pump(
        tester,
        EcardBillsPage(
          loader: (month, page) {
            calls++;
            final c = Completer<EcardBillPage>();
            pending.add(c);
            if (calls == 1) c.completeError(ApiError('账单接口异常'));
            return c.future;
          },
        ),
      );
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.text('消费明细查询失败'), findsOneWidget);
      expect(find.text('账单接口异常'), findsOneWidget);
      await tester.tap(find.text('重试'));
      await tester.pump();
      expect(pending, hasLength(2));
      pending[1].complete(_page([_entry(title: '当前月新结果')]));
      await tester.pumpAndSettle();
      expect(find.text('当前月新结果'), findsOneWidget);
      expect(find.textContaining('-¥12.50'), findsOneWidget);
      // 切到上月：请求挂起，旧内容立刻清空。再从挂起态切回本月，旧月响应必须丢弃。
      await tester.tap(find.byKey(const ValueKey('ecard-bills-prev-month')));
      await tester.pump();
      expect(find.text('当前月新结果'), findsNothing);
      expect(find.text('正在查询…'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ecard-bills-next-month')));
      await tester.pump();
      expect(pending, hasLength(4));
      pending[3].complete(_page([_entry(title: '回到当前月')]));
      await tester.pumpAndSettle();
      expect(find.text('回到当前月'), findsOneWidget);
      pending[2].complete(_page([_entry(title: '迟到的上月数据')]));
      await tester.pumpAndSettle();
      expect(find.text('迟到的上月数据'), findsNothing);
      expect(find.text('回到当前月'), findsOneWidget);
      final next = tester.widget<IconButton>(
        find.byKey(const ValueKey('ecard-bills-next-month')),
      );
      expect(next.onPressed, isNull, reason: '未来月份不可选');
      expect(calls, 4);
    });

    testWidgets('左右横滑换月：右滑到上月、左滑回本月，本月再左滑不动', (tester) async {
      final now = DateTime.now();
      final prev = DateTime(now.year, now.month - 1);
      final asked = <DateTime>[];
      await pump(
        tester,
        EcardBillsPage(
          initialMonth: now,
          loader: (month, page) async {
            asked.add(month);
            return _page([_entry()]);
          },
        ),
      );
      await tester.pumpAndSettle();
      final list = find.byType(ListView);
      // 视口 450 逻辑像素宽：300px 慢拖过半屏，速度 0.67 屏/秒不到快甩门槛。
      const slow = Duration(milliseconds: 1000);

      // 手指向右 = 上个月
      await tester.timedDrag(list, const Offset(300, 0), slow);
      await tester.pumpAndSettle();
      expect(find.text('${prev.year}年${prev.month}月'), findsOneWidget);
      expect(asked.last, prev);

      // 手指向左 = 下个月：回到当前月
      await tester.timedDrag(list, const Offset(-300, 0), slow);
      await tester.pumpAndSettle();
      expect(find.text('${now.year}年${now.month}月'), findsOneWidget);

      // 当前月再左滑：未来月份不可选，不动也不再请求
      final calls = asked.length;
      await tester.timedDrag(list, const Offset(-300, 0), slow);
      await tester.pumpAndSettle();
      expect(find.text('${now.year}年${now.month}月'), findsOneWidget);
      expect(asked.length, calls);
      expect(tester.takeException(), isNull);
    });

    testWidgets('横滑判定：慢速小幅拖动不换月，快甩换月', (tester) async {
      final now = DateTime.now();
      final prev = DateTime(now.year, now.month - 1);
      var calls = 0;
      await pump(
        tester,
        EcardBillsPage(
          initialMonth: now,
          loader: (month, page) async {
            calls++;
            return _page([_entry()]);
          },
        ),
      );
      await tester.pumpAndSettle();
      final list = find.byType(ListView);

      // 不到 1/10 屏、约 0.09 屏/秒：当作误触
      await tester.timedDrag(
        list,
        const Offset(40, 0),
        const Duration(milliseconds: 1000),
      );
      await tester.pumpAndSettle();
      expect(find.text('${now.year}年${now.month}月'), findsOneWidget);
      expect(calls, 1);

      // 不到半屏但约 4.4 屏/秒：快甩借一格
      await tester.timedDrag(
        list,
        const Offset(200, 0),
        const Duration(milliseconds: 100),
      );
      await tester.pumpAndSettle();
      expect(find.text('${prev.year}年${prev.month}月'), findsOneWidget);
      expect(calls, 2);
    });

    testWidgets('加载更多：追加分页、失败保留记录并原处重试、末页停止', (tester) async {
      var page2Calls = 0;
      final pages = <int>[];
      await pump(
        tester,
        EcardBillsPage(
          loader: (month, page) async {
            pages.add(page);
            if (page == 1) {
              return _page(
                [_entry(title: '第一页商户')],
                totalPages: 2,
                hasMore: true,
              );
            }
            page2Calls++;
            if (page2Calls == 1) throw ApiError('网络中断');
            return _page(
              [_entry(title: '第二页商户')],
              page: 2,
              totalPages: 2,
              expense: null,
              recharge: null,
            );
          },
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('加载更多'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ecard-bills-load-more')));
      await tester.pumpAndSettle();
      expect(find.text('第一页商户'), findsOneWidget);
      expect(find.text('网络中断'), findsOneWidget);
      expect(find.text('第二页商户'), findsNothing);
      await tester.tap(find.widgetWithText(TextButton, '重试'));
      await tester.pumpAndSettle();
      expect(find.text('第一页商户'), findsOneWidget);
      expect(find.text('第二页商户'), findsOneWidget);
      expect(find.text('没有更多记录了'), findsOneWidget);
      expect(find.text('¥12.50'), findsOneWidget, reason: '后续页缺合计时保留第一页合计');
      expect(pages, [1, 2, 2]);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('主屏入口即使风险提醒拦截付款码也能打开只读消费明细', (tester) async {
      AppState.I.demo = true;
      PluginRegistry.I = PluginRegistry(features: const [EcardPlugin()]);
      const wakelock =
          'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle';
      tester.binding.defaultBinaryMessenger.setMockMessageHandler(
        wakelock,
        (_) async =>
            const StandardMessageCodec().encodeMessage(<Object?>[null]),
      );
      await pump(tester, const EcardPage());
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ecard-bills-entry')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ecard-bills-entry')));
      await tester.pumpAndSettle();
      expect(find.byType(EcardBillsPage), findsOneWidget);
      expect(find.text('校园卡消费明细'), findsOneWidget);
      expect(find.text('第一食堂一层'), findsWidgets);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('360 逻辑像素窄屏：长商户、渠道、方式与大金额不溢出', (tester) async {
      final long = '超长商户与校园卡消费渠道名称用于检查窄屏布局是否完整换行' * 4;
      await pump(
        tester,
        EcardBillsPage(
          loader: (month, page) async => _page(
            [
              _entry(
                title: long,
                billName: long,
                routeInfo: long,
                amount: 1234567890.12,
              ),
              _entry(
                kind: EcardBillKind.recharge,
                billName: long,
                routeInfo: long,
                amount: 9876543210.98,
              ),
            ],
            expense: 1234567890.12,
            recharge: 9876543210.98,
          ),
        ),
        size: const Size(720, 1600),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.textContaining('-¥1234567890.12'), findsOneWidget);
      expect(find.textContaining('+¥9876543210.98'), findsOneWidget);
    });
  });
}
