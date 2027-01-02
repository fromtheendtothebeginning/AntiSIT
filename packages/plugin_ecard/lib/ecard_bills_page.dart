import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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

/// 校园卡消费明细：按月查看只读收支流水、月度合计与分页加载；左右横滑换月。
class EcardBillsPage extends StatefulWidget {
  const EcardBillsPage({super.key, this.initialMonth, this.loader, this.cache});

  final DateTime? initialMonth;
  final EcardBillsLoader? loader;

  /// 测试可注入独立内存缓存与假取数器；正常运行时用全局缓存。
  final EcardBillsCache? cache;

  @override
  State<EcardBillsPage> createState() => _EcardBillsPageState();
}

class _EcardBillsPageState extends State<EcardBillsPage> {
  static const int pageSize = CampusToolData.billPageSize;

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
  bool _refreshFailed = false;
  String? _moreError;

  /// 当前是否有一份可保留的成功结果（包括空月份与缓存）；失败时据此决定
  /// 是整页报错还是保留内容只做非阻断提示。
  bool _hasSnapshot = false;

  /// 当前展示的是否为缓存内容，尚未被本次网络响应替换。
  bool _fromCache = false;

  /// 每次重新加载／换月递增；迟到响应代次不同即丢弃。
  int _generation = 0;

  /// 本页横滑累计位移（逻辑像素）：松手时据此判「拖过半屏」。
  double _dragDx = 0;

  /// 换月方向（+1 下个月 / -1 上个月）：内容朝手势来的一侧滑入。
  int _slideDir = 0;

  bool get _useCache => widget.loader == null || widget.cache != null;

  EcardBillsCache get _cache => widget.cache ?? EcardBillsCache.I;

  /// 哪个账号能看这份缓存：演示、模式、学校接口与校园卡持有人不同即隔离。
  /// 磁盘缓存键仅使用身份摘要。
  String get _billsIdentity {
    final s = AppState.I;
    if (s.demo) return 'demo';
    return [
      s.mode.name,
      s.school.ecardBase,
      s.creds.studentId.trim(),
      s.creds.realName.trim(),
    ].join('\u0000');
  }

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
        : CampusToolData.bills(month, page);
  }

  String _errorText(Object error) =>
      error is ApiError ? error.message : error.toString();

  void _applySnapshot(EcardBillsSnapshot snapshot, {required bool fromCache}) {
    _entries = snapshot.entries;
    _expenseTotal = snapshot.expenseTotal;
    _rechargeTotal = snapshot.rechargeTotal;
    _page = snapshot.lastPage;
    _hasMore = snapshot.hasMore && snapshot.entries.isNotEmpty;
    _hasSnapshot = true;
    _fromCache = fromCache;
  }

  /// 首次进入、换月或首次失败后的重试。默认路径先铺出该月缓存（如果有），
  /// 是否再联网与工具页一致：自动刷新开着就后台拉新，关着且已有缓存只展示，
  /// 没有缓存则仍允许首次请求，避免只剩空页面。
  Future<void> _loadFirst() async {
    final gen = ++_generation;
    final month = _month;
    final identity = _billsIdentity;
    final cached = _useCache
        ? _cache.read(identity, month: month, pageSize: pageSize)
        : null;
    setState(() {
      _entries = const [];
      _expenseTotal = null;
      _rechargeTotal = null;
      _page = 0;
      _hasMore = false;
      _loading = cached == null;
      _refreshing = false;
      _loadingMore = false;
      _error = null;
      _refreshFailed = false;
      _moreError = null;
      _hasSnapshot = false;
      _fromCache = false;
      if (cached != null) _applySnapshot(cached, fromCache: true);
    });
    var hasCache = cached != null;
    if (!hasCache && _useCache && _cache.persistent) {
      final restored = await _cache.restore(
        identity,
        month: month,
        pageSize: pageSize,
      );
      if (!mounted || gen != _generation || identity != _billsIdentity) return;
      if (restored != null) {
        hasCache = true;
        setState(() {
          _loading = false;
          _applySnapshot(restored, fromCache: true);
        });
      }
    }
    if (hasCache) {
      if (AppState.I.autoRefreshTools) await _refresh();
      return;
    }
    try {
      final result = await _request(month, 1);
      if (!mounted ||
          gen != _generation ||
          (_useCache && identity != _billsIdentity)) {
        return;
      }
      if (_useCache) {
        _cache.putFirst(
          identity,
          month: month,
          pageSize: pageSize,
          page: result,
        );
      }
      setState(() {
        _entries = result.entries;
        _expenseTotal = result.expenseTotal;
        _rechargeTotal = result.rechargeTotal;
        _page = 1;
        _hasMore = result.hasMore && result.entries.isNotEmpty;
        _loading = false;
        _hasSnapshot = true;
        _fromCache = false;
        _error = null;
        _refreshFailed = false;
      });
    } catch (e) {
      if (!mounted || gen != _generation) return;
      setState(() {
        _loading = false;
        _error = _errorText(e);
      });
    }
  }

  /// 刷新按钮、下拉刷新与自动后台更新共用；始终绕过缓存取网络。
  /// 同一时间只允许一个第一页刷新；成功后原子替换，失败保留已有快照。
  Future<void> _refresh() async {
    if (_refreshing || _loading) return;
    final gen = ++_generation;
    final month = _month;
    final identity = _billsIdentity;
    setState(() {
      _refreshing = true;
      _loadingMore = false;
      _refreshFailed = false;
      _moreError = null;
    });
    try {
      final result = await _request(month, 1);
      if (!mounted || gen != _generation) return;
      if (_useCache && identity != _billsIdentity) {
        setState(() => _refreshing = false);
        return;
      }
      if (_useCache) {
        _cache.putFirst(
          identity,
          month: month,
          pageSize: pageSize,
          page: result,
        );
      }
      setState(() {
        _entries = result.entries;
        _expenseTotal = result.expenseTotal;
        _rechargeTotal = result.rechargeTotal;
        _page = 1;
        _hasMore = result.hasMore && result.entries.isNotEmpty;
        _error = null;
        _refreshFailed = false;
        _refreshing = false;
        _hasSnapshot = true;
        _fromCache = false;
      });
    } catch (e) {
      if (!mounted || gen != _generation) return;
      setState(() {
        _refreshing = false;
        final message = _errorText(e);
        if (!_hasSnapshot) {
          _error = message;
          _refreshFailed = false;
        } else {
          _refreshFailed = true;
        }
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loading || _refreshing || _loadingMore || !_hasMore) return;
    final gen = _generation;
    final next = _page + 1;
    final month = _month;
    final identity = _billsIdentity;
    setState(() {
      _loadingMore = true;
      _moreError = null;
    });
    try {
      final result = await _request(month, next);
      if (!mounted ||
          gen != _generation ||
          (_useCache && identity != _billsIdentity)) {
        if (mounted && gen == _generation && _loadingMore) {
          setState(() => _loadingMore = false);
        }
        return;
      }
      if (_useCache) {
        _cache.appendPage(
          identity,
          month: month,
          pageSize: pageSize,
          page: result,
        );
      }
      setState(() {
        if (result.entries.isNotEmpty) {
          _entries = [..._entries, ...result.entries];
        }
        _page = next;
        _hasMore = result.hasMore && result.entries.isNotEmpty;
        _expenseTotal = result.expenseTotal ?? _expenseTotal;
        _rechargeTotal = result.rechargeTotal ?? _rechargeTotal;
        _loadingMore = false;
        _hasSnapshot = true;
        _fromCache = false;
      });
    } catch (e) {
      if (!mounted || gen != _generation) return;
      setState(() {
        _loadingMore = false;
        _moreError = _errorText(e);
      });
    }
  }

  /// 换到相对当前月 [delta] 个月的月份；越过当前月时不动并返回 false。
  bool _stepMonth(int delta) {
    final target = DateTime(_month.year, _month.month + delta);
    if (delta > 0 && _monthAfter(target, DateTime.now())) return false;
    setState(() {
      _slideDir = delta;
      _month = target;
    });
    _loadFirst();
    return true;
  }

  /// 页面横滑换月：左滑看下个月、右滑看上个月，与月份卡片两侧按钮同一动作。
  /// 慢拖拖过半屏、或快甩（≥ 1 屏/秒）才算，其余当作误触。
  void _onHorizontalDragStart(DragStartDetails _) => _dragDx = 0;

  void _onHorizontalDragUpdate(DragUpdateDetails d) => _dragDx += d.delta.dx;

  void _onHorizontalDragEnd(DragEndDetails d) {
    final w = MediaQuery.sizeOf(context).width;
    if (w <= 0) return;
    // 手指向左 = 下一个月，取负号把方向翻成与 [_stepMonth] 的 delta 一致。
    final moved = -_dragDx / w;
    final flung = -d.velocity.pixelsPerSecond.dx / w;
    final step = moved.abs() >= 0.5
        ? moved.sign
        : (flung.abs() >= 1.0 ? flung.sign : 0.0);
    if (step != 0 && _stepMonth(step.round())) {
      HapticFeedback.selectionClick();
    }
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

  /// 月份卡片、月度合计与当月流水的滚动列表（横滑换月时整块跟着滑入）。
  Widget _listView(double topInset) => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: EdgeInsets.fromLTRB(12, 8 + topInset, 12, 24),
    children: [
      if (_hasSnapshot || _refreshing)
        ToolRefreshBar(
          refreshing: _loading || _refreshing,
          fromCache: _fromCache,
          failed: _refreshFailed,
          onRefresh: _refresh,
        ),
      _monthCard(),
      _summaryCard(),
      if (_loading)
        Padding(
          padding: const EdgeInsets.only(top: 54),
          child: Column(
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 12),
              Text(
                ec('bills.loading'),
                style: TextStyle(fontSize: 12, color: SemColors.textMuted),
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
  );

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
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onHorizontalDragStart: _onHorizontalDragStart,
              onHorizontalDragUpdate: _onHorizontalDragUpdate,
              onHorizontalDragEnd: _onHorizontalDragEnd,
              child: RefreshIndicator(
                edgeOffset: topInset,
                onRefresh: _refresh,
                // 换月后内容朝手势来的一侧滑入；按月份设 key，换月即重播。
                child: TweenAnimationBuilder<double>(
                  key: ValueKey(_month),
                  tween: Tween(begin: _slideDir * 0.12, end: 0),
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  builder: (_, dx, child) => FractionalTranslation(
                    translation: Offset(dx, 0),
                    child: child,
                  ),
                  child: _listView(topInset),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
