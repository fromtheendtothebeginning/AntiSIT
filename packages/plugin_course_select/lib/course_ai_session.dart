import 'package:campus_core/campus_core.dart';

import 'course_ai_service.dart';
import 'course_select_models.dart';

/// 工具调用状态（含用户中断）。
enum CourseAiToolState { running, done, failed, cancelled }

class CourseAiToolCallView {
  CourseAiToolCallView({
    required this.callId,
    required this.name,
    required this.argumentsJson,
    required this.round,
  });

  final String callId;
  final String name;
  final String argumentsJson;
  final int round;
  CourseAiToolState state = CourseAiToolState.running;
  String resultText = '';
  String error = '';
  bool expanded = false;

  Map<String, dynamic> toJson({required int maxResultChars}) => {
    'callId': callId,
    'name': name,
    'argumentsJson': argumentsJson,
    'round': round,
    'state': state.name,
    'resultText': _clip(resultText, maxResultChars),
    'error': error,
    'expanded': expanded,
  };

  static CourseAiToolCallView? fromJson(dynamic raw) {
    try {
      final m = (raw as Map).cast<String, dynamic>();
      final call = CourseAiToolCallView(
        callId: '${m['callId'] ?? ''}',
        name: '${m['name'] ?? ''}',
        argumentsJson: '${m['argumentsJson'] ?? '{}'}',
        round: asInt(m['round']) ?? 0,
      );
      call.state = CourseAiToolState.values.firstWhere(
        (s) => s.name == m['state'],
        orElse: () => CourseAiToolState.done,
      );
      call.resultText = '${m['resultText'] ?? ''}';
      call.error = '${m['error'] ?? ''}';
      call.expanded = m['expanded'] == true;
      return call;
    } catch (_) {
      return null;
    }
  }

  static String _clip(String text, int maxChars) {
    if (text.runes.length <= maxChars) return text;
    return String.fromCharCodes(text.runes.take(maxChars));
  }
}

class CourseAiToolGroupView {
  CourseAiToolGroupView({required this.round, required this.readOnly});

  final int round;
  final bool readOnly;
  final List<CourseAiToolCallView> calls = [];
  bool expanded = true;
  bool closed = false;

  bool get failed => calls.any((c) => c.state == CourseAiToolState.failed);

  int get failedCount =>
      calls.where((c) => c.state == CourseAiToolState.failed).length;

  bool get cancelled =>
      calls.any((c) => c.state == CourseAiToolState.cancelled);

  Map<String, dynamic> toJson({required int maxResultChars}) => {
    'round': round,
    'readOnly': readOnly,
    'expanded': expanded,
    'closed': closed,
    'calls': [for (final c in calls) c.toJson(maxResultChars: maxResultChars)],
  };

  static CourseAiToolGroupView? fromJson(dynamic raw) {
    try {
      final m = (raw as Map).cast<String, dynamic>();
      final group = CourseAiToolGroupView(
        round: asInt(m['round']) ?? 0,
        readOnly: m['readOnly'] != false,
      );
      group.expanded = m['expanded'] != false;
      group.closed = m['closed'] == true;
      final calls = m['calls'];
      if (calls is List) {
        for (final c in calls) {
          final call = CourseAiToolCallView.fromJson(c);
          if (call != null) group.calls.add(call);
        }
      }
      return group;
    } catch (_) {
      return null;
    }
  }
}

class CourseAiLine {
  CourseAiLine.user(this.text)
    : user = true,
      reasoning = '',
      streaming = false,
      thinkingExpanded = false,
      notice = '',
      stopped = false,
      ephemeral = false;

  CourseAiLine.assistant({
    this.text = '',
    this.streaming = false,
    this.ephemeral = false,
  }) : user = false,
       reasoning = '',
       thinkingExpanded = false,
       notice = '',
       stopped = false;

  final bool user;
  String text;
  String reasoning;
  bool streaming;
  bool thinkingExpanded;
  String notice;
  bool stopped;
  final bool ephemeral;
  final List<CourseAiToolGroupView> toolGroups = [];

  bool get saveable =>
      !ephemeral &&
      (user ||
          text.trim().isNotEmpty ||
          reasoning.trim().isNotEmpty ||
          toolGroups.isNotEmpty ||
          notice.trim().isNotEmpty);

  Map<String, dynamic> toJson({required int maxResultChars}) => {
    'user': user,
    'text': text,
    'reasoning': reasoning,
    'thinkingExpanded': thinkingExpanded,
    'notice': notice,
    'stopped': stopped,
    'toolGroups': [
      for (final g in toolGroups) g.toJson(maxResultChars: maxResultChars),
    ],
  };

  static CourseAiLine? fromJson(dynamic raw) {
    try {
      final m = (raw as Map).cast<String, dynamic>();
      final isUser = m['user'] == true;
      final line = isUser
          ? CourseAiLine.user('${m['text'] ?? ''}')
          : CourseAiLine.assistant(text: '${m['text'] ?? ''}');
      line.reasoning = '${m['reasoning'] ?? ''}';
      line.thinkingExpanded = m['thinkingExpanded'] == true;
      line.notice = '${m['notice'] ?? ''}';
      line.stopped = m['stopped'] == true;
      final groups = m['toolGroups'];
      if (groups is List) {
        for (final g in groups) {
          final group = CourseAiToolGroupView.fromJson(g);
          if (group != null) line.toolGroups.add(group);
        }
      }
      return line;
    } catch (_) {
      return null;
    }
  }

  /// 从磁盘恢复：流式态一律结束，未完成的工具调用按已中断收起。
  void normalizeRestored() {
    streaming = false;
    for (final group in toolGroups) {
      group.closed = true;
      group.expanded = false;
      for (final call in group.calls) {
        if (call.state == CourseAiToolState.running) {
          call.state = CourseAiToolState.cancelled;
          call.error = '用户已中断本次分析';
        }
        call.expanded = false;
      }
    }
  }
}

class CourseAiSession {
  CourseAiSession({
    required this.id,
    required this.title,
    required this.createdAt,
    required this.updatedAt,
    List<CourseAiLine>? lines,
    List<AiChatMessage>? history,
    this.proposal,
  }) : lines = lines ?? <CourseAiLine>[],
       history = history ?? <AiChatMessage>[];

  final String id;
  String title;
  final int createdAt;
  int updatedAt;
  final List<CourseAiLine> lines;
  final List<AiChatMessage> history;
  CourseAiProposal? proposal;

  Map<String, dynamic> toJson({required int maxResultChars}) => {
    'id': id,
    'title': title,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
    'lines': [
      for (final line in _recentLines())
        line.toJson(maxResultChars: maxResultChars),
    ],
    'history': [for (final m in history) courseAiMessageToJson(m)],
    'proposal': courseAiProposalToJson(proposal),
  };

  List<CourseAiLine> _recentLines() {
    final saveable = [
      for (final line in lines)
        if (line.saveable) line,
    ];
    if (saveable.length <= CourseAiSessionStore.maxLines) return saveable;
    return saveable.sublist(saveable.length - CourseAiSessionStore.maxLines);
  }

  static CourseAiSession? fromJson(dynamic raw) {
    try {
      final m = (raw as Map).cast<String, dynamic>();
      final id = '${m['id'] ?? ''}'.trim();
      if (id.isEmpty) return null;
      final now = DateTime.now().millisecondsSinceEpoch;
      final lines = <CourseAiLine>[];
      final rawLines = m['lines'];
      if (rawLines is List) {
        for (final l in rawLines) {
          final line = CourseAiLine.fromJson(l);
          if (line != null) lines.add(line);
        }
      }
      for (final line in lines) {
        line.normalizeRestored();
      }
      final history = <AiChatMessage>[];
      final rawHistory = m['history'];
      if (rawHistory is List) {
        for (final h in rawHistory) {
          final msg = courseAiMessageFromJson(h);
          if (msg != null) history.add(msg);
        }
      }
      return CourseAiSession(
        id: id,
        title: '${m['title'] ?? ''}',
        createdAt: asInt(m['createdAt']) ?? now,
        updatedAt: asInt(m['updatedAt']) ?? now,
        lines: lines,
        history: history,
        proposal: courseAiProposalFromJson(m['proposal']),
      );
    } catch (_) {
      return null;
    }
  }
}

class CourseAiSessionSnapshot {
  const CourseAiSessionSnapshot({
    required this.currentId,
    required this.sessions,
  });

  final String? currentId;
  final List<CourseAiSession> sessions;
}

/// 会话持久化：一个 JSON map 存进 ToolPageCache；损坏或版本不符按空处理。
class CourseAiSessionStore {
  static const String storageKey = 'course_ai.sessions.v1';
  static const int version = 1;
  static const int maxSessions = 20;
  static const int maxLines = 200;
  static const int maxToolResultChars = 8000;

  static Future<CourseAiSessionSnapshot> load() async {
    try {
      final raw = await ToolPageCache.read(storageKey);
      if (raw == null || asInt(raw['version']) != version) {
        return const CourseAiSessionSnapshot(currentId: null, sessions: []);
      }
      final sessions = <CourseAiSession>[];
      final rawSessions = raw['sessions'];
      if (rawSessions is List) {
        for (final s in rawSessions) {
          final session = CourseAiSession.fromJson(s);
          if (session != null) sessions.add(session);
        }
      }
      sessions.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      final limited = sessions.length > maxSessions
          ? sessions.sublist(0, maxSessions)
          : sessions;
      final current = '${raw['currentId'] ?? ''}'.trim();
      final currentId = limited.any((s) => s.id == current)
          ? current
          : (limited.isEmpty ? null : limited.first.id);
      return CourseAiSessionSnapshot(currentId: currentId, sessions: limited);
    } catch (_) {
      return const CourseAiSessionSnapshot(currentId: null, sessions: []);
    }
  }

  static Future<void> save(CourseAiSessionSnapshot snapshot) async {
    try {
      final sessions = List<CourseAiSession>.of(snapshot.sessions)
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      final limited = sessions.length > maxSessions
          ? sessions.sublist(0, maxSessions)
          : sessions;
      final currentId = limited.any((s) => s.id == snapshot.currentId)
          ? snapshot.currentId
          : null;
      await ToolPageCache.write(storageKey, {
        'version': version,
        'currentId': currentId,
        'sessions': [
          for (final s in limited) s.toJson(maxResultChars: maxToolResultChars),
        ],
      });
    } catch (_) {
      // 缓存只是体验优化，写失败静默。
    }
  }
}

Map<String, dynamic> courseAiMessageToJson(AiChatMessage m) => {
  'role': m.role,
  'content': m.content,
  if (m.toolCallId.isNotEmpty) 'toolCallId': m.toolCallId,
  if (m.toolCalls.isNotEmpty)
    'toolCalls': [
      for (final c in m.toolCalls)
        {'id': c.id, 'name': c.name, 'argumentsJson': c.argumentsJson},
    ],
};

AiChatMessage? courseAiMessageFromJson(dynamic raw) {
  try {
    final m = (raw as Map).cast<String, dynamic>();
    final role = '${m['role'] ?? ''}';
    if (role.isEmpty) return null;
    final toolCalls = <AiToolCall>[];
    final rawCalls = m['toolCalls'];
    if (rawCalls is List) {
      for (final c in rawCalls) {
        if (c is! Map) continue;
        final name = '${c['name'] ?? ''}'.trim();
        if (name.isEmpty) continue;
        toolCalls.add(
          AiToolCall(
            id: '${c['id'] ?? ''}',
            name: name,
            argumentsJson: '${c['argumentsJson'] ?? '{}'}',
          ),
        );
      }
    }
    return AiChatMessage(
      role: role,
      content: '${m['content'] ?? ''}',
      toolCalls: toolCalls,
      toolCallId: '${m['toolCallId'] ?? ''}',
    );
  } catch (_) {
    return null;
  }
}

Map<String, dynamic>? courseAiProposalToJson(CourseAiProposal? proposal) {
  if (proposal == null) return null;
  return {
    'summary': proposal.summary,
    'targets': [
      for (final t in proposal.targets)
        {
          'scope': t.scope.toJson(),
          'offer': t.offer.toJson(),
          'section': t.section.toJson(),
        },
    ],
  };
}

CourseAiProposal? courseAiProposalFromJson(dynamic raw) {
  try {
    if (raw is! Map) return null;
    final summary = '${raw['summary'] ?? ''}';
    final targets = <CourseGrabTarget>[];
    final rawTargets = raw['targets'];
    if (rawTargets is List) {
      for (final t in rawTargets) {
        if (t is! Map) continue;
        try {
          final scope = CourseScope.fromJson(
            (t['scope'] as Map).cast<String, dynamic>(),
          );
          final offer = CourseOffer.fromJson(
            (t['offer'] as Map).cast<String, dynamic>(),
          );
          final section = CourseSection.fromJson(
            (t['section'] as Map).cast<String, dynamic>(),
          );
          targets.add(
            CourseGrabTarget(
              scope: scope,
              offer: offer,
              section: section,
              entry: targetPlanEntry(scope, offer, section),
            ),
          );
        } catch (_) {
          // 跳过损坏的单个 target。
        }
      }
    }
    return CourseAiProposal(summary: summary, targets: targets);
  } catch (_) {
    return null;
  }
}
