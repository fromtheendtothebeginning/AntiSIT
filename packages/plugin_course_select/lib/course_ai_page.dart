import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'course_ai_service.dart';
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

class _AiLine {
  const _AiLine(this.user, this.text);

  final bool user;
  final String text;
}

class _CourseAiPageState extends State<CourseAiPage> {
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final List<_AiLine> _lines = [];
  bool _sending = false;
  CourseAiProposal? _proposal;

  AiCapability? get _ai =>
      PluginRegistry.I.capability<AiCapability>(PluginIds.ai);

  @override
  void initState() {
    super.initState();
    _lines.add(_AiLine(false, crs('ai.greeting')));
  }

  @override
  void dispose() {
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

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    final ai = _ai;
    if (ai == null) {
      _toast(crs('ai.notReady'));
      return;
    }
    _input.clear();
    setState(() {
      _lines.add(_AiLine(true, text));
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
      final result = await runner.generate(text);
      if (!mounted) return;
      setState(() {
        _sending = false;
        _lines.add(
          _AiLine(
            false,
            result.text.isEmpty ? crs('ai.noAnswer') : result.text,
          ),
        );
        _proposal = result.proposal;
      });
      _scrollToEnd();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _lines.add(
          _AiLine(
            false,
            crs('ai.failed', [e is ApiError ? e.message : e.toString()]),
          ),
        );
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

  Widget _bubble(BuildContext context, _AiLine line) {
    final maxWidth = MediaQuery.sizeOf(context).width * 0.86;
    return Align(
      alignment: line.user ? Alignment.centerRight : Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: line.user ? SemColors.accentSoft : SemColors.card,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: line.user ? SemColors.accentSoft : SemColors.border,
              ),
            ),
            child: Text(
              line.text,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.5,
                color: line.user ? SemColors.accent : SemColors.textPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _proposalCard() {
    final p = _proposal!;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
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
              Text(
                p.summary,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.5,
                  color: SemColors.textSecondary,
                ),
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
                  icon: const Icon(Icons.calendar_view_week_outlined, size: 17),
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
    );
  }

  Widget _inputBar(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(
        12,
        8,
        8,
        10 + MediaQuery.paddingOf(context).bottom,
      ),
      decoration: BoxDecoration(
        color: SemColors.card,
        border: Border(top: BorderSide(color: SemColors.border)),
      ),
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
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: crs('ai.send'),
            onPressed: _sending ? null : _send,
            icon: const Icon(Icons.arrow_upward_rounded),
          ),
        ],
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
                padding: EdgeInsets.fromLTRB(12, topInset + 8, 12, 8),
                itemCount: _lines.length + (_sending ? 1 : 0),
                itemBuilder: (context, i) {
                  if (i < _lines.length) return _bubble(context, _lines[i]);
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          crs('ai.analyzing'),
                          style: TextStyle(
                            fontSize: 12.5,
                            color: SemColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  );
                },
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
