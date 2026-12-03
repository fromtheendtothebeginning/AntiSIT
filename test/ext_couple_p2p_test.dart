import 'package:plugin_ext/plugin_ext.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 情侣课表的局域网 P2P：起两个服务（host / guest），走真实 HttpServer + 本机回环。
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    CoupleP2PService.debugLoopback = true;
  });

  tearDown(() {
    CoupleP2PService.debugLoopback = false;
  });

  test('扫码直连：双方各拿对方课表，sync 互推，leave 双方解绑', () async {
    final host = CoupleP2PService(extId: 'p2p-host-1');
    final guest = CoupleP2PService(extId: 'p2p-guest-1');
    addTearDown(host.dispose);
    addTearDown(guest.dispose);

    final invite = await host.invite(name: '甲');
    final code = '${invite['code']}';
    expect(RegExp(r'^[23456789A-HJ-NP-Z]{6}$').hasMatch(code), isTrue);
    final deepLink = '${invite['deep_link']}';
    expect(deepLink, startsWith('antisit-couple://pair?code='));

    final joined = await guest.join(deepLink);
    expect(joined['paired'], isTrue, reason: 'guest 应立刻拿到 host 的课表');

    final hostStatus = await host.status();
    expect(hostStatus['paired'], isTrue, reason: 'host 收完 /pair 应变成已配对');
    expect(hostStatus['partner_timetable'], isNotNull);
    expect(hostStatus['transport'], 'lan');

    // 用户改备注名 / 更新课表：同步到对方
    await guest.sync({
      'name': '乙',
      'data': {
        'semester': {'key': '2025-3', 'week': 1},
        'courses': [
          {'name': '大学物理', 'day': 2, 'slotStart': 3, 'slotEnd': 4},
        ],
      },
    });
    final hostAfter = await host.status();
    expect((hostAfter['partner'] as Map)['nickname'], '乙');
    final partnerTable = hostAfter['partner_timetable'] as Map;
    expect((partnerTable['data'] as Map)['courses'], hasLength(1));

    await host.sync({
      'name': '甲',
      'data': {
        'semester': {'key': '2025-3', 'week': 1},
        'courses': [
          {'name': '高等数学', 'day': 0, 'slotStart': 0, 'slotEnd': 1},
        ],
      },
    });
    final guestAfter = await guest.status();
    expect((guestAfter['partner'] as Map)['nickname'], '甲');
    expect(
      ((guestAfter['partner_timetable'] as Map)['data'] as Map)['courses'],
      hasLength(1),
    );

    await guest.leave();
    expect((await guest.status())['paired'], isFalse);
    // /leave 会通知 host；等这一路 HTTP 回来
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect((await host.status())['paired'], isFalse);
  });

  test('只输 6 位码：没有 UDP 发现时给出人话错误', () async {
    final host = CoupleP2PService(extId: 'p2p-host-2');
    final guest = CoupleP2PService(extId: 'p2p-guest-2');
    addTearDown(host.dispose);
    addTearDown(guest.dispose);
    await host.invite();
    // 这个码在测试里不会通过 UDP 发现（回环下没有广播），应快速失败而不是挂住。
    await expectLater(
      guest.join('K7M2QP'),
      throwsA(predicate((e) => '$e'.contains('没找到这个配对码'))),
    );
  });

  test('码解析：deep link / 纯码 / 非法串', () {
    expect(
      ExtCoupleChannel.extractCode('antisit-couple://pair?code=AB23CD'),
      'AB23CD',
    );
    expect(ExtCoupleChannel.extractCode(' ab2-3cd '), 'AB23CD');
    expect(ExtCoupleChannel.extractCode('hello'), isNull);
  });
}
