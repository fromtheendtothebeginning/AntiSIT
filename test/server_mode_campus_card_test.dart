import 'dart:io';

import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 服务器模式下的校园码 / 电费 / 校园卡充值：校付宝是公网接口，**由本机直连**，
/// 与服务器地址是否可达无关。这里把 `serverUrl` 留空（任何走服务器的调用都会立刻抛
/// `api.noServerUrl`），再把学校档案指到本地模拟校园服务，跑真 HTTP 验证：
/// 取码、查电费、充电费、校园卡充值下单都通，且电费历史仍然只从服务器读。
///
/// 不能初始化 TestWidgetsFlutterBinding：它会把 HttpClient 换成一律回 400 的假实现。
void main() {
  final mock = MockCampusServer.instance;

  setUpAll(() async => mock.start());
  tearDownAll(() async => mock.stop());

  CampusCreds cardCreds() => CampusCreds()
    ..studentId = MockCampusServer.studentId
    ..payPassword = MockCampusServer.payPassword
    ..dorm = MockCampusServer.dorm
    ..realName = MockCampusServer.realName;

  setUp(() async {
    HttpOverrides.global = null; // 保险：确保 HttpClient 不被测试框架拦截
    SharedPreferences.setMockInitialValues({});
    await mock.stop();
    await mock.start(); // 每个用例独立会话：校园卡 / 电费余额回到初始值
    await CampusDirect.I.disconnect();
    AppState.I
      ..demo = false
      ..mode = AppMode.server
      ..token = 'server-token'
      ..serverUrl =
          '' // 故意留空：走服务器的调用一律立刻失败
      ..school = mock.profile()
      ..studentInfo = null
      ..creds = cardCreds();
  });

  tearDown(() async {
    await CampusDirect.I.disconnect();
    AppState.I
      ..demo = false
      ..token = null
      ..serverUrl = ''
      ..mode = AppMode.server
      ..school = SchoolProfile.sit()
      ..studentInfo = null
      ..creds = CampusCreds();
  });

  group('服务器模式：校园码 / 电费直连校付宝', () {
    test('取码 + 卡余额：服务器地址为空也能出码', () async {
      final r = await ApiClient.I.ecard();
      final data = r['data'] as Map<String, dynamic>;
      expect(
        '${data['code']}',
        startsWith('MOCK|${MockCampusServer.studentId}'),
      );
      expect(data['card_balance'], 56.70);
      expect(data['refresh'], 55);
    });

    test('消费明细只读：服务器模式同样本机直连，支持月份边界与分页', () async {
      final page2 = await ApiClient.I.ecardBills(
        month: DateTime(2026, 12),
        page: 2,
        pageSize: 5,
      );
      expect(page2.entries, hasLength(5));
      expect(page2.page, 2);
      expect(page2.totalPages, 6);
      expect(page2.hasMore, isTrue);
      expect(page2.expenseTotal, isNotNull);
      expect(page2.rechargeTotal, 200);

      final feb = await ApiClient.I.ecardBills(
        month: DateTime(2024, 2),
        page: 1,
        pageSize: 30,
      );
      expect(feb.entries, hasLength(26));
      expect(feb.hasMore, isFalse);
      expect(feb.entries.first.paidAt, DateTime(2024, 2, 26, 8));
    });

    test('消费明细缺少支付密码：先报凭据指引，不发账单请求', () async {
      AppState.I.creds.payPassword = '';
      await expectLater(
        ApiClient.I.ecardBills(month: DateTime(2026, 12)),
        throwsA(
          isA<ApiError>().having(
            (e) => e.message,
            'message',
            contains('缺少校园卡支付密码'),
          ),
        ),
      );
      expect(mock.debugRequests, isEmpty);
    });

    test('电费查询：余额 / 校园卡余额 / 寝室', () async {
      final r = await ApiClient.I.electricityQuery();
      final data = r['data'] as Map<String, dynamic>;
      expect(data['balance'], 23.45);
      expect(data['card_balance'], 56.70);
      expect('${data['dorm']}', MockCampusServer.dorm);
    });

    test('后台巡检可不写本机历史：recordHistory=false 不追加', () async {
      Future<List<dynamic>> local() async {
        final h = await CampusDirect.I.electricityHistory(days: 1);
        return (h['records'] as List?) ?? const [];
      }

      expect(await local(), isEmpty);
      await ApiClient.I.electricityQuery(recordHistory: false);
      expect(await local(), isEmpty);
      await ApiClient.I.electricityQuery();
      expect(await local(), hasLength(1));
    });

    test('电费充值：扣款走校园卡余额，到账后余额变化', () async {
      final r = await ApiClient.I.electricityRecharge(50);
      expect(r['ok'], isTrue);
      expect((r['data'] as Map)['amount'], 50);

      final after = await ApiClient.I.electricityQuery();
      expect((after['data'] as Map)['balance'], 73.45);
    });

    test('校园卡充值：拿回支付宝 H5 表单（服务器模式以前直接不支持）', () async {
      final r = await ApiClient.I.ecardRecharge(20);
      final order = r['data'] as Map<String, dynamic>;
      expect('${order['refno']}', startsWith('MOCK'));
      expect('${order['html']}', contains('openapi.alipay.com'));
      expect(order['amount'], 20);
    });

    test('姓名留空时用本机学工快照补全并回填凭据', () async {
      AppState.I.creds.realName = '';
      AppState.I.studentInfo = {'xm': MockCampusServer.realName};

      final r = await ApiClient.I.ecard();
      expect(r['ok'], isTrue);
      expect(AppState.I.creds.realName, MockCampusServer.realName);
    });

    test('缺学号 / 缺支付密码：抛带填写指引的错误，不发请求', () async {
      AppState.I.creds.studentId = '';
      await expectLater(
        ApiClient.I.ecard(),
        throwsA(
          isA<ApiError>().having((e) => e.message, 'message', contains('缺少学号')),
        ),
      );

      AppState.I.creds
        ..studentId = MockCampusServer.studentId
        ..payPassword = '';
      await expectLater(
        ApiClient.I.electricityQuery(),
        throwsA(
          isA<ApiError>().having(
            (e) => e.message,
            'message',
            contains('缺少校园卡支付密码'),
          ),
        ),
      );
    });

    test('电费历史仍然只从服务器读：服务器地址为空 → 报错，不走本机记录', () async {
      await expectLater(
        ApiClient.I.electricityHistory(days: 7),
        throwsA(isA<ApiError>()),
      );
    });
  });
}
