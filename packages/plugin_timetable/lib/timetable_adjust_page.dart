import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:file_selector/file_selector.dart';

import 'package:campus_core/campus_core.dart';

import 'timetable_text.dart';

import 'timetable_semester_page.dart';
import 'timetable_excel.dart';
import 'timetable_excel_plan.dart';
import 'timetable_excel_preview_page.dart';

/// 「课表调整」二级页：调休规则、AI识别校历截图、Excel 导入预览与撤销。
///
/// 入口在课表页右上角「更多 → 课表调整」。调休规则一改就写盘（与以前的弹层一致，
/// 没有「保存」按钮），返回课表时由课表页重画。
class TimetableAdjustPage extends StatefulWidget {
  const TimetableAdjustPage({super.key, this.semesterKey, this.intake});

  /// 目标学期（`学年-学期码`，如 `2026-3`）。留空时用课表最近显示过的学期。
  final String? semesterKey;

  /// 应用外分享送来的单份副本；为空时是普通入口，只从相册／选择器取文件。
  final TimetableIntake? intake;

  @override
  State<TimetableAdjustPage> createState() => _TimetableAdjustPageState();
}

class _TimetableAdjustPageState extends State<TimetableAdjustPage> {
  SemesterTt get _tt {
    final (xnm, xqm) = timetableTargetSemester(widget.semesterKey);
    return TimetableStore.instance.semester(xnm, xqm);
  }

  /// 待添加的日期区间与类型（只在本页有效）。
  DateTime? _date;
  DateTime? _endDate;
  String _type = 'off'; // off=放假 / follow=按周 X 上课
  int _day = 0; // follow 时被借的星期（0=周一）

  /// 从校历图片识别的临时状态。
  bool _aiBusy = false;
  bool _aiLoaded = false;
  String? _aiMsg;
  bool _aiOk = false;

  bool _excelBusy = false;
  String? _excelMsg;
  bool _excelOk = false;
  bool _intakeStarted = false;

  @override
  void initState() {
    super.initState();
    _prepareAi();
    if (widget.intake != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _startSharedIntake());
    }
  }

  /// AI 配置按需读取；未读完前不把按钮判成「未配置」。
  Future<void> _prepareAi() async {
    final ai = PluginRegistry.I.capability<AiCapability>(PluginIds.ai);
    if (ai == null) return;
    try {
      await ai.load();
    } catch (e) {
      debugPrint('[调休] 读取 AI 配置失败：$e');
    }
    if (mounted) setState(() => _aiLoaded = true);
  }

  String _desc(TtAdjust a) => a.type == 'off'
      ? tts('semester.off')
      : tts('semester.follow', [tts('week.dayNames')[a.day.clamp(0, 6)]]);

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(msg, style: const TextStyle(fontSize: 13)),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  /// 删一条：按日期主键删，立即写盘（调休规则没有草稿态）。
  void _deleteRule(TtAdjust a) {
    setState(() => _tt.adjustments.removeWhere((x) => x.date == a.date));
    TimetableStore.instance.save();
  }

  Future<void> _pickDate({required bool end}) async {
    final now = DateTime.now();
    final picked = await showGlassDatePicker(
      context,
      initialDate: (end ? (_endDate ?? _date) : _date) ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 1),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (end) {
        _endDate = picked;
      } else {
        _date = picked;
      }
    });
  }

  /// 把选中的日期区间展开成逐日规则；同一天已有的规则按日期覆盖。
  void _addRange() {
    final start = _date;
    if (start == null) return;
    final entries =
        TimetableStore.expandDateRange(
              TimetableStore.iso(start),
              _endDate == null ? null : TimetableStore.iso(_endDate!),
            )
            .map(
              (d) =>
                  TtAdjust(date: TimetableStore.iso(d), type: _type, day: _day),
            )
            .toList();
    setState(() {
      _tt.adjustments = TimetableStore.mergeAdjustments(
        _tt.adjustments,
        entries,
      );
      _date = null;
      _endDate = null;
    });
    TimetableStore.instance.save();
    _toast(tts('adjust.added', [entries.length]));
  }

  /// 从校历截图识别调休（需先在「我的 → AI 设置」配识图模型）。
  Future<void> _pickHolidayImage() async {
    final ai = PluginRegistry.I.capability<AiCapability>(PluginIds.ai);
    if (ai == null) return;
    await ai.load();
    if (!mounted) return;
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (picked == null) return;
    await _recognizeHoliday(picked.readAsBytes, picked.mimeType ?? 'image/png');
  }

  /// 相册选取与分享收件共用：先看配置和学期起点，只有明确可用才上传图片字节。
  Future<void> _recognizeHoliday(
    Future<Uint8List> Function() read,
    String mime,
  ) async {
    if (_aiBusy) return;
    final ai = PluginRegistry.I.capability<AiCapability>(PluginIds.ai);
    if (ai == null) return;
    await ai.load();
    if (!mounted) return;
    final tt = _tt;
    if (!ai.available) {
      setState(() {
        _aiMsg = tts('semester.aiNoConfig');
        _aiOk = false;
      });
      return;
    }
    if (tt.startDate.isEmpty) {
      setState(() {
        _aiMsg = tts('semester.needStart');
        _aiOk = false;
      });
      return;
    }
    setState(() {
      _aiBusy = true;
      _aiMsg = null;
      _aiOk = false;
    });
    try {
      final bytes = await read();
      if (!mounted) return;
      final rules = await ai.parseHolidayImage(
        bytes,
        startDate: tt.startDate,
        weekCount: tt.weekCount,
        mime: mime,
      );
      if (!mounted) return;
      if (rules.isEmpty) {
        setState(() {
          _aiMsg = tts('semester.aiFailed');
          _aiOk = false;
        });
        return;
      }
      final entries = [
        for (final r in rules)
          TtAdjust(date: r.date, type: r.type, day: r.day ?? 0),
      ];
      setState(() {
        tt.adjustments = TimetableStore.mergeAdjustments(
          tt.adjustments,
          entries,
        );
        _aiMsg = tts('semester.aiDone', [rules.length]);
        _aiOk = true;
      });
      TimetableStore.instance.save();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _aiMsg = e is ApiError ? e.message : '$e';
        _aiOk = false;
      });
    } finally {
      if (mounted) setState(() => _aiBusy = false);
    }
  }

  Future<void> _pickExcel() async {
    if (_excelBusy || _aiBusy) return;
    XFile? picked;
    try {
      picked = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'Excel 课表',
            extensions: ['xlsx'],
            mimeTypes: [
              'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
            ],
          ),
        ],
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _excelMsg = '无法选择文件：$e';
          _excelOk = false;
        });
      }
      return;
    }
    if (picked == null || !mounted) return;
    final chosen = picked;
    if (!chosen.name.toLowerCase().endsWith('.xlsx')) {
      setState(() {
        _excelMsg = '只支持 .xlsx 文件';
        _excelOk = false;
      });
      return;
    }
    await _importExcelBytes(chosen.name, chosen.readAsBytes);
  }

  /// 选择器与系统分享共用。表格只在本机读：读成功先预览，用户确认前绝不写入。
  Future<void> _importExcelBytes(
    String fileName,
    Future<Uint8List> Function() read,
  ) async {
    if (_excelBusy || _aiBusy) return;
    final tt = _tt;
    if (tt.startDate.isEmpty) {
      setState(() {
        _excelMsg = tts('semester.needStart');
        _excelOk = false;
      });
      return;
    }
    setState(() {
      _excelBusy = true;
      _excelMsg = null;
      _excelOk = false;
    });
    try {
      final bytes = await read();
      final wb = readTtXlsx(bytes);
      final plan = buildTtExcelPlan(tt, wb);
      if (!mounted) return;
      if (plan.groups.isEmpty) {
        setState(() {
          _excelMsg = '没有找到与本人课表教学班序号相符的安排（课表须已从教务同步；有歧义的安排不会自动采用）';
          _excelOk = false;
          _excelBusy = false;
        });
        return;
      }
      setState(() => _excelBusy = false);
      final applied = await Navigator.of(context).push<int>(
        MaterialPageRoute(
          builder: (_) => TimetableExcelPreviewPage(
            semesterKey: widget.semesterKey,
            fileName: fileName,
            fingerprint: ttExcelFingerprint(bytes),
            workbook: wb,
            plan: plan,
          ),
        ),
      );
      if (!mounted) return;
      setState(() {
        if (applied != null) {
          _excelMsg = '已应用 $applied 处调整，可在下方撤销';
          _excelOk = true;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _excelMsg = e is TtXlsxException ? e.message : '$e';
        _excelOk = false;
        _excelBusy = false;
      });
    }
  }

  /// 分享页首帧后自动开始当前能力：图片识别校历、表格只进预览。失败保留重试入口。
  void _startSharedIntake() {
    if (_intakeStarted || !mounted || widget.intake == null) return;
    _intakeStarted = true;
    final input = widget.intake!;
    switch (input.kind) {
      case TimetableIntakeKind.image:
        _recognizeHoliday(
          () => Future<Uint8List>.value(File(input.path).readAsBytesSync()),
          input.mime,
        );
      case TimetableIntakeKind.spreadsheet:
        _importExcelBytes(
          input.displayName,
          () => Future<Uint8List>.value(File(input.path).readAsBytesSync()),
        );
    }
  }

  bool get _canRetryShared =>
      mounted &&
      !_aiBusy &&
      !_excelBusy &&
      !_aiOk &&
      !_excelOk &&
      widget.intake != null;

  void _retryShared() {
    if (!_canRetryShared) return;
    final input = widget.intake!;
    switch (input.kind) {
      case TimetableIntakeKind.image:
        _recognizeHoliday(
          () => Future<Uint8List>.value(File(input.path).readAsBytesSync()),
          input.mime,
        );
      case TimetableIntakeKind.spreadsheet:
        _importExcelBytes(
          input.displayName,
          () => Future<Uint8List>.value(File(input.path).readAsBytesSync()),
        );
    }
  }

  Widget _sharedIntakeCard(TimetableIntake input, bool noStart) {
    final image = input.kind == TimetableIntakeKind.image;
    final failed = image
        ? _aiMsg != null && !_aiOk
        : _excelMsg != null && !_excelOk;
    return AppCard(
      key: const ValueKey('tt-shared-intake'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                image ? Icons.image_outlined : Icons.table_chart_outlined,
                size: 20,
                color: SemColors.accent,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '来自分享 · AI调课',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: SemColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            input.displayName,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: SemColors.textPrimary),
          ),
          const SizedBox(height: 4),
          Text(
            image
                ? '仅识别校历中的放假、调休；图片会交给当前配置的识图模型，其他分享内容不上传。'
                : 'Excel 只在本机解析，先核对预览并确认才会保存；不调用 AI。',
            style: TextStyle(
              fontSize: 11,
              height: 1.5,
              color: SemColors.textMuted,
            ),
          ),
          if (failed) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const ValueKey('tt-shared-retry'),
              onPressed: image
                  ? (_canRetryShared ? _retryShared : null)
                  : (!noStart && _canRetryShared ? _retryShared : null),
              icon: const Icon(Icons.refresh, size: 17),
              label: Text(image ? '重新识别分享的图片' : '重新导入分享的表格'),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _undoGroup(TtCourseChangeGroup g) async {
    final groups = List<TtCourseChangeGroup>.of(_tt.courseChangeGroups);
    final changes = List<TtCourseChange>.of(_tt.courseChanges);
    final removed = _tt.courseChanges.where((c) => c.groupId == g.id).length;
    _tt.courseChangeGroups.removeWhere((x) => x.id == g.id);
    _tt.courseChanges.removeWhere((c) => c.groupId == g.id);
    try {
      await TimetableStore.instance.save();
      if (mounted) {
        setState(() {
          _excelMsg = '已撤销「${g.name}」，恢复 $removed 处原课次';
          _excelOk = true;
        });
      }
    } catch (_) {
      _tt.courseChangeGroups
        ..clear()
        ..addAll(groups);
      _tt.courseChanges
        ..clear()
        ..addAll(changes);
      if (mounted) {
        setState(() {
          _excelMsg = '撤销保存失败，课表未改动';
          _excelOk = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // 整页监听 AppState：顶栏样式开关改完要连 Scaffold 一起重建。
    return ListenableBuilder(
      listenable: AppState.I,
      builder: (context, _) {
        // 顶栏留白要在建 Scaffold 之前算（body 里的 MediaQuery 已被扣掉状态栏）。
        final topInset = glassTopInset(context);
        return Scaffold(
          extendBodyBehindAppBar: glassTopBarEnabled,
          appBar: glassAppBar(context, title: Text(tts('semester.adjust'))),
          body: GlassFadedBody(barHeight: topInset, child: _body(topInset)),
        );
      },
    );
  }

  Widget _body(double topInset) {
    final tt = _tt;
    final ai = PluginRegistry.I.capability<AiCapability>(PluginIds.ai);
    final noStart = tt.startDate.isEmpty;
    // AI 按钮：没装 / 没配模型 / 没设学期起点都不点（旧弹层在 ai 缺失时会空指针）。
    final aiLoading = ai != null && !_aiLoaded;
    final aiReady =
        ai != null && _aiLoaded && ai.available && !noStart && !_aiBusy;
    return ListView(
      // 顶部让出悬浮顶栏
      padding: EdgeInsets.fromLTRB(12, 8 + topInset, 12, 24),
      children: [
        if (widget.intake case final input?) _sharedIntakeCard(input, noStart),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      tts('adjust.rules'),
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                  ),
                  Text(
                    tts('semester.adjustCount', [tt.adjustments.length]),
                    style: TextStyle(fontSize: 12, color: SemColors.textMuted),
                  ),
                ],
              ),
              if (noStart) ...[
                const SizedBox(height: 6),
                Text(
                  tts('semester.needStart'),
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.5,
                    color: SemColors.warning,
                  ),
                ),
              ],
              const SizedBox(height: 4),
              if (tt.adjustments.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Center(
                    child: Text(
                      tts('semester.none'),
                      style: TextStyle(
                        fontSize: 13,
                        color: SemColors.textMuted,
                      ),
                    ),
                  ),
                )
              else
                for (final a in tt.adjustments)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(_desc(a), style: const TextStyle(fontSize: 14)),
                    subtitle: Text(
                      a.date,
                      style: TextStyle(
                        fontSize: 12,
                        color: SemColors.textMuted,
                      ),
                    ),
                    trailing: IconButton(
                      tooltip: tts('adjust.delete'),
                      icon: Icon(
                        Icons.delete_outline,
                        size: 20,
                        color: SemColors.textMuted,
                      ),
                      onPressed: () => _deleteRule(a),
                    ),
                  ),
            ],
          ),
        ),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tts('semester.addRule'),
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton(
                    onPressed: () => _pickDate(end: false),
                    child: Text(
                      _date == null
                          ? tts('semester.pickDate')
                          : TimetableStore.iso(_date!),
                    ),
                  ),
                  OutlinedButton(
                    onPressed: () => _pickDate(end: true),
                    child: Text(
                      _endDate == null
                          ? tts('semester.endDateOptional')
                          : '~ ${TimetableStore.iso(_endDate!)}',
                    ),
                  ),
                  GlassTabs(
                    labels: [
                      tts('semester.offShort'),
                      tts('semester.followShort'),
                    ],
                    index: _type == 'follow' ? 1 : 0,
                    onChanged: (i) =>
                        setState(() => _type = i == 1 ? 'follow' : 'off'),
                  ),
                  if (_type == 'follow')
                    DropdownButton<int>(
                      value: _day,
                      items: [
                        for (var i = 0; i < 7; i++)
                          DropdownMenuItem(
                            value: i,
                            child: Text(
                              tts('week.dayName', [tts('week.dayNames')[i]]),
                            ),
                          ),
                      ],
                      onChanged: (v) => setState(() => _day = v!),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  onPressed: _date == null ? null : _addRange,
                  child: Text(tts('semester.addRule')),
                ),
              ),
            ],
          ),
        ),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tts('semester.aiFromImage'),
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                tts('adjust.aiHint'),
                style: TextStyle(
                  fontSize: 12,
                  height: 1.6,
                  color: SemColors.textSecondary,
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: aiReady ? _pickHolidayImage : null,
                icon: _aiBusy || aiLoading
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.image_search_outlined, size: 18),
                label: Text(
                  _aiBusy || aiLoading
                      ? tts('semester.aiBusy')
                      : tts('adjust.aiPick'),
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: (!_excelBusy && !_aiBusy && !noStart)
                    ? _pickExcel
                    : null,
                icon: _excelBusy
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.table_chart_outlined, size: 18),
                label: Text(_excelBusy ? '正在读取表格…' : '导入 Excel 表格'),
              ),
              const SizedBox(height: 4),
              Text(
                'Excel 只在本机解析并先预览；不调用 AI，也不上传文件。仅支持 .xlsx。',
                style: TextStyle(
                  fontSize: 11,
                  height: 1.5,
                  color: SemColors.textMuted,
                ),
              ),
              if (ai != null && !_aiLoaded) ...[
                const SizedBox(height: 8),
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ] else if (ai == null || !ai.available) ...[
                const SizedBox(height: 6),
                Text(
                  tts('semester.aiNoConfig'),
                  style: TextStyle(
                    fontSize: 11,
                    height: 1.5,
                    color: SemColors.textMuted,
                  ),
                ),
              ],
              if (_aiMsg != null) ...[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: _aiOk ? SemColors.successSoft : SemColors.dangerSoft,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    _aiMsg!,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.5,
                      color: _aiOk ? SemColors.success : SemColors.danger,
                    ),
                  ),
                ),
              ],
              if (_excelMsg != null) ...[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: _excelOk
                        ? SemColors.successSoft
                        : SemColors.dangerSoft,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    _excelMsg!,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.5,
                      color: _excelOk ? SemColors.success : SemColors.danger,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        if (_tt.courseChangeGroups.isNotEmpty)
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '课程调整',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                ),
                const SizedBox(height: 4),
                for (final g in _tt.courseChangeGroups)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(g.name, style: const TextStyle(fontSize: 14)),
                    subtitle: Text(
                      '${_tt.courseChanges.where((c) => c.groupId == g.id).length} 条调整 · 撤销后恢复原课',
                      style: TextStyle(
                        fontSize: 12,
                        color: SemColors.textMuted,
                      ),
                    ),
                    trailing: IconButton(
                      tooltip: '撤销这批调整',
                      icon: Icon(
                        Icons.undo,
                        size: 20,
                        color: SemColors.textMuted,
                      ),
                      onPressed: () => _undoGroup(g),
                    ),
                  ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Text(
            tts('semester.renderNote'),
            style: TextStyle(
              fontSize: 11,
              height: 1.6,
              color: SemColors.textMuted,
            ),
          ),
        ),
      ],
    );
  }
}
