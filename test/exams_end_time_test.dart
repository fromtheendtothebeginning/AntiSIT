import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_exams/exams_page.dart';

void main() {
  test('按本地考试结束时间判断，忽略非法日期和缺失时间', () {
    expect(
      examEndTime({'date': '2026-12-31', 'end': '10:30'}),
      DateTime(2026, 12, 31, 10, 30),
    );
    expect(examEndTime({'date': '2026-02-30', 'end': '10:30'}), isNull);
    expect(examEndTime({'date': '2026-12-31'}), isNull);
  });
}
