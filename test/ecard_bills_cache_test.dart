import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';

EcardBillEntry entry(String title) => EcardBillEntry(
  kind: EcardBillKind.expense,
  title: title,
  billName: '校园卡',
  routeInfo: '余额',
  amountYuan: 1,
  signedAmountYuan: -1,
  incoming: false,
  paidAt: DateTime(2026, 12, 1),
);

EcardBillPage page(
  int n,
  List<String> titles, {
  bool more = false,
  double? total,
}) => EcardBillPage(
  entries: [for (final t in titles) entry(t)],
  page: n,
  totalPages: n + (more ? 1 : 0),
  hasMore: more,
  expenseTotal: total,
  rechargeTotal: null,
);

void main() {
  test('当前月 30 秒内新鲜、历史月 10 分钟内新鲜，过期后仍可读', () {
    var now = DateTime(2026, 12, 30, 12);
    final c = EcardBillsCache(clock: () => now);
    final s = c.putFirst(
      'me',
      month: DateTime(2026, 12),
      pageSize: 20,
      page: page(1, ['a']),
    );
    expect(c.isFresh(s), isTrue);
    now = now.add(const Duration(seconds: 30));
    expect(c.isFresh(s), isTrue);
    now = now.add(const Duration(seconds: 1));
    expect(c.isFresh(s), isFalse);
    expect(c.read('me', month: DateTime(2026, 12), pageSize: 20), isNotNull);
    now = DateTime(2026, 12, 30, 12);
    final old = c.putFirst(
      'me',
      month: DateTime(2026, 9),
      pageSize: 20,
      page: page(1, ['b']),
    );
    now = now.add(const Duration(minutes: 10));
    expect(c.isFresh(old), isTrue);
    now = now.add(const Duration(minutes: 1));
    expect(c.isFresh(old), isFalse);
  });

  test('分页合并保留合计；重取第一页替换整月、丢弃旧后续页', () {
    var now = DateTime(2026, 12, 30);
    final c = EcardBillsCache(clock: () => now);
    c.putFirst(
      'me',
      month: DateTime(2026, 12),
      pageSize: 20,
      page: page(1, ['a'], more: true, total: 2),
    );
    final merged = c.appendPage(
      'me',
      month: DateTime(2026, 12),
      pageSize: 20,
      page: page(2, ['b'], total: null),
    )!;
    expect(merged.entries.map((e) => e.title), ['a', 'b']);
    expect(merged.expenseTotal, 2);
    expect(merged.lastPage, 2);
    expect(
      c.appendPage(
        'me',
        month: DateTime(2026, 12),
        pageSize: 20,
        page: page(4, ['x']),
      ),
      isNull,
    );
    c.putFirst(
      'me',
      month: DateTime(2026, 12),
      pageSize: 20,
      page: page(1, ['new']),
    );
    final again = c.read('me', month: DateTime(2026, 12), pageSize: 20)!;
    expect(again.entries.map((e) => e.title), ['new']);
    expect(again.lastPage, 1);
  });

  test('最多保留指定月份数并按最近使用淘汰；身份变化立即清空', () {
    final c = EcardBillsCache(
      maxMonths: 2,
      clock: () => DateTime(2026, 12, 30),
    );
    c.putFirst(
      'me',
      month: DateTime(2026, 10),
      pageSize: 20,
      page: page(1, ['10']),
    );
    c.putFirst(
      'me',
      month: DateTime(2026, 11),
      pageSize: 20,
      page: page(1, ['11']),
    );
    expect(c.read('me', month: DateTime(2026, 10), pageSize: 20), isNotNull);
    c.putFirst(
      'me',
      month: DateTime(2026, 12),
      pageSize: 20,
      page: page(1, ['12']),
    );
    expect(c.read('me', month: DateTime(2026, 11), pageSize: 20), isNull);
    expect(c.read('me', month: DateTime(2026, 10), pageSize: 20), isNotNull);
    expect(c.read('other', month: DateTime(2026, 10), pageSize: 20), isNull);
    expect(c.read('me', month: DateTime(2026, 10), pageSize: 20), isNull);
    c.clear();
    expect(c.read('other', month: DateTime(2026, 12), pageSize: 20), isNull);
  });
}
