import 'dart:math' as math;

/// 一条校园卡收支流水的类型。仅使用官方门户公开展示的 tradetype 语义。
enum EcardBillKind { recharge, expense, other }

/// 规范化后的单条校园卡流水，只保留查询消费明细需要展示的已知字段。
class EcardBillEntry {
  const EcardBillEntry({
    required this.kind,
    required this.title,
    required this.billName,
    required this.routeInfo,
    required this.amountYuan,
    required this.signedAmountYuan,
    required this.incoming,
    required this.paidAt,
  });

  final EcardBillKind kind;
  final String title;
  final String billName;
  final String routeInfo;

  /// 金额绝对值（元）；上游缺失或格式非法时为 null。
  final double? amountYuan;

  /// 上游带方向的金额（元），用于未知类型判断收支方向。
  final double? signedAmountYuan;

  /// true = 入账（充值），false = 支出（消费）。
  final bool incoming;

  /// 本地日历时间；上游时间不合法或缺失时为 null。
  final DateTime? paidAt;
}

/// 一个月按页返回的校园卡流水。
class EcardBillPage {
  const EcardBillPage({
    required this.entries,
    required this.page,
    required this.totalPages,
    required this.hasMore,
    required this.expenseTotal,
    required this.rechargeTotal,
  });

  final List<EcardBillEntry> entries;
  final int page;
  final int? totalPages;
  final bool hasMore;
  final double? expenseTotal;
  final double? rechargeTotal;
}

double? _money(Object? value) {
  final n = value is num
      ? value.toDouble()
      : double.tryParse('${value ?? ''}'.trim());
  return n != null && n.isFinite ? n : null;
}

int? _positiveInt(Object? value) {
  final n = value is num
      ? value.toInt()
      : int.tryParse('${value ?? ''}'.trim());
  return n != null && n >= 0 ? n : null;
}

String _text(Object? value) => (value ?? '').toString().trim();

/// 官方 paytime 是本地时间 yyyyMMddHHmm；拒绝 2 月 30 日之类被 DateTime 自动进位的值。
DateTime? parseEcardBillTime(Object? value) {
  final s = _text(value);
  if (!RegExp(r'^\d{12,}$').hasMatch(s)) return null;
  final y = int.parse(s.substring(0, 4));
  final m = int.parse(s.substring(4, 6));
  final d = int.parse(s.substring(6, 8));
  final h = int.parse(s.substring(8, 10));
  final min = int.parse(s.substring(10, 12));
  final t = DateTime(y, m, d, h, min);
  if (t.year != y ||
      t.month != m ||
      t.day != d ||
      t.hour != h ||
      t.minute != min) {
    return null;
  }
  return t;
}

/// 解析 /openservice/miniprogram/getbilldata 的 data 字段。
///
/// 结构非法时抛 [FormatException]，避免把接口改版误显示成「本月没有记录」。
EcardBillPage parseEcardBillPage(
  Object? raw, {
  required int page,
  int pageSize = 20,
}) {
  if (raw is! Map) throw const FormatException('bill data is not an object');
  final rawList = raw['list'];
  if (rawList != null && rawList is! List) {
    throw const FormatException('bill list is not an array');
  }
  final list = (rawList as List?) ?? const [];
  final entries = <EcardBillEntry>[];
  for (final item in list) {
    if (item is! Map) {
      throw const FormatException('bill entry is not an object');
    }
    final type = _positiveInt(item['tradetype']);
    final signed = _money(item['amount']);
    final kind = type == 1
        ? EcardBillKind.recharge
        : type == 2
        ? EcardBillKind.expense
        : EcardBillKind.other;
    final incoming = kind == EcardBillKind.recharge
        ? true
        : kind == EcardBillKind.expense
        ? false
        : (signed ?? 0) >= 0;
    entries.add(
      EcardBillEntry(
        kind: kind,
        title: _text(item['shopname']),
        billName: _text(item['billname']),
        routeInfo: _text(item['routeinfo']),
        amountYuan: signed?.abs(),
        signedAmountYuan: signed,
        incoming: incoming,
        paidAt: parseEcardBillTime(item['paytime']),
      ),
    );
  }

  double? expenseTotal;
  double? rechargeTotal;
  final rawTotals = raw['totlist'];
  if (rawTotals != null && rawTotals is! List) {
    throw const FormatException('bill totals is not an array');
  }
  for (final item in (rawTotals as List?) ?? const []) {
    if (item is! Map) {
      throw const FormatException('bill total is not an object');
    }
    final kind = _positiveInt(item['tradetype']);
    final total = _money(item['tot']);
    if (total == null) continue;
    if (kind == 1) rechargeTotal = total.abs();
    if (kind == 2) expenseTotal = total.abs();
  }

  final totalPages = _positiveInt(raw['totalPage']);
  final hasMore =
      entries.isNotEmpty &&
      (totalPages != null && totalPages > 0
          ? page < totalPages
          : list.length >= math.max(1, pageSize));
  return EcardBillPage(
    entries: List.unmodifiable(entries),
    page: page,
    totalPages: totalPages,
    hasMore: hasMore,
    expenseTotal: expenseTotal,
    rechargeTotal: rechargeTotal,
  );
}
