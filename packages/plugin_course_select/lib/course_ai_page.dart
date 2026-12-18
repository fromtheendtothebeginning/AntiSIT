import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'course_ai_service.dart';
import 'course_ai_markdown.dart';
import 'course_select_models.dart';
import 'course_select_text.dart';

/// AI 选课助手：只读分析 + 给出方案卡片，用户点批准才把目标带回抢课页执行。
class CourseAiPage extends StatefulWidget {
  const CourseAiPage({
    super.key,
    required this.scopes,
    required this.selected,
    required this.selectedComplete,
    required this.selectedErr,
    this.initialScope,
    this.currentTargets = const [],
  });

  final List<CourseScope> scopes;
  final List<CoursePlanEntry> selected;
  final bool selectedComplete;
  final String? selectedErr;
  final CourseScope? initialScope;
  final List<CourseGrabTarget> currentTargets;

  @override
  State<CourseAiPage> createState() => _CourseAiPageState();
}

enum _ToolRunState { running, done, failed }

class _ToolCallView {
  _ToolCallView({
    required this.callId,
    required this.name,
    required this.argumentsJson,
    required this.round,
  });

  final String callId;
  final String name;
  final String argumentsJson;
  final int round;
  _ToolRunState state = _ToolRunState.running;
  String resultText = '';
  String error = '';
  bool expanded = false;
}

class _ToolGroupView {
  _ToolGroupView({required this.round, required this.readOnly});

  final int round;
  final bool readOnly;
  final List<_ToolCallView> calls = [];
  bool expanded = true;
  bool closed = false;

  bool get failed => calls.any((c) => c.state == _ToolRunState.failed);

  int get failedCount =>
      calls.where((c) => c.state == _ToolRunState.failed).length;
}

class _AiLine {
  _AiLine.user(this.text)
    : user = true,
      reasoning = '',
      streaming = false,
      thinkingExpanded = false;

  _AiLine.assistant({this.text = '', this.streaming = false})
    : user = false,
      reasoning = '',
      thinkingExpanded = false;

  final bool user;
  String text;
  String reasoning;
  bool streaming;
  bool thinkingExpanded;
  final List<_ToolGroupView> toolGroups = [];
}

class _ClipResult {
  const _ClipResult(this.text, this.clipped);
  final String text;
  final bool clipped;
}

class _CourseAiPageState extends State<CourseAiPage> {
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final List<_AiLine> _lines = [];
  bool _sending = false;
  CourseAiProposal? _proposal;
  Timer? _streamTimer;
  int _runToken = 0;

  AiCapability? get _ai =>
      PluginRegistry.I.capability<AiCapability>(PluginIds.ai);

  @override
  void initState() {
    super.initState();
    _lines.add(_AiLine.assistant(text: crs('ai.greeting')));
  }

  @override
  void dispose() {
    _streamTimer?.cancel();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }

  void _scrollToEnd({bool animated = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final end = _scroll.position.maxScrollExtent;
      if (animated) {
        _scroll.animateTo(
          end,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        );
      } else {
        _scroll.jumpTo(end);
      }
    });
  }

  void _scheduleStreamRefresh() {
    if (_streamTimer != null) return;
    // 模型按 token 推送增量；合并到 ~60ms 一次 setState，避免每个 token 都重排 UI。
    _streamTimer = Timer(const Duration(milliseconds: 60), () {
      _streamTimer = null;
      if (!mounted) return;
      setState(() {});
      _scrollToEnd(animated: false);
    });
  }

  void _appendStreamText(int run, _AiLine line, String delta) {
    if (!mounted || run != _runToken || !line.streaming) return;
    line.text += delta;
    _scheduleStreamRefresh();
  }

  void _appendStreamReasoning(int run, _AiLine line, String delta) {
    if (!mounted || run != _runToken || !line.streaming) return;
    line.reasoning += delta;
    _scheduleStreamRefresh();
  }

  void _resetStreamText(int run, _AiLine line) {
    if (!mounted || run != _runToken || !line.streaming) return;
    line.text = '';
    _scheduleStreamRefresh();
  }

  void _applyToolEvent(int run, _AiLine line, CourseAiToolEvent event) {
    if (!mounted || run != _runToken) return;
    if (event.phase == CourseAiToolPhase.start) {
      _ToolGroupView? group;
      if (event.readOnly) {
        for (final g in line.toolGroups.reversed) {
          if (g.round == event.round && g.readOnly && !g.closed) {
            group = g;
            break;
          }
        }
      } else {
        for (final g in line.toolGroups) {
          if (g.readOnly && !g.closed) {
            g.closed = true;
            g.expanded = false;
          }
        }
      }
      if (group == null) {
        group = _ToolGroupView(round: event.round, readOnly: event.readOnly);
        line.toolGroups.add(group);
      }
      group.expanded = true;
      group.calls.add(
        _ToolCallView(
          callId: event.callId,
          name: event.name,
          argumentsJson: event.argumentsJson,
          round: event.round,
        ),
      );
    } else {
      _ToolCallView? call;
      _ToolGroupView? group;
      for (final g in line.toolGroups) {
        for (final c in g.calls) {
          if (c.callId == event.callId) {
            call = c;
            group = g;
            break;
          }
        }
        if (call != null) break;
      }
      if (call != null && group != null) {
        call.state = event.ok ? _ToolRunState.done : _ToolRunState.failed;
        call.resultText = event.resultText;
        call.error = event.error;
        if (event.batchDone || !group.readOnly) {
          group.closed = true;
          group.expanded = false;
        }
      }
    }
    _scheduleStreamRefresh();
  }

  void _failOpenTools(_AiLine line, String message) {
    for (final g in line.toolGroups) {
      for (final c in g.calls) {
        if (c.state == _ToolRunState.running) {
          c.state = _ToolRunState.failed;
          c.error = message;
        }
      }
      if (!g.closed) {
        g.closed = true;
        g.expanded = false;
      }
    }
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    final ai = _ai;
    if (ai == null) {
      _toast(crs('ai.notReady'));
      return;
    }
    final run = ++_runToken;
    final userLine = _AiLine.user(text);
    final aiLine = _AiLine.assistant(streaming: true);
    _input.clear();
    setState(() {
      _lines.add(userLine);
      _lines.add(aiLine);
      _sending = true;
      _proposal = null;
    });
    _scrollToEnd();
    try {
      await ai.load();
      final runner = CourseAiRunner(
        ai: ai,
        scopes: widget.scopes,
        selected: widget.selected,
        selectedComplete: widget.selectedComplete,
        selectedErr: widget.selectedErr,
        initialScope: widget.initialScope,
        pendingTargets: widget.currentTargets,
      );
      final result = await runner.generate(
        text,
        onText: (delta) => _appendStreamText(run, aiLine, delta),
        onReasoning: (delta) => _appendStreamReasoning(run, aiLine, delta),
        onTextReset: () => _resetStreamText(run, aiLine),
        onToolEvent: (event) => _applyToolEvent(run, aiLine, event),
      );
      if (!mounted || run != _runToken) return;
      _streamTimer?.cancel();
      _streamTimer = null;
      setState(() {
        _sending = false;
        aiLine.streaming = false;
        aiLine.text = result.text.isEmpty ? crs('ai.noAnswer') : result.text;
        aiLine.reasoning = result.reasoning;
        _proposal = result.proposal;
      });
      _scrollToEnd();
    } catch (e) {
      if (!mounted || run != _runToken) return;
      _streamTimer?.cancel();
      _streamTimer = null;
      setState(() {
        _sending = false;
        aiLine.streaming = false;
        final failure = crs('ai.failed', [
          e is ApiError ? e.message : e.toString(),
        ]);
        _failOpenTools(aiLine, failure);
        final partial = aiLine.text.trimRight();
        aiLine.text = partial.isEmpty ? failure : '$partial\n\n$failure';
      });
      _scrollToEnd();
    }
  }

  Future<void> _openPreview() async {
    final p = _proposal;
    if (p == null) return;
    final cap = PluginRegistry.I.capability<TimetableCapability>(
      PluginIds.timetable,
    );
    if (cap == null) {
      _toast(crs('preview.unavailable'));
      return;
    }
    final data = buildTimetablePreview([
      ...widget.selected,
      ...p.targets.map((t) => t.entry),
    ]);
    await cap.openPreview(context, data);
  }

  void _approve() {
    final p = _proposal;
    if (p == null) return;
    if (!widget.selectedComplete) {
      _toast(crs('plan.selectionIncomplete', [widget.selectedErr ?? '']));
      return;
    }
    final v = validateCoursePlan([
      ...widget.selected,
      ...p.targets.map((t) => t.entry),
    ]);
    if (!v.ok) {
      _toast(v.errors.join('\n'));
      return;
    }
    Navigator.of(context).pop<List<CourseGrabTarget>>(p.targets);
  }

  String _toolLabel(String name) {
    const keys = <String, String>{
      'get_selection_state': 'ai.tool.names.get_selection_state',
      'list_all_courses': 'ai.tool.names.list_all_courses',
      'search_courses': 'ai.tool.names.search_courses',
      'list_sections': 'ai.tool.names.list_sections',
      'propose_plan': 'ai.tool.names.propose_plan',
    };
    final key = keys[name];
    if (key == null) return name;
    final label = crs(key);
    return label == key ? name : label;
  }

  String _prettyJson(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return '';
    try {
      return const JsonEncoder.withIndent('  ').convert(jsonDecode(s));
    } catch (_) {
      return raw;
    }
  }

  _ClipResult _clip(String text, int maxChars) {
    final runes = text.runes;
    if (runes.length <= maxChars) return _ClipResult(text, false);
    return _ClipResult(String.fromCharCodes(runes.take(maxChars)), true);
  }

  Widget _thinkingPanel(_AiLine line) {
    final expanded = line.thinkingExpanded;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: () {
            setState(() => line.thinkingExpanded = !line.thinkingExpanded);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.psychology_outlined,
                  size: 15,
                  color: SemColors.textMuted,
                ),
                const SizedBox(width: 4),
                Text(
                  crs('ai.thinking'),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: SemColors.textMuted,
                  ),
                ),
                if (line.streaming) ...[
                  const SizedBox(width: 6),
                  const SizedBox(
                    width: 10,
                    height: 10,
                    child: CircularProgressIndicator(strokeWidth: 1.5),
                  ),
                ],
                Icon(
                  expanded
                      ? Icons.expand_less_rounded
                      : Icons.expand_more_rounded,
                  size: 17,
                  color: SemColors.textMuted,
                ),
              ],
            ),
          ),
        ),
        if (expanded) ...[
          const SizedBox(height: 4),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(8, 6, 6, 6),
            decoration: BoxDecoration(
              color: SemColors.card.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: SemColors.border),
            ),
            child: CourseAiMarkdown(
              line.reasoning,
              color: SemColors.textSecondary,
              fontSize: 12.5,
            ),
          ),
        ],
      ],
    );
  }

  Widget _codeBlock(
    String label,
    String content, {
    int maxChars = 4000,
    bool isError = false,
  }) {
    final clipped = _clip(content, maxChars);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 7),
      decoration: BoxDecoration(
        color: isError ? SemColors.dangerSoft : SemColors.inputFill,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(
          color: isError
              ? SemColors.danger.withValues(alpha: 0.35)
              : SemColors.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: isError ? SemColors.danger : SemColors.textMuted,
            ),
          ),
          const SizedBox(height: 3),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 220),
            child: SingleChildScrollView(
              child: Text(
                clipped.text,
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.5,
                  fontFamily: 'monospace',
                  color: isError ? SemColors.danger : SemColors.textPrimary,
                ),
              ),
            ),
          ),
          if (clipped.clipped) ...[
            const SizedBox(height: 4),
            Text(
              crs('ai.tool.truncated', [maxChars]),
              style: TextStyle(fontSize: 10.5, color: SemColors.textMuted),
            ),
          ],
        ],
      ),
    );
  }

  Widget _toolCallRow(_ToolCallView call) {
    final failed = call.state == _ToolRunState.failed;
    final running = call.state == _ToolRunState.running;
    final statusText = running
        ? crs('ai.tool.statusRunning')
        : failed
        ? crs('ai.tool.statusFailed')
        : crs('ai.tool.statusDone');
    final statusColor = running
        ? SemColors.accent
        : failed
        ? SemColors.danger
        : SemColors.textMuted;
    final args = _prettyJson(call.argumentsJson);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: () {
            setState(() => call.expanded = !call.expanded);
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
            child: Row(
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: statusColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    '${_toolLabel(call.name)} · ${call.name}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: SemColors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  statusText,
                  style: TextStyle(fontSize: 10.5, color: statusColor),
                ),
                const SizedBox(width: 2),
                Icon(
                  call.expanded
                      ? Icons.expand_less_rounded
                      : Icons.expand_more_rounded,
                  size: 16,
                  color: SemColors.textMuted,
                ),
              ],
            ),
          ),
        ),
        if (call.expanded)
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                _codeBlock(
                  crs('ai.tool.args'),
                  args.isEmpty ? crs('ai.tool.empty') : args,
                ),
                if (running)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      crs('ai.tool.waiting'),
                      style: TextStyle(
                        fontSize: 11.5,
                        color: SemColors.textMuted,
                      ),
                    ),
                  )
                else
                  _codeBlock(
                    crs('ai.tool.result'),
                    failed
                        ? (call.error.isEmpty ? call.resultText : call.error)
                        : _prettyJson(call.resultText),
                    maxChars: 8000,
                    isError: failed,
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _toolGroupCard(_ToolGroupView group) {
    final running = !group.closed;
    final title = running
        ? crs('ai.tool.running', [group.calls.length])
        : group.failed
        ? crs('ai.tool.failed', [group.calls.length, group.failedCount])
        : crs('ai.tool.done', [group.calls.length]);
    final dotColor = running
        ? SemColors.accent
        : group.failed
        ? SemColors.danger
        : SemColors.success;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: SemColors.card.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: SemColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: () {
              setState(() => group.expanded = !group.expanded);
            },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              child: Row(
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: dotColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(
                        fontSize: 12,
                        color: SemColors.textMuted,
                      ),
                    ),
                  ),
                  Icon(
                    group.expanded
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 17,
                    color: SemColors.textMuted,
                  ),
                ],
              ),
            ),
          ),
          if (group.expanded) ...[
            Divider(height: 1, color: SemColors.border),
            for (final call in group.calls) _toolCallRow(call),
          ],
        ],
      ),
    );
  }

  Widget _assistantLine(BuildContext context, _AiLine line) {
    final openTool = line.toolGroups.any((g) => !g.closed);
    final hasText = line.text.trim().isNotEmpty;
    final children = <Widget>[];
    if (line.reasoning.trim().isNotEmpty) {
      children.add(_thinkingPanel(line));
      if (line.toolGroups.isNotEmpty || hasText || line.streaming) {
        children.add(const SizedBox(height: 7));
      }
    }
    for (final group in line.toolGroups) {
      children.add(_toolGroupCard(group));
    }
    if (hasText) {
      children.add(
        CourseAiMarkdown(
          line.text,
          color: SemColors.textPrimary,
          fontSize: 13.5,
        ),
      );
    } else if (line.streaming && !openTool) {
      children.add(
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 8),
            Text(
              crs('ai.analyzing'),
              style: TextStyle(fontSize: 12.5, color: SemColors.textMuted),
            ),
          ],
        ),
      );
    } else if (!line.streaming && line.toolGroups.isEmpty) {
      children.add(
        Text(
          crs('ai.noAnswer'),
          style: TextStyle(
            fontSize: 13.5,
            height: 1.5,
            color: SemColors.textPrimary,
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: SizedBox(
            width: double.infinity,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: children,
            ),
          ),
        ),
      ),
    );
  }

  Widget _userLine(BuildContext context, _AiLine line) {
    final maxWidth = MediaQuery.sizeOf(context).width * 0.82;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Align(
        alignment: Alignment.centerRight,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: SemColors.accentSoft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              line.text,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.5,
                color: SemColors.accent,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _message(BuildContext context, _AiLine line) =>
      line.user ? _userLine(context, line) : _assistantLine(context, line);

  Widget _proposalCard() {
    final p = _proposal!;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: AppCard(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.auto_awesome, size: 16, color: SemColors.accent),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        crs('ai.planTitle'),
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Capsule(
                      crs('ai.planCount', [p.targets.length]),
                      color: SemColors.accent,
                    ),
                  ],
                ),
                if (p.summary.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  CourseAiMarkdown(
                    p.summary,
                    color: SemColors.textSecondary,
                    fontSize: 12.5,
                  ),
                ],
                const SizedBox(height: 4),
                for (final t in p.targets)
                  Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Text(
                      '· ${t.entry.name}${t.entry.sectionName.isEmpty ? '' : ' · ${t.entry.sectionName}'}'
                      '${t.entry.rawTime.isEmpty ? '' : '（${t.entry.rawTime}）'}',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: SemColors.textPrimary,
                      ),
                    ),
                  ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    OutlinedButton.icon(
                      onPressed: _openPreview,
                      icon: const Icon(
                        Icons.calendar_view_week_outlined,
                        size: 17,
                      ),
                      label: Text(crs('plan.preview')),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton(
                        onPressed: _sending ? null : _approve,
                        child: Text(crs('ai.approve', [p.targets.length])),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  crs('ai.approveHint'),
                  style: TextStyle(fontSize: 11.5, color: SemColors.textMuted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _inputBar(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: SemColors.card,
        border: Border(top: BorderSide(color: SemColors.border)),
      ),
      padding: EdgeInsets.fromLTRB(
        12,
        8,
        6,
        8 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  controller: _input,
                  enabled: !_sending,
                  minLines: 1,
                  maxLines: 3,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _send(),
                  decoration: InputDecoration(
                    hintText: crs('ai.hint'),
                    isDense: true,
                    filled: true,
                    fillColor: SemColors.inputFill,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(20),
                      borderSide: BorderSide(color: SemColors.border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(20),
                      borderSide: BorderSide(color: SemColors.border),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              IconButton.filled(
                tooltip: crs('ai.send'),
                onPressed: _sending ? null : _send,
                icon: const Icon(Icons.arrow_upward_rounded),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final topInset = glassTopInset(context);
    return Scaffold(
      extendBodyBehindAppBar: glassTopBarEnabled,
      appBar: glassAppBar(context, title: Text(crs('ai.title'))),
      body: GlassFadedBody(
        barHeight: topInset,
        child: Column(
          children: [
            Expanded(
              child: ListView.builder(
                controller: _scroll,
                padding: EdgeInsets.fromLTRB(12, topInset + 10, 12, 8),
                itemCount: _lines.length,
                itemBuilder: (context, i) => _message(context, _lines[i]),
              ),
            ),
            if (_proposal != null) _proposalCard(),
            _inputBar(context),
          ],
        ),
      ),
    );
  }
}
