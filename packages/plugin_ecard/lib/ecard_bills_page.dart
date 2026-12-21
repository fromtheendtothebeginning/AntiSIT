import 'package:flutter/material.dart';

import 'package:campus_core/campus_core.dart';

import 'ecard_text.dart';

/// 测试或复用方可注入读取函数；默认走 [ApiClient.ecardBills]（只读，公网直连）。
typedef EcardBillsLoader =
    Future<EcardBillPage> Function(DateTime month, int page);

/// 展示一条校园卡流水的本地时间；上游时间无效时显示占位文案。
String formatEcardBillTime(DateTime? time) {
  if (time == null) return ec('bills.timeUnknown');
  String two(int n) => n.toString().padLeft(2, '0');
  return '${time.year}-${two(time.month)}-${two(time.day)} '
      '${two(time.hour)}:${two(time.minute)}';
}

String _amountText(double? amount) =>
    amount == null ? '—' : '¥${amount.toStringAsFixed(2)}';

/// 校园卡消费明细：按月查看只读收支流水、月度合计与分页加载。
class EcardBillsPage extends StatefulWidget {
  const EcardBillsPage({super.key, this.initialMonth, this.loader});

  final DateTime? initialMonth;
  final EcardBillsLoader? loader;

  @override
  State<EcardBillsPage> createState() => _EcardBillsPageState();
}

class _EcardBillsPageState extends State<EcardBillsPage> {
  static const int pageSize = 20;

  late DateTime _month;
  List<EcardBillEntry> _entries = const [];
  double? _expenseTotal;
  double? _rechargeTotal;
  int _page = 0;
  bool _hasMore = false;
  bool _loading = true;
  bool _refreshing = false;
  bool _loadingMore = false;
  String? _error;
  String? _refreshError;
  String? _moreError;

  /// 每次重新加载／换月递增；迟到响应代次不同即丢弃。
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final wanted = widget.initialMonth;
    final clamped = wanted != null && _monthAfter(wanted, now)
        ? DateTime(now.year, now.month)
        : (wanted ?? now);
    _month = DateTime(clamped.year, clamped.month);
    _loadFirst();
  }

  static bool _monthAfter(DateTime a, DateTime b) =>
      a.year > b.year || (a.year == b.year && a.month > b.month);

  Future<EcardBillPage> _request(DateTime month, int page) {
    final loader = widget.loader;
    return loader != null
        ? loader(month, page)
        : ApiClient.I.ecardBills(month: month, page: page, pageSize: pageSize);
  }

  String _errorText(Object error) =>
      error is ApiError ? error.message : error.toString();

  /// 首次进入、换月或首次失败后的重试：先清空旧月份，避免旧数据挂在新月份下。
  Future<void> _loadFirst() async {
    final gen = ++_generation;
    setState(() {
      _entries = const [];
      _expenseTotal = null;
      _rechargeTotal = null;
      _page = 0;
      _hasMore = false;
      _loading = true;
      _refreshing = false;
      _loadingMore = false;
      _error = null;
      _refreshError = null;
      _moreError = null;
    });
    try {
      final result = await _request(_month, 1);
      if (!mounted || gen != _generation) return;
      setState(() {
        _entries = result.entries;
        _expenseTotal = result.expenseTotal;
        _rechargeTotal = result.rechargeTotal;
        _page = 1;
        _hasMore = result.hasMore && result.entries.isNotEmpty;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || gen != _generation) return;
      setState(() {
        _loading = false;
        _error = _errorText(e);
      });
    }
  }

  /// 下拉刷新：保留现有内容，失败也只显示非阻断提示，不把已看到的数据清空。
  Future<void> _refresh() async {
    final gen = ++_generation;
    setState(() {
      _refreshing = true;
      _loadingMore = false;
      _refreshError = null;
      _moreError = null;
    });
    try {
      final result = await _request(_month, 1);
      if (!mounted || gen != _generation) return;
      setState(() {
        _entries = result.entries;
        _expenseTotal = result.expenseTotal;
        _rechargeTotal = result.rechargeTotal;
        _page = 1;
        _hasMore = result.hasMore && result.entries.isNotEmpty;
        _error = null;
        _refreshing = false;
      });
    } catch (e) {
      if (!mounted || gen != _generation) return;
      setState(() {
        _refreshing = false;
        final message = _errorText(e);
        if (_entries.isEmpty) {
          _error = message;
          _refreshError = null;
        } else {
          _refreshError = message;
        }
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loading || _refreshing || _loadingMore || !_hasMore) return;
    final gen = _generation;
    final next = _page + 1;
    setState(() {
      _loadingMore = true;
      _moreError = null;
    });
    try {
      final result = await _request(_month, next);
      if (!mounted || gen != _generation) return;
      setState(() {
        if (result.entries.isNotEmpty) {
          _entries = [..._entries, ...result.entries];
        }
        _page = next;
        _hasMore = result.hasMore && result.entries.isNotEmpty;
        _expenseTotal = result.expenseTotal ?? _expenseTotal;
        _rechargeTotal = result.rechargeTotal ?? _rechargeTotal;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted || gen != _generation) return;
      setState(() {
        _loadingMore = false;
        _moreError = _errorText(e);
      });
    }
  }

  void _stepMonth(int delta) {
    final target = DateTime(_month.year, _month.month + delta);
    if (delta > 0 && _monthAfter(target, DateTime.now())) return;
    setState(() => _month = target);
    _loadFirst();
  }

  Widget _monthCard() {
    final now = DateTime.now();
    final canNext =
        !_monthAfter(_month, now) &&
        (_month.year < now.year || _month.month < now.month);
    return AppCard(
      bottomGap: 10,
      child: Row(
        children: [
          IconButton(
            key: const ValueKey('ecard-bills-prev-month'),
            tooltip: ec('bills.prevMonth'),
            onPressed: () => _stepMonth(-1),
            icon: const Icon(Icons.chevron_left_rounded),
          ),
          Expanded(
            child: Text(
              '${_month.year}年${_month.month}月',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: SemColors.textPrimary,
              ),
            ),
          ),
          IconButton(
            key: const ValueKey('ecard-bills-next-month'),
            tooltip: ec('bills.nextMonth'),
            onPressed: canNext ? () => _stepMonth(1) : null,
            icon: const Icon(Icons.chevron_right_rounded),
          ),
        ],
      ),
    );
  }

  Widget _summaryCard() => AppCard(
    bottomGap: 10,
    child: Row(
      children: [
        Expanded(
          child: _summaryValue(
            ec('bills.monthExpense'),
            _amountText(_expenseTotal),
            SemColors.textPrimary,
          ),
        ),
        Container(width: 1, height: 34, color: SemColors.border),
        Expanded(
          child: _summaryValue(
            ec('bills.monthRecharge'),
            _amountText(_rechargeTotal),
            SemColors.success,
          ),
        ),
      ],
    ),
  );

  Widget _summaryValue(String label, String value, Color color) => Column(
    children: [
      Text(label, style: TextStyle(fontSize: 12, color: SemColors.textMuted)),
      const SizedBox(height: 4),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ),
      ),
    ],
  );

  Widget _messageState(
    IconData icon,
    String title,
    String? detail, {
    Widget? action,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 38, 24, 38),
      child: Column(
        children: [
          Icon(icon, size: 38, color: SemColors.textMuted),
          const SizedBox(height: 10),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: SemColors.textPrimary,
            ),
          ),
          if (detail != null) ...[
            const SizedBox(height: 6),
            Text(
              detail,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                height: 1.5,
                color: SemColors.textSecondary,
              ),
            ),
          ],
          if (action != null) ...[const SizedBox(height: 12), action],
        ],
      ),
    );
  }

  Widget _inlineError(String message, VoidCallback retry) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
    decoration: BoxDecoration(
      color: SemColors.danger.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: SemColors.danger.withValues(alpha: 0.45)),
    ),
    child: Row(
      children: [
        Icon(Icons.error_outline_rounded, size: 18, color: SemColors.danger),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            message,
            style: TextStyle(fontSize: 12, color: SemColors.textPrimary),
          ),
        ),
        TextButton(onPressed: retry, child: Text(ec('bills.retry'))),
      ],
    ),
  );

  Widget _detailLine(String label, String value, {bool muted = false}) =>
      Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 72,
              child: Text(
                label,
                style: TextStyle(fontSize: 12, color: SemColors.textMuted),
              ),
            ),
            Expanded(
              child: Text(
                value,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.35,
                  color: muted ? SemColors.textMuted : SemColors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      );

  Widget _entryCard(EcardBillEntry item) {
    final isExpense = item.kind == EcardBillKind.expense;
    final isRecharge = item.kind == EcardBillKind.recharge;
    final kindLabel = isRecharge
        ? ec('bills.recharge')
        : isExpense
        ? ec('bills.expense')
        : ec('bills.other');
    final kindColor = isRecharge
        ? SemColors.success
        : isExpense
        ? SemColors.danger
        : SemColors.textMuted;
    final title = item.kind == EcardBillKind.expense
        ? (item.title.isEmpty ? ec('bills.unknownMerchant') : item.title)
        : (item.billName.isNotEmpty
              ? item.billName
              : item.title.isNotEmpty
              ? item.title
              : kindLabel);
    final amount = item.amountYuan;
    final amountColor = isRecharge
        ? SemColors.success
        : isExpense
        ? SemColors.textPrimary
        : SemColors.textSecondary;
    final channelLabel = isRecharge
        ? ec('bills.rechargeChannel')
        : isExpense
        ? ec('bills.expenseChannel')
        : ec('bills.channel');
    final methodLabel = isRecharge
        ? ec('bills.rechargeMethod')
        : isExpense
        ? ec('bills.expenseMethod')
        : ec('bills.method');
    final channel = item.billName.isEmpty
        ? ec('bills.unknownValue')
        : item.billName;
    final method = item.routeInfo.isEmpty
        ? ec('bills.unknownValue')
        : item.routeInfo;
    return AppCard(
      bottomGap: 10,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: SemColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Capsule(kindLabel, color: kindColor),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.topRight,
                  child: Text(
                    amount == null
                        ? '—'
                        : '${item.incoming ? '+' : '-'}${_amountText(amount)}',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: amountColor,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Divider(height: 1, color: SemColors.border),
          const SizedBox(height: 5),
          _detailLine(channelLabel, channel),
          _detailLine(methodLabel, method),
          _detailLine(ec('bills.time'), formatEcardBillTime(item.paidAt)),
        ],
      ),
    );
  }

  Widget _footer() {
    if (_entries.isEmpty) return const SizedBox.shrink();
    if (_loadingMore) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 8),
            Text(
              ec('bills.loadingMore'),
              style: TextStyle(fontSize: 12, color: SemColors.textMuted),
            ),
          ],
        ),
      );
    }
    if (_moreError != null) {
      return Column(children: [_inlineError(_moreError!, _loadMore)]);
    }
    if (_hasMore) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: OutlinedButton(
          key: const ValueKey('ecard-bills-load-more'),
          onPressed: _loadMore,
          child: Text(ec('bills.loadMore')),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Text(
        ec('bills.noMore'),
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 12, color: SemColors.textMuted),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppState.I,
      builder: (context, _) {
        final topInset = glassTopInset(context);
        return Scaffold(
          extendBodyBehindAppBar: glassTopBarEnabled,
          appBar: glassAppBar(context, title: Text(ec('bills.title'))),
          body: GlassFadedBody(
            barHeight: topInset,
            child: RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(12, 8 + topInset, 12, 24),
                children: [
                  _monthCard(),
                  _summaryCard(),
                  if (_refreshError != null && _entries.isNotEmpty)
                    _inlineError(_refreshError!, _refresh),
                  if (_loading)
                    Padding(
                      padding: const EdgeInsets.only(top: 54),
                      child: Column(
                        children: [
                          const CircularProgressIndicator(),
                          const SizedBox(height: 12),
                          Text(
                            ec('bills.loading'),
                            style: TextStyle(
                              fontSize: 12,
                              color: SemColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    )
                  else if (_error != null && _entries.isEmpty)
                    _messageState(
                      Icons.receipt_long_outlined,
                      ec('bills.loadFailed'),
                      _error,
                      action: OutlinedButton(
                        onPressed: _loadFirst,
                        child: Text(ec('bills.retry')),
                      ),
                    )
                  else if (_entries.isEmpty)
                    _messageState(
                      Icons.receipt_long_outlined,
                      ec('bills.empty'),
                      ec('bills.emptyHint'),
                    )
                  else ...[
                    for (final entry in _entries) _entryCard(entry),
                    _footer(),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
