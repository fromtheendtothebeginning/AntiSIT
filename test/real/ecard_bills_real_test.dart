// 真实校园卡消费明细只读验收：默认跳过，只有 REAL_VERIFY=1 且本地配置了
// docs/private/e2e.json 的 studentId / realName / payPassword 后才运行。
// 验证官方 getbilldata 的请求日期、令牌信封、字段与分页；绝不打印原始响应。
import 'dart:convert';
import 'dart:io';

import 'package:campus_core/campus_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _config() {
  final f = File('docs/private/e2e.json');
  if (!f.existsSync()) return <String, dynamic>{};
  final value = jsonDecode(f.readAsStringSync());
  return value is Map ? value.cast<String, dynamic>() : <String, dynamic>{};
}

String _ymd(DateTime d) =>
    '${d.year}${d.month.toString().padLeft(2, '0')}${d.day.toString().padLeft(2, '0')}';

void main() {
  final enabled = Platform.environment['REAL_VERIFY'] == '1';
  test(
    '真实校付宝：只读消费明细（字段结构、自然月边界、分页信封）',
    () async {
      final cfg = _config();
      final sid = '${cfg['studentId'] ?? ''}'.trim();
      final name = '${cfg['realName'] ?? ''}'.trim();
      final pay = '${cfg['payPassword'] ?? ''}';
      if (sid.isEmpty || name.isEmpty || pay.isEmpty) {
        throw StateError(
          '真实消费明细验收缺少 studentId / realName / payPassword；'
          '请在本地被忽略的 docs/private/e2e.json 填写后再运行（勿发到聊天）。',
        );
      }
      HttpOverrides.global = null;
      SharedPreferences.setMockInitialValues(<String, Object>{});
      AppState.I
        ..demo = false
        ..mode = AppMode.direct
        ..school = SchoolProfile.sit()
        ..studentInfo = null
        ..creds = (CampusCreds()
          ..studentId = sid
          ..realName = name
          ..payPassword = pay);
      addTearDown(() async {
        await CampusDirect.I.disconnect();
        AppState.I.creds = CampusCreds();
      });

      final now = DateTime.now();
      final current = DateTime(now.year, now.month);
      final previous = DateTime(now.year, now.month - 1);
      final summary = <String, Object?>{};
      for (final entry in [
        ('current', current, 1),
        ('previous', previous, 1),
      ]) {
        final label = entry.$1;
        final month = entry.$2;
        final page = entry.$3;
        final start = DateTime(month.year, month.month);
        final end = DateTime(month.year, month.month + 1, 0);
        final raw = await CampusDirect.I.ecardBills(
          page: page,
          pageSize: 20,
          startDate: _ymd(start),
          endDate: _ymd(end),
        );
        final parsed = parseEcardBillPage(raw, page: page, pageSize: 20);
        expect(parsed.page, page);
        final rows = raw['list'];
        expect(rows, isA<List>(), reason: '官方返回 data.list 数组');
        final list = rows as List;
        final first = list.isEmpty ? null : list.first;
        expect(first == null || first is Map, isTrue);
        // 真实响应可能当月为空；有流水时确认官方前端使用的字段存在且类型合法。
        if (first is Map) {
          expect(first.containsKey('tradetype'), isTrue);
          expect(first.containsKey('amount'), isTrue);
          expect(first.containsKey('paytime'), isTrue);
        }
        expect(raw['totlist'] == null || raw['totlist'] is List, isTrue);
        expect(parsed.entries.length, list.length);
        summary[label] = {
          'entry_count': parsed.entries.length,
          'has_total_pages': raw['totalPage'] != null,
          'has_totals': raw['totlist'] is List,
          'has_more': parsed.hasMore,
          'first_has_amount': first is Map && first['amount'] != null,
          'first_has_paytime': first is Map && first['paytime'] != null,
          'first_has_tradetype': first is Map && first['tradetype'] != null,
        };
      }
      final out = File('build/ecard_bills_real_result.json');
      out.writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(summary),
      );
      stdout.writeln('真实消费明细只读验收通过：$summary');
    },
    skip: enabled ? false : '设置 REAL_VERIFY=1 且本地配置支付凭据后才运行',
  );
}
