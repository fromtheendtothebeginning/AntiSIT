import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'electricity_reminder_page.dart';
import 'electricity_text.dart';

/// 电费：复刻网站「电费查询」排版（大数字余额 + 充值/刷新 + 历史余额折线图 + 充值弹窗）。
class ElectricityPage extends StatefulWidget {
  const ElectricityPage({super.key});

  @override
  State<ElectricityPage> createState() => _ElectricityPageState();
}

class _ElectricityPageState extends State<ElectricityPage> {
  bool _loading = true;
  bool _historyLoading = false;

  /// 充值进行中：**必须与 [_loading] 分开**。充值成功后要立刻 `_load()` 刷新余额，
  /// 而 `_load()` 开头有「正在查询就跳过」的并发守卫——复用同一个标志会让刷新被
  /// 直接 return，页面停在充值前的旧余额，用户以为没到账再充一次（重复扣款）。
  bool _recharging = false;

  String? _err;
  Map<String, dynamic>? _data;
  List<Map<String, dynamic>> _history = [];
  int _days = 90;

  /// 当前展示的是本机缓存 / 本次刷新失败（顶部刷新条用）。
  bool _fromCache = false;
  bool _refreshFailed = false;

  static const _queryKey = 'electricity';

  /// 只缓存一份 90 天原始记录；7/30/90 的窗口都在本地按日聚合出来。
  static const _historyKey = 'electricity.history.90';

  @override
  void initState() {
    super.initState();
    _start();
  }

  /// 先读回提醒阈值，再展示 / 评估，避免拿默认阈值错误标记低余额或误发提醒。
  Future<void> _start() async {
    await ElectricityWatchService.I.ensureLoaded();
    if (!mounted) return;
    await _restore();
  }

  /// 先读本机缓存立即展示，再按「工具页自动刷新」设置决定是否后台拉新。
  Future<void> _restore() async {
    final cached = await ToolPageCache.read(_queryKey);
    final cachedHistory = await ToolPageCache.read(_historyKey);
    if (!mounted) return;
    final data = (cached?['data'] as Map?)?.cast<String, dynamic>();
    final history = ((cachedHistory?['records'] as List?) ?? const [])
        .cast<Map<String, dynamic>>();
    if (data != null || history.isNotEmpty) {
      setState(() {
        _data = data;
        _history = history;
        _loading = false;
        _fromCache = true;
      });
    }
    if (!AppState.I.autoRefreshTools &&
        (_data != null || _history.isNotEmpty)) {
      return;
    }
    await _refreshAll();
  }

  Future<void> _refreshAll() async {
    final results = await Future.wait<bool>([
      _load(),
      _loadHistory().then((_) => true),
    ]);
    // 只有本次余额查询成功才评估提醒；保留缓存时不能拿旧余额再提醒一次。
    if (mounted && results.first && _data != null) {
      await _evaluateReminder();
    }
  }

  Future<void> _evaluateReminder() async {
    final data = _data;
    if (data == null) return;
    await ElectricityWatchService.I.ensureLoaded();
    if (!mounted) return;
    await ElectricityWatchService.I.evaluate(data: data, history: _history);
  }

  Future<void> _openReminder() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const ElectricityReminderPage()));
    // 从提醒页回来可能刚打开提醒或改了阈值，用当前数据立刻评估一次。
    if (mounted && _data != null) await _evaluateReminder();
  }

  Future<bool> _load() async {
    if (_loading && _data != null) return false;
    setState(() {
      _loading = true;
      _refreshFailed = false;
      if (_data == null) _err = null;
    });
    try {
      final r = await ApiClient.I.electricityQuery();
      final data = r['data'] as Map<String, dynamic>?;
      _data = data;
      ToolCache.electricity = ToolCache.electricityOf(data);
      _fromCache = false;
      await ToolPageCache.write(_queryKey, {'data': data});
      return true;
    } catch (e) {
      // 有缓存时保留旧数据、只在顶部提示失败，不弹窗打断。
      if (_data == null) {
        _err = e is ApiError ? e.message : e.toString();
        if (mounted) showErr(context, e, title: el('page.loadFailed'));
      } else {
        _refreshFailed = true;
      }
      return false;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadHistory() async {
    setState(() {
      _historyLoading = _history.isEmpty;
      _refreshFailed = false;
    });
    try {
      final r = await ApiClient.I.electricityHistory(days: 90);
      _history = ((r['records'] as List?) ?? const [])
          .cast<Map<String, dynamic>>();
      await ToolPageCache.write(_historyKey, {'records': _history});
    } catch (_) {
      // 历史拉取失败保留已有曲线（查余额本身不受影响）。
    } finally {
      if (mounted) setState(() => _historyLoading = false);
    }
  }

  /// 切天数：7/30/90 都是同一份 90 天原始记录在本地按日聚合，切换不需要联网。
  void _switchDays(int days) {
    if (_days == days) return;
    setState(() => _days = days);
  }

  Future<void> _recharge() async {
    // 风险提醒（默认开启）拦在充值前：只弹提醒，查余额与历史不受影响；停用后无此闸。
    final risk = PluginRegistry.I.capability<RiskNoticeCapability>(
      PluginIds.risk,
    );
    if (risk != null) {
      await risk.warnBlocked(
        context,
        feature: el('rechargeDialog.riskFeature'),
      );
      return;
    }
    final balance = asDouble(_data?['balance']);
    final controller = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(el('rechargeDialog.title')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: SemColors.neutralSoft,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                el('rechargeDialog.balance', [
                  balance?.toStringAsFixed(2) ?? '—',
                ]),
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              el('rechargeDialog.amountLabel'),
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: controller,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                hintText: el('rechargeDialog.amountHint'),
                isDense: true,
              ),
              onSubmitted: (_) => Navigator.pop(ctx, true),
            ),
            const SizedBox(height: 10),
            Text(
              el('rechargeDialog.note'),
              style: TextStyle(fontSize: 11, color: SemColors.textMuted),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(el('rechargeDialog.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(el('rechargeDialog.confirm')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final amount = num.tryParse(controller.text.trim());
    // NaN 必须单独挡：num.tryParse('NaN') 不是 null，而 NaN 与任何数比较都是 false，
    // 于是 `NaN < 0.01` 和 `NaN > 500` 同时不成立，会让 NaN 通过校验送到扣款接口。
    final minAmount = PluginConfig.doubleOf(
      kElectricityTextId,
      'recharge.min',
      0.01,
    );
    final maxAmount = PluginConfig.doubleOf(
      kElectricityTextId,
      'recharge.max',
      500,
    );
    if (amount == null ||
        amount.isNaN ||
        amount < minAmount ||
        amount > maxAmount) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            el('rechargeDialog.invalidAmount', [
              _fmtNum(minAmount),
              _fmtNum(maxAmount),
            ]),
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    if (_recharging) return; // 双击防抖：扣款接口不能进两次
    setState(() => _recharging = true);
    try {
      await ApiClient.I.electricityRecharge(amount);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(el('rechargeDialog.success')),
          behavior: SnackBarBehavior.floating,
        ),
      );
      final refreshed = await _load(); // 刷新余额：确认到账，避免用户以为没充上而重复充值
      if (mounted) await _loadHistory();
      if (mounted && refreshed) await _evaluateReminder();
    } catch (e) {
      if (!mounted) return;
      final msg = e is ApiError ? e.message : e.toString();
      // 口径：只有「确定没被执行」才说失败，其余一律按结果未确认处理。
      final uncertain = writeOutcomeUncertain(e);
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(
            uncertain
                ? el('rechargeDialog.uncertainTitle')
                : el('rechargeDialog.failedTitle'),
          ),
          content: Text(
            uncertain
                ? el('rechargeDialog.uncertainBody', [msg])
                : el('rechargeDialog.failedBody', [msg]),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(el('rechargeDialog.ok')),
            ),
          ],
        ),
      );
      // 失败后也刷一次：直连模式下请求可能已扣款，余额是最直接的证据。
      if (uncertain && mounted) await _load();
    } finally {
      if (mounted) setState(() => _recharging = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // 整页监听 AppState 与电费提醒服务：顶栏样式/阈值变化要连 Scaffold 一起重建。
    return ListenableBuilder(
      listenable: Listenable.merge([AppState.I, ElectricityWatchService.I]),
      builder: (context, _) {
        final svc = ElectricityWatchService.I;
        if (!svc.isLoaded) {
          return Scaffold(
            appBar: glassAppBar(context, title: Text(el('page.title'))),
            body: const Center(child: CircularProgressIndicator()),
          );
        }
        final balance = asDouble(_data?['balance']);
        final card = asDouble(_data?['card_balance']);
        final remain = asDouble(_data?['remain']);
        final lowBalanceYuan = svc.settings.lowBalanceYuan;
        final warnDaysLeft = svc.settings.warnDaysLeft;
        final low = balance != null && balance < lowBalanceYuan;
        final forecast = forecastElectricity(
          data: _data,
          history: _history,
          windowDays: ElectricityWatchService.usageWindowDays,
          minForecastHours: ElectricityWatchService.minForecastHours,
        );
        // 图表只画按日聚合的曲线；预测 / 提醒仍用原始记录。
        final chartSeries = buildElectricitySeries(_history, _days);
        // 先算顶栏留白：body 里的 MediaQuery 已扣掉状态栏。
        final topInset = glassTopInset(context);
        return Scaffold(
          extendBodyBehindAppBar: glassTopBarEnabled,
          appBar: glassAppBar(
            context,
            title: Text(el('page.title')),
            actions: [
              IconButton(
                tooltip: el('page.reminder'),
                onPressed: _openReminder,
                icon: Icon(
                  svc.enabled
                      ? Icons.notifications_active_outlined
                      : Icons.notifications_none_outlined,
                ),
              ),
            ],
          ),
          body: GlassFadedBody(
            barHeight: topInset,
            child: PageStateView(
              loading: _loading && _data == null,
              error: _err,
              onRetry: _refreshAll,
              child: RefreshIndicator(
                // 下拉刷新圈从悬浮顶栏底边开始，不贴着屏幕最上沿。
                edgeOffset: topInset,
                onRefresh: _refreshAll,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(12, 8 + topInset, 12, 24),
                  children: [
                    ToolRefreshBar(
                      refreshing: _loading || _historyLoading,
                      fromCache: _fromCache,
                      failed: _refreshFailed,
                      onRefresh: _refreshAll,
                    ),
                    AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: BigStat(
                                  label: el('page.balanceLabel'),
                                  value: balance == null
                                      ? '—'
                                      : '¥${balance.toStringAsFixed(2)}',
                                  color: low ? SemColors.danger : null,
                                ),
                              ),
                              const SizedBox(width: 12),
                              BigStat(
                                label: el('page.cardBalanceLabel'),
                                value: card == null
                                    ? '—'
                                    : '¥${card.toStringAsFixed(2)}',
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              FilledButton(
                                onPressed: _loading || _recharging
                                    ? null
                                    : _recharge,
                                style: FilledButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 18,
                                    vertical: 8,
                                  ),
                                ),
                                child: Text(el('page.recharge')),
                              ),
                              const SizedBox(width: 10),
                              OutlinedButton(
                                onPressed: _loading ? null : _refreshAll,
                                style: OutlinedButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 18,
                                    vertical: 8,
                                  ),
                                ),
                                child: Text(
                                  _loading
                                      ? el('page.querying')
                                      : el('page.refresh'),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              if (_data?['dorm'] != null)
                                Capsule(el('page.dorm', [_data?['dorm']])),
                              if (remain != null)
                                Capsule(el('page.remain', [remain])),
                              if (forecast != null)
                                Capsule(
                                  el('page.dailyAvg', [
                                    forecast.dailyCost.toStringAsFixed(2),
                                  ]),
                                ),
                              if (forecast != null && forecast.daysLeft > 0)
                                Capsule(
                                  el('page.forecastUntil', [
                                    formatElectricityEmptyAt(
                                      forecast.emptyAt,
                                      DateTime.now(),
                                    ),
                                    electricityDaysLeftText(forecast.daysLeft),
                                  ]),
                                  color: forecast.daysLeft < warnDaysLeft
                                      ? SemColors.danger
                                      : SemColors.success,
                                ),
                              if (forecast != null && forecast.daysLeft <= 0)
                                Capsule(
                                  el('page.usedUp'),
                                  color: SemColors.danger,
                                ),
                              if (forecast == null)
                                Capsule(el('page.forecastUnknown')),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Center(
                      child: Text(
                        el('page.warn', [
                          _fmtNum(lowBalanceYuan),
                          _fmtNum(warnDaysLeft),
                        ]),
                        style: TextStyle(
                          fontSize: 11,
                          color: SemColors.textMuted,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    // 历史余额折线图（接口 /electricity/history）。
                    AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                el('page.historyTitle'),
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                el('page.historyHint'),
                                style: TextStyle(
                                  fontSize: 11,
                                  color: SemColors.textMuted,
                                ),
                              ),
                              const Spacer(),
                              SizedBox(
                                width: 126,
                                child: GlassTabs(
                                  labels: [
                                    el('page.days7'),
                                    el('page.days30'),
                                    el('page.days90'),
                                  ],
                                  index: const [7, 30, 90].indexOf(_days),
                                  onChanged: (i) {
                                    final d = const [7, 30, 90][i];
                                    _switchDays(d);
                                  },
                                  height: 28,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          if (_historyLoading)
                            const SizedBox(
                              height: 120,
                              child: Center(
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                            )
                          else
                            BalanceChart(records: chartSeries),
                          const SizedBox(height: 6),
                          Center(
                            child: Text(
                              el(
                                AppState.I.direct
                                    ? 'page.historyFooterDirect'
                                    : 'page.historyFooter',
                              ),
                              style: TextStyle(
                                fontSize: 10.5,
                                color: SemColors.textMuted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 数值文案：整数不带小数点（10.0 → 10），小数原样保留（7.5 仍是 7.5）。
String _fmtNum(num v) =>
    v == v.roundToDouble() ? v.round().toString() : v.toString();
