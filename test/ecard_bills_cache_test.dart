import 'package:shared_preferences/shared_preferences.dart';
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
  test('重启后恢复完整分页，隔离身份并随工具缓存清空', () async {
    SharedPreferences.setMockInitialValues({});
    final month = DateTime(2026, 12);
    final c = EcardBillsCache(persistent: true);
    c.putFirst(
      'a',
      month: month,
      pageSize: 1,
      page: page(1, ['one'], more: true, total: 5),
    );
    c.appendPage(
      'a',
      month: month,
      pageSize: 1,
      page: page(2, ['two'], more: true),
    );
    await c.pendingWrites;
    Future<EcardBillsSnapshot?> restore(String id) => EcardBillsCache(
      persistent: true,
    ).restore(id, month: month, pageSize: 1);
    expect(await restore('b'), isNull);
    final saved = (await restore('a'))!;
    expect(saved.entries.map((e) => e.title), ['one', 'two']);
    expect(saved.entries.last.paidAt, month);
    expect(saved.entries.last.signedAmountYuan, -1);
    expect(saved.expenseTotal, 5);
    expect(saved.hasMore, isTrue);
    expect(saved.lastPage, 2);
    await ToolPageCache.clearAll();
    expect(await restore('a'), isNull);
  });

  test('分页合并保留合计；重取第一页替换整月、丢弃旧后续页', () {
    final c = EcardBillsCache();
    c.putFirst(
      'me',
      month: DateTime(2026, 12),
      pageSize: 20,
      page: page(1, ['a'], more: true, total: 2),
    );
    final merged = c.read('me', month: DateTime(2026, 12), pageSize: 20)!;
    expect(merged.entries.map((e) => e.title), ['a']);
    c.appendPage(
      'me',
      month: DateTime(2026, 12),
      pageSize: 20,
      page: page(2, ['b'], total: null),
    );
    final afterMerge = c.read('me', month: DateTime(2026, 12), pageSize: 20)!;
    expect(afterMerge.entries.map((e) => e.title), ['a', 'b']);
    expect(afterMerge.expenseTotal, 2);
    expect(afterMerge.lastPage, 2);
    c.appendPage(
      'me',
      month: DateTime(2026, 12),
      pageSize: 20,
      page: page(4, ['x']),
    );
    expect(
      c
          .read('me', month: DateTime(2026, 12), pageSize: 20)!
          .entries
          .map((e) => e.title),
      ['a', 'b'],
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
    final c = EcardBillsCache(maxMonths: 2);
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
