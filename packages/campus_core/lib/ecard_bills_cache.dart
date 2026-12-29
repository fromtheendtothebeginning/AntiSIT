import 'dart:collection';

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

/// 校园卡消费明细的进程内缓存：按消费身份隔离，每月一个连续分页快照。
///
/// 只存内存，不把账单写进磁盘。是否自动联网由页面的「工具页自动刷新」设置决定，
/// 缓存本身不按年龄判断新鲜度。最多保留 [maxMonths] 个月，超出淘汰最久未使用的月份。
class EcardBillsCache {
  EcardBillsCache({this.maxMonths = 24});

  static final EcardBillsCache I = EcardBillsCache();

  final int maxMonths;

  final LinkedHashMap<String, EcardBillsSnapshot> _snapshots =
      LinkedHashMap<String, EcardBillsSnapshot>();
  String? _identity;

  static String _key(DateTime month, int pageSize) =>
      '${month.year.toString().padLeft(4, '0')}-${month.month.toString().padLeft(2, '0')}|$pageSize';

  void _useIdentity(String identity) {
    if (_identity == identity) return;
    _identity = identity;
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
  }

  /// 退出、换账号、切演示／学校或恢复备份时清空。
  void clear() {
    _identity = null;
    _snapshots.clear();
  }
}
