import 'package:campus_core/campus_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_activities/plugin_activities.dart';
import 'package:plugin_score/plugin_score.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 二级视图（我的报名 / 加分明细）必须尊重「工具页自动刷新」开关：
/// 有缓存且开关关闭时切过去不能偷偷拉网络；缓存为空时才允许拉一次。
void main() {
  const scoreCache = {
    'data': {
      'student': {'xh': '25110001', 'xm': '张三', 'nj': '2025'},
      'total': 8,
      'credit': 5,
      'groups': [],
    },
  };
  const creditCache = {
    'records': [
      {
        'name': '缓存记录',
        'credit': '0.20',
        'start': '2026-12-01 10:00:00',
        'dldm': '思想成长',
        'lbdm': '讲座',
        'status': '通过',
      },
    ],
  };
  const activitiesCache = {
    'data': {
      'activities': [
        {
          'id': 'a1',
          'name': '缓存活动',
          'host': '主办方',
          'start': '2026-12-01 10:00:00',
          'end': '2026-12-01 12:00:00',
          'bm_start': '2026-11-20 10:00:00',
          'bm_end': '2026-11-30 10:00:00',
        },
      ],
    },
  };
  const signedCache = {
    'items': [
      {
        'id': 's1',
        'name': '缓存报名',
        'start': '2026-12-01 10:00:00',
        'end': '2026-12-01 12:00:00',
        'status_text': '已报名',
        'dlmc': '思想成长',
        'lbmc': '讲座',
      },
    ],
  };

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    AppState.I.demo = false;
    AppState.I.mode = AppMode.server;
    AppState.I.serverUrl = ''; // 请求会立即失败：测试不碰真网络
    AppState.I.token = null;
    AppState.I.autoRefreshTools = false;
    await ToolPageCache.write('score', scoreCache);
    await ToolPageCache.write('score.credits', creditCache);
    await ToolPageCache.write('activities', activitiesCache);
    await ToolPageCache.write('activities.signed', signedCache);
    final sp = await SharedPreferences.getInstance();
    // 达标线用本地缓存顶掉 3 秒的远端配置请求
    await sp.setString('score_targets_v1', '{}');
    await sp.setInt(
      'score_targets_v1_at',
      DateTime.now().millisecondsSinceEpoch,
    );
  });

  tearDown(() {
    AppState.I.autoRefreshTools = true;
    AppState.I.demo = false;
    AppState.I.serverUrl = '';
    AppState.I.token = null;
  });

  ToolRefreshBar visibleBar(WidgetTester tester) {
    final finder = find.byType(ToolRefreshBar);
    expect(finder, findsOneWidget);
    return tester.widget<ToolRefreshBar>(finder);
  }

  Future<void> openScoreCredits(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: ScorePage()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('加分明细'));
    await tester.pumpAndSettle();
  }

  Future<void> openActivitiesSigned(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: ActivitiesPage()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('我的报名'));
    await tester.pumpAndSettle();
  }

  testWidgets('关自动刷新：加分明细有缓存时切过去不请求，直接显示缓存', (tester) async {
    AppState.I.autoRefreshTools = false;
    await openScoreCredits(tester);
    expect(find.text('缓存记录'), findsOneWidget);
    final bar = visibleBar(tester);
    expect(bar.fromCache, isTrue);
    expect(bar.failed, isFalse);
    expect(bar.refreshing, isFalse);
  });

  testWidgets('开自动刷新：加分明细有缓存时仍会请求一次（失败保留缓存）', (tester) async {
    AppState.I.autoRefreshTools = true;
    await openScoreCredits(tester);
    expect(find.text('缓存记录'), findsOneWidget);
    final bar = visibleBar(tester);
    expect(bar.failed, isTrue, reason: '空 serverUrl 下请求失败，说明确实尝试过');
  });

  testWidgets('关自动刷新：我的报名有缓存时切过去不请求，直接显示缓存', (tester) async {
    AppState.I.autoRefreshTools = false;
    await openActivitiesSigned(tester);
    expect(find.text('缓存报名'), findsOneWidget);
    final bar = visibleBar(tester);
    expect(bar.fromCache, isTrue);
    expect(bar.failed, isFalse);
    expect(bar.refreshing, isFalse);
  });

  testWidgets('开自动刷新：我的报名有缓存时仍会请求一次（失败保留缓存）', (tester) async {
    AppState.I.autoRefreshTools = true;
    await openActivitiesSigned(tester);
    expect(find.text('缓存报名'), findsOneWidget);
    final bar = visibleBar(tester);
    expect(bar.failed, isTrue);
  });
}
