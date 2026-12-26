import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_course_select/plugin_course_select.dart';

/// 选课 AI 的 Markdown：流式只画纯文本，定稿后解析一次并缓存复用 Widget。
void main() {
  final markdownBody = find.byWidgetPredicate(
    (w) => '${w.runtimeType}' == 'MarkdownBody',
  );

  testWidgets('流式期间无 MarkdownBody；完成后渲染一次，父级重建沿用同一实例', (tester) async {
    final streaming = ValueNotifier<bool>(true);
    final data = ValueNotifier<String>('半截 **Markdown**');
    final tick = ValueNotifier<int>(0);
    addTearDown(tick.dispose);
    addTearDown(streaming.dispose);
    addTearDown(data.dispose);
    var parentBuilds = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: ValueListenableBuilder<bool>(
          valueListenable: streaming,
          builder: (context, live, _) => ValueListenableBuilder<String>(
            valueListenable: data,
            builder: (context, text, _) => ValueListenableBuilder<int>(
              valueListenable: tick,
              builder: (context, _, _) {
                parentBuilds++;
                return CourseAiMarkdown(text, streaming: live);
              },
            ),
          ),
        ),
      ),
    );
    expect(markdownBody, findsNothing);
    expect(find.textContaining('半截 **Markdown**'), findsOneWidget);

    // 模拟打字机片段到达：仍是纯文本，不构建 MarkdownBody。
    data.value = '半截 **Markdown** 还在增长';
    await tester.pump();
    expect(markdownBody, findsNothing);

    final finalText = '半截 **Markdown** 还在增长，最后定稿。';
    data.value = finalText;
    streaming.value = false;
    await tester.pump();
    expect(markdownBody, findsOneWidget);
    final markdownElement = tester.element(markdownBody);
    final buildsBefore = parentBuilds;
    final stateBefore = tester.state(find.byType(CourseAiMarkdown));

    // 父级同一文本、同一样式继续重建多次（模拟每 60ms 的流式刷新尾帧）。
    for (var i = 0; i < 5; i++) {
      tick.value++;
      await tester.pump();
    }
    expect(parentBuilds, greaterThan(buildsBefore), reason: '父级确实重建了');
    expect(tester.state(find.byType(CourseAiMarkdown)), same(stateBefore));
    expect(
      tester.element(markdownBody),
      same(markdownElement),
      reason: '子元素未替换 → MarkdownBody 没有重新解析',
    );
    expect(markdownBody, findsOneWidget);
  });

  testWidgets('流式期间走纯文本；定稿后生成紧凑 Markdown 样式', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CourseAiMarkdown('## 标题\n\n- 条目 **加粗**', streaming: true),
        ),
      ),
    );
    expect(markdownBody, findsNothing);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: CourseAiMarkdown('## 标题\n\n- 条目 **加粗**')),
      ),
    );
    await tester.pump();
    expect(markdownBody, findsOneWidget);
    final dynamic body = tester.widget(markdownBody);
    // ignore: avoid_dynamic_calls
    expect(body.styleSheet.p.fontSize, 13.5);
  });
}
