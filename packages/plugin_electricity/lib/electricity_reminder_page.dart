import 'dart:async';

import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'electricity_text.dart';

/// 电费提醒设置：开关、余额/天数阈值、上次检查状态。
///
/// 检查与通知由 [ElectricityWatchService] 负责；这里只管展示与保存设置。
class ElectricityReminderPage extends StatefulWidget {
  const ElectricityReminderPage({super.key});

  @override
  State<ElectricityReminderPage> createState() =>
      _ElectricityReminderPageState();
}

class _ElectricityReminderPageState extends State<ElectricityReminderPage> {
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    unawaited(ElectricityWatchService.I.ensureLoaded());
  }

  Future<void> _toggle(bool v) async {
    final svc = ElectricityWatchService.I;
    final messenger = ScaffoldMessenger.of(context);
    String tip;
    if (v) {
      final result = await svc.enable();
      tip = switch (result) {
        ElectricityEnableResult.ok => el('reminder.justOn'),
        ElectricityEnableResult.initFailed => el('reminder.initFailed'),
        ElectricityEnableResult.permissionDenied => el('reminder.noPermission'),
      };
    } else {
      await svc.disable();
      tip = el('reminder.justOff');
    }
    if (!mounted) return;
    messenger.showSnackBar(
      SnackBar(content: Text(tip), behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _editThreshold({required bool balance}) async {
    final svc = ElectricityWatchService.I;
    final current = balance
        ? svc.settings.lowBalanceYuan
        : svc.settings.warnDaysLeft;
    final controller = TextEditingController(
      text: balance ? _fmtNum(current) : current.round().toString(),
    );
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          el(balance ? 'reminder.balanceTitle' : 'reminder.daysTitle'),
        ),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.numberWithOptions(decimal: balance),
          decoration: InputDecoration(
            hintText: el(
              balance ? 'reminder.balanceHint' : 'reminder.daysHint',
            ),
            helperText: el(
              balance ? 'reminder.balanceRange' : 'reminder.daysRange',
            ),
            isDense: true,
          ),
          onSubmitted: (_) => Navigator.pop(ctx, true),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(el('rechargeDialog.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(el('reminder.save')),
          ),
        ],
      ),
    );
    final text = controller.text.trim();
    if (saved != true) return;
    final parsed = num.tryParse(text);
    final low = balance
        ? (parsed?.toDouble() ?? double.nan)
        : svc.settings.lowBalanceYuan;
    final days = balance
        ? svc.settings.warnDaysLeft
        : (parsed?.toDouble() ?? double.nan);
    final ok = await svc.updateThresholds(
      lowBalanceYuan: low,
      warnDaysLeft: days,
    );
    if (!mounted) return;
    final message = ok
        ? el('reminder.saved')
        : balance
        ? el('reminder.invalidBalance', [
            _fmtNum(ElectricityWatchService.minLowBalanceYuan),
            _fmtNum(ElectricityWatchService.maxLowBalanceYuan),
          ])
        : el('reminder.invalidDays', [
            ElectricityWatchService.minWarnDaysLeft.round(),
            ElectricityWatchService.maxWarnDaysLeft.round(),
          ]);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _checkNow() async {
    if (_checking) return;
    setState(() => _checking = true);
    final r = await ElectricityWatchService.I.checkNow();
    if (!mounted) return;
    setState(() => _checking = false);
    final text = r.error != null
        ? el('reminder.checkFailed', [r.error])
        : r.skipped
        ? el('reminder.checkSkipped')
        : el('reminder.checkDone', [
            r.balance == null ? '—' : '¥${r.balance!.toStringAsFixed(2)}',
            r.forecast == null
                ? '—'
                : electricityDaysLeftText(r.forecast!.daysLeft),
          ]);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) {
    final topInset = glassTopInset(context);
    return ListenableBuilder(
      listenable: ElectricityWatchService.I,
      builder: (context, _) {
        final svc = ElectricityWatchService.I;
        if (!svc.isLoaded) {
          return Scaffold(
            appBar: glassAppBar(context, title: Text(el('reminder.title'))),
            body: const Center(child: CircularProgressIndicator()),
          );
        }
        final settings = svc.settings;
        final lastDays = svc.lastDaysLeft;
        return Scaffold(
          extendBodyBehindAppBar: glassTopBarEnabled,
          appBar: glassAppBar(
            context,
            title: Text(el('reminder.title')),
            actions: [
              if (settings.enabled)
                IconButton(
                  tooltip: el('reminder.checkNow'),
                  onPressed: _checking ? null : _checkNow,
                  icon: _checking
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh_rounded),
                ),
            ],
          ),
          body: GlassFadedBody(
            barHeight: topInset,
            child: ListView(
              padding: EdgeInsets.fromLTRB(12, 4 + topInset, 12, 24),
              children: [
                AppCard(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    children: [
                      SwitchListTile(
                        secondary: const Icon(
                          Icons.notifications_active_outlined,
                        ),
                        title: Text(el('reminder.switchTitle')),
                        subtitle: Text(
                          settings.enabled
                              ? el('reminder.on', [
                                  _fmtNum(settings.lowBalanceYuan),
                                  _fmtNum(settings.warnDaysLeft),
                                ])
                              : el('reminder.off'),
                          style: const TextStyle(fontSize: 12),
                        ),
                        value: settings.enabled,
                        onChanged: _toggle,
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.savings_outlined),
                        title: Text(el('reminder.balanceTitle')),
                        subtitle: Text(
                          el('reminder.balanceHint'),
                          style: const TextStyle(fontSize: 12),
                        ),
                        trailing: Text(
                          '¥${_fmtNum(settings.lowBalanceYuan)}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        onTap: () => _editThreshold(balance: true),
                      ),
                      ListTile(
                        leading: const Icon(Icons.event_outlined),
                        title: Text(el('reminder.daysTitle')),
                        subtitle: Text(
                          el('reminder.daysHint'),
                          style: const TextStyle(fontSize: 12),
                        ),
                        trailing: Text(
                          el('reminder.daysValue', [
                            _fmtNum(settings.warnDaysLeft),
                          ]),
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        onTap: () => _editThreshold(balance: false),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        el('reminder.statusTitle'),
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      _statusRow(
                        el('reminder.lastCheckLabel'),
                        svc.lastCheckAt == null
                            ? el('reminder.neverChecked')
                            : _fmtTime(svc.lastCheckAt!),
                      ),
                      _statusRow(
                        el('reminder.lastBalanceLabel'),
                        svc.lastBalance == null
                            ? '—'
                            : '¥${svc.lastBalance!.toStringAsFixed(2)}',
                      ),
                      _statusRow(
                        el('reminder.lastDaysLabel'),
                        lastDays == null
                            ? '—'
                            : electricityDaysLeftText(lastDays),
                      ),
                      if (svc.lastError != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          el('reminder.lastError', [svc.lastError]),
                          style: TextStyle(
                            fontSize: 12,
                            color: SemColors.danger,
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      Text(
                        el('reminder.backgroundHint'),
                        style: TextStyle(
                          fontSize: 11.5,
                          color: SemColors.textMuted,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        el('reminder.permissionHint'),
                        style: TextStyle(
                          fontSize: 11.5,
                          color: SemColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _statusRow(String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(fontSize: 12.5, color: SemColors.textMuted),
          ),
        ),
        Text(value, style: const TextStyle(fontSize: 12.5)),
      ],
    ),
  );

  static String _fmtTime(DateTime t) =>
      '${t.month}月${t.day}日 ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
}

String _fmtNum(num v) =>
    v == v.roundToDouble() ? v.round().toString() : v.toString();
