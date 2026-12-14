import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_ext/plugin_ext.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 市场目录固定按内置源顺序拉，不记住上次成功的镜像。
void main() {
  test('即使上次记的是 raw，也先拉 anticraft.top，再 jsDelivr、GitHub raw', () async {
    SharedPreferences.setMockInitialValues({
      'plugin.ext.market.mirror':
          'https://raw.githubusercontent.com/fromtheendtothebeginning/AntiSIT-market/main/',
    });
    final oldFetcher = MarketSource.fetcher;
    final urls = <String>[];
    MarketSource.fetcher = (uri) async {
      urls.add(uri.toString());
      throw StateError('offline');
    };
    addTearDown(() => MarketSource.fetcher = oldFetcher);
    MarketSource.I = MarketSource();
    await MarketSource.I.load(force: true);
    expect(urls, isNotEmpty);
    expect(urls.first, startsWith('https://anticraft.top/market/'));
    expect(urls[1], startsWith('https://cdn.jsdelivr.net/'));
    expect(urls[2], startsWith('https://raw.githubusercontent.com/'));
  });
}
