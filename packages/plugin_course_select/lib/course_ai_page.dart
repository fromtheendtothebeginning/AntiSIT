import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'course_ai_service.dart';
import 'course_ai_markdown.dart';
import 'course_ai_preferences.dart';
import 'course_ai_session.dart';
import 'course_select_models.dart';
import 'course_select_text.dart';
import 'course_select_ui.dart';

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

class _ClipResult {
  const _ClipResult(this.text, this.clipped);
  final String text;
  final bool clipped;
}

class _CourseAiPageState extends State<CourseAiPage> {
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();
  bool _sending = false;
  Timer? _streamTimer;
  Timer? _saveTimer;
  int _runToken = 0;
  late CourseAiSession _current;
  List<CourseAiSession> _sessions = [];
  bool _currentSaved = false;
  CourseAiPreferences _prefs = const CourseAiPreferences();
  late final Future<void> _loadFuture;
  int _newIdSeed = 0;
  AiCancelToken? _activeCancel;
  CourseAiLine? _activeAiLine;
  Completer<void>? _runDone;
  Future<void> _saveChain = Future<void>.value();
  bool _followOutput = true;
  bool _nearBottom = true;
  bool _programmaticScroll = false;
  static const double _nearBottomSlack = 32;

  List<CourseAiLine> get _lines => _current.lines;

  CourseAiProposal? get _proposal => _current.proposal;

  set _proposal(CourseAiProposal? value) => _current.proposal = value;

  AiCapability? get _ai =>
      PluginRegistry.I.capability<AiCapability>(PluginIds.ai);

  @override
  void initState() {
    super.initState();
    _current = _makeNewSession();
    _scroll.addListener(_onScroll);
    _loadFuture = Future.wait([_loadSessions(), _loadPreferences()]);
  }

  @override
  void dispose() {
    _runToken++;
    _activeCancel?.cancel();
    _streamTimer?.cancel();
    _saveTimer?.cancel();
    _saveTimer = null;
    if (_currentSaved || _sessions.isNotEmpty) _enqueueSave();
    _scroll.removeListener(_onScroll);
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  CourseAiSession _makeNewSession() {
    final now = DateTime.now().millisecondsSinceEpoch;
    return CourseAiSession(
      id: '${DateTime.now().microsecondsSinceEpoch}_${_newIdSeed++}',
      title: crs('ai.untitled'),
      createdAt: now,
      updatedAt: now,
      lines: [
        CourseAiLine.assistant(text: crs('ai.greeting'), ephemeral: true),
      ],
    );
  }

  Future<void> _loadSessions() async {
    final snapshot = await CourseAiSessionStore.load();
    if (!mounted || snapshot.sessions.isEmpty) return;
    final chosen = snapshot.sessions.firstWhere(
      (s) => s.id == snapshot.currentId,
      orElse: () => snapshot.sessions.first,
    );
    setState(() {
      _sessions = snapshot.sessions;
      _current = chosen;
      _currentSaved = true;
      _followOutput = true;
      _nearBottom = true;
    });
    _scrollToEnd(animated: false);
  }

  Future<void> _loadPreferences() async {
    final loaded = await CourseAiPreferencesStore.load();
    if (!mounted) return;
    setState(() => _prefs = loaded);
  }

  Future<bool> _savePreferences(CourseAiPreferences raw) async {
    final next = raw.normalized();
    final ok = await CourseAiPreferencesStore.save(next);
    if (!ok || !mounted) return false;
    setState(() => _prefs = next);
    return true;
  }

  String _titleFrom(String text) {
    final compact = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (compact.isEmpty) return crs('ai.untitled');
    final runes = compact.runes;
    return runes.length <= 24 ? compact : String.fromCharCodes(runes.take(24));
  }

  String _formatTime(int ms) {
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${dt.year}-${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}';
  }

  void _scheduleSave({bool immediate = false, bool force = false}) {
    if (!force && !_currentSaved && _sessions.isEmpty) return;
    if (!immediate) {
      _saveTimer?.cancel();
      _saveTimer = Timer(const Duration(milliseconds: 400), () {
        _saveTimer = null;
        _enqueueSave(force: force);
      });
      return;
    }
    _saveTimer?.cancel();
    _saveTimer = null;
    _enqueueSave(force: force);
  }

  void _enqueueSave({bool force = false}) {
    if (!force && !_currentSaved && _sessions.isEmpty) return;
    final snapshot = CourseAiSessionSnapshot(
      currentId: _currentSaved ? _current.id : null,
      sessions: List<CourseAiSession>.of(_sessions),
    );
    _saveChain = _saveChain.then((_) async {
      await CourseAiSessionStore.save(snapshot);
    });
  }

  void _markChanged({bool immediate = false}) {
    if (_currentSaved) {
      _current.updatedAt = DateTime.now().millisecondsSinceEpoch;
    }
    _scheduleSave(immediate: immediate);
  }

  void _toast(String message, {Duration? duration}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
          duration: duration ?? const Duration(seconds: 4),
          // 浮在输入栏上方，短暂提示也不遮住发送/停止按钮。
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 76),
        ),
      );
  }

  void _scrollToEnd({bool animated = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final end = _scroll.position.maxScrollExtent;
      if (animated) {
        _programmaticScroll = true;
        _scroll
            .animateTo(
              end,
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
            )
            .whenComplete(() => _programmaticScroll = false);
      } else {
        _programmaticScroll = true;
        _scroll.jumpTo(end);
        _programmaticScroll = false;
      }
    });
  }

  bool get _isNearBottom {
    if (!_scroll.hasClients) return true;
    final p = _scroll.position;
    return p.maxScrollExtent - p.pixels <= _nearBottomSlack;
  }

  void _onScroll() {
    final near = _isNearBottom;
    _nearBottom = near;
    if (_programmaticScroll) return;
    _followOutput = near;
  }

  void _scrollToEndIfFollowing({bool animated = true}) {
    if (!_followOutput || !_nearBottom) return;
    _scrollToEnd(animated: animated);
  }

  void _scheduleStreamRefresh() {
    if (_streamTimer != null) return;
    // 模型按 token 推送增量；合并到 ~60ms 一次 setState，避免每个 token 都重排 UI。
    _streamTimer = Timer(const Duration(milliseconds: 60), () {
      _streamTimer = null;
      if (!mounted) return;
      setState(() {});
      if (_followOutput && _nearBottom) _scrollToEnd(animated: false);
    });
  }

  void _appendStreamText(int run, CourseAiLine line, String delta) {
    if (!mounted || run != _runToken || !line.streaming) return;
    line.text += delta;
    _scheduleStreamRefresh();
    _markChanged();
  }

  void _appendStreamReasoning(int run, CourseAiLine line, String delta) {
    if (!mounted || run != _runToken || !line.streaming) return;
    line.reasoning += delta;
    _scheduleStreamRefresh();
    _markChanged();
  }

  void _resetStreamText(int run, CourseAiLine line) {
    if (!mounted || run != _runToken || !line.streaming) return;
    line.text = '';
    _scheduleStreamRefresh();
    _markChanged(immediate: true);
  }

  void _applyToolEvent(int run, CourseAiLine line, CourseAiToolEvent event) {
    if (!mounted || run != _runToken || !line.streaming) return;
    if (event.phase == CourseAiToolPhase.start) {
      CourseAiToolGroupView? group;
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
        group = CourseAiToolGroupView(
          round: event.round,
          readOnly: event.readOnly,
        );
        line.toolGroups.add(group);
      }
      group.expanded = true;
      group.calls.add(
        CourseAiToolCallView(
          callId: event.callId,
          name: event.name,
          argumentsJson: event.argumentsJson,
          round: event.round,
        ),
      );
    } else {
      CourseAiToolCallView? call;
      CourseAiToolGroupView? group;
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
        call.state = event.ok
            ? CourseAiToolState.done
            : CourseAiToolState.failed;
        call.resultText = event.resultText;
        call.error = event.error;
        if (event.batchDone || !group.readOnly) {
          group.closed = true;
          group.expanded = false;
        }
      }
    }
    _scheduleStreamRefresh();
    _markChanged();
  }

  void _failOpenTools(CourseAiLine line, String message) {
    for (final g in line.toolGroups) {
      for (final c in g.calls) {
        if (c.state == CourseAiToolState.running) {
          c.state = CourseAiToolState.failed;
          c.error = message;
        }
      }
      if (!g.closed) {
        g.closed = true;
        g.expanded = false;
      }
    }
  }

  void _stopOpenTools(CourseAiLine line) {
    for (final g in line.toolGroups) {
      for (final c in g.calls) {
        if (c.state == CourseAiToolState.running) {
          c.state = CourseAiToolState.cancelled;
          c.error = crs('ai.stopped');
        }
      }
      if (!g.closed) {
        g.closed = true;
        g.expanded = false;
      }
    }
  }

  void _syncHistory(CourseAiSession session, CourseAiRunner? runner) {
    if (runner == null) return;
    session.history
      ..clear()
      ..addAll(runner.history);
  }

  void _stopGeneration() {
    if (!_sending) return;
    _activeCancel?.cancel();
    _streamTimer?.cancel();
    _streamTimer = null;
    final aiLine = _activeAiLine;
    if (!mounted) return;
    setState(() {
      _sending = false;
      if (aiLine != null && aiLine.streaming) {
        aiLine.streaming = false;
        aiLine.stopped = true;
        aiLine.notice = crs('ai.stopped');
        _stopOpenTools(aiLine);
      }
    });
    _markChanged(immediate: true);
    _scrollToEndIfFollowing();
  }

  Future<void> _cancelActiveAndWait() async {
    if (_sending) {
      _stopGeneration();
    } else {
      _activeCancel?.cancel();
    }
    final done = _runDone;
    if (done != null) await done.future;
  }

  Future<void> _switchToSession(CourseAiSession? target) async {
    await _loadFuture;
    if (!mounted) return;
    if (target != null && identical(target, _current)) return;
    await _cancelActiveAndWait();
    if (!mounted) return;
    _streamTimer?.cancel();
    _streamTimer = null;
    setState(() {
      if (target == null) {
        _current = _makeNewSession();
        _currentSaved = false;
      } else {
        _current = target;
        _currentSaved = true;
      }
      _sending = false;
      _followOutput = true;
      _nearBottom = true;
    });
    _scheduleSave(immediate: true);
    _scrollToEnd(animated: false);
  }

  Future<void> _openHistory() async {
    await _loadFuture;
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      // 弹层压在会话内容上，必须是不透明底；card 是 55% 玻璃色，会透出下层字。
      backgroundColor: Color.alphaBlend(SemColors.menuBg, SemColors.bg),
      builder: (_) => _CourseAiHistorySheet(page: this),
    );
  }

  Future<void> _openSettings() async {
    await _loadFuture;
    if (!mounted) return;
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Color.alphaBlend(SemColors.menuBg, SemColors.bg),
      builder: (_) =>
          _CourseAiSettingsSheet(initial: _prefs, onSave: _savePreferences),
    );
    if (saved == true && mounted) {
      _toast(crs('ai.saved'), duration: const Duration(milliseconds: 1800));
    }
  }

  /// 删除一条本机会话；先停止并等待当前生成退出，最后强制写入当前快照，
  /// 防止迟到的回调或早先排队的保存把已删会话重新写回来。
  Future<void> _deleteSession(CourseAiSession target) async {
    await _loadFuture;
    if (!mounted) return;
    if (!_sessions.any((s) => s.id == target.id)) return;
    final wasCurrent = _current.id == target.id;
    if (wasCurrent) await _cancelActiveAndWait();
    if (!mounted) return;
    final index = _sessions.indexWhere((s) => s.id == target.id);
    if (index < 0) return;
    final deletingCurrent = _current.id == target.id;
    _sessions.removeAt(index);
    if (deletingCurrent) {
      _runToken++;
      _streamTimer?.cancel();
      _streamTimer = null;
      _sessions.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      final next = _sessions.isEmpty ? null : _sessions.first;
      setState(() {
        if (next == null) {
          _current = _makeNewSession();
          _currentSaved = false;
        } else {
          _current = next;
          _currentSaved = true;
        }
        _sending = false;
        _activeCancel = null;
        _activeAiLine = null;
        _runDone = null;
        _followOutput = true;
        _nearBottom = true;
      });
    } else {
      setState(() {});
    }
    _saveTimer?.cancel();
    _saveTimer = null;
    _enqueueSave(force: true);
    if (deletingCurrent) _scrollToEnd(animated: false);
  }

  Future<void> _send() async {
    if (_sending) return;
    await _loadFuture;
    if (!mounted) return;
    final pending = _runDone;
    if (pending != null) await pending.future;
    if (!mounted || _sending) return;
    final text = _input.text.trim();
    if (text.isEmpty) return;
    final ai = _ai;
    if (ai == null) {
      _toast(crs('ai.notReady'));
      return;
    }
    final session = _current;
    final run = ++_runToken;
    final cancel = AiCancelToken();
    _activeCancel = cancel;
    final done = Completer<void>();
    _runDone = done;
    final firstUser = !session.lines.any((l) => l.user);
    final now = DateTime.now().millisecondsSinceEpoch;
    final userLine = CourseAiLine.user(text);
    final aiLine = CourseAiLine.assistant(streaming: true);
    _input.clear();
    if (!_currentSaved) {
      session.title = _titleFrom(text);
    } else if (firstUser) {
      session.title = _titleFrom(text);
    }
    session.updatedAt = now;
    setState(() {
      session.lines.add(userLine);
      session.lines.add(aiLine);
      _proposal = null;
      _sending = true;
      _activeAiLine = aiLine;
      _followOutput = true;
      _nearBottom = true;
    });
    if (!_currentSaved) {
      _sessions.insert(0, session);
      _currentSaved = true;
    }
    _scrollToEnd();
    _markChanged(immediate: true);
    CourseAiRunner? runner;
    try {
      await ai.load();
      if (!mounted || run != _runToken || cancel.isCancelled) return;
      runner = CourseAiRunner(
        ai: ai,
        scopes: widget.scopes,
        selected: widget.selected,
        selectedComplete: widget.selectedComplete,
        selectedErr: widget.selectedErr,
        initialScope: widget.initialScope,
        pendingTargets: widget.currentTargets,
        history: session.history,
        reasoningEffort: _prefs.reasoningEffort,
        customRules: _prefs.customRules,
      );
      final result = await runner.generate(
        text,
        cancel: cancel,
        onText: (delta) => _appendStreamText(run, aiLine, delta),
        onReasoning: (delta) => _appendStreamReasoning(run, aiLine, delta),
        onTextReset: () => _resetStreamText(run, aiLine),
        onToolEvent: (event) {
          if (!mounted || run != _runToken) return;
          _applyToolEvent(run, aiLine, event);
          if (event.phase == CourseAiToolPhase.end && event.batchDone) {
            _syncHistory(session, runner);
            if (identical(_current, session)) {
              _markChanged(immediate: true);
            }
          }
        },
      );
      _syncHistory(session, runner);
      if (!mounted || run != _runToken || !identical(_current, session)) {
        return;
      }
      if (cancel.isCancelled || !aiLine.streaming) {
        _markChanged(immediate: true);
        return;
      }
      _streamTimer?.cancel();
      _streamTimer = null;
      setState(() {
        _sending = false;
        aiLine.streaming = false;
        aiLine.stopped = false;
        aiLine.notice = '';
        aiLine.text = result.text.isEmpty ? crs('ai.noAnswer') : result.text;
        aiLine.reasoning = result.reasoning;
        _proposal = result.proposal;
      });
      _markChanged(immediate: true);
      _scrollToEndIfFollowing();
    } catch (e) {
      _syncHistory(session, runner);
      final cancelled = e is AiCancelledException || cancel.isCancelled;
      if (cancelled ||
          !mounted ||
          run != _runToken ||
          !identical(_current, session)) {
        if (mounted && run == _runToken && identical(_current, session)) {
          _streamTimer?.cancel();
          _streamTimer = null;
          if (aiLine.streaming) {
            setState(() {
              _sending = false;
              aiLine.streaming = false;
              aiLine.stopped = true;
              aiLine.notice = crs('ai.stopped');
              _stopOpenTools(aiLine);
            });
          }
          _markChanged(immediate: true);
        }
        return;
      }
      _streamTimer?.cancel();
      _streamTimer = null;
      setState(() {
        _sending = false;
        aiLine.streaming = false;
        final failure = crs('ai.failed', [
          e is ApiError ? e.message : e.toString(),
        ]);
        _failOpenTools(aiLine, failure);
        aiLine.notice = failure;
      });
      _markChanged(immediate: true);
      _scrollToEndIfFollowing();
    } finally {
      if (identical(_activeCancel, cancel)) _activeCancel = null;
      if (identical(_activeAiLine, aiLine)) _activeAiLine = null;
      if (identical(_runDone, done)) _runDone = null;
      if (!done.isCompleted) done.complete();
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
      'get_class_timetable': 'ai.tool.names.get_class_timetable',
      'get_screened_courses': 'ai.tool.names.get_screened_courses',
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

  Widget _thinkingPanel(CourseAiLine line) {
    final expanded = line.thinkingExpanded;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: () {
            setState(() {
              line.thinkingExpanded = !line.thinkingExpanded;
              if (line.streaming && line.thinkingExpanded) {
                _followOutput = false;
              }
            });
            _markChanged();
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
              // 仅思考过程还在增长时走纯文本；正文开始输出后思考已定稿，可解析 Markdown。
              streaming: line.streaming && line.text.trim().isEmpty,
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

  Widget _toolCallRow(CourseAiToolCallView call) {
    final failed = call.state == CourseAiToolState.failed;
    final running = call.state == CourseAiToolState.running;
    final cancelled = call.state == CourseAiToolState.cancelled;
    final statusText = running
        ? crs('ai.tool.statusRunning')
        : failed
        ? crs('ai.tool.statusFailed')
        : cancelled
        ? crs('ai.tool.statusStopped')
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
                        : cancelled
                        ? (call.resultText.isNotEmpty
                              ? call.resultText
                              : (call.error.isEmpty
                                    ? crs('ai.stopped')
                                    : call.error))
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

  Widget _toolGroupCard(CourseAiToolGroupView group) {
    final running = !group.closed;
    final title = running
        ? crs('ai.tool.running', [group.calls.length])
        : group.cancelled
        ? crs('ai.tool.stopped', [group.calls.length])
        : group.failed
        ? crs('ai.tool.failed', [group.calls.length, group.failedCount])
        : crs('ai.tool.done', [group.calls.length]);
    final dotColor = running
        ? SemColors.accent
        : group.cancelled
        ? SemColors.textMuted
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

  Widget _assistantLine(BuildContext context, CourseAiLine line) {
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
          streaming: line.streaming,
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
    } else if (!line.streaming &&
        line.toolGroups.isEmpty &&
        line.notice.trim().isEmpty) {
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
    if (line.notice.trim().isNotEmpty) {
      if (children.isNotEmpty) children.add(const SizedBox(height: 7));
      children.add(
        Text(
          line.notice,
          style: TextStyle(
            fontSize: 12.5,
            height: 1.5,
            color: line.stopped ? SemColors.textMuted : SemColors.danger,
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

  Widget _userLine(BuildContext context, CourseAiLine line) {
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

  Widget _message(BuildContext context, CourseAiLine line) =>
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
    return CourseBottomBar(
      surfaceKey: const ValueKey('course-ai-input-bar'),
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
              if (_sending)
                IconButton.filled(
                  tooltip: crs('ai.stopGeneration'),
                  onPressed: _stopGeneration,
                  icon: const Icon(Icons.stop_rounded),
                )
              else
                IconButton.filled(
                  tooltip: crs('ai.send'),
                  onPressed: _send,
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
      appBar: glassAppBar(
        context,
        title: Text(crs('ai.title')),
        actions: [
          IconButton(
            tooltip: crs('ai.newSession'),
            onPressed: () => _switchToSession(null),
            icon: const Icon(Icons.add_comment_outlined),
          ),
          IconButton(
            tooltip: crs('ai.history'),
            onPressed: _openHistory,
            icon: const Icon(Icons.history_rounded),
          ),
          IconButton(
            tooltip: crs('ai.settings'),
            onPressed: _openSettings,
            icon: const Icon(Icons.tune_rounded),
          ),
        ],
      ),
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

/// 历史弹层独立保有「正在删除」状态，删除后立即按页面最新列表重绘。
class _CourseAiHistorySheet extends StatefulWidget {
  const _CourseAiHistorySheet({required this.page});

  final _CourseAiPageState page;

  @override
  State<_CourseAiHistorySheet> createState() => _CourseAiHistorySheetState();
}

class _CourseAiHistorySheetState extends State<_CourseAiHistorySheet> {
  String? _deletingId;

  Future<void> _delete(CourseAiSession session) async {
    if (_deletingId != null) return;
    final ok = await showCourseConfirmDialog(
      context,
      title: crs('ai.deleteSession'),
      content: Text(crs('ai.deleteBody')),
      confirmLabel: crs('ai.delete'),
      destructive: true,
    );
    if (!ok || !mounted || _deletingId != null) return;
    setState(() => _deletingId = session.id);
    await widget.page._deleteSession(session);
    if (!mounted) return;
    setState(() => _deletingId = null);
  }

  @override
  Widget build(BuildContext context) {
    final page = widget.page;
    final sessions = List<CourseAiSession>.of(page._sessions)
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return SafeArea(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 480),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      crs('ai.history'),
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (sessions.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
                child: Text(
                  crs('ai.historyEmpty'),
                  style: TextStyle(fontSize: 13, color: SemColors.textMuted),
                ),
              )
            else
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: sessions.length,
                  itemBuilder: (context, index) {
                    final s = sessions[index];
                    final isCurrent =
                        page._currentSaved && s.id == page._current.id;
                    final deleting = _deletingId == s.id;
                    return ListTile(
                      title: Text(
                        s.title.trim().isEmpty ? crs('ai.untitled') : s.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(page._formatTime(s.updatedAt)),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (isCurrent)
                            Text(
                              crs('ai.current'),
                              style: TextStyle(
                                fontSize: 11.5,
                                color: SemColors.accent,
                              ),
                            ),
                          const SizedBox(width: 4),
                          if (deleting)
                            const Padding(
                              padding: EdgeInsets.all(12),
                              child: SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                            )
                          else
                            IconButton(
                              key: ValueKey('course-ai-delete-${s.id}'),
                              tooltip: crs('ai.deleteSession'),
                              onPressed: _deletingId == null
                                  ? () => _delete(s)
                                  : null,
                              icon: Icon(
                                Icons.delete_outline_rounded,
                                size: 20,
                                color: SemColors.textMuted,
                              ),
                            ),
                        ],
                      ),
                      onTap: _deletingId != null
                          ? null
                          : () {
                              Navigator.of(context).pop();
                              page._switchToSession(s);
                            },
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 思考深度与自定义规则设置草稿：保存成功才关闭；写入失败保留草稿并提示。
class _CourseAiSettingsSheet extends StatefulWidget {
  const _CourseAiSettingsSheet({required this.initial, required this.onSave});

  final CourseAiPreferences initial;
  final Future<bool> Function(CourseAiPreferences prefs) onSave;

  @override
  State<_CourseAiSettingsSheet> createState() => _CourseAiSettingsSheetState();
}

class _CourseAiSettingsSheetState extends State<_CourseAiSettingsSheet> {
  late String _effort;
  late final TextEditingController _rules;
  bool _saving = false;
  bool _saveFailed = false;

  static const _effortLabels = <String, String>{
    '': 'ai.effortDefault',
    'none': 'ai.effortNone',
    'low': 'ai.effortLow',
    'medium': 'ai.effortMedium',
    'high': 'ai.effortHigh',
  };

  @override
  void initState() {
    super.initState();
    final normalized = widget.initial.normalized();
    _effort = normalized.reasoningEffort;
    _rules = TextEditingController(text: normalized.customRules);
  }

  @override
  void dispose() {
    _rules.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _saveFailed = false;
    });
    final ok = await widget.onSave(
      CourseAiPreferences(reasoningEffort: _effort, customRules: _rules.text),
    );
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _saving = false;
      _saveFailed = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                crs('ai.settings'),
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 18),
              Text(
                crs('ai.thinkingDepth'),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final entry in _effortLabels.entries)
                    ChoiceChip(
                      key: ValueKey(
                        'course-ai-effort-${entry.key.isEmpty ? 'default' : entry.key}',
                      ),
                      label: Text(crs(entry.value)),
                      selected: _effort == entry.key,
                      onSelected: _saving
                          ? null
                          : (_) => setState(() {
                              _effort = entry.key;
                              _saveFailed = false;
                            }),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                crs('ai.thinkingHint'),
                style: TextStyle(fontSize: 12, color: SemColors.textMuted),
              ),
              const SizedBox(height: 20),
              Text(
                crs('ai.customRules'),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey('course-ai-custom-rules'),
                controller: _rules,
                enabled: !_saving,
                minLines: 3,
                maxLines: 6,
                maxLength: CourseAiPreferences.maxRulesChars,
                textInputAction: TextInputAction.newline,
                onChanged: (_) {
                  if (_saveFailed) setState(() => _saveFailed = false);
                },
                decoration: InputDecoration(
                  hintText: crs('ai.customRulesHint'),
                  filled: true,
                  fillColor: SemColors.inputFill,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: SemColors.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: SemColors.border),
                  ),
                ),
              ),
              Text(
                crs('ai.customRulesNote'),
                style: TextStyle(fontSize: 12, color: SemColors.textMuted),
              ),
              if (_saveFailed) ...[
                const SizedBox(height: 10),
                Text(
                  crs('ai.saveFailed'),
                  key: const ValueKey('course-ai-save-failed'),
                  style: TextStyle(fontSize: 12.5, color: SemColors.danger),
                ),
              ],
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: _saving
                        ? null
                        : () => Navigator.of(context).pop(false),
                    child: Text(crs('common.cancel')),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    key: const ValueKey('course-ai-save-settings'),
                    onPressed: _saving ? null : _save,
                    child: Text(crs('ai.save')),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
