import 'dart:convert';

import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_ext/plugin_ext.dart';
import 'package:plugin_timetable/plugin_timetable.dart' show TimetablePlugin;
import 'package:shared_preferences/shared_preferences.dart';

/// 新增拓展接口（外部应用 / 微信小程序 / 二维码 / 扫码 / 课表）的回归。
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TimetableStore.instance.resetForImport();
  });

  tearDown(() {
    ExtAppLaunch.debugLaunch = null;
    TimetableStore.instance.resetForImport();
  });

  Future<ExtBridge> bridgeFor(
    WidgetTester tester, {
    String id = 'e1',
    bool gated = true,
    List<String> permissions = const [],
  }) async {
    late ExtBridge bridge;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) {
              bridge = ExtBridge(
                extId: id,
                context: ctx,
                item: ExtensionItem(
                  id: id,
                  name: '测试拓展',
                  url: 'https://example.com',
                  permissionsEnforced: gated,
                  permissions: permissions,
                ),
              );
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    return bridge;
  }

  group('微信小程序 / 外部应用', () {
    test('拼明文 URL Scheme：appid + path + query + envVersion', () async {
      final launched = <Uri>[];
      ExtAppLaunch.debugLaunch = (uri) async {
        launched.add(uri);
        return true;
      };
      final r = await ExtAppLaunch.openMiniProgram({
        'appid': 'wx1234567890abcdef',
        'path': '/pages/course/detail',
        'query': 'id=1&from=share',
        'envVersion': 'trial',
      });
      expect(r['mode'], 'scheme');
      expect(launched, hasLength(1));
      final got = launched.single;
      expect(got.scheme, 'weixin');
      expect(got.host, 'dl');
      expect(got.path, '/business/');
      expect(got.queryParameters['appid'], 'wx1234567890abcdef');
      expect(got.queryParameters['path'], 'pages/course/detail');
      expect(got.queryParameters['query'], 'id=1&from=share');
      expect(got.queryParameters['env_version'], 'trial');
    });

    test('直接传 scheme：只认 weixin://dl/business/', () async {
      ExtAppLaunch.debugLaunch = (_) async => true;
      final r = await ExtAppLaunch.openMiniProgram({
        'scheme': 'weixin://dl/business/?t=abc',
      });
      expect(r['mode'], 'scheme');
      await expectLater(
        ExtAppLaunch.openMiniProgram({'scheme': 'weixin://other/path'}),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('scheme 拉不起来时用 urlLink 兜底', () async {
      final launched = <Uri>[];
      ExtAppLaunch.debugLaunch = (uri) async {
        launched.add(uri);
        return uri.scheme == 'https';
      };
      final r = await ExtAppLaunch.openMiniProgram({
        'scheme': 'weixin://dl/business/?t=abc',
        'urlLink': 'https://wxaurl.cn/abc',
      });
      expect(r['mode'], 'urlLink');
      expect(launched.last.toString(), 'https://wxaurl.cn/abc');
    });

    test('只给 URL Link 也能打开（交给浏览器落地页）', () async {
      final launched = <Uri>[];
      ExtAppLaunch.debugLaunch = (uri) async {
        launched.add(uri);
        return true;
      };
      final r = await ExtAppLaunch.openMiniProgram({
        'urlLink': 'https://wxaurl.cn/only-link',
      });
      expect(r['mode'], 'urlLink');
      expect(launched.single.toString(), 'https://wxaurl.cn/only-link');
    });

    test('AppID / 路径 / envVersion 不合法都拒绝', () async {
      ExtAppLaunch.debugLaunch = (_) async => true;
      await expectLater(
        ExtAppLaunch.openMiniProgram({'appid': 'wx1', 'path': 'pages/a'}),
        throwsA(isA<ArgumentError>()),
      );
      await expectLater(
        ExtAppLaunch.openMiniProgram({
          'appid': 'wx1234567890abcdef',
          'path': '',
        }),
        throwsA(isA<ArgumentError>()),
      );
      await expectLater(
        ExtAppLaunch.openMiniProgram({
          'appid': 'wx1234567890abcdef',
          'path': 'pages/a',
          'envVersion': 'beta',
        }),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('外部链接：允许 https / 应用 scheme，拒绝 file 与 intent', () async {
      final launched = <Uri>[];
      ExtAppLaunch.debugLaunch = (uri) async {
        launched.add(uri);
        return true;
      };
      await ExtAppLaunch.openExternal({'url': 'https://example.com/x'});
      await ExtAppLaunch.openExternal({
        'url': 'alipays://platformapi/startapp?x=1',
      });
      expect(launched.map((u) => u.scheme), ['https', 'alipays']);
      await expectLater(
        ExtAppLaunch.openExternal({'url': 'file:///etc/passwd'}),
        throwsA(isA<ArgumentError>()),
      );
      await expectLater(
        ExtAppLaunch.openExternal({'url': 'intent://x#Intent;end'}),
        throwsA(isA<ArgumentError>()),
      );
    });
  });

  group('情侣课表配对码', () {
    test('从纯码 / deep link / 带前后缀的文本里提取', () {
      expect(ExtCoupleChannel.extractCode('K7M2QP'), 'K7M2QP');
      expect(ExtCoupleChannel.extractCode(' k7m-2qp '), 'K7M2QP');
      expect(
        ExtCoupleChannel.extractCode('antisit://couple?code=AB23CD'),
        'AB23CD',
      );
      expect(ExtCoupleChannel.extractCode('配对码：AB23CD，10 分钟内有效'), 'AB23CD');
      expect(ExtCoupleChannel.extractCode('你好'), isNull);
      expect(ExtCoupleChannel.extractCode('https://example.com'), isNull);
    });
  });

  group('二维码', () {
    test('返回内联 SVG，模块数正常', () {
      final r = ExtQr.render({'text': 'antisit://couple?code=ABC234'});
      expect(r['svg'], contains('<svg'));
      expect(r['svg'], contains('<path'));
      expect(r['modules'], greaterThan(10));
    });

    test('空内容 / 超长内容拒绝', () {
      expect(
        () => ExtQr.render({'text': '   '}),
        throwsA(isA<ArgumentError>()),
      );
      expect(
        () => ExtQr.render({'text': 'x' * (ExtQr.maxChars + 1)}),
        throwsA(isA<ArgumentError>()),
      );
    });
  });

  test('版本比较：dev.2 < 1.48.3，且 dev.2 > dev.1', () {
    expect(compareVersions('1.48.3-dev.2', '1.48.3'), lessThan(0));
    expect(compareVersions('1.48.3', '1.48.3-dev.2'), greaterThan(0));
    expect(compareVersions('1.48.3-dev.2', '1.48.3-dev.1'), greaterThan(0));
    expect(compareVersions('1.48.3-dev.2', '1.48.3-dev.2'), 0);
    expect(compareVersions('1.48.3', '1.48.2'), greaterThan(0));
  });

  test('minAppVersion：dev.2 与正式 1.48.3 都满足，dev.1 不满足', () {
    const item = ExtensionItem(
      id: 'sit.couple-timetable',
      name: '情侣课表',
      url: 'https://example.com',
      minAppVersion: '1.48.3-dev.2',
    );
    expect(item.needsNewerApp('1.48.3-dev.2'), isFalse);
    expect(item.needsNewerApp('1.48.3'), isFalse);
    expect(item.needsNewerApp('1.48.3-dev.1'), isTrue);
    expect(item.needsNewerApp('1.48.2'), isTrue);
  });

  test('新权限：接口映射与中文说明齐全', () {
    expect(
      kSensitivePermissions,
      containsAll(['camera', 'timetable', 'couple', 'open']),
    );
    expect(kMethodPermissions['scan.open'], 'camera');
    expect(kMethodPermissions['timetable.get'], 'timetable');
    expect(kMethodPermissions['couple.status'], 'couple');
    expect(kMethodPermissions['app.openMiniProgram'], 'open');
    expect(kPermissionLabels['camera'], isNotEmpty);
    expect(kPermissionLabels['timetable'], isNotEmpty);
    expect(kPermissionLabels['couple'], isNotEmpty);
    expect(kPermissionLabels['open'], isNotEmpty);
    expect(kServicePermissions['scan'], 'camera');
    expect(kServicePermissions['timetable'], 'timetable');
    expect(kServicePermissions['couple'], 'couple');
  });

  testWidgets('没声明 open 的拓展调不动外部应用；ui.qr 不受影响', (tester) async {
    final bridge = await bridgeFor(tester);
    await expectLater(
      bridge.call('app.openExternal', {'url': 'https://example.com'}),
      throwsA(predicate((e) => '$e'.contains('没有声明'))),
    );
    final qr = await bridge.call('ui.qr', {'text': 'hello'});
    expect((qr as Map)['svg'], contains('<svg'));
  });

  testWidgets('没开扫一扫插件时 scan.open 给出明确错误', (tester) async {
    final bridge = await bridgeFor(tester, permissions: const ['camera']);
    await expectLater(
      bridge.call('scan.open', {}),
      throwsA(predicate((e) => '$e'.contains('扫一扫'))),
    );
  });

  testWidgets('timetable.get 读当前学期：课程 / 作息 / 当前周', (tester) async {
    final oldRegistry = PluginRegistry.I;
    addTearDown(() => PluginRegistry.I = oldRegistry);
    PluginRegistry.I = PluginRegistry(features: const [TimetablePlugin()]);
    SharedPreferences.setMockInitialValues({
      'campus_timetable': jsonEncode({
        'version': 1,
        'nj': '2024',
        'active': '2025-3',
        'updatedAt': 1700000000000,
        'semesters': {
          '2025-3': {
            'name': '',
            'startDate': '2025-09-01',
            'weekCount': 20,
            'courses': [
              {
                'id': 'c1',
                'name': '高等数学',
                'place': 'A101',
                'teachers': '张老师',
                'day': 0,
                'slotStart': 0,
                'slotEnd': 1,
                'weekType': 'all',
                'weekStart': 1,
                'weekEnd': 16,
              },
            ],
            'events': [],
            'adjustments': [],
            'jwxt': {'weeks': {}},
          },
        },
      }),
    });
    await TimetableStore.instance.load();
    final bridge = await bridgeFor(tester, permissions: const ['timetable']);
    final snap = await bridge.call('timetable.get', {}) as Map;
    final semester = snap['semester'] as Map;
    expect(semester['key'], '2025-3');
    expect(semester['weekCount'], 20);
    expect(snap['slots']['starts'], hasLength(11));
    final courses = snap['courses'] as List;
    expect(courses, hasLength(1));
    expect(courses.single['name'], '高等数学');
    expect(courses.single['slotEnd'], 1);
  });

  testWidgets('没声明 timetable 的拓展读不到课表', (tester) async {
    final bridge = await bridgeFor(tester, permissions: const ['storage']);
    await expectLater(
      bridge.call('timetable.get', {}),
      throwsA(predicate((e) => '$e'.contains('没有声明'))),
    );
  });

  group('拍照（camera.capture）', () {
    test('权限表：拍照和扫码共用 camera 权限', () {
      expect(kMethodPermissions['camera.capture'], 'camera');
      expect(kMethodPermissions['camera.scan'], 'camera');
      expect(kMethodPermissions['camera.available'], 'camera');
      expect(kServicePermissions['camera'], 'camera');
      expect(kSensitivePermissions, contains('camera'));
    });

    testWidgets('没声明 camera 的拓展调不动拍照', (tester) async {
      final bridge = await bridgeFor(tester, permissions: const ['files']);
      await expectLater(
        bridge.call('camera.capture', const {}),
        throwsA(predicate((e) => '$e'.contains('没有声明'))),
      );
    });

    test('没有原生快门的环境给出明确错误，而不是静默返回 null', () async {
      // 桌面 / 测试环境（以及 iOS）没有原生相机入口：宁可 reject 让拓展提示，
      // 也不要回一个 null 让调用方误以为「用户取消了」。
      await expectLater(
        ExtCameraService.I.capture(const <String, Object?>{}),
        throwsA(isA<ArgumentError>()),
      );
    });
  });

  group('摄像头插件开关与实时串流', () {
    test('camera.setGuide：网页的 [[x,y]×4] 四边形能转成原生要的 {x,y} 点', () {
      final quad = ExtCameraService.parseGuideQuad([
        [0.1, 0.2],
        [0.9, 0.1],
        [0.8, 0.8],
        [0.2, 0.9],
      ]);
      expect(quad, isNotNull);
      expect(quad, hasLength(4));
      expect(quad![0]['x'], closeTo(0.1, 1e-9));
      expect(quad[0]['y'], closeTo(0.2, 1e-9));
      expect(quad[2]['x'], closeTo(0.8, 1e-9));
      // 对象写法也兼容
      final obj = ExtCameraService.parseGuideQuad([
        {'x': 0.1, 'y': 0.2},
        {'x': 0.9, 'y': 0.1},
        {'x': 0.8, 'y': 0.8},
        {'x': 0.2, 'y': 0.9},
      ]);
      expect(obj, isNotNull);
      expect(obj![3]['y'], closeTo(0.9, 1e-9));
      expect(ExtCameraService.parseGuideQuad(const []), isNull);
      expect(ExtCameraService.parseGuideQuad(null), isNull);
    });

    testWidgets('停用摄像头插件后拓展的 ctx.camera.* 全部不可用', (tester) async {
      final previous = PluginRegistry.I;
      addTearDown(() {
        PluginRegistry.I = previous;
      });
      PluginRegistry.I = PluginRegistry(
        features: const [_FakeCameraPlugin()],
        capabilities: const {PluginIds.camera: _FakeCameraCapability()},
      );
      final turned = await PluginRegistry.I.disable(PluginIds.camera);
      expect(turned, contains(PluginIds.camera));
      final bridge = await bridgeFor(tester, permissions: const ['camera']);
      expect(await bridge.call('camera.available', {}), isFalse);
      expect(await bridge.call('camera.setGuide', {'quad': null}), isFalse);
      await expectLater(
        bridge.call('camera.capture', const {}),
        throwsA(predicate((e) => '$e'.contains('摄像头插件已停用'))),
      );
      await expectLater(
        bridge.call('camera.scan', const {}),
        throwsA(predicate((e) => '$e'.contains('摄像头插件已停用'))),
      );
      // 重新开启后门放开（测试环境没有原生相机通道，应落到「平台不支持」而不是插件停用）
      await PluginRegistry.I.enable(PluginIds.camera);
      await expectLater(
        bridge.call('camera.scan', const {}),
        throwsA(predicate((e) => '$e'.contains('当前平台不支持'))),
      );
    });
  });
}

class _FakeCameraPlugin extends FeaturePlugin {
  const _FakeCameraPlugin();
  @override
  String get id => PluginIds.camera;
  @override
  String get name => '摄像头';
  @override
  String get description => '测试用摄像头插件';
  @override
  bool get defaultEnabled => true;
  @override
  bool get removable => true;
}

class _FakeCameraCapability extends CameraCapability {
  const _FakeCameraCapability();
  @override
  bool get available => true;
  @override
  CameraSession openSession({
    required ValueChanged<String> onDetected,
    Widget Function(CameraFailure failure)? errorBuilder,
  }) => throw UnimplementedError();
}
