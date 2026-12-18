import 'dart:io';

import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

CourseScope _scope(String id) => CourseScope(
  id: id,
  name: id,
  params: const {'xkkz_id': 'KZ', 'kklxdm': '1'},
);

const _offer = CourseOffer(
  id: 'K001',
  name: '高等数学',
  teacher: '',
  time: '',
  location: '',
  credit: '',
  capacity: null,
  selected: null,
  scopeId: 's',
  raw: {},
);

const _section = CourseSection(
  id: 'JXB1',
  courseId: 'K001',
  name: '',
  teacher: '',
  time: '',
  location: '',
  capacity: null,
  selected: null,
  raw: {},
);

const _selected = SelectedCourse(
  id: 'JXB1',
  name: '高等数学',
  teacher: '',
  courseId: 'K001',
  sectionId: 'JXB1',
);

void main() {
  test('四类读缓存按 TTL 命中与过期', () {
    var now = DateTime(2026, 1, 1);
    final cache = CourseSelectCache(now: () => now);
    const ns = 'server|school|account';

    cache.writeScopes(ns, [_scope('s')]);
    cache.writeOffers(ns, 'offers', [_offer]);
    cache.writeSections(ns, 'sections', [_section]);
    cache.writeSelected(ns, 'selected', [_selected]);

    expect(cache.readScopes(ns), hasLength(1));
    expect(cache.readOffers(ns, 'offers'), hasLength(1));
    expect(cache.readSections(ns, 'sections'), hasLength(1));
    expect(cache.readSelected(ns, 'selected'), hasLength(1));

    now = now.add(const Duration(seconds: 15));
    expect(cache.readScopes(ns), hasLength(1));
    expect(cache.readOffers(ns, 'offers'), hasLength(1));
    expect(cache.readSections(ns, 'sections'), isNull);
    expect(cache.readSelected(ns, 'selected'), isNull);

    now = now.add(const Duration(seconds: 15));
    expect(cache.readOffers(ns, 'offers'), isNull);
    expect(cache.readScopes(ns), hasLength(1));

    now = now.add(const Duration(seconds: 30));
    expect(cache.readScopes(ns), isNull);
  });

  test('空列表也是有效缓存，不会被当成未命中', () {
    final cache = CourseSelectCache();
    cache.writeOffers('ns', 'empty', const []);
    expect(cache.readOffers('ns', 'empty'), isNotNull);
    expect(cache.readOffers('ns', 'empty'), isEmpty);
  });

  test('命名空间切换会清空旧缓存，clear 清空全部', () {
    final cache = CourseSelectCache();
    cache.writeScopes('ns-a', [_scope('a')]);
    cache.writeOffers('ns-a', 'offers', [_offer]);
    expect(cache.readOffers('ns-a', 'offers'), hasLength(1));

    expect(cache.readScopes('ns-b'), isNull);
    expect(cache.readScopes('ns-a'), isNull, reason: '切到 ns-b 后旧命名空间已清空');

    cache.writeScopes('ns-a', [_scope('a')]);
    cache.clear();
    expect(cache.readScopes('ns-a'), isNull);
  });

  test('参数摘要与插入顺序无关，值不同则摘要不同', () {
    final a = courseSelectParamsFingerprint({'kklxdm': '1', 'xkkz_id': 'KZ'});
    final b = courseSelectParamsFingerprint({'xkkz_id': 'KZ', 'kklxdm': '1'});
    final c = courseSelectParamsFingerprint({'xkkz_id': 'KZ', 'kklxdm': '2'});
    expect(a, b);
    expect(a, isNot(c));
    expect(courseSelectFingerprint('same'), courseSelectFingerprint('same'));
  });

  group('直连 ApiClient 缓存', () {
    final mock = MockCampusServer.instance;

    setUpAll(() async {
      HttpOverrides.global = null;
      await mock.start();
    });
    tearDownAll(() async => mock.stop());
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      SecureStore.I = MemorySecureStore();
      await AppState.I.load();
      await CampusDirect.I.disconnect();
      await mock.stop();
      await mock.start();
      mock.debugResetCourseSelection();
      AppState.I
        ..demo = false
        ..mode = AppMode.direct
        ..school = mock.profile()
        ..creds = (CampusCreds()
          ..studentId = MockCampusServer.studentId
          ..password = MockCampusServer.password);
      CampusDirect.I.captchaPrompt = (image, hint, refresh, {error}) async {
        return hint.contains('教务')
            ? (mock.debugJwxtCaptcha ?? '')
            : (mock.debugAuthCaptcha ?? '');
      };
      CourseSelectCache.I.clear();
    });
    tearDown(CourseSelectCache.I.clear);

    int offerHits() => mock.debugRequests
        .where(
          (r) => r.endsWith('/jwglxt/xsxk/zzxkyzb_cxZzxkYzbPartDisplay.html'),
        )
        .length;

    test('读缓存命中、force 刷新、会话失效清缓存', () async {
      final scopes = await ApiClient.I.courseScopes();
      final offers = await ApiClient.I.courseOffers(scopes.first);
      expect(offers, isNotEmpty);

      final base = offerHits();
      await ApiClient.I.courseOffers(scopes.first);
      expect(offerHits(), base, reason: 'TTL 内应命中缓存');
      await ApiClient.I.courseOffers(scopes.first, force: true);
      expect(offerHits(), base + 1);

      mock.debugCourseReadStatus = 401;
      await expectLater(
        ApiClient.I.courseOffers(scopes.first, force: true),
        throwsA(
          isA<ApiError>().having((e) => e.sessionLost, 'sessionLost', isTrue),
        ),
      );
      mock.debugCourseReadStatus = null;
      final beforeRetry = offerHits();
      await ApiClient.I.courseOffers(scopes.first);
      expect(offerHits(), beforeRetry + 1, reason: '会话失效后读缓存应已清空');
    });
  });
}
