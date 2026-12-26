import 'package:campus_core/campus_core.dart';
import 'package:campus_service/main.dart';
import 'package:campus_service/page_transitions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 页面转场：前进滑入 / 返回滑出 / 预测式返回就是这套默认返回动画并由手指驱动；手势靠往 flutter/backgesture 通道发消息模拟。
void main() {
  Future<void> backGesture(
    WidgetTester tester,
    String method, [
    Map<String, Object?> args = const {},
  ]) async {
    final message = const StandardMethodCodec().encodeMethodCall(
      MethodCall(method, args),
    );
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'flutter/backgesture',
      message,
      (_) {},
    );
    await tester.pump();
  }

  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(GlassPalette.light),
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        const Scaffold(body: Center(child: Text('第二页'))),
                  ),
                ),
                child: const Text('push'),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> dragTo(WidgetTester tester, double progress) async {
    final width = tester.view.physicalSize.width / tester.view.devicePixelRatio;
    await backGesture(tester, 'updateBackGestureProgress', <String, Object?>{
      'x': 5.0 + progress * width,
      'y': 300.0,
      'progress': progress,
      'swipeEdge': 0,
    });
  }

  Future<void> startGesture(WidgetTester tester) =>
      backGesture(tester, 'startBackGesture', <String, Object?>{
        'touchOffset': <double>[5.0, 300.0],
        'progress': 0.0,
        'swipeEdge': 0,
      });

  testWidgets('普通 push：新页从右侧滑入，两层同步左移（不再有「延后 22%」）', (tester) async {
    await pumpApp(tester);
    final width = tester.view.physicalSize.width / tester.view.devicePixelRatio;
    final settledOld = tester.getTopLeft(find.text('push')).dx;

    await tester.tap(find.text('push'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90)); // 520ms 的前 17%
    final early = tester.getTopLeft(find.text('第二页')).dx;
    expect(early, greaterThan(0), reason: '入场页应当从右侧滑入，动画中还没到 0');
    // 两层同步：顶页在动，下层就必须已经在让位（旧实现这里下层一动不动）
    final earlyOld = tester.getTopLeft(find.text('push')).dx;
    expect(
      earlyOld,
      lessThan(settledOld),
      reason: '顶页已经滑入时，旧页必须已经在左移；原地不动就是两层不同步',
    );
    expect(
      earlyOld,
      greaterThan(settledOld - 0.21 * width),
      reason: '左移不超过 20% 屏宽',
    );
    expect(
      find.ancestor(
        of: find.text('第二页'),
        matching: find.byType(FadeTransition),
      ),
      findsNothing,
      reason: '入场页不能淡入，否则上一页会从透明处透出来',
    );

    await tester.pump(const Duration(milliseconds: 170)); // 过半
    final midOld = tester.getTopLeft(find.text('push')).dx;
    expect(midOld, lessThan(earlyOld), reason: '旧页应当继续整体左移');
    expect(
      midOld,
      greaterThan(settledOld - 0.21 * width),
      reason: '左移不超过 20% 屏宽',
    );

    await tester.pumpAndSettle();
    final settledNew = tester.getTopLeft(find.text('第二页')).dx;
    expect(early, greaterThan(settledNew), reason: '入场页从右侧滑入，动画中在落位点右边');
    // 落位后旧页被 Navigator 置为 offstage（不绘制），查位置要带 skipOffstage: false
    expect(
      tester.getTopLeft(find.text('push', skipOffstage: false)).dx,
      closeTo(settledOld - 0.2 * width, 2),
      reason: '旧页最终停在左移 20% 处',
    );
  });

  testWidgets('普通返回：当前页整块向右滑出，下层页从 −20% 回到原位', (tester) async {
    await pumpApp(tester);
    final width = tester.view.physicalSize.width / tester.view.devicePixelRatio;
    await tester.tap(find.text('push'));
    await tester.pumpAndSettle();

    final newSettled = tester.getTopLeft(find.text('第二页')).dx;
    final oldCovered = tester
        .getTopLeft(find.text('push', skipOffstage: false))
        .dx;

    Navigator.of(tester.element(find.text('第二页'))).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80)); // 260ms 的前 31%

    final popping = tester.getTopLeft(find.text('第二页', skipOffstage: false)).dx;
    expect(popping, greaterThan(newSettled), reason: '返回时当前页应当向右滑出');
    final revealed = tester.getTopLeft(find.text('push')).dx;
    expect(revealed, greaterThan(oldCovered), reason: '下层页应当从 −20% 往右回到原位');
    expect(
      revealed,
      lessThanOrEqualTo(oldCovered + 0.2 * width + 1),
      reason: '下层页最多回到原位，不会越过去',
    );

    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('push')).dx,
      closeTo(oldCovered + 0.2 * width, 2),
      reason: '落位后下层页回到原位',
    );
  });

  testWidgets('普通返回：下层页全程与顶页同步平移，没有「先顿住、再猛冲、最后停住」', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('push'));
    await tester.pumpAndSettle();

    final settledTop = tester.getTopLeft(find.text('第二页')).dx;
    final startCovered = tester
        .getTopLeft(find.text('push', skipOffstage: false))
        .dx;

    Navigator.of(tester.element(find.text('第二页'))).pop();
    await tester.pump();

    double? prevTop;
    double? prevCov;
    final topMoves = <double>[];
    final covMoves = <double>[];
    // 260ms / 16ms ≈ 16 帧；采 16 帧，动画还没结束
    for (var i = 0; i < 16; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final top =
          tester.getTopLeft(find.text('第二页', skipOffstage: false)).dx -
          settledTop;
      final cov =
          tester.getTopLeft(find.text('push', skipOffstage: false)).dx -
          startCovered;
      if (prevTop != null) {
        topMoves.add(top - prevTop);
        covMoves.add(cov - prevCov!);
      }
      prevTop = top;
      prevCov = cov;
    }

    // 顶页还在动的时候，下层页必须也在动（旧实现这里会有连续几帧纹丝不动）
    for (var i = 0; i < topMoves.length; i++) {
      if (topMoves[i].abs() <= 2) continue;
      expect(
        covMoves[i].abs(),
        greaterThan(0.2),
        reason:
            '第 $i 帧：顶页动了 ${topMoves[i]}px，下层页却只动 '
            '${covMoves[i]}px——返回时两层脱节就是卡顿的来源',
      );
    }

    // 两层位移速度比恒定 = 20%（旧实现在中后段会突然飙到 40%+ 再归零）
    for (var i = 0; i < topMoves.length; i++) {
      if (topMoves[i].abs() <= 2) continue;
      expect(
        (covMoves[i] / topMoves[i]).abs(),
        closeTo(0.20, 0.03),
        reason: '第 $i 帧：两层速度比 ${covMoves[i] / topMoves[i]}，应恒为 20%',
      );
    }

    await tester.pumpAndSettle();
    expect(find.text('第二页'), findsNothing);
  });

  testWidgets('普通前进：两层同样全程同步平移', (tester) async {
    await pumpApp(tester);

    final settledOld = tester.getTopLeft(find.text('push')).dx;
    await tester.tap(find.text('push'));
    await tester.pump();

    double? prevNew;
    double? prevOld;
    final newMoves = <double>[];
    final oldMoves = <double>[];
    for (var i = 0; i < 16; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final nu = tester.getTopLeft(find.text('第二页')).dx;
      final od = tester.getTopLeft(find.text('push', skipOffstage: false)).dx;
      if (prevNew != null) {
        newMoves.add(nu - prevNew);
        oldMoves.add(od - prevOld!);
      }
      prevNew = nu;
      prevOld = od;
    }

    // 新页从左往右归位（负向），旧页同时左移（负向）：两者必须同帧一起动
    for (var i = 0; i < newMoves.length; i++) {
      if (newMoves[i].abs() <= 2) continue;
      expect(
        oldMoves[i].abs(),
        greaterThan(0.2),
        reason:
            '第 $i 帧：新页动了 ${newMoves[i]}px，旧页只动 '
            '${oldMoves[i]}px——前进时两层脱节',
      );
      expect(
        (oldMoves[i] / newMoves[i]).abs(),
        closeTo(0.20, 0.03),
        reason: '第 $i 帧：前进两层速度比 ${oldMoves[i] / newMoves[i]}，应恒为 20%',
      );
    }
    expect(settledOld, isNotNull);

    await tester.pumpAndSettle();
    expect(find.text('第二页'), findsOneWidget);
  });

  testWidgets('返回时长 260ms（比原先 320ms 更短），前进仍是 520ms', (tester) async {
    await pumpApp(tester);
    const builder = SlidePageTransitionsBuilder();
    expect(
      builder.reverseTransitionDuration,
      const Duration(milliseconds: 260),
    );
    expect(
      builder.transitionDuration,
      const Duration(milliseconds: 520),
      reason: '前进时长不动，只缩短返回',
    );

    await tester.tap(find.text('push'));
    await tester.pumpAndSettle();

    Navigator.of(tester.element(find.text('第二页'))).pop();
    await tester.pump();
    // 220ms：260ms 时长下应仍在动画中
    await tester.pump(const Duration(milliseconds: 220));
    expect(
      find.text('第二页', skipOffstage: false),
      findsOneWidget,
      reason: '260ms 时长下 220ms 还应处于动画中',
    );

    await tester.pumpAndSettle();
    expect(find.text('第二页'), findsNothing);
  });

  testWidgets('预测式返回：手势期间严格线性 + 放大（小幅度手指动作触发大幅度动画）', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('push'));
    await tester.pumpAndSettle();
    final width = tester.view.physicalSize.width / tester.view.devicePixelRatio;
    final newSettled = tester.getTopLeft(find.text('第二页')).dx;

    await startGesture(tester);
    expect(find.text('第二页'), findsOneWidget, reason: '手势开始还不能返回');

    // 线性 + 放大 2 倍：手指划 25% 屏宽 → 页面走 50%；划 40% → 走 80%
    await dragTo(tester, 0.25);
    final at25 = tester.getTopLeft(find.text('第二页')).dx - newSettled;
    await dragTo(tester, 0.40);
    final at40 = tester.getTopLeft(find.text('第二页')).dx - newSettled;

    expect(
      at25,
      closeTo(0.50 * width, 0.02 * width),
      reason: '手势 25% 应推进 50%（放大 2 倍、线性）',
    );
    expect(
      at40,
      closeTo(0.80 * width, 0.02 * width),
      reason: '手势 40% 应推进 80%（线性无曲线加速段）',
    );
    expect(
      at40 - at25,
      closeTo(0.30 * width, 0.02 * width),
      reason: '两段位移差应当与手指位移差成固定比例（严格线性）',
    );

    // 与默认返回同一套观感：不做整页透明度淡出、不做圆角裁剪
    expect(
      find.ancestor(of: find.text('第二页'), matching: find.byType(Opacity)),
      findsNothing,
      reason: '手势期间不该给整页套 Opacity',
    );
    expect(
      find.ancestor(of: find.text('第二页'), matching: find.byType(ClipRRect)),
      findsNothing,
      reason: '手势期间不做整页圆角裁剪',
    );

    await backGesture(tester, 'cancelBackGesture');
    await tester.pumpAndSettle();
    expect(
      tester
          .state<NavigatorState>(find.byType(Navigator))
          .userGestureInProgress,
      isFalse,
      reason: '取消收尾后同样不能留下 userGestureInProgress',
    );
    expect(find.text('第二页'), findsOneWidget, reason: '取消手势应当留在原页');
    expect(
      tester.getTopLeft(find.text('第二页')).dx,
      closeTo(newSettled, 1),
      reason: '取消后回到原位',
    );
  });

  testWidgets('预测式返回：拖动后松手提交才真的返回', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('push'));
    await tester.pumpAndSettle();

    await startGesture(tester);
    await dragTo(tester, 0.5);
    expect(find.text('第二页'), findsOneWidget, reason: '还没松手，不能自己返回');

    await backGesture(tester, 'commitBackGesture');
    await tester.pumpAndSettle();
    expect(find.text('第二页'), findsNothing);
    expect(find.text('push'), findsOneWidget);
    // 收尾必须把 userGestureInProgress 归零，否则真机上触摸会被一直吞掉
    expect(
      tester
          .state<NavigatorState>(find.byType(Navigator))
          .userGestureInProgress,
      isFalse,
      reason: '手势收尾后不能留下 userGestureInProgress，否则整屏点不动',
    );
  });

  testWidgets('预测式返回：松手后从当前位置播完，不从头重播', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('push'));
    await tester.pumpAndSettle();
    final width = tester.view.physicalSize.width / tester.view.devicePixelRatio;
    final settled = tester.getTopLeft(find.text('第二页')).dx;

    await startGesture(tester);
    await dragTo(tester, 0.3); // 放大 2 倍 → 页面已推进 60%
    final atRelease = tester.getTopLeft(find.text('第二页')).dx - settled;
    expect(
      atRelease,
      closeTo(0.6 * width, 0.02 * width),
      reason: '松手时应推进 60% 屏宽',
    );

    await backGesture(tester, 'commitBackGesture');
    await tester.pump(const Duration(milliseconds: 16));
    final after =
        tester.getTopLeft(find.text('第二页', skipOffstage: false)).dx - settled;
    expect(
      after,
      greaterThanOrEqualTo(atRelease - 1),
      reason: '松手后应当从当前位置继续往右播完，不能倒回起点重播',
    );

    await tester.pumpAndSettle();
    expect(find.text('第二页'), findsNothing, reason: '收尾后完成返回');
  });

  testWidgets('预测式返回：松手取消后从当前位置回弹，不跳回起点重播', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('push'));
    await tester.pumpAndSettle();
    final width = tester.view.physicalSize.width / tester.view.devicePixelRatio;
    final settled = tester.getTopLeft(find.text('第二页')).dx;

    await startGesture(tester);
    await dragTo(tester, 0.3);
    final atRelease = tester.getTopLeft(find.text('第二页')).dx - settled;

    await backGesture(tester, 'cancelBackGesture');
    await tester.pump(const Duration(milliseconds: 16));
    final after = tester.getTopLeft(find.text('第二页')).dx - settled;
    expect(
      after,
      lessThanOrEqualTo(atRelease + 1),
      reason: '取消（回弹）时位移只能往回收，不会先跳到别的值',
    );
    expect(
      after,
      greaterThan(atRelease - 0.3 * width),
      reason: '回弹也是连续的，不会一帧就回到 0',
    );
    expect(width, greaterThan(0));

    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('第二页')).dx,
      closeTo(settled, 1),
      reason: '取消后回到原位',
    );
  });

  testWidgets('淡化样式：1:1 跟手 + 页内同色遮罩淡出，不套整页 Opacity / 圆角 / 缩放，松手提交才返回', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    AppState.I.predictiveBackStyle = PredictiveBackStyle.fade;
    addTearDown(
      () => AppState.I.predictiveBackStyle = PredictiveBackStyle.slide,
    );
    await pumpApp(tester);
    await tester.tap(find.text('push'));
    await tester.pumpAndSettle();
    final width = tester.view.physicalSize.width / tester.view.devicePixelRatio;
    final settled = tester.getTopLeft(find.text('第二页')).dx;

    await startGesture(tester);
    await dragTo(tester, 0.4);
    // 旧样式是 1:1 跟手（没有新样式那个 2 倍放大）
    final shift = tester.getTopLeft(find.text('第二页')).dx - settled;
    expect(
      shift,
      closeTo(0.4 * width, 0.02 * width),
      reason: '淡化样式按手指位移 1:1 移动',
    );
    for (final type in [Opacity, ClipRRect, Transform]) {
      final ancestors = find.ancestor(
        of: find.text('第二页'),
        matching: find.byType(type),
      );
      if (type == Transform) {
        // Transform 只允许位移，不允许缩放（旧淡出样式的 0.96~1.0 缩放已去掉）。
        for (final t in tester.widgetList<Transform>(ancestors)) {
          final m = t.transform.storage;
          expect(m[0], closeTo(1, 1e-6), reason: '手势画面不做缩放');
          expect(m[5], closeTo(1, 1e-6), reason: '手势画面不做缩放');
          expect(m[10], closeTo(1, 1e-6));
        }
      } else {
        expect(ancestors, findsNothing, reason: '手势期间整页不再套 $type');
      }
    }
    // 淡化由页面里一层向背景色靠拢的纯色遮罩表达：40% 位移时遮罩不透明度约 0.4。
    expect(
      tester
          .widgetList<ColoredBox>(find.byType(ColoredBox))
          .any((box) => box.color.a > 0.3 && box.color.a < 0.5),
      isTrue,
      reason: '拖动 40% 时页内应有稀释到背景色的半透明遮罩',
    );

    await backGesture(tester, 'commitBackGesture');
    await tester.pumpAndSettle();
    expect(find.text('第二页'), findsNothing, reason: '松手提交后完成返回');
    expect(
      tester
          .state<NavigatorState>(find.byType(Navigator))
          .userGestureInProgress,
      isFalse,
      reason: '收尾后不能留下 userGestureInProgress',
    );
  });

  testWidgets('淡化样式：重复 start 不会把计数加成 2，画面继续跟手', (tester) async {
    SharedPreferences.setMockInitialValues({});
    AppState.I.predictiveBackStyle = PredictiveBackStyle.fade;
    addTearDown(
      () => AppState.I.predictiveBackStyle = PredictiveBackStyle.slide,
    );
    await pumpApp(tester);
    await tester.tap(find.text('push'));
    await tester.pumpAndSettle();
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    final settled = tester.getTopLeft(find.text('第二页')).dx;

    await startGesture(tester);
    await startGesture(tester);
    await dragTo(tester, 0.3);
    expect(
      tester.getTopLeft(find.text('第二页')).dx,
      greaterThan(settled + 1),
      reason: '重复 start 后系统 update 仍要驱动画面，不能被清掉',
    );

    await backGesture(tester, 'commitBackGesture');
    await tester.pumpAndSettle();
    expect(find.text('第二页'), findsNothing);
    expect(nav.userGestureInProgress, isFalse);
  });

  testWidgets('关掉「预测式返回动画」：不接管手势，松手仍按普通返回', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await AppState.I.setPredictiveBack(false);
    addTearDown(() => AppState.I.predictiveBack = true);
    await pumpApp(tester);
    await tester.tap(find.text('push'));
    await tester.pumpAndSettle();
    final settled = tester.getTopLeft(find.text('第二页'));

    await startGesture(tester);
    await dragTo(tester, 0.6);
    expect(
      tester.getTopLeft(find.text('第二页')),
      settled,
      reason: '关掉预测式返回后，手势期间画面不该跟着动',
    );

    await backGesture(tester, 'commitBackGesture');
    await tester.pumpAndSettle();
    expect(find.text('第二页'), findsNothing, reason: '松手后仍要按普通返回退出');
  });

  testWidgets('预测式返回：重复 start 只记一次手势，commit 后计数归零', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('push'));
    await tester.pumpAndSettle();
    final nav = tester.state<NavigatorState>(find.byType(Navigator));

    await startGesture(tester);
    // 某些 ROM 会连发两次 start：不能把手势计数加成 2。
    await startGesture(tester);
    await dragTo(tester, 0.4);
    await backGesture(tester, 'commitBackGesture');
    await tester.pumpAndSettle();

    expect(find.text('第二页'), findsNothing);
    expect(nav.userGestureInProgress, isFalse, reason: '重复 start 后也必须把计数放回 0');
  });

  testWidgets('预测式返回：重复 commit 不会把下层页也退掉', (tester) async {
    await pumpApp(tester);
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    await tester.tap(find.text('push'));
    await tester.pumpAndSettle();
    nav.push(
      MaterialPageRoute(
        builder: (_) => const Scaffold(body: Center(child: Text('第三页'))),
      ),
    );
    await tester.pumpAndSettle();

    await startGesture(tester);
    await dragTo(tester, 0.4);
    // 同一次手势连发两次 commit（此时路由还没 dispose）：第二次必须忽略。
    await backGesture(tester, 'commitBackGesture');
    await backGesture(tester, 'commitBackGesture');
    await tester.pumpAndSettle();
    expect(find.text('第三页'), findsNothing);
    expect(
      find.text('第二页'),
      findsOneWidget,
      reason: '重复 commit 只能忽略，绝不能把下层页也退掉',
    );
    expect(nav.userGestureInProgress, isFalse);
  });

  testWidgets('预测式返回：手势中页面被程序化 pop 也要释放计数', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('push'));
    await tester.pumpAndSettle();
    final nav = tester.state<NavigatorState>(find.byType(Navigator));

    await startGesture(tester);
    await dragTo(tester, 0.2);
    Navigator.of(tester.element(find.text('第二页'))).pop();
    await tester.pumpAndSettle();

    expect(find.text('第二页'), findsNothing);
    expect(nav.userGestureInProgress, isFalse, reason: '路由在手势中销毁也必须补释放计数');
    expect(predictiveBackGesturing, isFalse);
  });

  testWidgets('预测式返回：重复 cancel 不报断言，页面留在原页', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('push'));
    await tester.pumpAndSettle();
    final nav = tester.state<NavigatorState>(find.byType(Navigator));

    await startGesture(tester);
    await dragTo(tester, 0.3);
    await backGesture(tester, 'cancelBackGesture');
    await backGesture(tester, 'cancelBackGesture');
    await tester.pumpAndSettle();

    expect(find.text('第二页'), findsOneWidget);
    expect(nav.userGestureInProgress, isFalse);
  });

  testWidgets('预测式返回：手势中切后台会回位并释放计数', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('push'));
    await tester.pumpAndSettle();
    final nav = tester.state<NavigatorState>(find.byType(Navigator));

    await startGesture(tester);
    await dragTo(tester, 0.3);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(find.text('第二页'), findsOneWidget);
    expect(
      nav.userGestureInProgress,
      isFalse,
      reason: '切后台后不能留下手势计数，否则回前台整屏点不动',
    );
  });

  testWidgets('预测式返回：3 秒没有收尾会按取消回位，迟到的 commit 仍能返回一次', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('push'));
    await tester.pumpAndSettle();
    final nav = tester.state<NavigatorState>(find.byType(Navigator));

    await startGesture(tester);
    await dragTo(tester, 0.2);
    await tester.pump(const Duration(seconds: 3, milliseconds: 100));
    await tester.pumpAndSettle();

    expect(find.text('第二页'), findsOneWidget, reason: '看门狗只把手势取消掉，不自动返回');
    expect(nav.userGestureInProgress, isFalse);

    // 系统终于把这次手势的 commit 补上来：按普通返回退一次。
    await backGesture(tester, 'commitBackGesture');
    await tester.pumpAndSettle();
    expect(find.text('第二页'), findsNothing);
    expect(nav.userGestureInProgress, isFalse);
  });

  testWidgets('预测式返回：系统先 cancel 再补 commit，仍要正常退回一次', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('push'));
    await tester.pumpAndSettle();
    final nav = tester.state<NavigatorState>(find.byType(Navigator));

    await startGesture(tester);
    await dragTo(tester, 0.3);
    // ColorOS 17 可能先发 cancel，紧接着再补 commit。
    await backGesture(tester, 'cancelBackGesture');
    await backGesture(tester, 'commitBackGesture');
    await tester.pumpAndSettle();

    expect(find.text('第二页'), findsNothing, reason: '迟到 commit 必须补一次返回');
    expect(nav.userGestureInProgress, isFalse);
  });

  testWidgets('预测式返回：划过大半屏后系统漏发 commit，看门狗按提交退出', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('push'));
    await tester.pumpAndSettle();
    final nav = tester.state<NavigatorState>(find.byType(Navigator));

    await startGesture(tester);
    await dragTo(tester, 0.9);
    await tester.pump(const Duration(seconds: 3, milliseconds: 100));
    await tester.pumpAndSettle();

    expect(find.text('第二页'), findsNothing, reason: '进度 >= 0.8 时看门狗应按提交退出');
    expect(nav.userGestureInProgress, isFalse);
  });

  testWidgets('淡化样式：系统先 cancel 再补 commit，仍要正常退回一次', (tester) async {
    SharedPreferences.setMockInitialValues({});
    AppState.I.predictiveBackStyle = PredictiveBackStyle.fade;
    addTearDown(
      () => AppState.I.predictiveBackStyle = PredictiveBackStyle.slide,
    );
    await pumpApp(tester);
    await tester.tap(find.text('push'));
    await tester.pumpAndSettle();
    final nav = tester.state<NavigatorState>(find.byType(Navigator));

    await startGesture(tester);
    await dragTo(tester, 0.3);
    await backGesture(tester, 'cancelBackGesture');
    await backGesture(tester, 'commitBackGesture');
    await tester.pumpAndSettle();

    expect(find.text('第二页'), findsNothing);
    expect(nav.userGestureInProgress, isFalse);
  });
}
