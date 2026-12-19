import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_course_select/course_ai_service.dart';
import 'package:plugin_course_select/course_ai_session.dart';
import 'package:plugin_course_select/course_select_models.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await ToolPageCache.clearAll();
  });

  test('会话标题、显示行、history 与待批准方案可往返，恢复时中断运行中工具', () async {
    const scope = CourseScope(id: 's1', name: '主修', params: {'x': '1'});
    const offer = CourseOffer(
      id: 'o1',
      name: '高数',
      teacher: '王',
      time: '周一1-2节',
      location: 'A101',
      credit: '3',
      capacity: 50,
      selected: 10,
      scopeId: 's1',
      raw: {'kcmc': '高数'},
    );
    const section = CourseSection(
      id: 'sec1',
      courseId: 'o1',
      name: '教学班1',
      teacher: '王',
      time: '周一1-2节',
      location: 'A101',
      capacity: 50,
      selected: 10,
      raw: {},
    );
    final target = CourseGrabTarget(
      scope: scope,
      offer: offer,
      section: section,
      entry: targetPlanEntry(scope, offer, section),
    );
    final assistant = CourseAiLine.assistant(text: '先查询');
    final group = CourseAiToolGroupView(round: 0, readOnly: true);
    group.calls.add(
      CourseAiToolCallView(
        callId: 'c1',
        name: 'search_courses',
        argumentsJson: '{}',
        round: 0,
      ),
    );
    assistant.toolGroups.add(group);
    final session = CourseAiSession(
      id: 'sess1',
      title: '帮我抢课',
      createdAt: 100,
      updatedAt: 200,
      lines: [CourseAiLine.user('帮我抢课'), assistant],
      history: [
        AiChatMessage.user('帮我抢课'),
        AiChatMessage.assistant(
          '先查询',
          toolCalls: const [
            AiToolCall(id: 'c1', name: 'search_courses', argumentsJson: '{}'),
          ],
        ),
        AiChatMessage.tool('c1', '{"ok":true}'),
      ],
      proposal: CourseAiProposal(summary: '方案', targets: [target]),
    );

    await CourseAiSessionStore.save(
      CourseAiSessionSnapshot(currentId: 'sess1', sessions: [session]),
    );
    final loaded = await CourseAiSessionStore.load();

    expect(loaded.currentId, 'sess1');
    final restored = loaded.sessions.single;
    expect(restored.title, '帮我抢课');
    expect(restored.lines.length, 2);
    expect(restored.lines[1].text, '先查询');
    final restoredGroup = restored.lines[1].toolGroups.single;
    expect(restoredGroup.closed, isTrue);
    expect(restoredGroup.expanded, isFalse);
    final call = restoredGroup.calls.single;
    expect(call.state, CourseAiToolState.cancelled);
    expect(call.error, contains('用户已中断'));
    expect(restored.history.map((m) => m.role).toList(), [
      'user',
      'assistant',
      'tool',
    ]);
    expect(restored.history[1].toolCalls.single.id, 'c1');
    final proposal = restored.proposal!;
    expect(proposal.summary, '方案');
    expect(proposal.targets.single.entry.name, '高数');
    expect(proposal.targets.single.section.id, 'sec1');
  });

  test('版本不符或损坏的存储按空会话处理', () async {
    await ToolPageCache.write(CourseAiSessionStore.storageKey, {
      'version': 999,
      'sessions': [],
    });
    expect((await CourseAiSessionStore.load()).sessions, isEmpty);

    await ToolPageCache.write(CourseAiSessionStore.storageKey, {
      'version': 1,
      'currentId': 'ghost',
      'sessions': [
        {'id': ''},
        'bad',
      ],
    });
    final loaded = await CourseAiSessionStore.load();
    expect(loaded.sessions, isEmpty);
    expect(loaded.currentId, isNull);
  });

  test('最多保留 20 个会话、每个会话 200 行显示、工具结果截到 8000 字符', () async {
    final sessions = <CourseAiSession>[
      for (var i = 0; i < 21; i++)
        CourseAiSession(
          id: 's$i',
          title: 'T$i',
          createdAt: i,
          updatedAt: i,
          lines: [for (var j = 0; j < 205; j++) CourseAiLine.user('line $j')],
        ),
    ];
    final longLine = CourseAiLine.assistant(text: '长结果');
    final longGroup = CourseAiToolGroupView(round: 0, readOnly: true);
    final longCall = CourseAiToolCallView(
      callId: 'long',
      name: 'search_courses',
      argumentsJson: '{}',
      round: 0,
    )..resultText = List.filled(9000, 'x').join();
    longGroup.calls.add(longCall);
    longLine.toolGroups.add(longGroup);
    sessions[1].lines.add(longLine);

    await CourseAiSessionStore.save(
      CourseAiSessionSnapshot(currentId: 's20', sessions: sessions),
    );
    final loaded = await CourseAiSessionStore.load();

    expect(loaded.sessions.length, 20);
    expect(loaded.sessions.any((s) => s.id == 's0'), isFalse);
    final s20 = loaded.sessions.firstWhere((s) => s.id == 's20');
    expect(s20.lines.length, 200);
    final s1 = loaded.sessions.firstWhere((s) => s.id == 's1');
    expect(s1.lines.length, 200);
    final restoredCall = s1.lines.last.toolGroups.single.calls.single;
    expect(restoredCall.resultText.length, 8000);
  });
}
