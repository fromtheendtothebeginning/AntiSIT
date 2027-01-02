import 'package:campus_core/campus_core.dart';
import 'package:campus_service/pages/usage_tips_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_ai/plugin_ai.dart';
import 'package:plugin_course_select/plugin_course_select.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final progress = TipProgress.instance;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    PluginRegistry.I = PluginRegistry();
    progress.load(await SharedPreferences.getInstance());
    progress.reset();
  });

  testWidgets('技巧中心跳转 MCP 页面，不开启连接', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => TextButton(
              onPressed: () => openTips(ctx),
              child: const Text('入口'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('入口'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('用电脑上的 AI 查询校园信息'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('去试试'));
    await tester.pumpAndSettle();
    expect(find.text('开启连接'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('入口'), findsOneWidget);
  });

  test('每次启动只提示一次，记录跨启动保留，重置不改变开关', () async {
    expect(progress.claim('a'), isTrue);
    expect(progress.learned('a'), isFalse);
    expect(progress.claim('b'), isFalse);
    progress.learn('c');
    final next = TipProgress()..load(await SharedPreferences.getInstance());
    expect(next.claim('a'), isFalse);
    expect(next.claim('c'), isFalse);
    expect(next.claim('b'), isTrue);
    next.setEnabled(false);
    next.reset();
    expect(next.claim('a'), isFalse);
    next.setEnabled(true);
    expect(next.claim('a'), isTrue);
  });

  testWidgets('隐藏页不占额度，气泡自动消失', (tester) async {
    Widget app(bool active) => MaterialApp(
      home: Scaffold(
        body: TickerMode(
          enabled: active,
          child: const TipAnchor(id: 'test', message: '提示', child: Text('入口')),
        ),
      ),
    );
    await tester.pumpWidget(app(false));
    await tester.pump(const Duration(seconds: 1));
    expect(progress.eligible('test'), isTrue);
    await tester.pumpWidget(app(true));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('提示'), findsOneWidget);
    await tester.pump(const Duration(seconds: 7));
    expect(find.text('提示'), findsNothing);
  });

  testWidgets('推荐可轮换、关闭，跳转前展示说明', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: TipRecommendation())),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('用电脑上的 AI 查询校园信息'), findsOneWidget);
    await tester.tap(find.text('换一个'));
    await tester.pump();
    expect(find.text('隐藏不用的功能'), findsOneWidget);
    await tester.tap(find.text('了解更多'));
    await tester.pumpAndSettle();
    expect(find.text('去试试'), findsOneWidget);
    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();
    expect(progress.learned('host.plugins'), isTrue);
    expect(find.text('了解更多'), findsNothing);
  });

  testWidgets('停用 AI 自动隐藏选课技巧，手动查看不受开关限制', (tester) async {
    PluginRegistry.I = PluginRegistry(
      features: const [AiPlugin(), CourseSelectPlugin()],
    );
    await tester.pumpWidget(const MaterialApp(home: UsageTipsPage()));
    expect(find.byIcon(Icons.auto_awesome_outlined), findsOneWidget);
    await PluginRegistry.I.disable(PluginIds.ai);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.auto_awesome_outlined), findsNothing);
    await tester.tap(find.text('主动提示'));
    await tester.pumpAndSettle();
    expect(progress.enabled, isFalse);
    await tester.tap(find.text('隐藏不用的功能'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();
    expect(find.text('已了解 1 / 2'), findsOneWidget);
  });
}
