import 'dart:collection';

import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/digests/sha256.dart';

import 'tool_page_cache.dart';
import 'ecard_bill.dart';

/// 一个月份截至上次成功响应的连续分页快照。
class EcardBillsSnapshot {
  EcardBillsSnapshot({
    required this.month,
    required this.pageSize,
    required this.entries,
    required this.expenseTotal,
    required this.rechargeTotal,
    required this.totalPages,
    required this.hasMore,
    required this.lastPage,
  });

  final DateTime month;
  final int pageSize;
  final List<EcardBillEntry> entries;
  final double? expenseTotal;
  final double? rechargeTotal;
  final int? totalPages;
  final bool hasMore;
  final int lastPage;
}

/// 按消费身份隔离，每月一个连续分页快照。内存按最近使用淘汰，磁盘随工具缓存清理。
class EcardBillsCache {
  EcardBillsCache({this.maxMonths = 24, this.persistent = false});

  static final EcardBillsCache I = EcardBillsCache(persistent: true);

  final bool persistent;
  String? _diskPrefix;

  String _diskKey(String key) {
    final digest = _diskPrefix ??= base64Url.encode(
      SHA256Digest().process(Uint8List.fromList(utf8.encode(_identity!))),
    );
    return 'ecardBills:$digest:$key';
  }

  Future<void> _pending = Future.value();
  Future<void> get pendingWrites => _pending;

  void _save(String key) {
    if (!persistent) return;
    final s = _snapshots[key];
    if (s == null) return;
    // 串行落盘，避免较早的第一页写入晚于追加页，或清空后旧任务回写。
    _pending = _pending.then((_) async {
      if (_snapshots[key] != s) return;
      await ToolPageCache.write(_diskKey(key), {
        'lastPage': s.lastPage,
        'totalPages': s.totalPages,
        'hasMore': s.hasMore,
        'expenseTotal': s.expenseTotal,
        'rechargeTotal': s.rechargeTotal,
        'entries': [
          for (final e in s.entries)
            {
              'kind': e.kind.name,
              'title': e.title,
              'billName': e.billName,
              'routeInfo': e.routeInfo,
              'amount': e.amountYuan,
              'signed': e.signedAmountYuan,
              'incoming': e.incoming,
              'paidAt': e.paidAt?.toIso8601String(),
            },
        ],
      });
    });
  }

  Future<EcardBillsSnapshot?> restore(
    String identity, {
    required DateTime month,
    required int pageSize,
  }) async {
    final current = read(identity, month: month, pageSize: pageSize);
    if (current != null || !persistent) return current;
    final key = _key(month, pageSize);
    final data = await ToolPageCache.read(_diskKey(key));
    if (_identity != identity || data == null) return null;
    if (_snapshots.containsKey(key)) return _snapshots[key];
    try {
      final lastPage = data['lastPage'] as int;
      if (lastPage < 1) return null;
      final snapshot = EcardBillsSnapshot(
        month: _monthOnly(month),
        pageSize: pageSize,
        lastPage: lastPage,
        totalPages: data['totalPages'] as int?,
        hasMore: data['hasMore'] as bool,
        expenseTotal: (data['expenseTotal'] as num?)?.toDouble(),
        rechargeTotal: (data['rechargeTotal'] as num?)?.toDouble(),
        entries: List.unmodifiable([
          for (final e in data['entries'] as List)
            EcardBillEntry(
              kind: EcardBillKind.values.byName(e['kind'] as String),
              title: e['title'] as String,
              billName: e['billName'] as String,
              routeInfo: e['routeInfo'] as String,
              amountYuan: (e['amount'] as num?)?.toDouble(),
              signedAmountYuan: (e['signed'] as num?)?.toDouble(),
              incoming: e['incoming'] as bool,
              paidAt: e['paidAt'] == null
                  ? null
                  : DateTime.parse(e['paidAt'] as String),
            ),
        ]),
      );
      _remember(key, snapshot);
      return snapshot;
    } catch (_) {
      return null;
    }
  }

  final int maxMonths;

  final LinkedHashMap<String, EcardBillsSnapshot> _snapshots =
      LinkedHashMap<String, EcardBillsSnapshot>();
  String? _identity;

  static String _key(DateTime month, int pageSize) =>
      '${month.year.toString().padLeft(4, '0')}-${month.month.toString().padLeft(2, '0')}|$pageSize';

  void _useIdentity(String identity) {
    if (_identity == identity) return;
    _identity = identity;
    _diskPrefix = null;
    _snapshots.clear();
  }

  DateTime _monthOnly(DateTime month) => DateTime(month.year, month.month);

  /// 读取一个月的快照；不存在返回 null。命中会刷新最近使用顺序。
  EcardBillsSnapshot? read(
    String identity, {
    required DateTime month,
    required int pageSize,
  }) {
    _useIdentity(identity);
    final key = _key(month, pageSize);
    final found = _snapshots.remove(key);
    if (found == null) return null;
    _snapshots[key] = found; // 重新插入到末尾 = 最近使用。
    return found;
  }

  /// 用第一页响应原子替换该月快照，旧的后继页随之失效。
  void putFirst(
    String identity, {
    required DateTime month,
    required int pageSize,
    required EcardBillPage page,
  }) {
    _useIdentity(identity);
    final snapshot = EcardBillsSnapshot(
      month: _monthOnly(month),
      pageSize: pageSize,
      entries: List<EcardBillEntry>.unmodifiable(page.entries),
      expenseTotal: page.expenseTotal,
      rechargeTotal: page.rechargeTotal,
      totalPages: page.totalPages,
      hasMore: page.hasMore && page.entries.isNotEmpty,
      lastPage: 1,
    );
    final key = _key(month, pageSize);
    _remember(key, snapshot);
    _save(key);
  }

  void _remember(String key, EcardBillsSnapshot snapshot) {
    _snapshots.remove(key);
    _snapshots[key] = snapshot;
    while (_snapshots.length > maxMonths) {
      _snapshots.remove(_snapshots.keys.first);
    }
  }

  /// 成功加载下一页后合并；只有紧接当前最后一页才接受，防止跳页或重复拼接。
  void appendPage(
    String identity, {
    required DateTime month,
    required int pageSize,
    required EcardBillPage page,
  }) {
    _useIdentity(identity);
    final key = _key(month, pageSize);
    final old = _snapshots.remove(key);
    if (old == null) return;
    if (page.page != old.lastPage + 1) {
      _snapshots[key] = old;
      return;
    }
    _snapshots[key] = EcardBillsSnapshot(
      month: old.month,
      pageSize: old.pageSize,
      entries: List<EcardBillEntry>.unmodifiable([
        ...old.entries,
        ...page.entries,
      ]),
      expenseTotal: page.expenseTotal ?? old.expenseTotal,
      rechargeTotal: page.rechargeTotal ?? old.rechargeTotal,
      totalPages: page.totalPages ?? old.totalPages,
      hasMore: page.hasMore && page.entries.isNotEmpty,
      lastPage: page.page,
    );
    _save(key);
  }

  /// 清空内存，磁盘由 ToolPageCache.clearAll 统一清理。
  void clear() {
    _identity = null;
    _snapshots.clear();
  }
}
